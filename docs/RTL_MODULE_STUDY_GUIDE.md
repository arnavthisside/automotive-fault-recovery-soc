# RTL Module-by-Module Study Guide

**Project:** FPGA-Based Automotive Fault Recovery and Dynamic Reconfiguration System with RISC-V Embedded Control  
**Institution:** RV College of Engineering (CoE-EM) × Greaves Electric Mobility  

---

## 1. Architecture Overview

The SoC is partitioned into two hardware-isolated domains plus a board-level FPGA wrapper:
1. **Board Wrapper (`pynq_board_top.sv`):** 125→50 MHz Clocking Wizard (`clk_wiz_0`), reset synchronization, 2-FF input synchronizers, 20 ms button debouncers, LED/RGB status mapping, VIO (`vio_0`), and ILA (`ila_0`).
2. **RISC-V Supervisory Domain (`automotive_soc_top.sv`):** `picorv32` RV32I processor, `axi4lite_master_bridge`, `axi4lite_interconnect`, `instr_rom` (32 KB), `data_sram` (32 KB), `axi_uart`, `axi_timer`, and `axi_gpio`.
3. **Autonomous Hardware Recovery Domain (`recovery_domain_top.sv`):** Deterministic, CPU-independent pipeline executing fault reception, validation, classification, policy lookup, break-before-make reconfiguration, hardware event logging, and interrupt generation in **6–10 clock cycles (120–200 ns @ 50 MHz)**.

---

## 2. Shared Package

### `rtl/packages/fault_recovery_pkg.sv`
- **Role:** Central SystemVerilog package defining all types, constants, enumerations, fault IDs, policy bitfields, and default policy table values.
- **Key Definitions:**
  - `NUM_SUBSYSTEMS = 4` (`SUBSYS_MOTOR_DRIVE=0`, `SUBSYS_SENSOR=1`, `SUBSYS_BATTERY=2`, `SUBSYS_COMM=3`).
  - `severity_e`: `SEV_INFO (2'd0)`, `SEV_WARNING (2'd1)`, `SEV_MAJOR (2'd2)`, `SEV_CRITICAL (2'd3)`.
  - `op_mode_e`: `MODE_NORMAL (2'd0)`, `MODE_DEGRADED (2'd1)`, `MODE_LIMP_HOME (2'd2)`, `MODE_SAFE_SHUTDOWN (2'd3)`.
  - `derate_level_e`: `DERATE_100 (0)`, `DERATE_75 (1)`, `DERATE_50 (2)`, `DERATE_25 (3)`, `DERATE_0 (4)`.
  - `recovery_fsm_state_e`: 12 states (`FSM_IDLE` through `FSM_COMPLETE`, `FSM_ESCALATE`, `FSM_SAFE_STATE`).
  - `fault_event_t`, `policy_entry_t`, `event_log_entry_t` packed structs.
  - `CRIT_CLEAR_AUTH_KEY = 16'hA55A` and `DEVICE_ID_VAL = 32'h41564652` (`"AVFR"`).

---

## 3. Top-Level & Board Wrapper Modules

### `rtl/wrappers/pynq_board_top.sv`
- **Role:** Top-level FPGA wrapper for TUL PYNQ-Z2 / Digilent PYNQ-Z1 (`xc7z020clg400-1`).
- **Inputs:** `clk_125mhz_i`, `sw_i[1:0]`, `btn_i[3:0]`, `uart_rx_i`.
- **Outputs:** `led_o[3:0]`, `rgb4_o[2:0]`, `rgb5_o[2:0]`, `uart_tx_o`.
- **Internal Logic:**
  - `clk_wiz_0` (or `SIM_BEHAV_CLK` divider in fast RTL sim) converts `125 MHz` PL clock to `50 MHz` (`clk_50mhz`) and outputs `pll_locked`.
  - `rst_sync1_q` / `rst_sync2_q` (`ASYNC_REG = "TRUE"`) synchronize `pll_locked & ~btn_db_q[0]` into `rst_ni`.
  - 2-FF `ASYNC_REG` synchronizers (`sw_sync*`, `btn_sync*`) + 20 ms (`DEBOUNCE_CYC = 1_000_000`) per-button debouncers.
  - Switch/button fault decoder maps `SW[1:0]` to subsystem and `BTN[1..3]` to Warning/Major/Critical faults.
  - `vio_0` drives optional VIO fault injection, authorized `0xA55A` clear, and `cpu_stall`; `ila_0` captures 1024-sample waveforms of `fsm_state`, `op_mode`, `last_latency`, `ch_enable`, and `rec_irq`.
  - Drives `led_o[0..3]` (Primary active, Redundant active, Degraded/Limp, Safe-State), `rgb4_o` (Green/Yellow/Blue/Red mode), and `rgb5_o` (Green heartbeat or Red if `cpu_stall`).
- **Dependencies:** `clk_wiz_0`, `vio_0`, `ila_0`, `automotive_soc_top`.

### `rtl/top/automotive_soc_top.sv`
- **Role:** Integrates the PicoRV32 processor, AXI4-Lite fabric, memories, peripherals, and `recovery_domain_top`.
- **Inputs:** `clk_i`, `rst_ni`, `cpu_stall_i`, `uart_rx_i`, `sim_rx_valid_i/byte_i`, `gpio_in_i[31:0]`, `ext_fault_*`, `ext_clear_*`.
- **Outputs:** `uart_tx_o`, `sim_tx_valid_o/byte_o`, `gpio_out_o/dir_o`, `op_mode_o`, `safe_state_o`, `crit_latched_o`, `fsm_state_o`, `ch_health_o`, `ch_isolated_o`, `ch_enable_o`, `red_sel_o`, `derate_level_o`, `subsys_enable_o`, `last_latency_o`, `rec_irq_o`, `sw_reconfig_out_o`, `sw_bench_mode_o`.
- **Internal Logic:** Connects `picorv32` (`ENABLE_IRQ=1`, `PROGADDR_IRQ=32'h0000_0010`) through `axi4lite_master_bridge` to the 8-slave `axi4lite_interconnect`. Wires `rec_irq_o` to `cpu_irq[4]` and `timer_irq` to `cpu_irq[3]`.

---

## 4. RISC-V Core, Bus & Memory Modules

### `third_party/riscv_core/picorv32.v`
- **Role:** Open-source 32-bit RV32I processor core (YosysHQ) acting as supervisory controller.
- **Internal Logic:** Multi-cycle RV32I execution with native memory handshake (`mem_valid`/`mem_ready`), custom IRQ vector (`0x0000_0010`), and `cpu_stall_i` input (`~cpu_stall_i` gates `mem_ready` / wait-state or reset-independent stall). Hardware recovery continues uninhibited even when `cpu_stall_i = 1`.

### `rtl/bus/axi4lite_master_bridge.sv`
- **Role:** Converts PicoRV32 native `mem_valid`/`mem_instr`/`mem_wstrb` transactions into compliant AXI4-Lite master read/write channels.
- **Internal Logic:** Synchronous state machine (`always_ff @(posedge clk_i)`) handling `AW+W -> B` for stores (`mem_wstrb != 0`) and `AR -> R` for instruction fetches and loads (`mem_wstrb == 0`).

### `rtl/bus/axi4lite_interconnect.sv`
- **Role:** 1-master, 8-slave AXI4-Lite address decoder and multiplexer.
- **Address Decoding:**
  - Slave 0: `0x0000_0000` (`instr_rom`)
  - Slave 1: `0x1000_0000` (`data_sram`)
  - Slave 2: `0x2000_0000` (`axi_uart`)
  - Slave 3: `0x2000_1000` (`axi_timer`)
  - Slave 4: `0x2000_2000` (`axi_gpio`)
  - Slave 5: `0x4000_0000` (`recovery_domain_top` — Control/Status)
  - Slave 6: `0x4000_1000` (`recovery_domain_top` — Policy Table)
  - Slave 7: `0x4000_2000` (`recovery_domain_top` — Event Logger)

### `rtl/memory/instr_rom.sv`
- **Role:** 32 KB (8192 × 32-bit) read-only instruction/rodata Block RAM initialized via `$readmemh(INIT_FILE, mem)`.
- **Internal Logic:** Uses `(* ram_style = "block" *)` and synchronous `always_ff @(posedge clk_i)` read so Vivado infers `RAMB36E1` blocks without `REQP-1839` async reset warnings.

### `rtl/memory/data_sram.sv`
- **Role:** 32 KB (8192 × 32-bit) byte-writeable data/stack/heap Block RAM.
- **Internal Logic:** Separate synchronous `always_ff @(posedge clk_i)` BRAM read/write with 4-bit `s_axi_wstrb_i` byte enables and synchronous AXI4-Lite control registers.

---

## 5. Peripherals

### `rtl/peripherals/axi_uart.sv`
- **Role:** AXI4-Lite UART console (115200 baud @ 50 MHz with `baud_div = 434`; `baud_div = 4` in `SIM_FAST_UART` simulation) plus cycle-accurate simulation bypass (`sim_tx_valid_o`, `sim_rx_valid_i`).
- **Internal Logic:** 16-entry TX/RX FIFOs, 2-FF `ASYNC_REG` synchronizer (`rx_sync1_q`, `rx_sync2_q`) on `uart_rx_i`, start/8-data/stop bit serializer and oversampled deserializer.

### `rtl/peripherals/axi_timer.sv`
- **Role:** 32-bit free-running / compare timer at `0x2000_1000` generating `timer_irq_o` when `COUNT >= CMP`.

### `rtl/peripherals/axi_gpio.sv`
- **Role:** 32-bit general-purpose I/O at `0x2000_2000` with optional hardware fault-injection trigger (`GPIO_FAULT_INJ_EN`) translating GPIO edge events into fault packets.

---

## 6. Hardware Recovery Domain (`rtl/recovery/` & `rtl/subsystems/`)

### `rtl/recovery/recovery_domain_top.sv`
- **Role:** Top-level wrapper of the autonomous hardware fault recovery pipeline. Connects MMIO (`recovery_reg_bank`), external/GPIO fault inputs, FIFO, parser, classifier, policy engine, FSM, reconfiguration controller, logger, interrupt unit, and `ev_subsystems_model`.

### `rtl/recovery/timestamp_counter.sv`
- **Role:** 64-bit monotonic cycle counter (`timestamp_o[63:0]`) clocked at 50 MHz (`20 ns` resolution), shared by the hardware event logger and `REC_TIMESTAMP_LO/HI` MMIO registers.

### `rtl/recovery/fault_event_if.sv`
- **Role:** 3-source fault arbitration & ingestion interface (External Hardware > GPIO > RISC-V MMIO) with `ready/valid` handshaking and **Critical Bypass** (`crit_bypass_valid_o`) so `SEV_CRITICAL` faults bypass the FIFO immediately.

### `rtl/recovery/fault_event_fifo.sv`
- **Role:** Parameterized 16-deep synchronous FIFO buffering non-critical fault packets (`fault_event_t`) with `full`, `empty`, `count`, and `overflow_cnt` telemetry.

### `rtl/recovery/fault_event_parser.sv`
- **Role:** Combinational validator checking `fault_id` against the 19 supported automotive fault codes, `subsys_id < 4`, and `channel_id < 2`, flagging malformed packets (`event_is_valid_o = 0`).

### `rtl/recovery/severity_classifier.sv`
- **Role:** Combinational/override severity resolver mapping each `fault_id` to its hardware safety floor (`INFO`, `WARNING`, `MAJOR`, `CRITICAL`) and asserting `is_critical_o` so critical faults cannot be downgraded by software.

### `rtl/recovery/policy_lookup_engine.sv`
- **Role:** Maps `(severity, fault_id)` to a `policy_entry_t` (`action_mask`, `target_derate`, `target_mode`, `escalate_if_no_red`, `latch_critical`). Supports runtime updates from `recovery_reg_bank` except `SEV_CRITICAL`, which is permanently hardware-locked.

### `rtl/recovery/recovery_decision_fsm.sv`
- **Role:** Deterministic 12-state hardware FSM (`FSM_IDLE` → `FSM_CAPTURE_EVENT` → `FSM_VALIDATE_EVENT` → `FSM_CLASSIFY_FAULT` → `FSM_LOOKUP_POLICY` → `FSM_CHECK_CHANNEL_HEALTH` → `FSM_SELECT_ACTION` → `FSM_EXECUTE_RECOVERY` → `FSM_VERIFY_RECOVERY` → `FSM_LOG_EVENT` → `FSM_COMPLETE`, plus `FSM_ESCALATE` and `FSM_SAFE_STATE`).
- **Internal Logic:** Executes recovery in 6–10 cycles, preempts lower-priority handling on `crit_bypass_valid_i`, measures exact cycle latency (`lat_cnt_q` → `last_latency_o`, `max_latency_o`), and triggers `hw_event_logger` and `interrupt_gen_unit`.

### `rtl/recovery/reconfig_controller.sv`
- **Role:** Logical dynamic reconfiguration actuator (formally verified with SymbiYosys k-induction).
- **Internal Logic:**
  - Enforces **Break-Before-Make (BBM)** redundancy switching: disables both channels (`ch_enable_o[sid] <= 2'b00`) on cycle 1 and enables the healthy alternate channel on cycle 2 (`bbm_pending_q`), guaranteeing `ch_enable_o[i] != 2'b11` at all times.
  - Applies subsystem derating (`DERATE_100..DERATE_0`), channel isolation (`ch_isolated_o`), operating mode transitions (`NORMAL`, `DEGRADED`, `LIMP_HOME`, `SAFE_SHUTDOWN`), and critical latch (`crit_latched_o`) requiring `0xA55A` authorization key to clear.

### `rtl/recovery/hw_event_logger.sv`
- **Role:** 64-entry circular hardware ring buffer recording `seq_num`, `fault_id`, `subsys_id`, `severity`, `timestamp[31:0]`, `action_mask`, and `latency_cycles` for every fault event without CPU intervention.

### `rtl/recovery/interrupt_gen_unit.sv`
- **Role:** W1C (Write-1-to-Clear) interrupt status/enable aggregator combining 4 sources: Fault Received (`bit 0`), Recovery Complete (`bit 1`), Critical Fault (`bit 2`), and Policy/Escalation (`bit 3`).

### `rtl/recovery/recovery_reg_bank.sv`
- **Role:** AXI4-Lite slave bank exposing Control/Status (`0x4000_0000`), Policy Table (`0x4000_1000`), and Event Logger (`0x4000_2000`) registers to PicoRV32.

### `rtl/subsystems/ev_subsystems_model.sv`
- **Role:** Synthesizable behavioral model of the 4 EV subsystems (Motor Drive, Sensor Array, Battery Management, Communication Bus) reflecting `ch_health`, `ch_enable`, `red_sel`, `derate_level`, and `safe_state`.

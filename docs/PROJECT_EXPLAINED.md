# Project Explained — Automotive Fault Recovery & Dynamic Reconfiguration SoC

## 1. What Problem Does This Project Solve?
Electric vehicles (EVs) contain interconnected subsystems: motor drives, sensors, battery management (BMS), and communication buses. If a fault occurs (e.g., primary motor channel failure or battery overvoltage), software-only recovery on a microcontroller introduces interrupt entry latency, register stacking, and polling delays. This project solves that by placing **time-critical fault recovery in dedicated digital hardware (Domain B)** while keeping a **RISC-V processor (Domain A)** for supervision, runtime policy configuration, diagnostics, and logging.

## 2. Why Hardware-Based Recovery + RISC-V Supervision?
- **Hardware (Domain B):** Responds deterministically in **6–10 clock cycles (120–200 ns @ 50 MHz)** and continues operating even if the RISC-V CPU is stalled or interrupts are masked.
- **RISC-V (Domain A, PicoRV32 RV32I):** Provides programmability—booting bare-metal C firmware (`firmware/src/main.c`), configuring policies (`0x4000_1000`), reading hardware event logs (`0x4000_2000`), and serving a UART CLI (`0x2000_0000`).

## 3. Module-by-Module Breakdown
| Module | File | Role |
|---|---|---|
| `fault_recovery_pkg` | `rtl/packages/fault_recovery_pkg.sv` | Defines `fault_event_t`, fault IDs (`0x01..0x33`), severities, modes, and actions. |
| `picorv32` | `third_party/riscv_core/picorv32.v` | Third-party RV32I CPU with custom IRQ instructions (`0x0000_0010` vector). |
| `axi4lite_master_bridge` | `rtl/bus/axi4lite_master_bridge.sv` | Converts PicoRV32 native memory handshake to AXI4-Lite. |
| `axi4lite_interconnect` | `rtl/bus/axi4lite_interconnect.sv` | Decodes ROM (`0x0000_0000`), SRAM (`0x1000_0000`), UART/Timer/GPIO (`0x2000_*`), Recovery (`0x4000_*`). |
| `instr_rom` / `data_sram` | `rtl/memory/` | 32 KB BRAM ROM (initialized with `firmware_fpga.mem`) & 32 KB BRAM SRAM. |
| `fault_event_if` | `rtl/recovery/fault_event_if.sv` | Arbitrates External/TB, SW MMIO (`FAULT_INJECT`), and GPIO fault sources; stamps timestamp. |
| `fault_event_fifo` | `rtl/recovery/fault_event_fifo.sv` | 16-entry queue with sticky overflow and **critical-fault bypass** (`crit_bypass_valid_o`). |
| `fault_event_parser` | `rtl/recovery/fault_event_parser.sv` | Validates fault ID, subsystem match, and channel range; detects repeated/persistent faults. |
| `severity_classifier` | `rtl/recovery/severity_classifier.sv` | Classifies `INFO`/`WARNING`/`MAJOR`/`CRITICAL` and enforces critical invariants. |
| `policy_lookup_engine` | `rtl/recovery/policy_lookup_engine.sv` | Looks up committed severity policy or per-fault override (`SEV_POLICY_CRITICAL` locked). |
| `recovery_decision_fsm` | `rtl/recovery/recovery_decision_fsm.sv` | 13-state FSM (`IDLE` → `CAPTURE` → `VALIDATE` → `CLASSIFY` → `LOOKUP` → `CHECK_HEALTH` → `SELECT` → `EXECUTE` → `VERIFY` → `LOG` → `COMPLETE`) with `RECOVERY_TIMEOUT` escalation. |
| `reconfig_controller` | `rtl/recovery/reconfig_controller.sv` | Executes channel isolation (`ch_isolated_o`), 1-cycle break-before-make switching (`red_sel_o`, `ch_enable_o`), derating (`derate_level_o`), and mode transitions (`op_mode_o`). |
| `hw_event_logger` | `rtl/recovery/hw_event_logger.sv` | 64-entry circular 96-bit log buffer (non-blocking). |
| `interrupt_gen_unit` | `rtl/recovery/interrupt_gen_unit.sv` | W1C `INT_STATUS` + `INT_ENABLE` → `rec_irq_o` to PicoRV32. |
| `pynq_board_top` | `rtl/wrappers/pynq_board_top.sv` | 125→50 MHz `clk_wiz_0`, debounced buttons, switches, LEDs, RGBs, `vio_0`, `ila_0`. |

## 4. Three Complete Fault Walkthroughs
1. **Scenario A — Primary Motor Failure (`0x01`, MAJOR):** `ext_valid` asserts → `fault_event_if` stamps timestamp → `fault_event_fifo` → `recovery_decision_fsm` checks `ch_health_o[0][1]` (healthy) → `reconfig_controller` isolates `ch_isolated[0][0]=1`, disables both channels (`2'b00`) for 1 cycle (break-before-make), enables redundant (`2'b10`, `red_sel[0]=1`), sets `op_mode=DEGRADED` in **10 cycles (200 ns)** → `hw_event_logger` logs record → `rec_irq_o` interrupts PicoRV32.
2. **Scenario B — Motor Overtemperature (`0x04`, WARNING):** FSM looks up `SEV_POLICY_WARNING` → `reconfig_controller` sets `derate_level[0]=DERATE_75` (75%) and `op_mode=DEGRADED` in **9 cycles (180 ns)**.
3. **Scenario C — Battery Overvoltage (`0x20`, CRITICAL) While CPU Stalled (`cpu_stall_i=1`):** Even with PicoRV32 frozen, `FSM_CLASSIFY_FAULT` detects `is_critical=1` → jumps to `FSM_SAFE_STATE` → `reconfig_controller` asserts `safe_state_o=1`, `crit_latched_o=1`, `op_mode=SAFE_SHUTDOWN`, disables all subsystems in **6 cycles (120 ns)**. Requires `0xA55A` auth key to clear.

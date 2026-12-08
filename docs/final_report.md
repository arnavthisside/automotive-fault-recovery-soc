# Final Engineering Report
**Title:** FPGA-Based Automotive Fault Recovery and Dynamic Reconfiguration System with RISC-V Embedded Control  
**Institution:** RV College of Engineering (RVCE), Department of Electrical and Electronics Engineering  
**Centre:** Centre of Excellence in e-Mobility (CoE-EM) | **Collaboration:** RVCE × Greaves Electric Mobility  
**Guide:** Dr. Suresh C  

---

## 1. Abstract
Electric vehicles (EVs) integrate tightly coupled motor drive, sensor, battery management, and communication subsystems where a fault in one channel can jeopardize vehicle stability. Software-only fault handling introduces interrupt latency and execution jitter that are unsuitable for time-critical faults. This project presents an ASIC-oriented, synthesizable SystemVerilog SoC that decouples deterministic hardware recovery (Domain B) from RISC-V supervisory control (Domain A). Verified using Verilator, Cocotb, and bare-metal RV32I C firmware on an integrated PicoRV32 processor, the hardware recovery engine completes critical safe-state assertion in **6 clock cycles (120 ns @ 50 MHz)** and primary-to-redundant break-before-make switching in **10 clock cycles (200 ns @ 50 MHz)**—achieving a **44.1× speedup** over interrupt-driven RISC-V software (441 cycles) and **112.0× speedup** over polling software (1,120 cycles), while remaining operational even when the RISC-V CPU is stalled.

## 2. Introduction & Automotive Background
Modern EV platforms—such as electric two-wheelers and three-wheelers—rely on real-time coordination between traction inverters, position/current sensors, Battery Management Systems (BMS), and vehicle communication buses. While functional safety standards such as ISO 26262 motivate fail-safe and fail-operational architectures, this work serves as an educational laboratory proof-of-concept demonstrating deterministic digital fault containment, runtime logical reconfiguration, and hardware–software co-design.

## 3. Problem Definition & Objectives
- **Problem:** Software-only recovery suffers from bus arbitration, context-saving, and polling latency; fixed hardware recovery lacks runtime configurability.
- **Objectives:** (1) Design an ASIC-oriented SystemVerilog fault recovery architecture; (2) Implement a deterministic Recovery Decision FSM; (3) Support channel isolation, break-before-make redundancy switching, derating, and operating-mode control; (4) Integrate an RV32I RISC-V processor for supervision, policy updates, and diagnostics; (5) Quantify latency, hardware-vs-software speedup, and synthesis metrics.

## 4. Proposed Dual-Domain SoC Architecture
Aligned with Slide 11 of `COE ppt phase 1.pptx`:
- **Domain A (RISC-V Control Domain):** PicoRV32 (RV32I + IRQ), `axi4lite_master_bridge.sv`, `axi4lite_interconnect.sv`, 32 KB `instr_rom.sv` (`0x0000_0000`), 32 KB `data_sram.sv` (`0x1000_0000`), `axi_uart.sv` (`0x2000_0000`), `axi_timer.sv` (`0x2000_1000`), and `axi_gpio.sv` (`0x2000_2000`).
- **Domain B (Recovery Hardware Domain, `0x4000_0000..0x4000_2FFF`):** `timestamp_counter.sv`, `fault_event_if.sv`, `fault_event_fifo.sv`, `fault_event_parser.sv`, `severity_classifier.sv`, `policy_lookup_engine.sv`, `recovery_decision_fsm.sv`, `reconfig_controller.sv`, `hw_event_logger.sv`, `interrupt_gen_unit.sv`, `recovery_reg_bank.sv`, and `ev_subsystems_model.sv`.

## 5. Fault Event Interface & Severity Classification
The standardized packed `fault_event_t` structure carries `valid`, `fault_id` (8b), `subsys_id` (4b), `severity` (2b), `channel_id` (4b), `event_info` (14b), and `timestamp` (32b). `fault_event_if.sv` arbitrates between External/TB, Software MMIO, and GPIO sources. `fault_event_fifo.sv` provides a 16-entry queue with a dedicated **critical-fault bypass** so `SEV_CRITICAL` events are never dropped on overflow. Four severities (`INFO`, `WARNING`, `MAJOR`, `CRITICAL`) map to configurable policies, with `SEV_POLICY_CRITICAL` hardware-locked (`0x0000FC7B`) and shadow registers requiring an atomic `POLICY_COMMIT` write.

## 6. Recovery Decision Engine & Dynamic Reconfiguration
`recovery_decision_fsm.sv` implements a 13-state deterministic FSM with critical preemption, redundant-channel health checking, and a bounded `RECOVERY_TIMEOUT` (default 32 cycles). `reconfig_controller.sv` performs **runtime logical reconfiguration** (not FPGA bitstream DPR): channel isolation, 1-cycle break-before-make redundancy switching (enforcing mutually exclusive `ch_enable_o != 2'b11`), prototype derating (`100%`, `75%`, `50%`, `25%`, `0%`), and operating-mode transitions (`NORMAL`, `DEGRADED`, `LIMP_HOME`, `SAFE_SHUTDOWN`). Clearing a latched critical fault requires authorization key `0xA55A`.

## 7. Embedded RISC-V Firmware
Bare-metal RV32I C firmware (`firmware/src/main.c`, `6,476` bytes `.text`) boots from ROM, initializes `uart`, `recovery`, and PicoRV32 IRQs (`start.S`), and exposes an interactive UART CLI (`help`, `status`, `channels`, `logs`, `policy`, `set_policy`, `inject`, `clear`, `bench`, `version`).

## 8. Verification Methodology & Results
- **Unit Verification:** `tb_recovery_domain.sv` (**19/19 passed**), `tb_axi_bus.sv` (**5/5 passed**), `tb_fault_fifo.sv` (**4/4 passed**).
- **Full-System SoC Integration:** `tb_soc_integration.sv` (**9/9 passed**) booting actual RV32I firmware, testing UART CLI, runtime policy updates, CPU-stalled critical recovery (`cpu_stall_i = 1`), and on-chip HW vs SW benchmarking.
- **Randomized Verification:** Cocotb (`test_recovery_cocotb.py`, seed=42) across 25 randomized fault injections.

## 9. Experimental Results & HW vs. SW Comparison
Measured at 50 MHz (20 ns clock period) on `automotive_soc_top`:
- **Hardware CRITICAL Safe-State:** 6 cycles (120 ns)
- **Hardware WARNING Derating:** 9 cycles (180 ns)
- **Hardware MAJOR Redundancy Switch (BBM):** 10 cycles (200 ns)
- **RISC-V SW Interrupt-Driven Recovery:** 441 cycles (8,820 ns) — **44.1× slower than HW**
- **RISC-V SW Polling-Based Recovery:** 1,120 cycles (22,400 ns) — **112.0× slower than HW**

Plots and raw datasets are stored in `results/plots/` and `results/benchmarks/`.

## 10. FPGA & ASIC Considerations, Limitations & Conclusion
Core RTL is technology-independent and lint-clean under Verilator `-Wall`. Vivado Tcl scripts (`synthesis/vivado/build_vivado.tcl`) and Yosys synthesis (`synthesis/yosys/synth.ys`) are provided; physical board bitstreams are omitted pending target board confirmation. The prototype successfully validates deterministic hardware fault recovery with RISC-V supervisory control.

## 11. References
Refer to `COE ppt phase 1.pptx` Slide 14 for the complete Phase-1 literature references [1]–[10].

## 12. Vivado 2025.2 FPGA Synthesis, Implementation & Formal Proof (Updated)
- **Target Device & Board:** `xc7z020clg400-1` (Provisional TUL PYNQ-Z2; PYNQ-Z1 profile also provided)
- **Clocking:** 125 MHz PL reference (`H16`) → `clk_wiz_0` MMCM → **50.0 MHz** system clock (`WNS = +4.858 ns`, `TNS = 0.000 ns`, `WHS = +0.030 ns`, `THS = 0.000 ns`, `0` failing endpoints, `0` DRC errors).
- **Post-Route Resource Utilization (`pynq_board_top` with `clk_wiz_0`, `vio_0`, `ila_0`, PicoRV32, 32 KB ROM, 32 KB SRAM, Recovery Domain):**
  - **Slice LUTs:** `8,243` / `53,200` (`15.49%`) — `u_soc`: `6,091` (`u_cpu`: `1,836`, `u_recovery_domain`: `3,776`); `ila_0`: `1,236`; `vio_0`: `385`; `dbg_hub`: `472`
  - **Slice Registers:** `17,133` / `106,400` (`16.10%`)
  - **Block RAM Tiles:** `18` / `140` (`12.86%`) — `16` BRAM36 (`instr_rom` + `data_sram`) + `2` BRAM36 (`ila_0`)
  - **DSPs:** `0` / `220` (`0.00%`)
  - **Estimated Total On-Chip Power:** `0.252 W` (`0.143 W` Dynamic, `0.109 W` Static)
- **Expanded Verification & Formal Proof:**
  - `tb_expanded_verification.sv`: `1,019` faults injected, `1,023` checks passed, `0` failed.
  - SymbiYosys + Z3 (`reconfig_safety_formal.sby`): **Proven by k-induction** (`PASS`, `rc=0`) for channel mutual exclusion, safe-state subsystem/channel disable, and critical-latch authorization lock.
- **Generated Programming Files:** `deliverables/pynq_z2/automotive_recovery.bit` (`4,045,690` bytes) and `deliverables/pynq_z2/automotive_recovery.ltx` (`59,981` bytes). Physical board programming and hardware ILA capture remain pending physical PYNQ board connection.

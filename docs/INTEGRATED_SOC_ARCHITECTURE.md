# Integrated Automotive Monitoring, Fault Detection & Recovery SoC Architecture

**Project Title:** Digital Design of SoC for Real-Time Automotive Monitoring, Fault Detection and Recovery with RISC-V Embedded Control  
**Institution:** RV College of Engineering (CoE-EM) × Greaves Electric Mobility | **Guide:** Dr. Suresh C  
**System Clock:** `50 MHz` (`20 ns` period) | **Synthesis/Timing Evaluation Target:** `xc7z020clg400-1` (AMD Vivado `2025.2`)  

---

## 1. Three-Domain Architecture

1. **Domain A — Shared RISC-V Supervisory Control:**
   - `picorv32` RV32I processor (`ENABLE_IRQ=1`, `PROGADDR_IRQ=0x0000_0010`), `axi4lite_master_bridge`, 7-slave `axi4lite_interconnect`, 32 KB `instr_rom`, 32 KB `data_sram`, `axi_uart` (115200 baud / fast sim), `axi_timer`, and `axi_gpio`.
   - Executes bare-metal C firmware (`monitor`, `thresholds`, `detected`, `status`, `channels`, `logs`, `policy`, `clear`, `bench`).
2. **Domain B — Automotive Signal Monitoring & Fault Detection (`rtl/monitoring/`, Aditya Chachan):**
   - Accepts synchronous 50 MHz digitized inputs (`v_bus_i`, `i_phase_a/b/c_i`, `motor_speed_i`, `motor_temp_i`, `sensor_status_i`, `sample_valid_i`).
   - `signal_preprocessor`: 4-tap moving-average filter (`>> 2`) with startup tap preloading and 1-cycle raw bypass for critical OV/OC protection.
   - `signal_feature_extractor`: 16-sample mean-square currents + integer RMS, signed-safe peak detection, hysteresis zero-crossing frequency estimator, and windowed 3-phase current imbalance.
   - `automotive_fault_detector`: Detects 7 automotive fault conditions, applies persistence/hysteresis, prioritizes critical events, and outputs standardized fault packets over `ready/valid`.
   - `monitor_reg_bank`: AXI4-Lite slave at `0x4000_3000 – 0x4000_3FFF`.
3. **Domain C — Autonomous Fault Recovery & Dynamic Reconfiguration (`rtl/recovery/`, Arnav Saxena):**
   - `monitor_fault_event_if` arbitrates monitoring events and external fault injection into `recovery_domain_top` (critical priority, zero dropped events).
   - `fault_event_if`, 16-deep `fault_event_fifo` + critical bypass, `fault_event_parser`, `severity_classifier`, `policy_lookup_engine`, 12-state `recovery_decision_fsm`, `reconfig_controller` (Break-Before-Make switching, derating, safe-state latching, `0xA55A` auth clear), `hw_event_logger` (64 entries), and `interrupt_gen_unit`.

---

## 2. Terminology & Scope Boundaries
- **Fault Monitoring:** Continuous acquisition, filtering, and feature extraction on digitized automotive signals.
- **Fault Detection:** Comparing raw/filtered signals and extracted features against thresholds/rules to flag abnormal conditions.
- **Fault Classification:** Assigning standardized fault IDs and enforcing safety-critical severity floors (`severity_classifier`).
- **Fault Recovery:** Executing deterministic mitigation actions (isolation, redundancy switch, derating, safe shutdown).
- **Logical Runtime Reconfiguration vs. Physical FPGA Partial Reconfiguration:** This SoC implements **logical runtime hardware reconfiguration** (deterministic muxing, channel isolation, break-before-make switching, and power derating inside static RTL), **not** physical FPGA Dynamic Partial Reconfiguration (bitstream ICAP/PCAP reloading).
- **Submission Scope:** This is a synthesizable digital SoC design validated through RTL simulation, functional verification, formal verification of `reconfig_controller`, and Vivado synthesis/static timing analysis. Analog acquisition, physical FPGA board testing, real automotive sensor integration, actual EV deployment, and ASIC fabrication are outside the completed scope.

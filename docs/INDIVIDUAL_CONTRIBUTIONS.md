# Individual Contributions & Technical Boundaries

**Common Project Title:** Digital Design of SoC for Real-Time Automotive Monitoring, Fault Detection and Recovery with RISC-V Embedded Control  
**Institution:** Centre of Excellence in e-Mobility, RV College of Engineering × Greaves Electric Mobility  
**Guide:** Dr. Suresh C  

---

## 1. Shared SoC Infrastructure (Domain A & Integration)
- **Processor & Bus:** Single shared `picorv32` RV32I processor, `axi4lite_master_bridge`, 7-slave `axi4lite_interconnect` (`0x0000_0000` ROM, `0x1000_0000` SRAM, `0x2000_0000..2000` UART/Timer/GPIO, `0x4000_0000..2FFF` Recovery, `0x4000_3000` Monitoring).
- **Embedded Firmware:** Bare-metal C runtime, IRQ handler, and UART CLI supporting both monitoring inspection (`monitor`, `thresholds`, `detected`) and recovery supervision (`status`, `channels`, `logs`, `policy`, `clear`, `bench`).

## 2. Arnav Saxena (`1RV23EE012`) — Autonomous Fault Recovery & Dynamic Reconfiguration (Domain C)
- **Scope:** Fault event reception/FIFO (`fault_event_if`, `fault_event_fifo`), packet validation (`fault_event_parser`), hardware-enforced safety classification (`severity_classifier`), runtime policy engine (`policy_lookup_engine`), 12-state deterministic recovery FSM (`recovery_decision_fsm`), logical dynamic reconfiguration (`reconfig_controller`: Break-Before-Make switching, isolation, derating, safe-state latching, `0xA55A` authorized clearance), 64-entry `hw_event_logger`, and `interrupt_gen_unit`.
- **Key Verified Metrics:** Warning `9` cyc (`180 ns`), Major `10` cyc (`200 ns`), Critical `6` cyc (`120 ns`), CPU-stalled recovery verified, SymbiYosys k-induction formal proof (`PASS`) on `reconfig_controller.sv`.

## 3. Aditya Chachan — Real-Time Automotive Signal Monitoring & Fault Detection (Domain B)
- **Scope:** Digitized automotive signal interface (`v_bus`, 3-phase `i_a/b/c`, `motor_speed`, `motor_temp`, `sensor_status`), 4-tap moving-average preprocessor with startup preloading and raw critical bypass (`signal_preprocessor`), 16-sample feature extractor (`signal_feature_extractor`: mean-square/RMS, peak, hysteresis zero-crossing frequency, 3-phase imbalance), 7-fault priority detector (`automotive_fault_detector`), monitoring AXI4-Lite register bank (`monitor_reg_bank`), and priority arbiter (`monitor_fault_event_if`).
- **Key Verified Metrics:** `2`-cycle (`40 ns` @ 50 MHz) critical raw detection latency, `16`-sample feature window, `50 Hz` frequency estimation, `TP=7, TN=3, FP=0, FN=0` on synthetic verification dataset (`18/18` unit tests passed), `11`-cycle (`220 ns`) end-to-end Battery OV signal-to-safe-state latency.

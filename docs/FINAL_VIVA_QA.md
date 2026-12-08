# Final Viva Questions & Answers (Integrated SoC)

1. **Q: How are the two students' subsystems partitioned and connected?**  
   **A:** Domain A is the shared PicoRV32 + AXI4-Lite supervisory subsystem. Domain B (`rtl/monitoring/`, Aditya) processes digitized automotive signals and outputs standardized `fault_event_t` packets over a `ready/valid` interface. Domain C (`rtl/recovery/`, Arnav) arbitrates those packets via `monitor_fault_event_if` into `recovery_domain_top` to execute deterministic hardware mitigation.

2. **Q: Why does critical overvoltage/overcurrent use a raw bypass around the moving-average filter?**  
   **A:** A 4-tap moving average smooths noise on temperature, speed, and undervoltage, but delays sudden step spikes. Critical protection (`v_bus >= 60.0 V`, `|i| >= 30.0 A`) uses the 1-cycle raw bypass path with 0-sample persistence, achieving `2`-cycle (`40 ns`) detection and `11`-cycle (`220 ns`) end-to-end safe-state activation.

3. **Q: How do you avoid false 3-phase imbalance on balanced AC sinusoidal currents?**  
   **A:** Balanced 120°-shifted sine waves never have equal instantaneous values. `signal_feature_extractor.sv` computes per-phase mean-square (`I_ms`) over a 16-sample window and compares `max(I_ms) - min(I_ms)` (`90` during balanced operation vs. `23,710` during Phase A imbalance).

4. **Q: Does this project use FPGA Partial Bitstream Reconfiguration (DPR)?**  
   **A:** No. It uses **logical runtime hardware reconfiguration** (static-RTL Break-Before-Make channel switching, isolation, derating, and safe-state control), which is deterministic in `6–10` clock cycles and directly ASIC-portable.

5. **Q: What happens if the RISC-V CPU crashes or stalls during a fault?**  
   **A:** Both Domain B (monitoring/detection) and Domain C (recovery FSM/reconfiguration/logging) operate independently of CPU instruction execution. In `tb_integrated_automotive_demo` Scenario 8, `cpu_stall_i = 1` freezes PicoRV32 while `65.0 V` battery overvoltage is still detected and placed in `SAFE_SHUTDOWN`.

6. **Q: What is the scope limitation of the current submission?**  
   **A:** Validation was performed via Vivado 2025.2 RTL behavioral simulation, post-synthesis functional netlist simulation (baseline), formal k-induction on `reconfig_controller.sv`, and Vivado synthesis/static timing analysis. Physical PYNQ board testing, real EV sensors, and ISO 26262 certification are outside this academic submission scope.

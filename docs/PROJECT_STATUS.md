# Project Status & Persistent Progress Log

**Current Phase:** Final Integrated 3-Domain SoC & Dual Presentations Complete  
**Last Updated:** 2026-12-04  

## Completed Milestones
- [x] **Baseline Preserved:** Git branch `baseline_before_monitoring_integration` created at commit `4989502`; `backups/baseline_3396c84/` preserved.
- [x] **Domain B Monitoring RTL (`rtl/monitoring/`):** Implemented `signal_preprocessor.sv`, `signal_feature_extractor.sv`, `automotive_fault_detector.sv`, `monitor_fault_event_if.sv`, `monitor_reg_bank.sv`, and `automotive_monitor_top.sv`.
- [x] **3-Domain SoC & Firmware Integration:** Extended `fault_recovery_pkg.sv` (`FLT_MTR_PHASE_IMBAL`, `FLT_MTR_OVERSPEED`), `axi4lite_interconnect.sv` (Slave 6 at `0x4000_3000`), `automotive_soc_top.sv` (`ENABLE_MONITORING`), and RISC-V firmware (`monitor`, `thresholds`, `detected`).
- [x] **Vivado 2025.2 XSim Verification (9/9 Testbenches Passing, 0 Failures):**
  - `tb_automotive_monitor`: **18 PASSED, 0 FAILED** (`TP=7, TN=3, FP=0, FN=0`)
  - `tb_integrated_automotive_demo`: **14 PASSED, 0 FAILED** (Scenarios 1–10 + UART CLI)
  - Legacy Regression: `tb_recovery_domain` (**19/19**), `tb_axi_bus` (**5/5**), `tb_fault_fifo` (**4/4**), `tb_pynq_board` (**5/5**), `tb_expanded_verification` (**1,023/1,023**), `tb_vivado_demo` (**9/9**), `tb_soc_integration` (**9/9**).
- [x] **Integrated Synthesis (`results/final_integrated/reports/`):** `automotive_soc_top` (`ENABLE_MONITORING=1`, `xc7z020clg400-1` @ 50 MHz): `8,150` LUTs (`15.32%`), `14,961` FFs (`14.06%`), `16` BRAM36 (`11.43%`), `3` DSP48E1, `WNS = +0.689 ns`, `WHS = +0.045 ns`, `0` failing endpoints.
- [x] **Final Presentations & Submission Package:** `Arnav_Saxena_Final_CoE_Presentation.pptx` (`.pdf`), `Aditya_Chachan_Final_CoE_Presentation.pptx` (`.pdf`), and `FINAL_SUBMISSION/`.

## Scope Boundary
Physical FPGA board deployment, real sensor/ADC acquisition, and ISO 26262 certification are outside the current academic submission scope.

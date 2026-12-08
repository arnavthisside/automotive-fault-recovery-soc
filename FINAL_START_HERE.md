# FINAL START HERE — Validated Automotive Monitoring & Fault Recovery SoC Demo

**Frozen Baseline Tag**: `FINAL_VALIDATED_SOC_DEMO` (commit `50dd8bd`)  
**Production RTL & Firmware Diff vs `f084984`**: **0 changes** (100% preserved)

---

## 1. Quick-Start Demonstration (Windows Native)

1. Double-click **`LAUNCH_FINAL_DEMO.bat`** (automatically maps `V:`, clears port `8095`, starts `uvicorn dashboard.backend.dataset_app:app`, and opens `http://127.0.0.1:8095`).
2. Wait ~3 seconds for the header status pill to turn **`WS: LIVE RTL`**.
3. Replay real-world profiles (`ESOGU 15LMS Thermal Transition`, `Technion Healthy`, `Technion Open-Phase Fault`), inject any of the 7 fault classes, toggle **`Stall PicoRV32 CPU`**, test **`Bad Key (0x1234)`** vs **`Auth Clear (0xA55A)`**, and click **`Export Full CSV`** for 69-column validation data.

---

## 2. Verified Engineering & Acceptance Results

- **14 / 14 Playwright Browser Acceptance Scenarios**: **PASSED** (`0` console errors, `0` page errors, `0` failed requests) — see [results/final_browser_acceptance/FINAL_BROWSER_ACCEPTANCE_REPORT.md](results/final_browser_acceptance/FINAL_BROWSER_ACCEPTANCE_REPORT.md).
- **10-Point Audit & Technion Validation**: **PASSED** — `technion_normal_motor` (`TP=0, FP=0, FN=0, TN=240`), `technion_open_phase_fault` (`TP=16, FP=0, FN=0, TN=224`, `15` episodes, `FLT_MTR_OVERCURRENT (0x03)`), `sim_ns` exact `360 ns / 18 cycles @ 50 MHz`, `69`-column CSV — see [FINAL_LIVE_DASHBOARD_AUDIT.md](FINAL_LIVE_DASHBOARD_AUDIT.md) and [REAL_WORLD_DATASET_VALIDATION.md](REAL_WORLD_DATASET_VALIDATION.md).
- **Pytest Suite (`dashboard/tests/test_dataset_demo.py`)**: **3 / 3 PASSED**.
- **Existing 9-Testbench XSim Regression**: **All 9 testbenches PASSED (0 FAILED)**.

---

## 3. Key Locations
- **Dashboard Backend & UI**: `dashboard/backend/dataset_app.py`, `dashboard/frontend/dataset_dashboard.html`
- **RTL Testbench & XSim Bridge**: `verification/integration/tb_dataset_replay.sv`, `scripts/xsim_live_bridge.py`
- **Browser Acceptance Evidence**: `results/final_browser_acceptance/` (14 PNG screenshots, `acceptance_results.json`, `exported_live_session.csv`)
- **Dataset Validation Evidence**: `results/dataset_demo/` (`audit_validation_summary.json`, `technion_*_validation.csv`, PNG plots)
- **Final Submissions & Presentations**: `FINAL_SUBMISSION/`

---

## 4. Known Limitations
- **Open-Loop Replay**: Recorded dataset RPM and phase currents do not dynamically decay when `SAFE_SHUTDOWN` or `DERATE` is asserted.
- **Technion Sample Rate**: Source `.mat` files omit physical Hz metadata (`1600 Hz` is an assumed replay rate matching `monitor_reg_bank`'s default register).
- **Simulation Only**: Validated in Vivado 2025.2 XSim + Microsoft Edge; physical PYNQ-Z2 FPGA or EV dynamometer hardware testing was not performed.

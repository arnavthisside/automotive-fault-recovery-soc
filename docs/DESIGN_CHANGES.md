# Design Changes Summary (`feature/real-world-dataset-demo`)

- **Zero Production RTL Modifications**: `rtl/` (`automotive_soc_top`, `automotive_monitor_top`, `recovery_domain_top`, `picorv32`, etc.) is completely unchanged from validated baseline commit `f084984`.
- **Untouched Baseline Artifacts**: `vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr` and `FINAL_SUBMISSION/` presentations remain untouched.
- **New Verification & Co-Simulation Assets**:
  - `verification/integration/tb_dataset_replay.sv` — Dual-mode (batch + rising-edge live Tcl) RTL testbench.
  - `vivado/tcl/create_dataset_vivado.tcl` & `vivado/waveforms/12_dataset_replay.wcfg` — Isolated Vivado 2025.2 XSim project & waveform config.
  - `scripts/acquire_datasets.py`, `scripts/dataset_adapter.py`, `scripts/xsim_live_bridge.py`, `scripts/generate_dataset_plots.py`.
  - `dashboard/backend/dataset_app.py`, `dashboard/frontend/dataset_dashboard.html`, `dashboard/tests/test_dataset_demo.py`.
  - Root `.bat` launchers (`SETUP_DATASET_DEMO.bat`, `RUN_DATASET_SIMULATION.bat`, `START_LIVE_DASHBOARD.bat`, `OPEN_DATASET_VIVADO.bat`, `RUN_DATASET_VERIFICATION.bat`) & `.gitignore` exclusion of `datasets/raw/` and `*.mat`.

# Dashboard Demonstration & Reproduction Guide

## 1. Exact Reproduction Steps (Windows Native)

1. **Map Workspace Drive**:
   ```powershell
   if (!(Test-Path V:\)) { subst V: "<repo-root>" }
   ```
2. **Launch Live Dashboard**:
   Run `START_LIVE_DASHBOARD.bat` (or `python -m uvicorn dashboard.backend.dataset_app:app --app-dir V:\ --host 127.0.0.1 --port 8095`) and open `http://127.0.0.1:8095`.
3. **Reproduce Automated Audit & Technion Validation**:
   ```powershell
   python V:\scripts\run_audit_validation.py
   python -m pytest V:\dashboard\tests\test_dataset_demo.py -v
   ```
   Outputs are written to `V:\results\dataset_demo\audit_validation_summary.json`, `technion_normal_validation.csv`, and `technion_open_phase_validation.csv`.

## 2. Dashboard Controls & Verification Checklist
- **Profile Selector**: Switching datasets clears waveform & table history cleanly via `segment_id` without clearing the hardware `safe_state` latch (use **Reset SoC** for full hardware reset, or **Auth Clear (`0xA55A`)** when fault stimulus is removed).
- **Provenance & Open-Loop Banner**: Verify per-KPI tags (`RECORDED`, `NOMINAL`, `UNAVAILABLE`, `INJECTED`) and `Freq: N/A (freq_valid=0)` when no zero-crossing period is valid.
- **CSV Export**: Click **Export Full CSV** (`/api/export/csv`) to download the 69-column telemetry, threshold, latency, FSM trace, and 4-subsystem actuator log.

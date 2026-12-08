# Final Live Dashboard Engineering Audit

**Branch**: `feature/real-world-dataset-demo` | **Backup Tag**: `backup-pre-audit-afb1fd8`  
**Production RTL Changes**: **None** (Zero modifications to `rtl/`; all fixes isolated to testbench instrumentation, FastAPI backend, and HTML/JS frontend).

---

## 1. Issue-by-Issue Audit & Resolution Table

| # | Area | Original Problem / Question | Root Cause | Correction Implemented | Modified Files | Verification Evidence | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | **Timing (`sim_ns`)** | `sim_ns` incremented by `360000` per 18 cycles instead of `360 ns` @ 50 MHz. | `tb_dataset_replay.sv` used `` `timescale 1ns/1ps `` with `%0t` formatting `$time` in global `1 ps` precision (`1 ns = 1000`). | Replaced `%0t` with `longint'($realtime)` (`%0d`) in `tb_dataset_replay.sv` so `18 cycles * 20 ns = 360 ns`. | `verification/integration/tb_dataset_replay.sv` | `SIM_NS_DELTA: 360`, `CYC_DELTA: 18` | **PASS** |
| 2 | **Technion Open-Phase vs Phase Imbalance** | Technion open-phase triggers `FLT_MTR_OVERCURRENT` (`0x03`) without `FLT_MTR_PHASE_IMBAL` (`0x06`). | `signal_preprocessor` 4-tap moving average attenuates high-frequency Technion currents (`max_raw=389` -> `max_filt=144`), keeping 16-sample `imbal_ms` (`<= 4320`) below `thresh_imbal_ms = 10000`. | Preserved RTL thresholds unchanged; exported `imbal_ms`, `thresh_imbal_ms`, `i_a/b/c_filt`, and verified against Python reference (`4318` vs RTL `4320`). | `verification/integration/tb_dataset_replay.sv`, `scripts/run_audit_validation.py` | `technion_open_phase_validation.csv`, `audit_validation_summary.json` | **PASS** |
| 3 | **Single-Phase OC Secondary Imbalance** | Does sustained single-phase OC injection trigger secondary phase imbalance? | Sustained 16+ samples at `Ia=35.0 A` yields `imbal_ms = 98552 > 10000` when the 16-sample window closes. | Verified simultaneous `active_faults = 0b100010` (`bit1=OC`, `bit5=PH_IMBAL`) without masking. | `scripts/run_audit_validation.py` | `oc_secondary_imbal`: `bit1_oc=True, bit5_imbal=True` | **PASS** |
| 4 | **Latency Separation & Critical Retention** | Needed separate `det_lat`, `rec_lat`, `e2e_lat`, `last_fault_id`, and preserved `last_crit_rec_lat`. | Previous JSON omitted `last_fault_id`, `e2e_lat`, and `last_crit_rec_lat`. | Tracked `last_crit_rec_lat_q` in `tb_dataset_replay.sv` (`6 cyc = 120 ns`), computed `e2e_lat = det_lat + rec_lat`, exported `last_fault_id_hex/name`. | `verification/integration/tb_dataset_replay.sv`, `dashboard/backend/dataset_app.py` | `audit_validation_summary.json`: `last_crit_rec_lat=6` after subsequent OT | **PASS** |
| 5 | **Plot History on Dataset Switch** | Switching datasets retained old waveform points. | Frontend arrays `histV/I/Spd/Imb` only cleared on page reload. | Added `segment_id` counter in `dataset_app.py` on profile switch (without clearing HW safety latch) + `clearPlotHistory()` on `segment_id` change. | `dashboard/backend/dataset_app.py`, `dashboard/frontend/dataset_dashboard.html` | `SWITCH_SEG: 2 -> 3` | **PASS** |
| 6 | **Frequency Validity & Open-Loop Provenance** | Display `N/A` when `freq_valid=0`; separate `RECORDED`/`NOMINAL`/`UNAVAILABLE`/`INJECTED`; show open-loop disclaimer. | `freq_hz` rendered `0 Hz` before valid ZC period; generic single provenance badge. | Gated `freq_hz_display = None` when `freq_valid=0` (`"N/A"` in UI/CSV); added per-signal provenance badges + Open-Loop banner. | `dashboard/backend/dataset_app.py`, `dashboard/frontend/dataset_dashboard.html` | Verified in `/api/export/csv` (`freq_hz=N/A`) & UI | **PASS** |
| 7 | **4-Subsystem Actuators & Cycle FSM Trace** | Dashboard lacked Battery/Sensor/Comm decoding & cycle-level FSM transitions. | Only Motor channel bits were exported; table showed periodic snapshots. | Exported all 4 subsystems (`ch_en_*`, `ch_iso_*`, `red_sel`, `derate_*`) + cycle-level `fsm_trace` (`0->1->2->3->12->9->10->0`). | `verification/integration/tb_dataset_replay.sv`, `dashboard/backend/dataset_app.py`, `dashboard/frontend/dataset_dashboard.html` | Verified all 4 subsystems + `fsm_trace` | **PASS** |
| 8 | **69-Column CSV Export** | Needed full independent validation CSV export. | Previous CSV had 20 columns. | Expanded `/api/export/csv` to **69 columns** covering provenance, raw/filtered signals, RMS, thresholds, faults, latencies, FSM trace, and 4 subsystems. | `dashboard/backend/dataset_app.py` | `CSV_COLS: 69`, `HAS_THRESH_IMBAL: True` | **PASS** |
| 9 | **7-Fault & Policy Clean-Reset Verification** | Verify all 7 faults & policies individually from clean resets. | Needed isolated per-fault trace from clean reset. | Executed `run_audit_validation.py` across all 7 faults + 6 safety policy scenarios. | `scripts/run_audit_validation.py` | `7/7` faults & `6/6` policies **PASSED** | **PASS** |

---

## 2. Measurement Boundaries & Open-Loop Limitations
- **Detection Latency (`det_lat`)**: Cycles from fault condition persistence satisfaction (0 persistence raw bypass for OV/OC; `persist_limit=3` for UV/SNS/OS/OT; 16-sample window pulse for PH_IMBAL) to `fault_valid_o` assertion (`2 cycles = 40 ns` @ 50 MHz).
- **Recovery Latency (`rec_lat`)**: Cycles from recovery domain acceptance to `recovery_decision_fsm` action completion (`6 cycles = 120 ns` critical `SAFE_SHUTDOWN`; `9–10 cycles = 180–200 ns` major/warning).
- **End-to-End Latency (`e2e_lat`)**: `det_lat + rec_lat` when both belong to the latest event (`8–12 cycles = 160–240 ns`).
- **Open-Loop Replay**: Recorded dataset RPM and phase currents are pre-captured offline signals replayed into `automotive_soc_top`; they do **not** physically decay when `SAFE_SHUTDOWN` or `DERATE` is commanded. Physical PYNQ-Z2 FPGA or EV dynamometer testing was not performed.

---

## 3. Final Acceptance Audit (10-Point Verification)

| # | Acceptance Item | Verified Evidence | Status |
| :--- | :--- | :--- | :--- |
| 1 | **Technion Frequency Estimation vs Sampling Rate** | Technion `freq_valid=1` on `204/240` (normal) and `220/240` (open-phase) rows; RTL `freq_est_hz = sample_rate_hz (1600) / zc_period` produces `[48, 200, 228, 266, 400, 533, 800] Hz` (`zc_period = 2..8` samples), matching fast zero-crossings in Technion data. **Limitation**: `1600 Hz` is an assumed rate (source `Read_me` omits physical Hz). | **PASS** |
| 2 | **WebSocket Disconnect/Reconnect & Stale-Data Handling** | `dataset_dashboard.html` `ws.onclose` applies `body.ws-stale` (dims KPIs/charts), sets `WS: DISCONNECTED (STALE)`, and retries `connectWS()` every `1500 ms`; `ws.onopen` restores `WS: LIVE RTL`. | **PASS** |
| 3 | **Cycle-Level FSM Trace Correctness** | `fsm_trace` (`0->1->2->3->12->9->10->0` for OV/OC; `0->1->2->3->4->5->6->7->8->9->10->0` for UV/OT) matches `fault_recovery_pkg.sv` `recovery_fsm_state_e` (`0..12`). Fixed `FSM_NAMES` in `dataset_app.py` to use exact RTL enum names (`VERIFY_RECOVERY`, `LOG_EVENT`, `COMPLETE`, `ESCALATE`, `SAFE_STATE`). | **PASS** |
| 4 | **Critical Preemption & Break-Before-Make (BBM)** | Live TestClient verified `ot (DEGRADED) -> ov (SAFE_SHUTDOWN, safe=1)` preemption. `reconfig_controller.sv` (`bbm_pending_q`) breaks primary before enabling redundant channel on the next clock cycle. | **PASS** |
| 5 | **Per-Subsystem Decoding (`MTR/SNS/BAT/COM`)** | Verified in 69-col CSV (`ch_en_mtr=1, ch_en_sns=1, derate_mtr=75%`) and 4-subsystem UI table (`motor`, `sensor`, `battery`, `comm`). | **PASS** |
| 6 | **Exact Measurement Boundaries & `e2e_lat`** | `det_lat` = condition onset/persistence to `fault_valid_o` (`2 cyc`); `rec_lat` = recovery acceptance to FSM completion (`6–10 cyc`); `e2e_lat = det_lat + rec_lat` (`8–12 cyc`, conservative upper-bound sum; overlapped FIFO cycle saves 1 cyc inside `tb_integrated_automotive_demo`). | **PASS** |
| 7 | **All Dashboard Controls** | Verified `speed=10 Hz`, `start`, `pause`, `resume`, `step`, `inject(dur=3)` countdown (`remaining_after: 2`), `clear_injections` (`[]`), `cpu_stall` (`True -> False`), `0x1234`/`0xA55A`, and `reset`. | **PASS** |
| 8 | **Dataset Loop Indication & Per-Signal Provenance** | Verified `LOOP_WRAPAROUND: loop_count=1, cursor=1` after 181 steps on `esogu_15lms` (180 rows); CSV `prov_v_bus=RECORDED, prov_i_abc=UNAVAILABLE`. | **PASS** |
| 9 | **69-Column CSV Values Verified** | `CSV_SHAPE: (181, 69)`, `sim_ns=765470`, `cycles=38263`, `v_bus_v=49.7`, `imbal_ms=0`, `thresh_imbal_ms=10000`, `freq_hz=NaN` (`freq_valid=0`), `op_mode=DEGRADED`. | **PASS** |
| 10 | **Production RTL & Firmware Unchanged** | `git diff f084984..a771beb --stat -- rtl/ firmware/` returned empty (0 changes). | **PASS** |

---

## 4. Terminate Old Server & Launch Updated Dashboard (Exact Windows Commands)

```powershell
# 1. Terminate any existing Uvicorn/Python dashboard process listening on port 8095
Get-NetTCPConnection -LocalPort 8095 -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force }

# 2. Ensure V: drive mapping is active
if (!(Test-Path V:\)) { subst V: "<repo-root>" }

# 3. Launch updated Live RTL Dashboard (or double-click START_LIVE_DASHBOARD.bat)
python -m uvicorn dashboard.backend.dataset_app:app --app-dir V:\ --host 127.0.0.1 --port 8095
```

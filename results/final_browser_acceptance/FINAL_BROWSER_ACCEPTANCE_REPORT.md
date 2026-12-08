# Final Browser-Based Acceptance Report

- **Target URL**: `http://127.0.0.1:8095` (FastAPI + WebSocket + Live Vivado 2025.2 XSim RTL)
- **Browser Engine**: Playwright + Microsoft Edge (headless `1440x960`)
- **Automated Script**: [run_browser_acceptance.py](../../scripts/run_browser_acceptance.py)
- **Raw JSON Evidence**: [acceptance_results.json](acceptance_results.json)
- **Exported CSV Evidence**: [exported_live_session.csv](exported_live_session.csv) (`180` rows x `69` columns)
- **Production RTL / Firmware Modifications**: **None** (Zero changes to `rtl/` or `firmware/`).

---

## 1. Consolidated 14-Scenario PASS/FAIL Table

| # | Scenario | Time (s) | Expected Outcome | Observed Browser Output | Screenshot | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | **Normal ESOGU telemetry & provenance** | 4.08 | `NORMAL`, `V/T/S=RECORDED`, `I=UNAVAILABLE`, `Freq=N/A` | `MODE: NORMAL`, `V/T/S=RECORDED`, `I=UNAVAILABLE`, `Freq: N/A (freq_valid=0)` | `screenshots/01_normal_esogu_provenance.png` | **PASS** |
| 2 | **Recorded ESOGU overtemp & 75% derating** | 15.22 | `DEGRADED`, `MTR_OT` active, Motor `75%` | `MODE: DEGRADED`, `led6: led on`, `MOTOR 1 0 0 75%`, `tagT=RECORDED` | `screenshots/02_recorded_esogu_overtemp_derate75.png` | **PASS** |
| 3 | **Sensor fault & sensor redundancy switching** | 4.71 | `DEGRADED`, `SNS_FLT` active, `0x10`, Sensor `RedSel=1` | `MODE: DEGRADED`, `led2: led on`, `SENSOR 2 1 1 100%`, `FLT_SNS_PRI_FAIL (0x10)` | `screenshots/03_sensor_fault_redundancy.png` | **PASS** |
| 4 | **Phase imbalance & motor redundancy switching** | 5.07 | `DEGRADED`, `PH_IMB` active, `0x06`, Motor `RedSel=1` | `MODE: DEGRADED`, `led5: led on`, `MOTOR 2 1 1 100%`, `FLT_MTR_PHASE_IMBAL (0x06)` | `screenshots/04_phase_imbalance_motor_red.png` | **PASS** |
| 5 | **Battery undervoltage & `LIMP_HOME`** | 4.47 | `LIMP_HOME`, `BAT_UV` active, `0x21`, `SAFE_STATE: 0` | `MODE: LIMP_HOME`, `led3: led on`, `SAFE_STATE: 0`, `FLT_BAT_UNDERVOLT (0x21)` | `screenshots/05_battery_uv_limp_home.png` | **PASS** |
| 6 | **Motor overspeed & `DEGRADED` mode** | 4.58 | `DEGRADED`, `MTR_OS` active, `0x07` | `MODE: DEGRADED`, `led4: led on`, `FLT_MTR_OVERSPEED (0x07)` | `screenshots/06_motor_overspeed_degraded.png` | **PASS** |
| 7 | **Motor OC, secondary imbalance & retained crit latency** | 5.06 | `SAFE_SHUTDOWN`, `MTR_OC+PH_IMB` active, `critLat=6 cyc` | `MODE: SAFE_SHUTDOWN`, `SAFE_STATE: 1`, `CRIT_LATCH: 1`, `Retained Crit Rec: 6 cyc (120 ns)` | `screenshots/07_motor_oc_secondary_imbal_crit_lat.png` | **PASS** |
| 8 | **Battery OV with PicoRV32 stalled** | 3.66 | `SAFE_SHUTDOWN`, `SAFE_STATE: 1` while `CPU STALLED` | `MODE: SAFE_SHUTDOWN`, `SAFE_STATE: 1`, `CPU: STALLED (HW ONLY)`, `led0: led on` | `screenshots/08_battery_ov_cpu_stalled.png` | **PASS** |
| 9 | **Invalid clear key (`0x1234`) rejection** | 0.16 | `SAFE_SHUTDOWN` & `SAFE_STATE: 1` retained | `MODE: SAFE_SHUTDOWN`, `SAFE_STATE: 1` | `screenshots/09_invalid_clear_rejected.png` | **PASS** |
| 10 | **Authorized clear (`0xA55A`) restores `NORMAL`** | 0.15 | `NORMAL`, `SAFE_STATE: 0`, `CRIT_LATCH: 0` | `MODE: NORMAL`, `SAFE_STATE: 0`, `CRIT_LATCH: 0` | `screenshots/10_authorized_clear_normal.png` | **PASS** |
| 11 | **Healthy Technion dataset replay** | 7.35 | `NORMAL`, `I=RECORDED`, `Freq VALID` | `MODE: NORMAL`, `SAFE_STATE: 0`, `tagI=RECORDED`, `Freq: 48 Hz (VALID)` | `screenshots/11_technion_healthy_replay.png` | **PASS** |
| 12 | **Open-phase Technion replay (no manual injections)** | 10.53 | `SAFE_SHUTDOWN`, `MTR_OC (0x03)`, `Active Injections: NONE` | `MODE: SAFE_SHUTDOWN`, `SAFE_STATE: 1`, `led1: led on`, `0x03`, `NONE` | `screenshots/12_technion_open_phase_fault.png` | **PASS** |
| 13 | **Dataset switch clears history, preserves latch, & `LOOP 1`** | 22.78 | History cleared, `SAFE_STATE: 1` preserved, `LOOP 1` | `safe_preserved_on_switch: SAFE_STATE: 1`, `LOOP 1 \| SAMPLE 0/180` | `screenshots/13_dataset_switch_and_loop.png` | **PASS** |
| 14 | **FSM trace, 69-col CSV export & WS stale/reconnect** | 2.05 | 69 cols, `fsm_trace` present, WS stale->`LIVE RTL`, 0 errors | `csv_shape=[180, 69]`, `fsm_trace='0->1->2->3->4->5->6->7->8->9->10->0'`, `DISCONNECTED (STALE)->LIVE RTL`, `0` console/page/network errors | `screenshots/14_fsm_trace_csv_and_ws_recovery.png` | **PASS** |

**Overall Result**: **14 / 14 PASSED** (`0` console errors, `0` page errors, `0` failed requests).

---

## 2. Defects Found & Resolved During Browser Acceptance
1. **Retained Critical Recovery Latency Overwritten by Secondary `MAJOR` Fault (`tb_dataset_replay.sv`)**:
   - *Root Cause*: `last_crit_rec_lat_q` previously checked `(crit_latched || safe_state || last_severity == SEV_CRITICAL)`, allowing secondary `PH_IMBAL` (`10 cyc`) during Scenario 07 to overwrite `MTR_OC`'s `6 cyc` critical latency.
   - *Fix*: Restricted capture strictly to `(dut.gen_monitoring.u_monitor.last_severity == SEV_CRITICAL) && last_latency != 16'd0`. Scenario 07 now preserves `6 cyc (120 ns)`.
2. **Duplicate Step Row on Profile Switch & Missing Favicon (`dataset_dashboard.html`)**:
   - *Root Cause*: `updateUI()` appended `r.step > 0` even when switching profiles without advancing steps, and missing `<link rel="icon">` caused a 404 console error.
   - *Fix*: Added `lastRenderedStep` guard and `<link rel="icon" href="data:,">`.

---

## 3. Remaining Limitations
- Dataset replay is **open-loop**: recorded RPM and phase currents do not physically decay in response to `SAFE_SHUTDOWN` or `DERATE` commands.
- Technion normalized `.mat` files omit physical sample-rate metadata (`1600 Hz` is an assumed rate matching `monitor_reg_bank`'s default register).
- Executed on Windows-native Vivado 2025.2 XSim + Microsoft Edge; physical PYNQ-Z2 FPGA or EV dynamometer testing was not performed.

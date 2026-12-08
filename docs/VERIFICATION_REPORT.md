# Dataset-Driven Demo Verification Report

## 1. Batch XSim Dataset Replay (`tb_dataset_replay`)

Executed in Vivado 2025.2 XSim (`tb_dataset_replay_behav`, `ENABLE_MONITORING=1`):
- Replayed 180 real 1 Hz urban cargo EV samples from `esogu_15lms_thermal_transition.hex`:
  - Normal telemetry (`< 85 °C`) maintained `MODE_NORMAL`.
  - Natural `>= 85 °C` motor temperature samples triggered `mon_active_faults[6]`, `DERATE_75`, and `MODE_DEGRADED`.
- Verified controlled fault injection + recovery on top of real ESOGU telemetry:
  - Battery OV (`64.0 V`): `det_lat = 2 cycles`, `rec_lat = 6 cycles`, `safe_state = 1`, `crit_latched = 1`.
  - Unauthorized clear (`0x1234`) rejected; authorized clear (`0xA55A`) restored `MODE_NORMAL`.
  - CPU-stalled Motor Overcurrent (`35.0 A`, `cpu_stall_i = 1`): autonomous HW `SAFE_SHUTDOWN`.
  - Sensor fault, Battery UV, and Motor Overspeed (`5500 RPM`) all detected and recovered.
- **Result**: `DATASET REPLAY SUMMARY: 11 PASSED, 0 FAILED` (output saved to `results/dataset_demo/dataset_replay_results.csv`).

## 2. Automated Python + Live RTL Pytest Suite (`dashboard/tests/test_dataset_demo.py`)

Executed with Python 3.12 (`pytest V:\dashboard\tests\test_dataset_demo.py -v`):
- `test_processed_datasets_and_provenance`: **PASSED** (verified all 5 profiles, ESOGU 15LMS >=85 C count, and provenance tags).
- `test_xsim_live_bridge_7_faults_and_clear`: **PASSED** (verified live XSim boot, OV/OC/OT/SNS/UV/OS detection, CPU stall autonomous HW recovery, 0x1234 rejection, 0xA55A clear).
- `test_fastapi_endpoints_live_rtl`: **PASSED** (verified `/`, `/api/profiles`, `/api/control/step`, `/api/fault/inject`, `/api/soc/clear`, `/api/export/csv`).
- **Result**: `3 passed` in `11.70s`.

## 3. Live WebSocket End-to-End Verification (`http://127.0.0.1:8095`)

Verified against running Uvicorn server backed by `XSimLiveBridge`:
- `GET /api/state`: `200 NORMAL`
- `WS /ws` initial & playback frames (`esogu_15lms_thermal_transition`): advanced cursor & streamed `ESOGU_RECORDED_TELEMETRY` (`49.5 V`, `82 °C`)
- Fault injection OV (`64.0 V`) -> `SAFE_SHUTDOWN`, `safe_state=1`, `crit_latched=1`; `0xA55A` clear -> `NORMAL`, `safe_state=0`.

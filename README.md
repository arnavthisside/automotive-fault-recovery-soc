# Digital Design of SoC for Real-Time Automotive Monitoring, Fault Detection and Recovery with RISC-V Embedded Control

> **Original Validated Commit**: `50dd8bd` | **Validated Release Tag**: `FINAL_VALIDATED_SOC_DEMO`  
> **Publication Snapshot**: Clean source & validation release prepared from `feature/real-world-dataset-demo` (`8c4180a` / `50dd8bd`)  
> **Institution**: RV College of Engineering (Department of Electrical and Electronics Engineering, Centre of Excellence in e-Mobility)  
> **Industry Collaboration**: RVCE &times; Greaves Electric Mobility | **Project Guide**: Dr. Suresh C

---

## 1. Overview & Automotive Problem Statement

Modern electric vehicles (EVs) require deterministic, sub-microsecond hardware fault detection and safe-state enforcement when traction inverter, battery, or sensor faults occur—especially if supervisory software hangs or stalls under bus contention. Relying solely on software interrupt routines introduces unpredictable response delays and single-point-of-failure risks when the processor is stalled.

This project implements and validates a **three-domain SystemVerilog System-on-Chip (SoC)** running at **50 MHz (`20 ns/cycle`)** on a **PicoRV32 RISC-V** embedded core, combined with a **real-world EV/motor dataset replay and live Vivado 2025.2 XSim WebSocket dashboard**.

---

## 2. Three-Domain SoC Architecture

```text
+-----------------------------------------------------------------------------------+
|                        AUTOMOTIVE SOC TOP (50 MHz, 20 ns/clk)                     |
|                                                                                   |
|  [Domain A: Supervisory Control]       [Domain B: Real-Time Signal Monitoring]   |
|  +-----------------------------+       +----------------------------------------+ |
|  | PicoRV32 (RV32I) CPU        |       | 4-Tap Moving-Avg + Raw Bypass Preproc  | |
|  | AXI4-Lite Interconnect      |<----->| 16-Sample Feature Extractor (MS/RMS/   | |
|  | UART CLI / Timer / GPIO     | MMIO  |   Peak / Zero-Crossing Freq / Imbal)   | |
|  +--------------+--------------+       | 7-Fault Hardware Detector + Priority   | |
|                 |                      +-------------------+--------------------+ |
|                 | AXI4-Lite                                | Fault Events         |
|                 v                                          v                      |
|  [Domain C: Autonomous Hardware Recovery & Logical Reconfiguration]               |
|  +------------------------------------------------------------------------------+ |
|  | Fault Event FIFO (16-deep) -> Severity Classifier -> Policy Lookup Engine    | |
|  | -> Recovery Decision FSM (13 states) -> Reconfig Controller (BBM / Derate)   | |
|  | -> 4-Subsystem EV Model (Motor, Sensor, Battery, Comm) + HW Event Logger     | |
|  +------------------------------------------------------------------------------+ |
+-----------------------------------------------------------------------------------+
```

### Architectural Highlights
- **Supervisory RISC-V Control (`rtl/core/`, `firmware/`)**: PicoRV32 RV32I processor boots `firmware_sim.mem` in `32,934` cycles (`658.68 µs`), providing UART telemetry CLI (`monitor`, `thresholds`, `detected`, `logs`) and AXI4-Lite threshold configuration at `0x4000_3000`.
- **Monitoring & Detection Pipeline (`rtl/monitoring/`)**:
  - `signal_preprocessor.sv`: 4-tap moving-average filter with raw-sample bypass (`1`-cycle latency) for critical thresholds.
  - `signal_feature_extractor.sv`: 16-sample sliding window computing per-phase mean-square, integer RMS (`sqrt`), peak current/voltage, zero-crossing frequency (`sample_rate_hz / zc_period`), and phase imbalance (`ms_max - ms_min`).
  - `automotive_fault_detector.sv`: Priority-encoded hardware detector across 7 fault classes with configurable persistence (`persist_limit = 3` for non-critical, `0` for critical raw bypass).
- **Autonomous Recovery & Logical Reconfiguration (`rtl/recovery/`)**:
  - Executes independently in hardware **even when PicoRV32 is stalled (`cpu_stall_i = 1`)**.
  - Implements 13-state `recovery_decision_fsm`, Break-Before-Make (BBM) primary-to-redundant channel switching (`reconfig_controller.sv`), power derating (`DERATE_100` to `DERATE_0`), and safety-critical latch requiring authorized key `0xA55A` (rejecting `0x1234`). *(Reconfiguration is logical channel/mode switching in RTL, not physical partial bitstream reconfiguration.)*

---

## 3. Seven Monitored Faults & Verified Hardware Policies

| Bit | Fault ID | Condition & Default Threshold | Severity | Hardware Recovery Action | Measured Latency (@ 50 MHz) |
| :---: | :--- | :--- | :--- | :--- | :--- |
| `0` | `FLT_BAT_OVERVOLT` (`0x20`) | `v_bus_raw >= 60.0 V` (`600`) | **CRITICAL** | `SAFE_SHUTDOWN`, `safe_state=1`, `crit_latched=1`, `derate=0%` | `det=2 cyc` (40 ns), `rec=6 cyc` (120 ns) |
| `1` | `FLT_MTR_OVERCURRENT` (`0x03`) | `raw_i_max >= 30.0 A` (`300`) | **CRITICAL** | `SAFE_SHUTDOWN`, `ch_iso_mtr=1`, `safe_state=1`, `crit_latched=1` | `det=2 cyc` (40 ns), `rec=6 cyc` (120 ns) |
| `2` | `FLT_SNS_PRI_FAIL` (`0x10`) | `sensor_status != 4'b1111` | **MAJOR** | `DEGRADED`, Sensor BBM switch to redundant (`red_sel[1]=1`) | `det=2 cyc` (40 ns), `rec=10 cyc` (200 ns) |
| `3` | `FLT_BAT_UNDERVOLT` (`0x21`) | `v_bus_filt <= 36.0 V` (`360`) | **MAJOR** | `LIMP_HOME` (`op_mode=2`) | `det=2 cyc` (40 ns), `rec=9 cyc` (180 ns) |
| `4` | `FLT_MTR_OVERSPEED` (`0x07`) | `speed_filt >= 5000 RPM` | **MAJOR** | `DEGRADED`, Motor BBM switch to redundant (`red_sel[0]=1`) | `det=2 cyc` (40 ns), `rec=10 cyc` (200 ns) |
| `5` | `FLT_MTR_PHASE_IMBAL` (`0x06`) | `imbalance_ms >= 10000` (`(10 A)^2`) | **MAJOR** | `DEGRADED`, Motor BBM switch to redundant (`red_sel[0]=1`) | `det=2 cyc` (40 ns), `rec=10 cyc` (200 ns) |
| `6` | `FLT_MTR_OVERTEMP` (`0x04`) | `temp_filt >= 85 °C` | **WARNING** | `DEGRADED`, Motor derated to `DERATE_75` (75%) | `det=2 cyc` (40 ns), `rec=9 cyc` (180 ns) |

---

## 4. Real-World Dataset Integration & Live RTL Dashboard

Two independent public datasets drive `automotive_soc_top` (`ENABLE_MONITORING=1`) inside persistent **Vivado 2025.2 XSim** (`scripts/xsim_live_bridge.py`, `~94.2 ms/step`), streamed over WebSockets (`dashboard/backend/dataset_app.py`) to an interactive instrument-cluster UI (`dashboard/frontend/dataset_dashboard.html`):

| Dataset | Profile(s) | Provenance & Signals | Key Validation Result |
| :--- | :--- | :--- | :--- |
| **ESOGU-ML5EV** (Zenodo `14912892`, Apache-2.0) | `esogu_15lms_thermal_transition` (180 rows @ 1 Hz), `esogu_35lms_high_speed`, `esogu_25lms_mixed_drive` | `v_bus`, `temp`, `speed` (**RECORDED**); 3-phase `i_a/b/c` (**UNAVAILABLE** — `DC_Link_Current` never substituted) | Natural `>= 85 °C` region (36 raw rows) autonomously triggers `FLT_MTR_OVERTEMP` & `75%` derating |
| **Technion Motor Faults** (`gitlab.com/power-systems-technion/motor-faults`) | `technion_normal_motor` (240 rows), `technion_open_phase_fault` (240 rows) | `I0..I2`, `Speed` (**RECORDED**, assumed `1600 Hz`); `v_bus=48.0 V`, `temp=45 °C` (**NOMINAL**) | Normal: `TP=0, FP=0, FN=0, TN=240` (`MODE_NORMAL`). Open-Phase: `TP=16, FP=0, FN=0, TN=224`, 15 OC episodes (`0x03`), `SAFE_SHUTDOWN` |

### Selected Visual Evidence
![Normal ESOGU Provenance](results/final_browser_acceptance/screenshots/01_normal_esogu_provenance.png)
![Technion Open-Phase Fault Replay](results/final_browser_acceptance/screenshots/12_technion_open_phase_fault.png)
![RTL Dataset Replay Timeline](results/dataset_demo/rtl_dataset_replay_timeline.png)

---

## 5. Verification & Authoritative Synthesis Results

| Verification / Synthesis Suite | Authoritative Report / Scope | Verified Result |
| :--- | :--- | :--- |
| **Integrated Vivado XSim Regression** (`run_all_7_xsim.tcl` + `run_monitoring_xsim.tcl`) | All 9 RTL testbenches (`tb_recovery_domain`, `tb_axi_bus`, `tb_fault_fifo`, `tb_pynq_board`, `tb_expanded_verification`, `tb_vivado_demo`, `tb_soc_integration`, `tb_automotive_monitor`, `tb_integrated_automotive_demo`) | **9 / 9 PASSED, 0 FAILED** (`1,019` randomized faults / `1,023` checks in expanded suite) |
| **Batch Dataset Replay** (`tb_dataset_replay.sv`) | ESOGU natural thermal + 7-fault controlled matrix | **11 / 11 PASSED, 0 FAILED** |
| **Playwright Browser Acceptance** (`scripts/run_browser_acceptance.py`) | End-to-end UI + WebSocket + XSim RTL + 69-column CSV export | **14 / 14 PASSED**, `0` console/page/network errors |
| **Pytest Backend & Bridge Suite** (`dashboard/tests/test_dataset_demo.py`) | Dataset metadata, `XSimLiveBridge`, FastAPI endpoints | **3 / 3 PASSED** |
| **Integrated SoC Synthesis** (`results/final_integrated/reports/integrated_synth_timing.rpt` & `integrated_synth_utilization.rpt`) | `automotive_soc_top` (`ENABLE_MONITORING=1`, `xc7z020clg400-1`) | `WNS = 0.689 ns`, `TNS = 0.000 ns`, `WHS = 0.045 ns`, `8,150` LUTs (`15.32%`), `14,961` FFs (`14.06%`), `16` BRAM (`11.43%`), `3` DSPs (`1.36%`) |
| **Earlier Recovery-Only PYNQ-Z2 Impl.** (`vivado/reports/impl_timing_summary.rpt` & `impl_utilization.rpt`) | Pre-monitoring baseline `pynq_board_top` (`xc7z020clg400-1` post-route) | `WNS = 4.858 ns`, `WHS = 0.030 ns`, `8,243` LUTs (`15.49%`), `17,133` FFs (`16.10%`), `18` BRAM (`12.86%`), `0` DSPs |

---

## 6. Reproducible Windows Setup & Demo Instructions

### Prerequisites
- **OS**: Windows 10/11
- **EDA Tool**: AMD Vivado 2025.2 (update `config/vivado_environment.json` or `.bat` launchers if installed outside `<XILINX_VIVADO>\bin`)
- **Python**: Python 3.12 (`pip install -r requirements.txt`)
- **Path Mapping**: Map the repository to `V:\` to avoid Vivado Windows path-length limits:
  ```cmd
  subst V: "%CD%"
  ```

### Quick Start
1. **First-Time Setup** (downloads raw datasets & builds `Automotive_Dataset_Demo.xpr`): `SETUP_DATASET_DEMO.bat`
2. **Launch Live RTL Dashboard** (`http://127.0.0.1:8095`): `LAUNCH_FINAL_DEMO.bat`
3. **Run Batch XSim Replay & Plots**: `RUN_DATASET_SIMULATION.bat`
4. **Run Automated Tests**: `RUN_DATASET_VERIFICATION.bat`

---

## 7. Repository Structure
- `rtl/` — Production SystemVerilog/Verilog SoC (`core/`, `monitoring/`, `recovery/`, `bus/`, `memory/`, `peripherals/`, `subsystems/`, `top/`, `packages/`)
- `firmware/` — PicoRV32 C/assembly firmware, linker script, `firmware_sim.mem`
- `verification/` — Unit, integration, formal SVA properties, and `tb_dataset_replay.sv`
- `dashboard/` — FastAPI/WebSocket backend (`backend/dataset_app.py`), UI (`frontend/dataset_dashboard.html`), pytest (`tests/test_dataset_demo.py`)
- `scripts/` — Dataset acquisition, fixed-point adapter, `xsim_live_bridge.py`, validation & Playwright suites
- `datasets/` — Processed CSV/HEX profiles & `dataset_metadata.json` (`datasets/raw/` excluded; reproducible via `scripts/acquire_datasets.py`)
- `vivado/` — Tcl build scripts, XDC constraints, `.wcfg` waveforms, baseline reports (generated caches/runs/snapshots excluded)
- `results/` — Browser acceptance evidence (`final_browser_acceptance/`), dataset replay validation (`dataset_demo/`), integrated synthesis reports (`final_integrated/`)
- `docs/`, `FINAL_LIVE_DASHBOARD_AUDIT.md`, `REAL_WORLD_DATASET_VALIDATION.md`, `FINAL_START_HERE.md` — Engineering documentation & audit reports

---

## 8. Third-Party Licenses & Dataset Citations
- **PicoRV32 (`rtl/core/`)**: Open-source RISC-V core by Claire Xenia Wolf, **ISC License** (copyright/permission notice preserved in source).
- **ESOGU-ML5EV Dataset**: Zenodo Record `14912892`, **Apache-2.0 License** (`datasets/raw/` excluded; reproducible via `scripts/acquire_datasets.py`).
- **Technion Synchronous Motor Faults Dataset**: `gitlab.com/power-systems-technion/motor-faults` (both raw `.mat` files and derived CSV/HEX profiles are **excluded from this public repository** because upstream licensing is not explicitly specified; run `SETUP_DATASET_DEMO.bat` or `scripts/acquire_datasets.py` + `scripts/dataset_adapter.py` to fetch and convert locally).
- **Project-Owned Code**: Academic project authored at RV College of Engineering; no blanket open-source license has been assigned without institutional/author authorization.

---

## 9. Known Limitations & Contributors
- **Known Limitations**: Open-loop dataset replay (recorded RPM/currents do not decay on shutdown); Technion `.mat` files lack physical Hz metadata (`1600 Hz` assumed); verified via Vivado 2025.2 XSim without physical PYNQ-Z2 FPGA, physical EV, or physical partial reconfiguration; no general fleet-wide 100% fault-detection claim is made.
- **Contributors**: **Arnav Saxena** (Fault Recovery, Dynamic Reconfiguration, Live Dataset Replay & Dashboard Integration) and **Aditya Chachan** (Real-Time Automotive Signal Monitoring & Fault Detection) — **RV College of Engineering**, Centre of Excellence in e-Mobility, in collaboration with **Greaves Electric Mobility**, guided by **Dr. Suresh C**.

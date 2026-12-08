# Real-World Dataset Validation Report

Independent verification executed from clean XSim resets (`scripts/run_audit_validation.py`) with **zero manual fault injections**.

---

## 1. Dataset Scaling, Sampling Rate & Provenance

| Dataset Profile | Source File | Samples | Sampling Rate & Resampling | Scaled Signal Mapping & Provenance |
| :--- | :--- | :--- | :--- | :--- |
| **`technion_normal_motor`** | `Preprocessed_No_failed.mat` (`train_data[0, :240]`, shape `(329, 10000, 9)`) | 240 | Assumed `1600 Hz` (`dataset_time_s = i / 1600.0`; source `Read_me` omits Hz); no interpolation/resampling (`stride=1`) | `i_a/b/c = round(I0..2 * 1000)` (**RECORDED**); `speed` (**RECORDED**); `v_bus = 48.0 V`, `temp = 45 °C`, `sns = 0xF` (**NOMINAL**) |
| **`technion_open_phase_fault`** | `Preprocessed_Disconnect_Phase_10_11_21_.mat` (`train_data[0, :240]`, shape `(703, 10000, 9)`) | 240 | Assumed `1600 Hz` (`stride=1`, no resampling) | `i_a/b/c = round(I0..2 * 1000)` (**RECORDED**); `speed` (**RECORDED**); `v_bus = 48.0 V`, `temp = 45 °C`, `sns = 0xF` (**NOMINAL**) |
| **`esogu_15lms_thermal_transition`** | `15LMS.csv` (Zenodo `14912892`, Apache-2.0) | 180 | Native `1.0 Hz` (`stride=1`) | `v_bus`, `temp`, `speed` (**RECORDED**); `i_a/b/c = 0` (**UNAVAILABLE**, `DC_Link_Current` never substituted) |

---

## 2. Healthy vs Open-Phase Replay Results (Clean Resets, No Manual Injections)

| Metric | `technion_normal_motor` | `technion_open_phase_fault` |
| :--- | :--- | :--- |
| **Total Replayed Samples** | `240` | `240` |
| **Raw Samples `\|I\| >= 30.0 A` (`300`)** | `0` | `16` |
| **Confusion Matrix vs 30.0 A Threshold** | `TP=0, FP=0, FN=0, TN=240` (100% agreement) | `TP=16, FP=0, FN=0, TN=224` (100% agreement) |
| **Distinct Overcurrent Episodes** | `0` | `15` |
| **Detected Fault IDs (`last_fault_id`)** | `0x00` (`NONE`) | `0x03` (`FLT_MTR_OVERCURRENT`) |
| **First Fault Sample & Dataset Time** | `None` | Sample `64` (`dataset_time_s = 0.040 s`, `Ia=38.7 A`, `Ib=-38.9 A`, `Ic=0.1 A`) |
| **RTL `det_lat` / `rec_lat` (Critical OC)** | `N/A` | `2 cycles (40 ns)` / `6 cycles (120 ns)` |
| **RTL Peak Current (`max i_peak`, 4-tap filt)** | `10.5 A` | `14.4 A` |
| **RTL Max `imbal_ms` vs Python Reference** | `515` (RTL) vs `thresh = 10000` | `4320` (RTL) vs `4318` (Python ref), `thresh = 10000` |
| **Final Recovery State** | `MODE_NORMAL (0)`, `safe_state = 0` | `MODE_SAFE_SHUTDOWN (3)`, `safe_state = 1`, `crit_latched = 1` |

---

## 3. Root Cause: Why Open-Phase Triggers `0x03` Overcurrent Without `0x06` Phase Imbalance
1. `automotive_fault_detector.sv` evaluates **Motor Overcurrent (`cond_oc`)** on the **unfiltered raw peak** (`raw_i_max >= 300`, i.e., `30.0 A`), so all 16 raw samples reaching `38.9 A` trigger `FLT_MTR_OVERCURRENT` in `2 cycles`.
2. `automotive_fault_detector.sv` evaluates **Phase Imbalance (`cond_imbal`)** on `signal_feature_extractor`'s **16-sample mean-square difference** of **4-tap moving-average filtered currents** (`signal_preprocessor.sv`) against `thresh_imbal_ms = 10000` (`monitor_reg_bank.sv`).
3. Because Technion's AC oscillations reverse rapidly sample-to-sample, the 4-tap MA filter attenuates the peak amplitude from `38.9 A` (`raw`) down to `14.4 A` (`filt`), yielding `max_imbal_ms = 4320` (RTL) / `4318` (Python reference), which remains below `10000`.
4. **Limitation**: These results validate threshold agreement and RTL fault handling on two specific lab/urban datasets (`n=240` each); they do not claim general automotive fleet accuracy.

---

## 4. Individual 7-Fault & Policy Matrix (Clean Resets)

| Fault / Policy Case | `last_fault_id` | `det_lat` / `rec_lat` | `op_mode` / `safe_state` | Actuator Action (`mtr` / `red_sel`) | Retained Post-Fault | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Battery OV (`64.0 V`)** | `0x20` | `2` / `6` cyc | `SAFE_SHUTDOWN (3)` / `1` | `ch_en=0, derate=0%` | `SAFE_SHUTDOWN (1)` | **PASS** |
| **Motor OC (`35.0 A`)** | `0x03` | `2` / `6` cyc | `SAFE_SHUTDOWN (3)` / `1` | `ch_en=0, ch_iso=1, derate=0%` | `SAFE_SHUTDOWN (1)` | **PASS** |
| **Battery UV (`31.0 V`)** | `0x21` | `2` / `9` cyc | `LIMP_HOME (2)` / `0` | `ch_en=1, derate=100%` | `LIMP_HOME (0)` | **PASS** |
| **Motor OT (`92 °C`)** | `0x04` | `2` / `9` cyc | `DEGRADED (1)` / `0` | `ch_en=1, derate=75%` | `DEGRADED (0)` | **PASS** |
| **Sensor Fault (`0b1011`)** | `0x10` | `2` / `10` cyc | `DEGRADED (1)` / `0` | `red_sel=2` (Sensor red.) | `DEGRADED (0)` | **PASS** |
| **Motor Overspeed (`5500 RPM`)** | `0x07` | `2` / `10` cyc | `DEGRADED (1)` / `0` | `ch_en=2, ch_iso=1, red_sel=1` | `DEGRADED (0)` | **PASS** |
| **Phase Imbalance (`Ia=22 A`)** | `0x06` | `2` / `10` cyc | `DEGRADED (1)` / `0` | `ch_en=2, ch_iso=1, red_sel=1` | `DEGRADED (0)` | **PASS** |
| **CPU-Stalled OV / `0x1234` / `0xA55A` / Persist / Safe-Dom** | `0x20` | `2` / `6` cyc | Latch enforced & preserved | Preserves `last_crit_rec_lat=6` | Confirmed | **PASS** |

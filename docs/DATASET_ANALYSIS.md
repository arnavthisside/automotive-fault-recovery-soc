# Real-World Automotive Dataset Analysis

## 1. Selected Public Datasets

Two independent public electric-vehicle / motor-drive datasets are integrated on branch `feature/real-world-dataset-demo`. Each dataset comes from a separate physical testbench and is **never** combined into a single synthetic vehicle record.

| Dataset | Source & License | Files Acquired | Rate & Scale | Key Signals Used |
| :--- | :--- | :--- | :--- | :--- |
| **ESOGU-ML5EV** | Zenodo record `14912892` (Apache-2.0) | 35 CSV files, 14,658 total rows (`0.69 MB` zip, SHA256 `599D0F37D991B4D86F54C6E55137EDBCEBE691CDB0A893CE675442DD08ADC8F9`) | 1 Hz real urban cargo EV road telemetry, 0 nulls | `DC_Link_Voltage` (44.250–50.398 V), `MotorTemperature` (-1.0–90.500 °C), `Speed_Measured` (-38.0–4631.51 RPM), `DC_Link_Current` (-88.911–368.0 A, logged for reference only) |
| **Technion Synchronous Motor Faults** | GitLab `power-systems-technion/motor-faults` | `Preprocessed_No_failed.mat` (`194,277,610` bytes, `train_data` shape `(329, 10000, 9)`), `Preprocessed_Disconnect_Phase_10_11_21_.mat` (`414,574,928` bytes, `train_data` shape `(703, 10000, 9)`) | High-rate 3-phase benchtop recordings (`generate_dataset.py` channel order `0:V0..2:V2, 3:I0..5:I2, 6:Irot, 7:Speed`) | `I0, I1, I2` (normal range `[-0.2285, +0.2267]`), `Speed` (`[-0.32, 3.45]`) |

## 2. Generated Dataset Profiles (`datasets/processed/`)

Exported by `scripts/dataset_adapter.py` and cataloged in `datasets/dataset_metadata.json`:

1. **`esogu_15lms_thermal_transition`** (`15LMS.csv`, 180 samples @ 1 Hz):
   - `v_bus_range_v`: `48.29–50.05 V`
   - `temp_range_c`: `81.08–88.0 °C`
   - `speed_range_rpm`: `462.8–1684.4 RPM`
   - Contains **36 raw `>= 85.0 °C` samples** (39 rounded `temp_s16 >= 85` samples), naturally crossing the SoC's 85 °C motor overtemperature threshold without synthetic injection.
2. **`esogu_35lms_high_speed`** (`35LMS.csv`, 180 samples @ 1 Hz):
   - `v_bus_range_v`: `47.23–50.30 V`, `temp_range_c`: `53.09–64.72 °C`, `speed_range_rpm`: `176.4–4543.4 RPM`, 0 natural overtemp samples.
3. **`esogu_25lms_mixed_drive`** (`25LMS.csv`, 180 samples @ 1 Hz):
   - `v_bus_range_v`: `47.78–50.28 V`, `temp_range_c`: `76.0–79.44 °C`, `speed_range_rpm`: `-5.1–3441.6 RPM`.
4. **`technion_normal_motor`** (`Preprocessed_No_failed.mat`, 240 samples):
   - Healthy 3-phase motor currents scaled by `1000.0` to `0.1 A/LSB` (`~±23 A` peak envelope) with nominal synthetic `v_bus = 48.0 V` and `temp = 45 °C` supplements.
5. **`technion_open_phase_fault`** (`Preprocessed_Disconnect_Phase_10_11_21_.mat`, 240 samples):
   - Recorded 3-phase open-phase fault trial with `ac_current_provenance = TECHNION_RECORDED_3PHASE`.

#!/usr/bin/env python3
"""
Real-World Automotive Dataset Adapter for RTL Simulation & Live Dashboard
Converts ESOGU-ML5EV CSV telemetry and Technion Motor Faults .mat recordings
into fixed-point RTL-scaled sample streams matching automotive_soc_top.sv.

RTL Fixed-Point Scaling (verified against rtl/monitoring/*.sv):
  - v_bus_i         : uint16, 0.1 V/LSB   (e.g. 48.8 V -> 488)
  - i_phase_a/b/c_i : int16,  0.1 A/LSB   (e.g. -14.1 A -> -141)
  - motor_speed_i   : uint16, 1 RPM/LSB   (e.g. 1500 RPM -> 1500)
  - motor_temp_i    : int16,  1 degC/LSB  (e.g. 85 C -> 85)
  - sensor_status_i : uint4,  4'b1111 = all healthy
"""
import argparse
import hashlib
import json
from pathlib import Path
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW_ESOGU = ROOT / "datasets" / "raw" / "esogu_ml5ev" / "snmbzkrt87-ESOGU-ML5EV-2d8556e" / "data"
RAW_TECH = ROOT / "datasets" / "raw" / "technion_motor_faults"
PROC_DIR = ROOT / "datasets" / "processed"
META_PATH = ROOT / "datasets" / "dataset_metadata.json"


def clamp_u16(val: float) -> int:
    return max(0, min(65535, int(round(val))))


def clamp_s16(val: float) -> int:
    return max(-32768, min(32767, int(round(val))))


def process_esogu_profile(csv_name: str, profile_name: str, start_row: int, max_rows: int) -> dict:
    csv_path = RAW_ESOGU / csv_name
    df = pd.read_csv(csv_path)
    sub = df.iloc[start_row:start_row + max_rows].copy().reset_index(drop=True)

    # Timestamp normalization (seconds relative to segment start)
    ts = pd.to_datetime(sub["Time_Stamp"])
    t_rel_s = (ts - ts.iloc[0]).dt.total_seconds().astype(float)

    rows = []
    for i, r in sub.iterrows():
        v_raw = r["DC_Link_Voltage"]
        spd_raw = r["Speed_Measured"]
        tmp_raw = r["MotorTemperature"]
        dc_i = r["DC_Link_Current"]

        valid = not (pd.isna(v_raw) or pd.isna(spd_raw) or pd.isna(tmp_raw))
        sns_sts = 0xF if valid else 0x0

        # Never substitute DC_Link_Current for 3-phase AC currents; hold Ia/Ib/Ic = 0 (unavailable)
        rows.append({
            "sample_idx": i,
            "dataset_time_s": round(float(t_rel_s.iloc[i]), 3),
            "dataset_timestamp": str(r["Time_Stamp"]),
            "v_bus_u16": clamp_u16(v_raw * 10.0) if valid else 480,
            "i_a_s16": 0,
            "i_b_s16": 0,
            "i_c_s16": 0,
            "speed_u16": clamp_u16(max(0.0, float(spd_raw))) if valid else 0,
            "temp_s16": clamp_s16(tmp_raw) if valid else 25,
            "sensor_status_u4": sns_sts,
            "dc_link_current_a": round(float(dc_i), 2),
            "provenance": "ESOGU_RECORDED_TELEMETRY",
            "ac_current_provenance": "UNAVAILABLE_NOMINAL_ZERO",
            "natural_overtemp": int(float(tmp_raw) >= 85.0) if valid else 0,
        })

    out_df = pd.DataFrame(rows)
    PROC_DIR.mkdir(parents=True, exist_ok=True)
    csv_out = PROC_DIR / f"{profile_name}.csv"
    hex_out = PROC_DIR / f"{profile_name}.hex"
    out_df.to_csv(csv_out, index=False)

    # Export compact space-separated integer file for Verilog $fscanf
    with hex_out.open("w", encoding="utf-8") as f:
        for r in rows:
            f.write(
                f"{r['v_bus_u16']} {r['i_a_s16']} {r['i_b_s16']} {r['i_c_s16']} "
                f"{r['speed_u16']} {r['temp_s16']} {r['sensor_status_u4']}\n"
            )

    return {
        "profile": profile_name,
        "source_file": csv_name,
        "samples": len(out_df),
        "sample_rate_hz": 1.0,
        "v_bus_range_v": [round(float(sub["DC_Link_Voltage"].min()), 2), round(float(sub["DC_Link_Voltage"].max()), 2)],
        "temp_range_c": [round(float(sub["MotorTemperature"].min()), 2), round(float(sub["MotorTemperature"].max()), 2)],
        "speed_range_rpm": [round(float(sub["Speed_Measured"].min()), 1), round(float(sub["Speed_Measured"].max()), 1)],
        "natural_overtemp_samples": int((sub["MotorTemperature"] >= 85.0).sum()),
        "csv_path": str(csv_out.relative_to(ROOT)).replace("\\", "/"),
        "rtl_stream_path": str(hex_out.relative_to(ROOT)).replace("\\", "/"),
    }


def process_technion_mat(mat_name: str, profile_name: str, key_hint: str, max_samples: int = 240) -> dict | None:
    mat_path = RAW_TECH / mat_name
    if not mat_path.exists() or mat_path.stat().st_size < 10000:
        return None
    import scipy.io as sio
    mat = sio.loadmat(str(mat_path))
    keys = [k for k in mat.keys() if not k.startswith("__")]
    arr = None
    if "train_data" in mat and isinstance(mat["train_data"], np.ndarray):
        arr = mat["train_data"]
    else:
        for k in keys:
            v = mat[k]
            if isinstance(v, np.ndarray) and v.ndim >= 2:
                if arr is None or v.size > arr.size:
                    arr = v
    if arr is None:
        return None

    # Handle 3D (trials, timesteps, features) or 2D (timesteps, features)
    # Per generate_dataset.py: 0:V0, 1:V1, 2:V2, 3:I0, 4:I1, 5:I2, 6:Irotor, 7:Speed
    if arr.ndim == 3:
        seq = arr[0]
    else:
        seq = arr
    if seq.shape[0] < seq.shape[1] and seq.shape[0] <= 16:
        seq = seq.T
    seq = seq[:max_samples]

    rows = []
    for i in range(len(seq)):
        row = seq[i]
        ia = float(row[3]) if len(row) > 5 else 0.0
        ib = float(row[4]) if len(row) > 5 else 0.0
        ic = float(row[5]) if len(row) > 5 else 0.0
        spd = abs(float(row[7])) if len(row) > 7 else 1500.0
        # Scale speed if normalized or rad/s vs RPM
        if spd < 100.0:
            spd = spd * 1500.0
        rows.append({
            "sample_idx": i,
            "dataset_time_s": round(i / 1600.0, 6),
            "dataset_timestamp": f"sample_{i}",
            "v_bus_u16": 480,  # Nominal 48.0 V synthetic supplement
            "i_a_s16": clamp_s16(ia * 1000.0),  # Technion normalized current [-0.23..+0.23] -> 0.1 A/LSB (~+/-23 A)
            "i_b_s16": clamp_s16(ib * 1000.0),
            "i_c_s16": clamp_s16(ic * 1000.0),
            "speed_u16": clamp_u16(spd),
            "temp_s16": 45,    # Nominal 45 C synthetic supplement
            "sensor_status_u4": 0xF,
            "dc_link_current_a": 0.0,
            "provenance": f"TECHNION_{key_hint}",
            "ac_current_provenance": "TECHNION_RECORDED_3PHASE",
            "natural_overtemp": 0,
        })

    out_df = pd.DataFrame(rows)
    csv_out = PROC_DIR / f"{profile_name}.csv"
    hex_out = PROC_DIR / f"{profile_name}.hex"
    out_df.to_csv(csv_out, index=False)
    with hex_out.open("w", encoding="utf-8") as f:
        for r in rows:
            f.write(
                f"{r['v_bus_u16']} {r['i_a_s16']} {r['i_b_s16']} {r['i_c_s16']} "
                f"{r['speed_u16']} {r['temp_s16']} {r['sensor_status_u4']}\n"
            )
    return {
        "profile": profile_name,
        "source_file": mat_name,
        "samples": len(out_df),
        "raw_shape": list(arr.shape),
        "raw_keys": keys,
        "csv_path": str(csv_out.relative_to(ROOT)).replace("\\", "/"),
        "rtl_stream_path": str(hex_out.relative_to(ROOT)).replace("\\", "/"),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-tech", action="store_true")
    args = parser.parse_args()

    profiles = []
    # Profile 1: ESOGU 15LMS segment crossing 85 C naturally (rows 180..360)
    profiles.append(process_esogu_profile("15LMS.csv", "esogu_15lms_thermal_transition", 180, 180))
    # Profile 2: ESOGU 35LMS high-speed urban loop (rows 0..180)
    profiles.append(process_esogu_profile("35LMS.csv", "esogu_35lms_high_speed", 0, 180))
    # Profile 3: ESOGU 25LMS mixed load + natural thermal rise (rows 0..180)
    profiles.append(process_esogu_profile("25LMS.csv", "esogu_25lms_mixed_drive", 0, 180))

    if not args.skip_tech:
        t1 = process_technion_mat("Preprocessed_No_failed.mat", "technion_normal_motor", "NORMAL")
        if t1:
            profiles.append(t1)
        t2 = process_technion_mat("Preprocessed_Disconnect_Phase_10_11_21_.mat", "technion_open_phase_fault", "OPEN_PHASE")
        if t2:
            profiles.append(t2)

    meta = {
        "generated_at": pd.Timestamp.now().isoformat(),
        "datasets": {
            "esogu_ml5ev": {
                "name": "ESOGU-ML5EV",
                "zenodo_doi": "10.5281/zenodo.14912892",
                "github": "https://github.com/snmbzkrt87/ESOGU-ML5EV",
                "license": "Apache-2.0",
                "sample_rate_hz": 1.0,
                "available_signals": ["DC_Link_Voltage", "DC_Link_Current", "MotorTemperature", "Speed_Measured", "Torque_Measured", "Time_Stamp"],
                "unavailable_signals": ["Phase_A_Current", "Phase_B_Current", "Phase_C_Current", "Sensor_Status_Flags"],
            },
            "technion_motor_faults": {
                "name": "Technion Synchronous Motor Electrical Fault Dataset",
                "gitlab": "https://gitlab.com/power-systems-technion/motor-faults",
                "available_signals": ["Voltage_0..2", "Current_0..2", "Rotor_Current", "Speed", "Fault_Label"],
                "unavailable_signals": ["DC_Link_Voltage", "Motor_Temperature"],
            },
        },
        "profiles": profiles,
    }
    META_PATH.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print("DATASET_ADAPTER_COMPLETE:", json.dumps(profiles, indent=2))


if __name__ == "__main__":
    main()

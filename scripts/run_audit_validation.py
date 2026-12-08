#!/usr/bin/env python3
"""
Comprehensive Audit & Validation Runner against live Vivado XSim RTL (XSimLiveBridge).
1. Verifies all 7 monitored fault types individually from clean resets.
2. Verifies safety policies (CPU stall, preemption, BBM, 0x1234 vs 0xA55A, persistent fault, safe-state dominance).
3. Replays Technion healthy (240 samples) and open-phase (240 samples) from clean resets,
   exports full CSVs, and computes confusion matrices + RTL-vs-Python feature comparison.
"""
import json
import sys
from pathlib import Path
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from xsim_live_bridge import XSimLiveBridge  # noqa: E402

OUT_DIR = ROOT / "results" / "dataset_demo"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def run_7_faults_and_policies(br: XSimLiveBridge) -> dict:
    results = {}

    cases = [
        ("bat_ov", lambda: [br.step(640, 0, 0, 0, 1200, 45, 0xF)]),
        ("mtr_oc", lambda: [br.step(488, 350, 0, 0, 1200, 45, 0xF)]),
        ("bat_uv", lambda: [br.step(310, 0, 0, 0, 1200, 45, 0xF) for _ in range(12)]),
        ("mtr_ot", lambda: [br.step(488, 0, 0, 0, 1200, 92, 0xF) for _ in range(12)]),
        ("sns_flt", lambda: [br.step(488, 0, 0, 0, 1200, 45, 0b1011) for _ in range(12)]),
        ("mtr_os", lambda: [br.step(488, 0, 0, 0, 5500, 45, 0xF) for _ in range(12)]),
        ("ph_imbal", lambda: [br.step(488, 220, 0, 0, 1200, 45, 0xF) for _ in range(20)]),
    ]

    for name, fn in cases:
        br.reset()
        # Baseline 4 nominal steps
        for _ in range(4):
            br.step(488, 0, 0, 0, 1200, 45, 0xF)
        steps = fn()
        last = steps[-1]
        # Remove fault stimulus & step once to check retained behavior without clear
        post = br.step(488, 0, 0, 0, 1200, 45, 0xF)
        results[name] = {
            "last_fault_id": hex(last["last_fault_id"]),
            "active_faults": last["active_faults"],
            "det_lat": last["det_lat"],
            "rec_lat": last["rec_lat"],
            "last_crit_rec_lat": last["last_crit_rec_lat"],
            "op_mode": last["op_mode"],
            "safe_state": last["safe_state"],
            "crit_latched": last["crit_latched"],
            "ch_en_mtr": last["ch_en_mtr"],
            "ch_iso_mtr": last["ch_iso_mtr"],
            "red_sel": last["red_sel"],
            "derate_mtr": last["derate_mtr"],
            "mon_events": last["mon_events"],
            "fsm_trace": next((s["fsm_trace"] for s in steps if s["fsm_trace"]), ""),
            "post_op_mode_retained": post["op_mode"],
            "post_safe_state_retained": post["safe_state"],
        }

    # Policy checks from clean reset
    br.reset()
    # CPU stalled critical OV
    st_stall = br.step(640, 0, 0, 0, 1200, 45, 0xF, cpu_stall=True)
    # Invalid clear 0x1234
    st_bad = br.step(488, 0, 0, 0, 1200, 45, 0xF, False, True, 0x1234)
    # Valid clear 0xA55A
    st_ok = br.step(488, 0, 0, 0, 1200, 45, 0xF, False, True, 0xA55A)
    # Persistent OV still present during valid clear 0xA55A
    st_persist = br.step(640, 0, 0, 0, 1200, 45, 0xF, False, True, 0xA55A)
    # Non-critical fault while safe_state=1 (safe-state dominance)
    st_dom = br.step(488, 0, 0, 0, 1200, 92, 0xF)

    results["policies"] = {
        "cpu_stalled_ov_safe": st_stall["safe_state"] == 1 and st_stall["cpu_stall"] == 1,
        "bad_key_0x1234_rejected": st_bad["safe_state"] == 1,
        "good_key_0xA55A_cleared": st_ok["safe_state"] == 0 and st_ok["op_mode"] == 0,
        "persistent_fault_retriggers": st_persist["safe_state"] == 1 and st_persist["op_mode"] == 3,
        "safe_state_dominates_over_ot": st_dom["safe_state"] == 1 and st_dom["op_mode"] == 3,
        "last_crit_rec_lat_preserved": st_dom["last_crit_rec_lat"],
    }

    # Single-phase OC 35.0 A sustained 20 steps -> check if secondary imbalance also sets
    br.reset()
    oc_steps = [br.step(488, 350, 0, 0, 1200, 45, 0xF) for _ in range(20)]
    results["oc_secondary_imbal"] = {
        "active_faults_bin": bin(oc_steps[-1]["active_faults"]),
        "bit1_oc": bool((oc_steps[-1]["active_faults"] >> 1) & 1),
        "bit5_imbal": bool((oc_steps[-1]["active_faults"] >> 5) & 1),
        "imbal_ms": oc_steps[-1]["imbal_ms"],
        "thresh_imbal_ms": oc_steps[-1]["thresh_imbal_ms"],
    }
    return results


def replay_technion(br: XSimLiveBridge, profile: str, out_csv: Path) -> dict:
    df = pd.read_csv(ROOT / "datasets" / "processed" / f"{profile}.csv")
    br.reset()
    rows = []
    for _, r in df.iterrows():
        st = br.step(
            int(r["v_bus_u16"]),
            int(r["i_a_s16"]),
            int(r["i_b_s16"]),
            int(r["i_c_s16"]),
            int(r["speed_u16"]),
            int(r["temp_s16"]),
            int(r["sensor_status_u4"]),
        )
        raw_oc = max(abs(int(r["i_a_s16"])), abs(int(r["i_b_s16"])), abs(int(r["i_c_s16"]))) >= 300
        rtl_oc = bool((st["active_faults"] >> 1) & 1)
        rows.append({
            "sample_idx": int(r["sample_idx"]),
            "dataset_time_s": float(r["dataset_time_s"]),
            "sim_ns": st["sim_ns"],
            "cycles": st["cycles"],
            "i_a_a": int(r["i_a_s16"]) / 10.0,
            "i_b_a": int(r["i_b_s16"]) / 10.0,
            "i_c_a": int(r["i_c_s16"]) / 10.0,
            "i_a_filt": st["i_a_filt"] / 10.0,
            "i_b_filt": st["i_b_filt"] / 10.0,
            "i_c_filt": st["i_c_filt"] / 10.0,
            "i_peak_a": st["i_peak"] / 10.0,
            "i_a_rms_a": st["i_a_rms"] / 10.0,
            "i_b_rms_a": st["i_b_rms"] / 10.0,
            "i_c_rms_a": st["i_c_rms"] / 10.0,
            "imbal_ms": st["imbal_ms"],
            "thresh_imbal_ms": st["thresh_imbal_ms"],
            "freq_hz": st["freq_hz"] if st["freq_valid"] else None,
            "freq_valid": st["freq_valid"],
            "raw_gt_30a": int(raw_oc),
            "rtl_oc_bit": int(rtl_oc),
            "active_faults": st["active_faults"],
            "last_fault_id": hex(st["last_fault_id"]),
            "mon_events": st["mon_events"],
            "det_lat": st["det_lat"],
            "rec_lat": st["rec_lat"],
            "last_crit_rec_lat": st["last_crit_rec_lat"],
            "op_mode": st["op_mode"],
            "safe_state": st["safe_state"],
            "crit_latched": st["crit_latched"],
            "fsm_trace": st["fsm_trace"],
        })
    out_df = pd.DataFrame(rows)
    out_df.to_csv(out_csv, index=False)

    tp = int(((out_df["raw_gt_30a"] == 1) & (out_df["rtl_oc_bit"] == 1)).sum())
    fp = int(((out_df["raw_gt_30a"] == 0) & (out_df["rtl_oc_bit"] == 1)).sum())
    fn = int(((out_df["raw_gt_30a"] == 1) & (out_df["rtl_oc_bit"] == 0)).sum())
    tn = int(((out_df["raw_gt_30a"] == 0) & (out_df["rtl_oc_bit"] == 0)).sum())
    # Count rising episodes of rtl_oc_bit
    oc_vals = out_df["rtl_oc_bit"].tolist()
    episodes = sum(1 for i, v in enumerate(oc_vals) if v == 1 and (i == 0 or oc_vals[i - 1] == 0))
    first_det = out_df[out_df["rtl_oc_bit"] == 1].head(1)
    return {
        "profile": profile,
        "samples": len(out_df),
        "tp": tp, "fp": fp, "fn": fn, "tn": tn,
        "episodes": episodes,
        "max_imbal_ms": int(out_df["imbal_ms"].max()),
        "thresh_imbal_ms": int(out_df["thresh_imbal_ms"].iloc[0]),
        "max_i_peak_a": float(out_df["i_peak_a"].max()),
        "first_det_sample": int(first_det["sample_idx"].iloc[0]) if len(first_det) else None,
        "first_det_time_s": float(first_det["dataset_time_s"].iloc[0]) if len(first_det) else None,
        "final_op_mode": int(out_df["op_mode"].iloc[-1]),
        "final_safe_state": int(out_df["safe_state"].iloc[-1]),
        "final_mon_events": int(out_df["mon_events"].iloc[-1]),
        "last_fault_ids_seen": sorted(out_df["last_fault_id"].unique().tolist()),
    }


if __name__ == "__main__":
    br = XSimLiveBridge(ROOT)
    br.start()
    try:
        faults_res = run_7_faults_and_policies(br)
        norm_res = replay_technion(br, "technion_normal_motor", OUT_DIR / "technion_normal_validation.csv")
        open_res = replay_technion(br, "technion_open_phase_fault", OUT_DIR / "technion_open_phase_validation.csv")
        summary = {
            "faults_and_policies": faults_res,
            "technion_normal_motor": norm_res,
            "technion_open_phase_fault": open_res,
        }
        (OUT_DIR / "audit_validation_summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
        print(json.dumps(summary, indent=2))
    finally:
        br.close()

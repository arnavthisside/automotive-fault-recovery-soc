#!/usr/bin/env python3
"""
Generate dataset and RTL replay figures in results/dataset_demo/.
"""
from pathlib import Path
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[1]
PROC_DIR = ROOT / "datasets" / "processed"
OUT_DIR = ROOT / "results" / "dataset_demo"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def plot_esogu_thermal_profile():
    df = pd.read_csv(PROC_DIR / "esogu_15lms_thermal_transition.csv")
    fig, axes = plt.subplots(3, 1, figsize=(10, 7.5), sharex=True)

    axes[0].plot(df["sample_idx"], df["v_bus_u16"] / 10.0, color="#0ea5e9", linewidth=1.6, label="DC Bus Voltage (V)")
    axes[0].axhline(58.0, color="#ef4444", linestyle="--", linewidth=1.0, label="OV Threshold (58.0 V)")
    axes[0].axhline(38.0, color="#f59e0b", linestyle="--", linewidth=1.0, label="UV Threshold (38.0 V)")
    axes[0].set_ylabel("V_bus (V)")
    axes[0].set_title("ESOGU-ML5EV 15LMS Urban Cargo EV Telemetry (1 Hz Recorded)")
    axes[0].legend(loc="upper right", fontsize=8)
    axes[0].grid(alpha=0.25)

    axes[1].plot(df["sample_idx"], df["speed_u16"], color="#10b981", linewidth=1.5, label="Motor Speed (RPM)")
    axes[1].set_ylabel("Speed (RPM)")
    axes[1].legend(loc="upper right", fontsize=8)
    axes[1].grid(alpha=0.25)

    axes[2].plot(df["sample_idx"], df["temp_s16"], color="#f97316", linewidth=1.8, label="Motor Temp (C)")
    axes[2].axhline(85.0, color="#ef4444", linestyle="--", linewidth=1.2, label="Overtemp Threshold (85 C)")
    axes[2].fill_between(
        df["sample_idx"],
        df["temp_s16"],
        85.0,
        where=(df["temp_s16"] >= 85),
        color="#ef4444",
        alpha=0.2,
        label="Natural >=85 C Region (36 samples)",
    )
    axes[2].set_ylabel("Temp (C)")
    axes[2].set_xlabel("Dataset Sample Index (1 Hz)")
    axes[2].legend(loc="lower right", fontsize=8)
    axes[2].grid(alpha=0.25)

    plt.tight_layout()
    plt.savefig(OUT_DIR / "esogu_15lms_profile.png", dpi=150)
    plt.close(fig)


def plot_technion_comparison():
    df_norm = pd.read_csv(PROC_DIR / "technion_normal_motor.csv").head(120)
    df_fault = pd.read_csv(PROC_DIR / "technion_open_phase_fault.csv").head(120)

    fig, axes = plt.subplots(2, 1, figsize=(10, 6.5), sharex=True)
    for ax, df, title in [
        (axes[0], df_norm, "Technion Dataset: Normal 3-Phase Motor Currents (Scaled 0.1 A/LSB)"),
        (axes[1], df_fault, "Technion Dataset: Open-Phase Fault (Disconnect_Phase_10_11_21)"),
    ]:
        ax.plot(df["sample_idx"], df["i_a_s16"] / 10.0, label="I_a (A)", linewidth=1.4)
        ax.plot(df["sample_idx"], df["i_b_s16"] / 10.0, label="I_b (A)", linewidth=1.4)
        ax.plot(df["sample_idx"], df["i_c_s16"] / 10.0, label="I_c (A)", linewidth=1.4)
        ax.set_ylabel("Current (A)")
        ax.set_title(title)
        ax.legend(loc="upper right", fontsize=8)
        ax.grid(alpha=0.25)
    axes[1].set_xlabel("High-Rate Sample Index (1.6 kHz)")
    plt.tight_layout()
    plt.savefig(OUT_DIR / "technion_phase_currents.png", dpi=150)
    plt.close(fig)


def plot_rtl_replay_results():
    csv_path = OUT_DIR / "dataset_replay_results.csv"
    if not csv_path.exists():
        return
    # Note: tb_dataset_replay writes 23 columns while header has 24 names if imbalance/tag shifted,
    # parse safely using header or explicit names if needed.
    df = pd.read_csv(csv_path, index_col=False)
    fig, axes = plt.subplots(3, 1, figsize=(11, 8), sharex=True)

    axes[0].plot(df["idx"], df["v_bus"] / 10.0, color="#0ea5e9", linewidth=1.4, label="V_bus (V)")
    axes[0].plot(df["idx"], df["temp"], color="#f97316", linewidth=1.4, label="Temp (C)")
    axes[0].set_ylabel("V / degC")
    axes[0].set_title("Vivado XSim RTL Dataset Replay + Controlled 7-Fault Injection Sequence")
    axes[0].legend(loc="upper left", fontsize=8)
    axes[0].grid(alpha=0.25)

    axes[1].plot(df["idx"], df["op_mode"], color="#8b5cf6", linewidth=1.6, drawstyle="steps-post", label="op_mode (0=Norm,1=Deg,2=Lim,3=Safe)")
    axes[1].plot(df["idx"], df["safe_state"] * 3.0, color="#ef4444", linestyle="--", linewidth=1.2, drawstyle="steps-post", label="safe_state (x3)")
    axes[1].set_ylabel("Recovery Mode")
    axes[1].legend(loc="upper left", fontsize=8)
    axes[1].grid(alpha=0.25)

    axes[2].bar(df["idx"], pd.to_numeric(df["rec_lat"], errors="coerce").fillna(0), color="#10b981", width=0.8, label="HW Recovery Latency (cycles @ 50 MHz)")
    axes[2].set_ylabel("Cycles")
    axes[2].set_xlabel("RTL Replay Sample Index (16 cycles / 320 ns per sample)")
    axes[2].legend(loc="upper left", fontsize=8)
    axes[2].grid(alpha=0.25)

    plt.tight_layout()
    plt.savefig(OUT_DIR / "rtl_dataset_replay_timeline.png", dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    plot_esogu_thermal_profile()
    plot_technion_comparison()
    plot_rtl_replay_results()
    print("GENERATED_PLOTS:", [p.name for p in sorted(OUT_DIR.glob("*.png"))])

# Demonstration Guide (Scenarios 1–10)

All demonstrations run against real compiled SystemVerilog RTL and compiled RV32I C firmware inside WSL2 Ubuntu.

## Prerequisites
```bash
cd "/mnt/c/Users/arnav/OneDrive/Desktop/coe int proj/automotive-fault-recovery-soc"
source scripts/env.sh
```

## Automated CLI & Simulation Demos
1. **Full SoC Integration Demo (Demos 1–9):**
   ```bash
   make test-integration
   ```
   Covers: RISC-V boot (`BOOT_OK`), Primary Motor failure + Redundant switch, UART CLI (`status`, `logs`, `clear 0xA55A`), Runtime policy modification (`set_policy`), CPU-stalled firmware-independent CRITICAL battery safe-state, and on-chip HW vs SW recovery benchmark (`bench`).
2. **Domain B Unit Demo (All Severities, Escalation, Auth Clear, Invalid Events):**
   ```bash
   make test-unit
   ```
3. **Quick End-to-End Bridge Demo (`make demo`):**
   ```bash
   make demo
   ```
4. **Interactive Web Dashboard (Demo 10):**
   ```bash
   make dashboard
   ```
   Open `http://127.0.0.1:8000` in your browser to inject faults, stall the RISC-V CPU, inspect EV subsystem states, and export event logs as CSV.

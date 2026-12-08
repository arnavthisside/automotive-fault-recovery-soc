# Live Automotive RTL Dashboard Guide

Access at `http://127.0.0.1:8095` after running `START_LIVE_DASHBOARD.bat`.

## Panel Overview

1. **Header Status Pills**:
   - `WS: LIVE RTL` confirms active WebSocket telemetry from `XSimLiveBridge`.
   - `MODE: NORMAL / DEGRADED / LIMP_HOME / SAFE_SHUTDOWN` reflects `recovery_decision_fsm` output `op_mode_o`.
   - `SAFE_STATE`, `CRIT_LATCH`, and `CPU: RUNNING / STALLED` display hardware safety latches and PicoRV32 stall status.
2. **Dataset Replay & Vivado XSim Controls**:
   - Select any of the 5 processed ESOGU or Technion profiles.
   - Use **Play**, **Pause**, **Step +1**, **Reset SoC**, rate slider (`1–15 Hz`), and **Export CSV**.
   - Timebase cards separate **Dataset Time**, **RTL Sim Time (50 MHz)**, **RTL Cycles**, and **XSim Wall Step**.
   - **Provenance Badge** shows whether current signals are recorded (`ESOGU_RECORDED_TELEMETRY`, `TECHNION_RECORDED_3PHASE`), synthetic nominal, or actively overridden by fault injection.
3. **Fault Injection & Autonomous HW Recovery Controls**:
   - Inject any of the 7 fault conditions (`ov`, `uv`, `oc`, `ot`, `sns`, `imbal`, `os`) for `1–30` steps.
   - Toggle **Stall PicoRV32 CPU** to demonstrate that critical overcurrent/overvoltage recovery still executes autonomously in hardware in **6 cycles (120 ns)**.
   - Test **Bad Key (`0x1234`)** (rejected) vs **Auth Clear (`0xA55A`)** (restores `MODE_NORMAL` once fault stimulus ends).
4. **Real-Time Waveforms & RTL Fault Inspector**:
   - Live dual charts (`V_bus` & `Motor Temp`, 3-phase `I_a/I_b/I_c`), 7 fault LEDs matching `active_faults_o[6:0]`, detection/recovery latency in cycles & ns, and transition history table.

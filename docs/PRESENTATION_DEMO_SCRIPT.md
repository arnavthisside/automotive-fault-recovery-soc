# Live Presentation & Viva Demonstration Script (~5 Minutes)

1. **Launch (`0:00 - 0:30`)**: Double-click `START_LIVE_DASHBOARD.bat`. Wait 3 seconds for `WS: LIVE RTL` at `http://127.0.0.1:8095`. Point out that **all telemetry processing and recovery decisions execute inside compiled SystemVerilog RTL in Vivado XSim**.
2. **Real-World ESOGU-ML5EV Replay (`0:30 - 2:00`)**:
   - Select `ESOGU 15LMS Thermal Transition (>=85 C Overtemp)` and click **Play**.
   - Highlight the provenance badge (`ESOGU_RECORDED_TELEMETRY`, `AC: UNAVAILABLE_NOMINAL_ZERO`) and the three independent timebases (`Dataset Time`, `RTL Sim Time @ 50 MHz`, `XSim Wall Step`).
   - Watch `Motor Temp` naturally cross `85 °C` -> `MTR_OT` LED lights up, `MODE` transitions `NORMAL -> DEGRADED`, and `Derate` activates autonomously.
3. **Technion 3-Phase Open-Phase Fault (`2:00 - 3:00`)**:
   - Switch profile to `Technion Open-Phase Fault` and show live `I_a, I_b, I_c` waveforms (`TECHNION_RECORDED_3PHASE`).
4. **CPU-Stalled Autonomous Hardware Recovery (`3:00 - 4:30`)**:
   - Click **Stall PicoRV32 CPU** (`CPU: STALLED (HW ONLY)`), then click **Inject Motor OC (35.0 A)** or **Inject Battery OV (64.0 V)**.
   - Show that even with the RISC-V processor frozen, `SAFE_SHUTDOWN` (`SAFE_STATE: 1`, `CRIT_LATCH: 1`) triggers in **`rec_lat = 6 cycles (120 ns)`**.
   - Test **Bad Key (`0x1234`)** (stays latched), stop overlay injections, and click **Auth Clear (`0xA55A`)** to restore `MODE: NORMAL`.
5. **Vivado Waveform Evidence (`4:30 - 5:00`)**: Show `results/dataset_demo/rtl_dataset_replay_timeline.png` or open `OPEN_DATASET_VIVADO.bat` with `12_dataset_replay.wcfg`.

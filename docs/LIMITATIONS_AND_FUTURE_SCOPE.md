# Limitations and Future Scope

## Current Scope & Limitations
1. **Separate Dataset Origins**: ESOGU-ML5EV provides real 1 Hz EV DC-link voltage, motor temperature, and speed, while Technion provides high-rate 3-phase AC stator currents (`I0..I2`). Because ESOGU-ML5EV only logs `DC_Link_Current`, phase currents remain `0` (`UNAVAILABLE_NOMINAL_ZERO`) during ESOGU replay, and `v_bus`/`temp` are nominal supplements (`48.0 V`, `45 °C`) during Technion replay.
2. **Pre-Hardware Simulation**: Executed in Vivado 2025.2 XSim rather than on a physical PYNQ-Z2 board.
3. **Interactive Step Rate**: Persistent Tcl stdin/stdout IPC sustains `~10.6 steps/s` (~`94 ms/step`), suitable for interactive demonstration rather than cycle-accurate 50 MHz wall-clock playback.

## Future Scope
- Deploy the validated `Automotive_Fault_Recovery_PYNQ_Z2` bitstream onto physical PYNQ-Z2 hardware and stream the same processed `.csv` profiles over AXI-GPIO / PYNQ DMA at hardware clock speed.
- Extend `dataset_adapter.py` to support additional CAN/DBC vehicle logs or motor dynamometer captures.

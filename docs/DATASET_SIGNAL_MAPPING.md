# Dataset-to-RTL Signal Mapping and Provenance Rules

## 1. RTL Fixed-Point Input Interface (`automotive_soc_top`)

| RTL Port | Width / Signedness | Physical Unit & Scale | ESOGU-ML5EV Mapping | Technion Motor Mapping |
| :--- | :--- | :--- | :--- | :--- |
| `mon_v_bus_i` | `logic [15:0]` | `0.1 V / LSB` (480 = 48.0 V) | `round(DC_Link_Voltage * 10)` (`ESOGU_RECORDED_TELEMETRY`) | `480` (`48.0 V` synthetic nominal) |
| `mon_i_a_i`, `mon_i_b_i`, `mon_i_c_i` | `logic signed [15:0]` | `0.1 A / LSB` (350 = 35.0 A) | `0, 0, 0` (`UNAVAILABLE_NOMINAL_ZERO`, never substituted with `DC_Link_Current`) | `round(I0..I2 * 1000)` (`TECHNION_RECORDED_3PHASE`) |
| `mon_speed_i` | `logic [15:0]` | `1 RPM / LSB` | `round(abs(Speed_Measured))` (`ESOGU_RECORDED_TELEMETRY`) | `round(abs(Speed) * 1500)` when `< 100` |
| `mon_temp_i` | `logic signed [15:0]` | `1 °C / LSB` | `round(MotorTemperature)` (`ESOGU_RECORDED_TELEMETRY`) | `45` (`45 °C` synthetic nominal) |
| `mon_sns_sts_i` | `logic [3:0]` | Active-high healthy bits `[3:0]` (`4'b1111` = healthy) | `4'b1111` unless sensor fault injected | `4'b1111` unless sensor fault injected |

## 2. Fault Bitmask Ordering (`mon_active_faults_o[6:0]`)

Verified directly from `rtl/monitoring/automotive_fault_detector.sv`:
- **Bit 0**: `BAT_OVERVOLT` (`CRITICAL`, raw bypass, threshold >= 580 = 58.0 V)
- **Bit 1**: `MTR_OVERCURRENT` (`CRITICAL`, raw bypass, threshold >= 300 = 30.0 A)
- **Bit 2**: `SNS_ABNORMAL` (`MAJOR`, filtered/persisted, `sensor_status != 4'b1111`)
- **Bit 3**: `BAT_UNDERVOLT` (`MAJOR`, filtered/persisted, threshold <= 360 = 36.0 V)
- **Bit 4**: `MTR_OVERSPEED` (`MAJOR`, filtered/persisted, threshold >= 5000 RPM)
- **Bit 5**: `MTR_PHASE_IMBAL` (`MAJOR`, feature window imbalance)
- **Bit 6**: `MTR_OVERTEMP` (`WARNING`, filtered/persisted, threshold >= 85 °C)

## 3. Three Distinct Timebases

1. **Dataset Time (`dataset_time_s`)**: Recorded interval in the original file (`1.0 s/sample` for ESOGU-ML5EV).
2. **RTL Simulation Time (`sim_ns`, `cycles`)**: Exact 50 MHz SoC clock ticks (`20 ns/cycle`). Each dataset sample advances 16-18 clock cycles (`320–360 ns`) in interactive XSim mode after PicoRV32 firmware boot (~`660 µs`, `32,934` cycles).
3. **Wall-Clock Time (`wall_step_ms`)**: Host IPC + XSim evaluation latency (~`45–95 ms/step`, ~`10–22 steps/s`).

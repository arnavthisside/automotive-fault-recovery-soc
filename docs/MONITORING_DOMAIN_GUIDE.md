# Monitoring Domain Technical Guide (`rtl/monitoring/`)

**Author Focus:** Aditya Chachan — Real-Time Automotive Signal Monitoring and Hardware-Based Fault Detection

---

## 1. Digitized Signal Scaling (Illustrative Simulation Units)
| Signal | Width / Type | Scaling | Nominal |
|---|---|---|---|
| `v_bus_i` | `16-bit` unsigned | `0.1 V / LSB` | `480` (`48.0 V`) |
| `i_phase_a/b/c_i` | `16-bit` signed | `0.1 A / LSB` | `±141` (`±14.1 A` peak, `10.0 A` RMS) |
| `motor_speed_i` | `16-bit` unsigned | `1 RPM / LSB` | `3000` RPM |
| `motor_temp_i` | `16-bit` signed | `1 °C / LSB` | `45` °C |
| `sensor_status_i` | `4-bit` flags | Bitmask (`4'b1111` = all OK) | `4'b1111` |

*All thresholds are illustrative simulation parameters, not manufacturer-certified EV limits.*

## 2. Signal Preprocessing (`signal_preprocessor.sv`)
- **Filter:** 4-tap moving average (`18-bit` accumulator shifted right by 2 bits).
- **Startup:** First valid sample preloads all 4 taps to prevent artificial zero-ramp undervoltage.
- **Latency:** 1 clock cycle (`20 ns` @ 50 MHz).
- **Critical Raw Bypass:** `v_bus_raw_o` and `i_a/b/c_raw_o` bypass the moving average so critical overvoltage (`>= 60.0 V`) and overcurrent (`>= 30.0 A`) are never delayed by filtering.

## 3. Feature Extraction (`signal_feature_extractor.sv`)
- **Window:** `N = 16` samples (`WIN_LOG2 = 4`).
- **Mean-Square & RMS:** Accumulates `|i|^2` (`36-bit` accumulator), shifts by 4 for `i_a/b/c_ms_o` in `(0.1 A)^2`, and computes `i_a_rms_o` (`0.1 A`) via a 16-cycle restoring integer square root.
- **Peak Detection:** Tracks `max(|i_a|, |i_b|, |i_c|)` with `-32768 -> 32767` saturation (`abs_s16`).
- **Frequency Estimator:** Zero-crossing period detector on `i_a_filt` with `±0.5 A` (`±5`) hysteresis. Marks `freq_valid_o = 1` only after `>= 2` rising zero-crossings and computes `sample_rate_hz / period` via a 16-cycle integer divider.
- **Phase Imbalance:** `imbalance_ms = max(I_a_ms, I_b_ms, I_c_ms) - min(I_a_ms, I_b_ms, I_c_ms)` over the 16-sample window (immune to balanced 120°-shifted 3-phase sinusoids).

## 4. Supported Faults & MMIO (`0x4000_3000 – 0x4000_3FFF`)
| Fault Condition | Fault ID | Subsystem | Severity | Path / Persistence | Default Threshold |
|---|---|---|---|---|---|
| Battery Overvoltage | `0x20` | Battery | `CRITICAL` | Raw bypass (0 persist) | `60.0 V` (`600`) |
| Motor Overcurrent | `0x03` | Motor | `CRITICAL` | Raw bypass (0 persist) | `30.0 A` (`300`) |
| Sensor Abnormality | `0x10` | Sensor | `MAJOR` | Filtered (`2` samples) | `sensor_status != 4'b1111` |
| Battery Undervoltage | `0x21` | Battery | `MAJOR` | Filtered (`3` samples) | `36.0 V` (`360`) |
| Motor Overspeed | `0x07` | Motor | `MAJOR` | Filtered (`3` samples) | `5000 RPM` |
| 3-Phase Imbalance | `0x06` | Motor | `MAJOR` | Feature window (`16` samples) | `10,000 (0.1 A)^2` |
| Motor Overtemperature | `0x04` | Motor | `WARNING` | Filtered (`3` samples) | `85 °C` |

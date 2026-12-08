# Performance & Timing Analysis

## 1. RTL Hardware Latency (@ 50 MHz System Clock, 20 ns/cycle)

Measured directly inside Vivado 2025.2 XSim (`tb_dataset_replay`):
- **Critical Fault Detection Latency (`det_lat`)**: **2 cycles (40 ns)** for raw-bypass critical faults (`BAT_OVERVOLT`, `MTR_OVERCURRENT`).
- **Autonomous HW Recovery Latency (`rec_lat`)**: **6 cycles (120 ns)** from fault event acceptance to `SAFE_SHUTDOWN` (`safe_state_o = 1`, `crit_latched = 1`).
- **PicoRV32 Boot Time in XSim**: **32,934 cycles (`658.68 µs`)** (`firmware_sim.mem`).

## 2. Live Co-Simulation Throughput (`XSimLiveBridge`)

Measured on Windows native with persistent `xsim.bat tb_dataset_replay_behav -nolog`:
- **Initial Snapshot Boot (`start()`)**: `~2.83 s` (loads compiled snapshot and advances `700,000 ns` past firmware boot to `XSIM_READY`).
- **Interactive Per-Step Latency**: `~94.2 ms/step` (`10.6 steps/s` with rising-edge handshake + `20 ns` deassert run), supporting smooth real-time dashboard playback at `1–10 Hz`.
- **16-18 RTL cycles per dataset sample**: Avoids re-invoking `xsim` per sample (which would cost `~3 s/sample`), achieving >30x speedup over non-persistent simulation.

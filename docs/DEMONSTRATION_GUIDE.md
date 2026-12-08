# Vivado 2025.2 Simulation & Hardware Demonstration Guide

**Project:** `Automotive_Fault_Recovery_PYNQ_Z2` (`xc7z020clg400-1`)  
**Simulation Top:** `tb_vivado_demo` (`50 MHz` clock = `20 ns` period)  

---

## 1. Quick-Start in Vivado 2025.2 GUI
1. Double-click `OPEN_PROJECT.bat` (maps `V:` and opens `Automotive_Fault_Recovery_PYNQ_Z2.xpr`).
2. In **Sources → Simulation Sources → sim_1**, right-click **`tb_vivado_demo`** → **Set as Top**.
3. Click **Flow Navigator → Simulation → Run Simulation → Run Behavioral Simulation**.
4. Load any of the 10 focused waveform configurations below via **File → Simulation Waveform → Open Configuration...**, or run the verified Vivado 2025.2 Tcl commands in the **Tcl Console**:
   ```tcl
   restart
   run all
   open_wave_config V:/vivado/waveforms/03_fault_injection_classification.wcfg
   ```

---

## 2. Ten Focused Simulation Demonstrations (Verified Timestamps in `tb_vivado_demo`)

| # | Demonstration | Waveform File (`.wcfg`) | Exact Timestamp Window (`ns`) | Key Signal Names & Expected Values |
|---|---|---|---|---|
| **1** | **RISC-V Boot & Firmware Execution** | `01_riscv_boot_firmware.wcfg` | `0` – `643,050 ns` | `rst_ni: 0→1`, `boot_seen: 0→1` (`BOOT_OK`), `sim_tx_valid`, `sim_tx_byte[7:0]`, `op_mode[1:0] = 0` (`NORMAL`) |
| **2** | **AXI4-Lite Communication** | `02_axi4lite_communication.wcfg` | `200` – `5,000 ns` | `m_axi_arvalid/arready/araddr` (`0x0000_0000+`), `m_axi_rvalid/rdata`, `m_axi_awvalid/wvalid/bvalid` (`0x2000_0000` UART, `0x4000_0000` Recovery) |
| **3** | **Fault Injection & Classification** | `03_fault_injection_classification.wcfg` | `643,050` – `645,490 ns` | `ext_valid = 1`, `ext_ready = 1`, `ext_fid[7:0]` (`0x04`, `0x01`, `0x10`, `0x20`), `eff_severity[1:0]` (`1`, `2`, `3`), `is_critical` (`0`→`1`) |
| **4** | **Warning Fault & Derating** | `04_warning_fault_derating.wcfg` | `643,050` – `643,590 ns` | `ext_fid = 0x04` (Motor Overtemp), `derate_level[0] = 1` (`DERATE_75`), `op_mode = 1` (`DEGRADED`), `last_latency = 9` cyc (`180 ns`) |
| **5** | **Major Fault & Redundant Channel Switch** | `05_major_fault_redundancy_switch.wcfg` | `643,710` – `644,810 ns` | Motor `0x01` (`644,270 ns`) & Sensor `0x10` (`644,810 ns`): `ch_enable` transitions `01 → 00 → 10` (Break-Before-Make), `ch_isolated = 01`, `red_sel = 1`, `last_latency = 10` cyc (`200 ns`) |
| **6** | **Critical Fault & Safe-State Activation** | `06_critical_fault_safe_state.wcfg` | `644,930` – `645,490 ns` | `ext_fid = 0x20` (Battery Overvolt), `safe_state = 1`, `crit_latched = 1`, `subsys_enable = 4'b0000`, `op_mode = 3` (`SAFE_SHUTDOWN`), `last_latency = 6` cyc (`120 ns`) |
| **7** | **Recovery While RISC-V CPU Stalled** | `07_cpu_stalled_hw_recovery.wcfg` | `645,770` – `646,510 ns` | `cpu_stall = 1`, `cpu_mem_ready = 0` (CPU frozen), `ext_fid = 0x20` → `safe_state = 1`, `op_mode = 3`, `last_latency = 6` cyc (`120 ns`) |
| **8** | **Authorized & Unauthorized Clearance** | `08_authorized_unauthorized_clear.wcfg` | `645,490` – `645,770 ns` | `ext_clear_valid = 1`: `ext_clear_key = 0x1234` rejected at `645,630 ns` (`safe_state` stays `1`); `0xA55A` accepted at `645,770 ns` (`safe_state = 0`, `crit_latched = 0`, `op_mode = 0`) |
| **9** | **Recovery Latency Measurement** | `09_recovery_latency_measurement.wcfg` | `643,050` – `646,510 ns` | `lat_cnt_q` increments from `1` at `FSM_CAPTURE_EVENT` to `last_latency = 9` (Warning), `10` (Major), `6` (Critical) at `FSM_COMPLETE` (`fsm_state = 10`) |
| **10** | **Interrupt Generation & Event Logging** | `10_interrupt_and_event_logging.wcfg` | `643,050` – `646,510 ns` | `rec_irq = 1` on fault arrival/completion, `int_status[3:0]`, `wr_en_i = 1` at `FSM_LOG_EVENT`, `log_count_o` & `total_events_o` increment `0→1→...→5` |

---

## 3. HW vs. SW Latency Comparison (`tb_soc_integration`)
Run `tb_soc_integration` in XSim (or view `results/plots/hw_vs_sw_latency.png`):
- **Dedicated HW Recovery FSM (MAJOR switch):** `10` cycles (`200 ns` @ 50 MHz)
- **RISC-V SW Interrupt-Driven:** `441` cycles (`8,820 ns` @ 50 MHz — **44.1× slower**)
- **RISC-V SW Polling Loop:** `1,120` cycles (`22,400 ns` @ 50 MHz — **112.0× slower**)

---

## 4. Physical PYNQ-Z2 Hardware Demo (Pending Physical Board)
When the PYNQ-Z2 board is connected (`JP4=JTAG`, `JP5=USB`), program `deliverables/pynq_z2/automotive_recovery.bit` + `.ltx` and follow `docs/PYNQ_FIRST_HARDWARE_TEST.md`.

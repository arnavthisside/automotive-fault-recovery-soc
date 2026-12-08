# Physical PYNQ Board Hardware Testing Checklist

> **Important:** Do **not** mark `[x]` on any hardware verification item until you have physically observed it on a connected PYNQ-Z2 / PYNQ-Z1 board. Simulation and post-route timing results do **not** substitute for physical silicon testing.

---

## 1. Pre-Flight Hardware & Board Setup
- [ ] **1.1 Confirm Board Model & Revision:** Inspect PCB silkscreen (`TUL PYNQ-Z2` vs `Digilent PYNQ-Z1`) and record revision: `______________`
- [ ] **1.2 Verify Constraint Profile:**
  - For **TUL PYNQ-Z2**: use `deliverables/pynq_z2/automotive_recovery.bit` (`fpga/boards/pynq_z2/pynq_z2.xdc`).
  - For **Digilent PYNQ-Z1**: rebuild with `fpga/boards/pynq_z1/pynq_z1.xdc` if RGB/pin mapping differs.
- [ ] **1.3 Set Board Jumpers:**
  - `JP4 = JTAG` (boot mode jumper — required so Vivado Hardware Manager can program PL directly).
  - `JP5 = USB` (power select jumper — powers board from micro-USB).
- [ ] **1.4 Connect Cables:** Plug micro-USB cable into `PROG/UART` port (`J14`), turn power switch `SW` ON, and verify the red `POWER` LED lights.
- [ ] **1.5 Open Serial Terminal (Optional UART CLI):** Connect at **115200 baud, 8N1, no flow control** (`firmware_fpga.mem` uses `baud_div = 434` @ 50 MHz).

---

## 2. Vivado 2025.2 Programming
- [ ] **2.1 Launch Hardware Manager:** Open Vivado 2025.2 (via `OPEN_PROJECT.bat`) → **Flow Navigator → Open Hardware Manager → Open Target → Auto Connect**.
- [ ] **2.2 Detect Device:** Confirm `xc7z020_1` appears in the **Hardware** tree.
- [ ] **2.3 Program Bitstream & Probes:**
  - Right-click `xc7z020_1` → **Program Device...**
  - Bitstream file: `deliverables/pynq_z2/automotive_recovery.bit`
  - Debug probes file: `deliverables/pynq_z2/automotive_recovery.ltx`
  - *(Or run in Tcl Console: `source V:/vivado/tcl/program_pynq.tcl`)*
- [ ] **2.4 Verify Debug Cores Appear:** Confirm `hw_vio_1` (`vio_0`) and `hw_ila_1` (`ila_0`) appear under `xc7z020_1`.

---

## 3. Initial Boot & Expected LED / RGB Behavior
- [ ] **3.1 Clock & Heartbeat:** Confirm `RGB5` blinks **Green** (confirms `clk_wiz_0` 125→50 MHz MMCM lock and alive counter).
- [ ] **3.2 RISC-V Boot & Normal Mode:** Confirm `RGB4` is solid **Green** (`MODE_NORMAL`), `LD0 = 1` (Motor Primary active), `LD1 = 0`, `LD2 = 0`, `LD3 = 0`.
- [ ] **3.3 UART Banner:** Confirm serial terminal prints `RVCE CoE-EM x Greaves Electric Mobility`, `DeviceID: 0x41564652`, and `BOOT_OK` with `soc> ` prompt.
- [ ] **3.4 Physical Reset (`BTN0`):** Press `BTN0`; confirm clean return to `MODE_NORMAL` (`RGB4 = Green`).

| System State / Mode | `LD0` (Pri En) | `LD1` (Red En) | `LD2` (Degraded/Limp) | `LD3` (Safe State) | `RGB4` (Mode) | `RGB5` (CPU/Clk) |
|---|---|---|---|---|---|---|
| `MODE_NORMAL` | `ON` | `OFF` | `OFF` | `OFF` | **Green** | Blinking **Green** |
| `WARNING` (Derated) | `ON` | `OFF` | `ON` | `OFF` | **Yellow** | Blinking **Green** |
| `MAJOR` (Switched to Redundant) | `OFF` | `ON` | `ON` | `OFF` | **Yellow** | Blinking **Green** |
| `LIMP_HOME` (Both channels lost) | `OFF` | `OFF` | `ON` | `OFF` | **Blue** | Blinking **Green** |
| `CRITICAL` (`SAFE_SHUTDOWN`) | `OFF` | `OFF` | `OFF` | `ON` | **Red** | Blinking **Green** |
| `CPU Stalled` (`vio_cpu_stall=1`) | Per recovery | Per recovery | Per recovery | Per recovery | Per mode | Solid **Red** |

---

## 4. Push-Button & Switch Fault Injection
- [ ] **4.1 Subsystem Selection (`SW1:SW0`):** Toggle `00` (Motor), `01` (Sensor), `10` (Battery), `11` (Comm) and confirm `LD0`/`LD1` track the selected subsystem.
- [ ] **4.2 Warning Fault (`BTN1`):** With `SW=00`, press `BTN1` once → confirm `LD2=1`, `RGB4=Yellow`, UART `status` shows `DerateCode=1` (75%).
- [ ] **4.3 Major Fault (`BTN2`):** With `SW=00`, press `BTN2` once → confirm `LD0=0`, `LD1=1`, `LD2=1`, `RGB4=Yellow`.
- [ ] **4.4 Critical Fault (`BTN3`):** With `SW=10` (Battery), press `BTN3` once → confirm `LD3=1`, `RGB4=Red`, `LD0=0`, `LD1=0`.

---

## 5. VIO (`hw_vio_1`) Fault Injection & CPU-Stalled Recovery
- [ ] **5.1 Add VIO Probes:** In `hw_vio_1` dashboard, click `+` and add all `probe_in*` and `probe_out*`.
- [ ] **5.2 Unauthorized Clear Rejection:** With `safe_state == 1`, set `vio_clr_key = 0x1234`, toggle `vio_clr_trig` `0→1→0` → confirm `safe_state` remains `1` (`RGB4=Red`).
- [ ] **5.3 Authorized Clear (`0xA55A`):** Set `vio_clr_key = 0xA55A`, toggle `vio_clr_trig` `0→1→0` → confirm `op_mode == 0` (`MODE_NORMAL`, `RGB4=Green`).
- [ ] **5.4 VIO Fault Injection:** Set `vio_fault_id = 0x01`, `vio_subsys_id = 0`, `vio_severity = 2`, toggle `vio_inj_trig` `0→1→0` → confirm `op_mode == 1`, `red_sel[0] == 1`.
- [ ] **5.5 CPU-Independent Recovery:** Set `vio_cpu_stall = 1` (confirm `RGB5 = Red`), inject Critical fault `vio_fault_id = 0x20`, `vio_subsys_id = 2`, `vio_severity = 3` → confirm `safe_state == 1` and `op_mode == 3` **while RISC-V is stalled**. Set `vio_cpu_stall = 0` and clear with `0xA55A`.

---

## 6. ILA (`hw_ila_1`) Triggering & Hardware Latency Measurement
- [ ] **6.1 Configure Trigger:** In `hw_ila_1`, set Trigger Setup to `ext_fault_valid == 1 (R)` (rising edge) and trigger position to `128` (out of `1024`).
- [ ] **6.2 Arm & Capture:** Click **Run Trigger** (`▶`), then press `BTN2` or toggle `vio_inj_trig`.
- [ ] **6.3 Measure Actual Hardware Latency:** Inspect `fsm_state`, `ch_enable`, `op_mode`, and `last_latency` (Unsigned Decimal) in the captured ILA waveform:
  - Warning (`0x04`): `_____` cycles (`_____` ns)
  - Major (`0x01`): `_____` cycles (`_____` ns)
  - Critical (`0x20`): `_____` cycles (`_____` ns)
- [ ] **6.4 Export Capture:** Run `write_hw_ila_data -csv_file V:/results/logs/hw_ila_capture.csv [get_hw_ilas hw_ila_1]` in Tcl Console.

---

## 7. Hardware Troubleshooting
| Symptom | Likely Cause | Fix |
|---|---|---|
| `Auto Connect` finds no target | `JP4` not on `JTAG`, USB cable charge-only, or Digilent driver missing | Set `JP4=JTAG`, use data micro-USB cable on `PROG/UART`, reinstall Vivado cable drivers (`install_digilent.exe`). |
| `RGB5` stays OFF after programming | Wrong bitstream or `clk_wiz_0` not receiving 125 MHz | Verify `automotive_recovery.bit` is for `xc7z020clg400-1` and `H16` is 125 MHz PL clock. |
| No UART text in terminal | Wrong baud rate or `firmware_sim.mem` used instead of `firmware_fpga.mem` | Set terminal to `115200 8N1`; verify `pynq_board_top.sv` default `ROM_INIT_FILE = "firmware_fpga.mem"`. |
| `hw_vio_1` / `hw_ila_1` missing | `.ltx` probes file not loaded during Program Device | Re-program with both `automotive_recovery.bit` and `automotive_recovery.ltx`. |
| Button press triggers nothing | Hold time shorter than 20 ms debouncer (`DEBOUNCE_CYC = 1_000_000`) | Hold `BTN1`/`BTN2`/`BTN3` cleanly for >50 ms. |

---

**Session Sign-Off:** Date: `____________` | Board: `____________` | Verified by: `____________`

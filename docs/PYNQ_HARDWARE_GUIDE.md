# PYNQ Hardware Deployment & Physical Operation Guide

> [!IMPORTANT]
> Confirm your physical board model (`PYNQ-Z2` vs `PYNQ-Z1`) before programming. Both use `xc7z020clg400-1`, and core PL pins (`H16`, `SW0..1`, `BTN0..3`, `LD0..3`, `LD4..5`) match, but power/jumper silkscreens differ slightly.

## 1. Board Setup & Jumpers (Standalone JTAG Mode)
1. Set **Boot Mode Jumper (`JP4`)** to **JTAG** (so the board boots from Vivado JTAG without requiring an SD card).
2. Set **Power Jumper (`JP5`)** to **USB** (or `REG` if using a 12V DC barrel adapter).
3. Connect the micro-USB cable between your PC and the **PROG/UART** port on the PYNQ board.
4. Turn the power switch **ON**.

## 2. Programming via Vivado Hardware Manager
1. Open **Hardware Manager** → **Open Target** → **Auto Connect**.
2. Verify `xc7z020_1` appears under `localhost`.
3. Right-click `xc7z020_1` → **Program Device...**:
   - **Bitstream file:** `deliverables/pynq_z2/automotive_recovery.bit`
   - **Debug probes file:** `deliverables/pynq_z2/automotive_recovery.ltx`
4. Click **Program**. `RGB5` should blink Green (50 MHz heartbeat), and `RGB4` should light Green (`MODE_NORMAL`).

## 3. Physical Switch, Button & LED Reference

### Subsystem Selection (`SW1:SW0`)
| `SW1` | `SW0` | Selected Subsystem | `BTN1` (Warning) | `BTN2` (Major) | `BTN3` (Critical) |
|---|---|---|---|---|---|
| `0` | `0` | Motor Drive (`0`) | `0x04` Overtemp (75% Derate) | `0x01` Pri Fault (Redundant Switch) | `0x03` Overcurrent (Safe-State) |
| `0` | `1` | Sensor (`1`) | `0x12` Out-of-Range (75% Derate) | `0x10` Pri Fail (Redundant Switch) | `0x14` Red Fail (Safe-State) |
| `1` | `0` | Battery (`2`) | `0x21` Undervolt (Limp-Home 50%) | `0x24` Comm Fail (Limp-Home 25%) | `0x20` Overvolt (Safe-State) |
| `1` | `1` | Comm (`3`) | `0x31` Invalid Msg (Log/Degrade) | `0x32` Pri Fail (Redundant Switch) | `0x33` Red Fail (Safe-State) |

### LED Indicators
- `LD0`: Primary Channel Enabled (for subsystem selected by `SW1:SW0`)
- `LD1`: Redundant Channel Enabled (for subsystem selected by `SW1:SW0`)
- `LD2`: Operating Mode is `DEGRADED` or `LIMP_HOME`
- `LD3`: `SAFE_SHUTDOWN` / Critical Fault Latched
- `RGB4`: **Green**=`NORMAL`, **Yellow**=`DEGRADED`, **Blue**=`LIMP_HOME`, **Red**=`SAFE_SHUTDOWN`
- `RGB5`: **Green Blink**=RISC-V Running, **Red Solid**=RISC-V Stalled (`vio_cpu_stall=1`)
- `BTN0`: Hardware System Reset

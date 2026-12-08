# RISC-V Firmware Study Guide

**Target Core:** PicoRV32 (RV32I + custom IRQ instructions, 50 MHz)  
**Toolchain:** `riscv-none-elf-gcc` (xPack GCC) → dual targets: `firmware_sim.mem` & `firmware_fpga.mem`  

---

## 1. Boot Sequence & Linker Layout

### Linker Script (`firmware/linker.ld`)
- **`ROM (rx)`:** `0x0000_0000` – `0x0000_7FFF` (32 KB, mapped to `instr_rom.sv`). Holds `.vectors`, `.text`, `.rodata`, and the LMA image of `.data` (`_sidata`).
- **`RAM (rwx)`:** `0x1000_0000` – `0x1000_7FFF` (32 KB, mapped to `data_sram.sv`). Holds `.data`, `.bss`, and the downward-growing stack (`_stack_top = 0x1000_7FF0`).

### Startup Assembly (`firmware/startup/start.S`)
1. **Reset Vector (`0x0000_0000`):** Jumps to `_start`.
2. **IRQ Vector (`0x0000_0010`, `PROGADDR_IRQ`):** Saves caller-saved RV32I registers (`x1`, `x5–x7`, `x10–x17`, `x28–x31`) to a 64-byte stack frame, reads PicoRV32 pending IRQ mask via `getq a0, q1` (`.word 0x0080250b`), calls C `irq_handler(uint32_t irqs)`, restores registers, and executes `retirq` (`.word 0x0400000b`).
3. **`_start` Initialization:**
   - Initializes `sp = _stack_top`.
   - Copies initialized globals (`.data`) from ROM (`_sidata`) to SRAM (`_sdata.._edata`).
   - Zeroes `.bss` (`_sbss.._ebss`).
   - Calls `main()`.
4. **`picorv32_set_irq_mask(mask)`:** Executes PicoRV32 custom `maskirq a0, a0` (`.word 0x0605250b`) to enable/disable CPU interrupts (`0x00000000` unmasks all 32 IRQ lines).

---

## 2. SoC Memory Map (`firmware/include/register_map.h`)

| Base Address | Size | Peripheral / Block | Key Registers |
|---|---|---|---|
| `0x0000_0000` | 32 KB | Instruction ROM (`instr_rom`) | Read-only RV32I instructions & `.rodata` |
| `0x1000_0000` | 32 KB | Data SRAM (`data_sram`) | `.data`, `.bss`, stack |
| `0x2000_0000` | 4 KB | AXI UART (`axi_uart`) | `UART_TX_DATA (+0x00)`, `RX_DATA (+0x04)`, `STATUS (+0x08)`, `CTRL (+0x0C)`, `BAUD_DIV (+0x10)` |
| `0x2000_1000` | 4 KB | AXI Timer (`axi_timer`) | `TIMER_COUNT (+0x00)`, `CMP (+0x04)`, `CTRL (+0x08)`, `STATUS (+0x0C)` |
| `0x2000_2000` | 4 KB | AXI GPIO (`axi_gpio`) | `GPIO_DATA_IN (+0x00)`, `DATA_OUT (+0x04)`, `DIR (+0x08)`, `FAULT_INJ_EN (+0x0C)` |
| `0x4000_0000` | 4 KB | Recovery Control/Status | `REC_DEVICE_ID (+0x00 = 0x41564652)`, `GLOBAL_CTRL (+0x08)`, `OP_MODE (+0x10)`, `ACTIVE_FAULT (+0x14)`, `FAULT_INJECT (+0x30)`, `FAULT_CLEAR (+0x34)`, `INT_ENABLE (+0x38)`, `INT_STATUS (+0x3C)`, `LATENCY (+0x44)`, `TIMESTAMP_LO/HI (+0x48/4C)`, `POLICY_COMMIT (+0x50)`, `SW_RECONFIG_OUT (+0x54)` |
| `0x4000_1000` | 4 KB | Policy Table | `POL_SEV_INFO (+0x00)`, `WARNING (+0x04)`, `MAJOR (+0x08)`, `CRITICAL (+0x0C, HW-locked)` |
| `0x4000_2000` | 4 KB | HW Event Logger | `LOG_CTRL (+0x00)`, `LOG_STATUS (+0x04)`, `LOG_RD_INDEX (+0x08)`, `LOG_DATA_W0/W1/W2 (+0x0C/10/14)` |

---

## 3. Interrupts & MMIO Drivers

- **Initialization (`recovery_init()` in `firmware/drivers/recovery.c`):**
  - Enables hardware recovery (`REC_GLOBAL_CTRL = 0x1`), sets watchdog timeout (`REC_TIMEOUT = 32` cycles), clears pending IRQs (`REC_INT_STATUS = 0xF`), enables all 4 recovery IRQ sources (`REC_INT_ENABLE = 0xF`), and enables circular event logging (`LOG_CTRL = 0x5`).
- **Interrupt Service Routine (`irq_handler()` in `firmware/src/main.c`):**
  - Reads `REC_INT_STATUS`, increments `g_irq_count`, executes SW benchmark action when `g_sw_bench_active == 1`, and writes `REC_INT_STATUS = sts` (W1C) to acknowledge.
- **Policy Configuration (`recovery_set_policy()` & `recovery_commit_policy()`):**
  - Rejects `sev >= SEV_CRITICAL` in software (and hardware permanently locks `POL_SEV_CRITICAL`).
  - Writes `POL_SEV_INFO/WARNING/MAJOR`, then writes `1` to `REC_POLICY_COMMIT` (`0x4000_0050`) to atomically activate the updated policy.
- **Fault Clearance (`recovery_clear_fault(subsys_mask, auth_key)`):**
  - When `crit_latched` is asserted (`REC_GLOBAL_STATUS bit 2`), `auth_key` must equal `0xA55A` (`CRIT_AUTH_KEY`), otherwise firmware returns `-1` and hardware keeps `SAFE_SHUTDOWN` latched.

---

## 4. UART CLI Commands (`firmware/src/main.c`)

| Command | Action |
|---|---|
| `help` | Prints supported CLI commands |
| `status` | Prints `Mode`, `SafeState`, `CritLatch`, `IRQs`, `Last Action`, `Latency`, and `Last Fault` |
| `channels` | Prints per-subsystem (`MOTOR`, `SENSOR`, `BATTERY`, `COMM`) `Health`, `Iso`, `Sel` (`PRI`/`RED`), and `DerateCode` |
| `logs` | Reads up to 16 entries from `LOG_DATA_W0/W1/W2` (`seq`, `FID`, `Sub`, `Sev`, `TS`, `Act`, `Lat`) |
| `policy` | Displays `POL_SEV_INFO`, `WARNING`, `MAJOR`, `CRITICAL` hex words |
| `mode` | Displays raw `REC_OP_MODE` |
| `latency` | Displays `Last` and `Max` hardware recovery latency in 50 MHz clock cycles |
| `version` | Displays `DeviceID` (`0x41564652`) and `HWVer` (`0x00010000`) |
| `faults` | Lists valid fault ID ranges (`Motor 0x01..05`, `Sensor 0x10..14`, `Bat 0x20..24`, `Comm 0x30..33`) |
| `inject <fid> <sub> <sev> <ch>` | Writes `REC_FAULT_INJECT` to trigger a fault via MMIO |
| `set_policy <sev> <val>` | Updates `POL_SEV_*` (for `sev < 3`) and commits via `REC_POLICY_COMMIT` |
| `clear <key>` | Attempts fault/latch clearance (requires `0xA55A` if critical fault latched) |
| `bench` | Runs 5-iteration HW vs SW Polling vs SW IRQ latency benchmark |

---

## 5. Dual Firmware Build Targets (`firmware/Makefile`)
- **`firmware_sim.mem`:** Built with `-DSIM_FAST_UART` (`uart_init(4)` → 4 cycles/bit) for fast XSim/Verilator UART simulation.
- **`firmware_fpga.mem`:** Built without `SIM_FAST_UART` (`uart_init(434)` → `50,000,000 / 115,200 ≈ 434` cycles/bit) for real 115200-baud physical PYNQ-Z2/Z1 UART operation.

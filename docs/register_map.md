# Memory-Mapped Register Map

All registers are 32-bit aligned and accessed over the AXI4-Lite interconnect. Invalid address accesses return `AXI_RESP_SLVERR` (`2'b10`).

## Address Regions

| Base Address | Size | Region | Description |
|---|---|---|---|
| `0x0000_0000` | 32 KB | Instruction ROM | Bare-metal RISC-V firmware |
| `0x1000_0000` | 32 KB | Data SRAM | Stack, heap, `.data`, `.bss` |
| `0x2000_0000` | 4 KB | UART | 115200 baud serial console |
| `0x2000_1000` | 4 KB | Timer | 32-bit cycle timer & IRQ |
| `0x2000_2000` | 4 KB | GPIO | Digital I/O & fault injection |
| `0x4000_0000` | 4 KB | Recovery Controller | Control, status, fault injection, clear |
| `0x4000_1000` | 4 KB | Policy Table | Shadowed recovery policies |
| `0x4000_2000` | 4 KB | Event Logger | 64-entry circular hardware event log |

## Recovery Controller (`0x4000_0000`)

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| `0x00` | `DEVICE_ID` | RO | `0x41564652` | ASCII `"AVFR"` |
| `0x04` | `HW_VERSION` | RO | `0x00010000` | Version 1.0.0 |
| `0x08` | `GLOBAL_CTRL` | RW | `0x00000001` | `[0]` recovery_en, `[1]` sw_reset, `[2]` auto_clear, `[3]` sw_bench_mode |
| `0x0C` | `GLOBAL_STATUS` | RO | `0x00000000` | `[0]` busy, `[1]` safe_state, `[2]` crit_latched, `[3]` fault_active, `[7:4]` fsm_state |
| `0x10` | `OPERATING_MODE` | RO | `0x00000000` | `[1:0]` current_mode, `[3:2]` prev_mode |
| `0x14` | `ACTIVE_FAULT` | RO | `0x00000000` | `[7:0]` fault_id, `[11:8]` subsys, `[13:12]` sev, `[17:14]` ch, `[31]` valid |
| `0x18` | `RECOVERY_ACTION` | RO | `0x00000000` | `[7:0]` action_mask, `[10:8]` derate, `[15:12]` rec_status |
| `0x1C` | `CHANNEL_HEALTH` | RO | `0x000000FF` | 2 bits per subsystem (`[0]`=Pri, `[1]`=Red) |
| `0x20` | `CHANNEL_ISOLATION` | RO | `0x00000000` | 2 bits per subsystem isolation status |
| `0x24` | `REDUNDANCY_SEL` | RO | `0x00000000` | 1 bit per subsystem (`0`=Primary, `1`=Redundant) |
| `0x28` | `DERATING_STATUS` | RO | `0x00000000` | 4-bit nibble per subsystem derating level |
| `0x2C` | `RECOVERY_TIMEOUT` | RW | `0x00000020` | Recovery acknowledgement timeout (cycles) |
| `0x30` | `FAULT_INJECT` | WO | `0x00000000` | `[7:0]` fault_id, `[11:8]` subsys, `[13:12]` sev, `[17:14]` ch, `[31]` strobe |
| `0x34` | `FAULT_CLEAR` | WO | `0x00000000` | `[0]` clear_req, `[4:1]` subsys_mask, `[31:16]` auth_key (`0xA55A` for critical) |
| `0x38` | `INT_ENABLE` | RW | `0x0000000F` | `[0]` fault_rx, `[1]` rec_done, `[2]` crit_fault, `[3]` log_overflow |
| `0x3C` | `INT_STATUS` | W1C | `0x00000000` | Write-1-to-clear interrupt status |
| `0x40` | `FIFO_STATUS` | RO | `0x00000001` | `[0]` empty, `[1]` full, `[2]` overflow_sticky, `[7:3]` count, `[15:8]` dropped |
| `0x44` | `RECOVERY_LATENCY` | RO | `0x00000000` | `[15:0]` last_cycles, `[31:16]` max_cycles |
| `0x48` | `TIMESTAMP_LO` | RO | `0x00000000` | Cycle counter `[31:0]` |
| `0x4C` | `TIMESTAMP_HI` | RO | `0x00000000` | Cycle counter `[63:32]` |
| `0x50` | `POLICY_COMMIT` | WO/RO | `0x00000000` | Write `[0]=1` to commit shadow policy; Read `[1]` = shadow_dirty |
| `0x54` | `SW_RECONFIG_OUT` | RW | `0x00000000` | SW-driven reconfiguration output for HW vs SW benchmarking |

## Policy Table (`0x4000_1000`)

- `0x00..0x08`: `SEV_POLICY_INFO`, `SEV_POLICY_WARNING`, `SEV_POLICY_MAJOR` (RW, shadowed until `POLICY_COMMIT[0]=1`).
- `0x0C`: `SEV_POLICY_CRITICAL` (RO, locked at `0x0000FC7B` — cannot be weakened by firmware).
- `0x40 + 4*fault_id`: Optional per-fault override (`[31]`=enable, `[15:0]`=policy). Critical-locked faults cannot be weakened.

## Event Logger (`0x4000_2000`)

- `0x00` `LOG_CTRL`: `[0]` log_en, `[1]` clear_log, `[2]` overwrite_on_full
- `0x04` `LOG_STATUS`: `[7:0]` count, `[8]` empty, `[9]` full, `[10]` overflow_sticky, `[31:16]` total_events
- `0x08` `LOG_RD_INDEX`: Index `0..63` to read
- `0x0C..0x14` `LOG_DATA_W0..W2`: 96-bit log record words

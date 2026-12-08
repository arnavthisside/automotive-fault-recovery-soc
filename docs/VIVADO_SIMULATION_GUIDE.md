# Vivado XSim Behavioral Simulation Guide

## Testbenches Available in `sim_1`
| Testbench Top | File | Purpose |
|---|---|---|
| `tb_recovery_domain` | `verification/unit/tb_recovery_domain.sv` | Unit test of Domain B (19 checks) |
| `tb_axi_bus` | `verification/unit/tb_axi_bus.sv` | AXI4-Lite bridge, SRAM byte strobes, SLVERR |
| `tb_fault_fifo` | `verification/unit/tb_fault_fifo.sv` | FIFO overflow & critical bypass |
| `tb_soc_integration` | `verification/integration/tb_soc_integration.sv` | Full PicoRV32 firmware boot, UART CLI, CPU stall, HW vs SW bench |
| `tb_pynq_board` | `verification/integration/tb_pynq_board.sv` | PYNQ switches, debounced buttons, LEDs, RGB4 |
| `tb_expanded_verification` | `verification/integration/tb_expanded_verification.sv` | 19-fault sweep + 1,000-event randomized campaign |

## Step-by-Step in Vivado GUI
1. Under **Sources** → **Simulation Sources** → `sim_1`, right-click the desired testbench (e.g. `tb_soc_integration`) and click **Set as Top**.
2. Click **Flow Navigator** → **Simulation** → **Run Simulation** → **Run Behavioral Simulation**.
3. In the Tcl Console at the bottom, type `run all` (or `run 30 ms` for `tb_soc_integration`) to execute to `$finish`.
4. Check the **Tcl Console** for `[PASS]` lines and `SUMMARY: ... 0 FAILED`.
5. In the **Waveform** window, expand `dut` → `u_recovery_domain` → `u_rec_fsm` (`state_q`) and `u_reconfig` (`op_mode_o`, `ch_enable_o`, `red_sel_o`, `safe_state_o`).
6. Right-click a signal → **Radix** → **Unsigned Decimal** (for `last_latency_o`) or **Hexadecimal** (for `fault_id`).
7. Use two markers (`Add Marker`) on `ext_fault_valid_i` rising edge and `FSM_COMPLETE` to measure exact clock cycles (`cycles × 20 ns`).

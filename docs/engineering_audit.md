# Independent Engineering Audit Report

**Audit Date:** 2026-11-25  
**Scope:** All existing RTL (`rtl/`), firmware (`firmware/`), testbenches (`verification/`), synthesis scripts (`synthesis/`), and documentation (`docs/`).

## Summary of Findings

| ID | Severity | Component | Finding | Resolution |
|---|---|---|---|---|
| AUD-01 | **Critical** | `rtl/memory/instr_rom.sv`, `data_sram.sv` | Asynchronous reset `if (!rst_ni) s_axi_rdata_o <= 32'd0;` on RAM read output prevents optimal Vivado Block RAM inference and can synthesize 32 KB arrays as flip-flops. | Separate synchronous RAM read (`always_ff @(posedge clk_i)`) from AXI control (`rvalid`), add `(* ram_style = "block" *)`, and use `"firmware.mem"` for Vivado `$readmemh`. |
| AUD-02 | **Major** | `rtl/peripherals/axi_uart.sv` | `uart_rx_i` serial pin was declared but unused (only `sim_rx_valid_i` pushed to RX FIFO), preventing physical external USB-UART operation. | Implemented 2-FF synchronized 115200-baud UART RX deserializer on `uart_rx_i` feeding the RX FIFO. |
| AUD-03 | **Major** | `rtl/memory/instr_rom.sv` | Hardcoded `INIT_FILE = "firmware/build/firmware.hex"` fails in Vivado XSim working directory (`sim_1/behav/xsim`) and Vivado synthesis unless added as a Memory File. | Parameterized `INIT_FILE` cleanly and generated `firmware/build/firmware.mem` added to Vivado `sources_1` as `Memory File`. |
| AUD-04 | **Major** | `rtl/recovery/recovery_domain_top.sv` | No PYNQ board wrapper, no MMCM/Clocking Wizard (125 MHz -> 50 MHz), no button debouncers, no LED status mapping, and no VIO/ILA debug cores. | Created `rtl/wrappers/pynq_board_top.sv` with `clk_wiz_0`, reset sync, 2-FF input sync, debouncers, board LED/RGB mapping, VIO, and ILA. |
| AUD-05 | **Minor** | `verification/formal/` | SymbiYosys (`sby`) failed because Yosys built-in `read_verilog -sv` lacks `import pkg::*;` in module header. | Documented; created self-contained formal wrapper `reconfig_safety_formal.sv` without header `import` for Yosys/SBY. |
| AUD-06 | **Info** | `firmware/src/main.c` | `SIM_FAST_UART` sets `baud_div = 4` for fast simulation; physical 50 MHz FPGA requires `baud_div = 434` (115200 baud). | Added dual build targets: `firmware_sim.mem` (`SIM_FAST_UART`) and `firmware_fpga.mem` (`115200` baud). |

## Verification of Historical Claims
- `tb_recovery_domain`: Independently re-verified (19/19 passed).
- `tb_axi_bus`: Independently re-verified (5/5 passed).
- `tb_fault_fifo`: Independently re-verified (4/4 passed).
- `tb_soc_integration`: Independently re-verified (9/9 passed); observed HW=10 cyc, SW IRQ=441 cyc, SW Poll=1120 cyc.
- Previous Yosys synthesis only covered `picorv32.v` (9,485 cells); full SoC + PYNQ synthesis & implementation will be executed in Vivado 2025.2.

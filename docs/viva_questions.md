# Viva Preparation Guide (42 Technical Questions & Answers)

1. **Q: What is the core architectural principle of this project?**
   A: Separating time-critical fault recovery (Domain B, deterministic hardware FSM) from non-time-critical supervision, policy configuration, diagnostics, and logging (Domain A, RISC-V RV32I processor).
2. **Q: Why can't we rely solely on RISC-V software for automotive fault recovery?**
   A: Software introduces interrupt entry latency, register stacking, bus polling, and execution jitter (441 cycles via IRQ, 1,120 cycles via polling on our RV32I core), whereas dedicated hardware recovers in 6–10 cycles (120–200 ns at 50 MHz).
3. **Q: Which RISC-V core did you integrate and why?**
   A: PicoRV32 (ISC license, RV32I + IRQ support). It has a small LUT footprint, clean native memory interface, and full compatibility with Verilator, Yosys, and `riscv-none-elf-gcc`.
4. **Q: How does PicoRV32 communicate with the rest of the SoC?**
   A: Through `axi4lite_master_bridge.sv`, which translates PicoRV32's `mem_valid/mem_ready/mem_wstrb` native handshake into standard AXI4-Lite read/write transactions on `axi4lite_interconnect.sv`.
5. **Q: What happens if firmware accesses an unmapped address or writes to Instruction ROM?**
   A: The interconnect or `instr_rom` returns `AXI_RESP_SLVERR` (`2'b10`) without stalling the bus.
6. **Q: What fields are in the standardized `fault_event_t` packet?**
   A: `valid` (1b), `fault_id` (8b), `subsys_id` (4b), `severity` (2b), `channel_id` (4b), `event_info` (14b), and `timestamp` (32b).
7. **Q: Which fault sources are supported?**
   A: External/testbench digital interface, memory-mapped software fault injection (`FAULT_INJECT`), and GPIO-triggered fault injection (`axi_gpio`), arbitrated by `fault_event_if.sv`.
8. **Q: How are critical faults protected if the Fault Event FIFO is full?**
   A: `fault_event_fifo.sv` detects `severity == SEV_CRITICAL` when `full_o` is asserted and latches it into a dedicated `crit_bypass_valid_o` slot instead of dropping it.
9. **Q: How does `fault_event_parser.sv` validate incoming events?**
   A: It checks that `fault_id` is in the supported fault table, `subsys_id` matches `expected_subsys_for_fault(fault_id)`, and `channel_id < CHANNELS_PER_SUBSYS`.
10. **Q: What are the four severity levels?**
    A: `INFO` (0), `WARNING` (1), `MAJOR` (2), and `CRITICAL` (3).
11. **Q: Can firmware disable critical-fault safe-state protection?**
    A: No. `severity_classifier.sv`, `policy_lookup_engine.sv`, and `recovery_reg_bank.sv` lock `SEV_POLICY_CRITICAL` (`0x0000FC7B`) as read-only and enforce `ASSERT_SAFE_STATE` for critical faults.
12. **Q: How do you prevent mid-recovery policy tearing when firmware updates policies?**
    A: `recovery_reg_bank.sv` uses shadow registers (`shadow_sev_pol_q`) that only take effect atomically when firmware writes `1` to `POLICY_COMMIT`.
13. **Q: Name the states of `recovery_decision_fsm.sv`.**
    A: `IDLE`, `CAPTURE_EVENT`, `VALIDATE_EVENT`, `CLASSIFY_FAULT`, `LOOKUP_POLICY`, `CHECK_CHANNEL_HEALTH`, `SELECT_ACTION`, `EXECUTE_RECOVERY`, `VERIFY_RECOVERY`, `LOG_EVENT`, `COMPLETE`, `ESCALATE`, `SAFE_STATE`.
14. **Q: What is the measured hardware recovery latency for CRITICAL, WARNING, and MAJOR faults?**
    A: At 50 MHz: CRITICAL = 6 cycles (120 ns), WARNING = 9 cycles (180 ns), MAJOR with break-before-make = 10 cycles (200 ns).
15. **Q: What is break-before-make redundancy switching and why is it used?**
    A: `reconfig_controller.sv` deasserts both `ch_enable_o` bits (`2'b00`) for one clock cycle before enabling the redundant channel (`2'b10`), preventing simultaneous primary+redundant contention.
16. **Q: How is mutually exclusive channel enable enforced?**
    A: By `reconfig_controller.sv` RTL logic, runtime assertions in both testbenches, and formal `assert (ch_enable[i] != 2'b11)`.
17. **Q: What happens when both primary and redundant channels fail?**
    A: `FSM_CHECK_CHANNEL_HEALTH` detects `!red_available` with `escalate_if_no_red` and transitions to `FSM_ESCALATE`, disabling the subsystem and entering `MODE_LIMP_HOME`.
18. **Q: What happens if `reconfig_ack_i` is not received within `RECOVERY_TIMEOUT`?**
    A: `FSM_VERIFY_RECOVERY` increments `timeout_cnt_q` and escalates to `FSM_ESCALATE` / `MODE_SAFE_SHUTDOWN` with `REC_STS_TIMEOUT`.
19. **Q: What are the four operating modes and legal transitions?**
    A: `NORMAL` (0), `DEGRADED` (1), `LIMP_HOME` (2), `SAFE_SHUTDOWN` (3). Hardware only degrades monotonically; returning to `NORMAL` requires authorized fault clearance.
20. **Q: How is unauthorized fault clearance prevented after a critical fault?**
    A: `reconfig_controller.sv` latches `crit_latched_o` and requires `clear_auth_key_i == 16'hA55A` in `FAULT_CLEAR` to clear it.
21. **Q: Is this FPGA bitstream-level Dynamic Partial Reconfiguration (DPR)?**
    A: No. It is runtime logical reconfiguration via hardware multiplexers, enable/isolation logic, derating outputs, and operating-mode control.
22. **Q: What are the 5 prototype derating levels?**
    A: `DERATE_100` (100%), `DERATE_75` (75%), `DERATE_50` (50%), `DERATE_25` (25%), `DERATE_0` (0% disabled).
23. **Q: What does the Hardware Event Logger store in each 96-bit record?**
    A: `seq_num`, `fault_id`, `subsys_id`, `severity`, `channel_id`, `timestamp`, `action_mask`, `prev_mode`, `new_mode`, `rec_status`, and `latency_cycles`.
24. **Q: Can event logging block time-critical recovery?**
    A: No. `hw_event_logger.sv` accepts writes in 1 cycle with zero backpressure; if full, it sets a sticky overflow flag and optionally overwrites.
25. **Q: How do interrupts reach the RISC-V processor?**
    A: `interrupt_gen_unit.sv` latches 4 W1C status bits (`fault_rx`, `rec_done`, `crit_fault`, `log_overflow`), masks with `INT_ENABLE`, and drives `rec_irq_o` into PicoRV32's `irq` bus.
26. **Q: How did you prove recovery works even when RISC-V firmware is stalled?**
    A: `automotive_soc_top.sv` includes `cpu_stall_i` which freezes PicoRV32's memory interface; Test 5 in `tb_soc_integration.sv` stalls the CPU and injects `FLT_BAT_OVERVOLT`, verifying `safe_state_o == 1`.
27. **Q: How is the bare-metal C firmware compiled and loaded into RTL?**
    A: Compiled with `riscv-none-elf-gcc -march=rv32i -mabi=ilp32 -Os`, converted to `firmware.hex` via `objcopy` + Python, and loaded into `instr_rom.sv` via `$readmemh`.
28. **Q: How does PicoRV32 handle interrupts in assembly?**
    A: `start.S` places `_irq_vector` at `0x0000_0010` (`PROGADDR_IRQ`), saves caller-saved registers, reads `q1` via `getq`, calls `irq_handler()`, restores registers, and executes `retirq`.
29. **Q: Why did you add `SIM_FAST_UART`?**
    A: At 50 MHz and 115200 baud (`baud_div=434`), 1 character takes 4,340 cycles. Using `baud_div=4` in simulation speeds up UART CLI tests by ~100x while keeping real serial bit shifting active.
30. **Q: What memory map regions are used?**
    A: ROM `0x0000_0000`, SRAM `0x1000_0000`, UART `0x2000_0000`, Timer `0x2000_1000`, GPIO `0x2000_2000`, Recovery Ctrl `0x4000_0000`, Policy Table `0x4000_1000`, Event Logger `0x4000_2000`.
31. **Q: How does the Software vs. Hardware benchmark ensure a fair comparison?**
    A: Both run on the exact same 50 MHz SoC clock, triggered by the same `FAULT_INJECT` event, measured with the same `TIMESTAMP_LO` cycle counter until reconfiguration output assertion.
32. **Q: What speedup did hardware recovery achieve over software?**
    A: 10 cycles (HW) vs 441 cycles (SW IRQ, 44.1x speedup) vs 1,120 cycles (SW Polling, 112.0x speedup).
33. **Q: How are byte-level writes handled in Data SRAM and Register Bank?**
    A: Using the 4-bit AXI `wstrb` signal (`apply_wstrb()` in `recovery_reg_bank.sv` and per-byte `mem[wr_idx]` enables in `data_sram.sv`).
34. **Q: What verification tools were used?**
    A: Verilator 5.055 (`-Wall` linting + `--binary` SystemVerilog testbenches), Cocotb 2.1.0 (constrained-random Python tests), Yosys 0.71, and pytest.
35. **Q: Why is `COE ppt phase 1.pptx` Slide 11 important?**
    A: Slide 11 defines the two-domain architecture (RISC-V Control Domain + Recovery Hardware Domain) and the 5-stage recovery pipeline + Configuration/Logger blocks.
36. **Q: What EV subsystems are modeled?**
    A: Motor Drive (Pri/Red), Sensor Interface (Pri/Red), Battery Management, and Communication Interface (Pri/Red) in `ev_subsystems_model.sv`.
37. **Q: How does the interactive dashboard get its data?**
    A: FastAPI (`dashboard/backend/app.py`) communicates over stdio JSON with `/tmp/sim_bridge`, a compiled Verilator C++ executable of `automotive_soc_top`.
38. **Q: Is this system ISO 26262 certified?**
    A: No. It is an educational laboratory proof-of-concept using abstract digital fault events and simulated subsystems.
39. **Q: What would be needed for an ASIC tape-out?**
    A: SRAM macro replacement, ECC/parity, DFT scan chains, clock-gating, STA signoff, and physical DRC/LVS.
40. **Q: Why was `picorv32.v` not modified?**
    A: Keeping third-party IP unmodified preserves provenance and allows drop-in updates; protocol adaptation is cleanly isolated in `axi4lite_master_bridge.sv`.
41. **Q: What happens during `make all`?**
    A: It runs Verilator linting, compiles the RV32I firmware, runs all unit tests, runs the full-system SoC integration test, runs benchmarks + plot generation, and runs Yosys synthesis.
42. **Q: How can a user deploy this on a physical Xilinx Artix-7 board?**
    A: Compile firmware without `-DSIM_FAST_UART`, add a board wrapper with a 50 MHz clock and vendor master XDC pins, and run `synthesis/vivado/build_vivado.tcl`.

43. **Q: How is the 125 MHz PYNQ-Z2 PL clock converted to the 50 MHz system clock?**
    A: `pynq_board_top.sv` instantiates Vivado's `clk_wiz_0` (MMCM) taking `clk_125mhz_i` (pin `H16`) and generating a jitter-filtered 50 MHz `clk_50mhz` plus a `locked` signal used to release reset safely.
44. **Q: Why must mechanical push-buttons on PYNQ be debounced and edge-detected?**
    A: Mechanical switches bounce for several milliseconds; without the 20 ms debouncer and rising-edge single-pulse detector in `pynq_board_top.sv`, one button press would inject dozens of duplicate fault events into the FIFO.
45. **Q: How does `instr_rom.sv` infer Block RAM instead of flip-flops in Vivado?**
    A: It uses `(* ram_style = "block" *)` and a synchronous `always_ff @(posedge clk_i)` read without an asynchronous reset on `s_axi_rdata_o`, allowing Vivado to map the 32 KB ROM and 32 KB SRAM cleanly into 36 Kb BRAM primitives.
46. **Q: Why are there two firmware memory files (`firmware_sim.mem` and `firmware_fpga.mem`)?**
    A: `firmware_sim.mem` compiles with `-DSIM_FAST_UART` (`baud_div = 4`) so RTL simulations complete in milliseconds, whereas `firmware_fpga.mem` uses `baud_div = 434` for standard 115200 baud communication at 50 MHz.
47. **Q: Does the standalone PYNQ configuration require Linux, Jupyter, or an SD card?**
    A: No. Configuration A runs purely in the Zynq Programmable Logic (PL) and is programmed directly over JTAG via Vivado Hardware Manager with `JP4=JTAG`.
48. **Q: What is the role of Vivado VIO (`vio_0`) in this project?**
    A: VIO provides real-time JTAG-based virtual buttons/sliders (`vio_inj_trig`, `vio_fault_id`, `vio_cpu_stall`, `vio_clr_trig`) and live status readback (`op_mode`, `fsm_state`, `last_latency`, `ch_enable_packed`) inside Vivado Hardware Manager.
49. **Q: How does Vivado ILA (`ila_0`) verify hardware recovery latency on the actual FPGA?**
    A: Triggering `ila_0` (1024 samples @ 50 MHz) on `ext_fault_valid == 1` captures the exact cycle-by-cycle transition of `fsm_state`, `ch_enable_packed`, `safe_state`, and `last_latency` in silicon.
50. **Q: What formal verification properties were proven with SymbiYosys + Z3?**
    A: Using k-induction (`reconfig_safety_formal.sby`), we formally proved: (1) primary and redundant channel enables are never simultaneously `2'b11`, (2) `safe_state` disables all subsystems and channels, and (3) `crit_latched` cannot return to `MODE_NORMAL` without `clear_auth_key_i == 0xA55A`.
51. **Q: Why did `axi_uart.sv` need a 2-FF synchronizer on `uart_rx_i`?**
    A: Because `uart_rx_i` comes from an external asynchronous USB-UART adapter; the 2-stage flip-flop synchronizer prevents metastability before the 10-bit serial deserializer samples the start and data bits.
52. **Q: Can PYNQ-Z1 and PYNQ-Z2 share the same core XDC constraints?**
    A: Yes, for the PL clock (`H16`), switches (`M20/M19`), buttons (`D19/D20/L20/L19`), LEDs (`R14/P14/N16/M14`), and RGB LEDs (`N15/G17/L15`, `M15/L14/G14`), both boards use the same `xc7z020clg400-1` pins, though board-specific headers (RPi/audio) differ.

# Beginner-Friendly Vivado GUI User Guide

**Project:** `Automotive_Fault_Recovery_PYNQ_Z2`  
**Vivado Version:** AMD Vivado `v2025.2` (64-bit)  
**Target Device:** `xc7z020clg400-1` (Provisional Board: TUL PYNQ-Z2)

---

## 1. Opening the Project
1. Double-click **Vivado 2025.2** on your desktop, OR run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/open_vivado_project.ps1
   ```
2. In Vivado, click **Open Project** and select:
   `vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr`
3. In the **Project Summary** panel, verify **Project part** is `xc7z020clg400-1`.
4. Expand **Sources** → **Design Sources** to inspect:
   - `pynq_board_top` (Top-level board wrapper)
   - `u_clk_wiz` (`clk_wiz_0` — 125 MHz → 50 MHz)
   - `u_soc` (`automotive_soc_top` — PicoRV32 + AXI4-Lite + Recovery Domain)
   - `u_vio` (`vio_0`) & `u_ila` (`ila_0`)
5. Expand **Memory Files** to see `firmware_fpga.mem` and `firmware_sim.mem`.
6. Expand **Constraints** → `constrs_1` → `pynq_z2.xdc`.

## 2. Understanding the Design
- **Domain A (`u_cpu`, `u_axi_bridge`, `u_axi_ic`, `u_rom`, `u_sram`, `u_uart`, `u_timer`, `u_gpio`):** The PicoRV32 RV32I processor executes C firmware from `instr_rom.sv` (`0x0000_0000`), using `data_sram.sv` (`0x1000_0000`) for stack/variables, and communicates with peripherals and the recovery engine over AXI4-Lite.
- **Domain B (`u_recovery_domain`):** Operates deterministically at 50 MHz independently of the CPU. Faults enter `fault_event_if.sv` → `fault_event_fifo.sv` → `fault_event_parser.sv` → `severity_classifier.sv` → `policy_lookup_engine.sv` → `recovery_decision_fsm.sv` → `reconfig_controller.sv` → `ev_subsystems_model.sv`, and are recorded in `hw_event_logger.sv`.

## 3. Running Behavioral Simulation (XSim)
See [VIVADO_SIMULATION_GUIDE.md](VIVADO_SIMULATION_GUIDE.md) for step-by-step XSim instructions.

## 4. Modifying RTL & Firmware
- **Modifying Faults/Policies in RTL:** Edit `rtl/packages/fault_recovery_pkg.sv`, then re-run simulation and synthesis.
- **Modifying C Firmware:** Edit `firmware/src/main.c` or `firmware/drivers/recovery.c`, run `make firmware` inside WSL2 (`source scripts/env.sh && make firmware`), which regenerates `firmware_sim.mem` and `firmware_fpga.mem`. **Note:** Any firmware change requires re-running **Synthesis**, **Implementation**, and **Generate Bitstream** so the updated `firmware_fpga.mem` is embedded into Block RAM.

## 5. Synthesis, Implementation & Bitstream
1. **Run Synthesis** (Flow Navigator → *Synthesis* → *Run Synthesis*). When done, click **Open Synthesized Design** → **Schematic** and **Report Utilization**.
2. **Run Implementation** (*Implementation* → *Run Implementation*). When done, click **Open Implemented Design** → **Report Timing Summary** (verify **WNS ≥ 0 ns** and **WHS ≥ 0 ns** for the 50 MHz clock).
3. **Generate Bitstream** (*Program and Debug* → *Generate Bitstream*). Outputs are exported to `deliverables/pynq_z2/automotive_recovery.bit` and `automotive_recovery.ltx`.

## 6. Programming & Debugging on PYNQ
See [PYNQ_HARDWARE_GUIDE.md](PYNQ_HARDWARE_GUIDE.md) and [VIVADO_ILA_VIO_GUIDE.md](VIVADO_ILA_VIO_GUIDE.md).

# Consolidated Vivado 2025.2 Laboratory Manual

**Project:** `Automotive_Fault_Recovery_PYNQ_Z2` (`xc7z020clg400-1`)

---

## Lab 1: Opening the Project & Exploring RTL
1. Double-click `OPEN_PROJECT.bat` in the project root (automatically maps `V:` if needed and launches Vivado 2025.2).
2. In **Sources → Design Sources**, expand `pynq_board_top` → `u_soc` (`automotive_soc_top`) → `u_recovery_domain`.
3. Click **Flow Navigator → RTL Analysis → Open Elaborated Design → Schematic** to inspect the dual-domain connections.

## Lab 2: Running `tb_vivado_demo` & 10 Demonstration Waveforms
1. Under **Sources → Simulation Sources → sim_1**, right-click `tb_vivado_demo` → **Set as Top**.
2. Click **Flow Navigator → Simulation → Run Simulation → Run Behavioral Simulation**.
3. Load any of the 10 focused waveform configurations in `vivado/waveforms/` via **File → Simulation Waveform → Open Configuration...** (or `open_wave_config V:/vivado/waveforms/<name>.wcfg` in Tcl Console):
   - `01_riscv_boot_firmware.wcfg` — RISC-V boot & UART `BOOT_OK`
   - `02_axi4lite_communication.wcfg` — AXI4-Lite master/slave transactions
   - `03_fault_injection_classification.wcfg` — Fault injection & severity classification
   - `04_warning_fault_derating.wcfg` — Warning fault & 75% derating
   - `05_major_fault_redundancy_switch.wcfg` — Major fault & Break-Before-Make switch
   - `06_critical_fault_safe_state.wcfg` — Critical fault & `SAFE_SHUTDOWN` latch
   - `07_cpu_stalled_hw_recovery.wcfg` — Recovery while PicoRV32 is stalled (`cpu_stall = 1`)
   - `08_authorized_unauthorized_clear.wcfg` — Unauthorized (`0x1234` rejected) vs Authorized (`0xA55A`) clear
   - `09_recovery_latency_measurement.wcfg` — Cycle-accurate latency (`6–10` cycles / `120–200 ns`)
   - `10_interrupt_and_event_logging.wcfg` — Interrupt generation & hardware event logger
   - *(Or `vivado_complete_demo.wcfg` for the all-in-one overview.)*
4. In the Tcl Console, type `restart` then `run all`.
5. Inspect the **Tcl Console** for `[PASS]` messages across all demonstration stages. See `docs/DEMONSTRATION_GUIDE.md` for exact simulation timestamps and expected signal values.

## Lab 3: Synthesis, Implementation & Post-Netlist Simulation
1. Click **Open Synthesized Design** → **Report Utilization** (`8,243` LUTs, `17,133` FFs, `18` BRAM36, `0` DSPs).
2. Click **Open Implemented Design** → **Report Timing Summary** (verify `WNS = +7.192 ns >= 0`, `WHS = +0.023 ns >= 0`, `0` failing endpoints out of `40,422`, `0` multiple-clock pins).
3. To run post-synthesis functional or post-implementation timing (SDF) simulation, set `tb_pynq_post_impl` as `sim_1` top and run **Run Post-Synthesis Functional Simulation** or **Run Post-Implementation Timing Simulation**.

## Lab 4: PYNQ Programming, Switches/Buttons, VIO & ILA
1. Set `JP4=JTAG`, `JP5=USB`, connect micro-USB, power ON.
2. **Hardware Manager → Open Target → Auto Connect → Program Device**:
   - Bitstream: `deliverables/pynq_z2/automotive_recovery.bit`
   - Probes: `deliverables/pynq_z2/automotive_recovery.ltx`
3. **Physical Controls:** `SW[1:0]` selects subsystem (`00` Motor, `01` Sensor, `10` Battery, `11` Comm); `BTN1` injects Warning, `BTN2` Major, `BTN3` Critical; `BTN0` resets.
4. **VIO (`hw_vio_1`):** Add all `probe_in*` and `probe_out*`. Follow `docs/PYNQ_FIRST_HARDWARE_TEST.md` for VIO fault injection, `0xA55A` clear, and `vio_cpu_stall` testing.
5. **ILA (`hw_ila_1`):** Add trigger `ext_fault_valid == 1 (R)`, click **Run Trigger**, press `BTN2` or toggle `vio_inj_trig`, and inspect the 1024-sample capture. Export via `write_hw_ila_data`.

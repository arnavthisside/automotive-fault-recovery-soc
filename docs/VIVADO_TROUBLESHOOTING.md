# Vivado & PYNQ Troubleshooting Guide

| Symptom | Root Cause | Solution |
|---|---|---|
| `Vivado 12-172: File ... does not exist` with spaces in path | Unquoted path or missing `[list ...]` in Tcl `add_files` | Always wrap paths with spaces in `[list "..."]` in Tcl scripts. |
| `ProjectBase 1-489: Path > 80 chars` warning | Deep OneDrive directory nesting | Scripts handle this; if IP paths exceed 260 chars on another PC, map drive with `subst V: "<repo>"`. |
| `firmware_fpga.mem` not found in XSim/Synth | Memory file not added to `sources_1` as `Memory File` | Verify `firmware_fpga.mem` and `firmware_sim.mem` appear under *Memory Files* in `sources_1`. |
| `No xc7z020 FPGA target detected` | USB unplugged, board powered off, or `JP4` not on JTAG | Connect USB to `PROG/UART`, turn power ON, set `JP4=JTAG`, click *Auto Connect*. |
| ILA / VIO not visible in Hardware Manager | `.ltx` file missing or mismatched with `.bit` | Program using matching `deliverables/pynq_z2/automotive_recovery.bit` and `automotive_recovery.ltx`. |
| LEDs do not respond to `BTN1..3` | `BTN0` (Reset) held or `clk_wiz_0` not locked | Ensure `BTN0` is released and `H16` 125 MHz clock is active. |
| External UART prints garbage | Firmware compiled with `-DSIM_FAST_UART` (`baud_div=4`) | Ensure `firmware_fpga.mem` (compiled without `-DSIM_FAST_UART`, `115200` baud) is used for bitstream. |

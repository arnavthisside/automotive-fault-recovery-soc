# Vivado Development Environment Setup

## Detected Toolchain
- **Vivado Version:** AMD Vivado `v2025.2` (64-bit)
- **Executable Path:** `vivado.bat`
- **XSim Tools:** `xvlog.bat`, `xelab.bat`, `xsim.bat` (verified present in `Vivado\bin\`)
- **Target Device:** `xc7z020clg400-1` (Zynq-7000 SoC)
- **Provisional Board:** `PYNQ-Z2` (official constraints present in `Vivado\data\boards\board_files\Pynq-Z2\`)
- **Configuration File:** `config/vivado_environment.json`

## Path & OneDrive Considerations
- The repository resides inside `<repo-root>` (which contains spaces in `coe int proj`).
- All PowerShell and Vivado Tcl scripts quote paths properly and use `[file normalize ...]` so spaces do not break Vivado project creation or XSim.
- For WSL2 open-source tools (RISC-V GCC, Verilator, Cocotb, SymbiYosys), `scripts/env.sh` is used.

## Re-Detecting Vivado
```powershell
powershell -ExecutionPolicy Bypass -File scripts/detect_vivado.ps1
```

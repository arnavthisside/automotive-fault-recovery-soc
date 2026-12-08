# Unified Windows Vivado Build Automation Pipeline
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent

Write-Output "=== [1/6] Detecting Vivado ==="
& (Join-Path $PSScriptRoot "detect_vivado.ps1")
& (Join-Path $PSScriptRoot "setup_vivado.ps1")

Write-Output "=== [2/6] Building RISC-V Firmware (via WSL) ==="
$wslRepo = ($repoRoot -replace '\\', '/') -replace '^([A-Za-z]):', { "/mnt/" + $_.Groups[1].Value.ToLower() }
wsl bash -c "cd '$wslRepo' && source scripts/env.sh && make firmware"
if ($LASTEXITCODE -ne 0) { throw "Firmware build failed!" }

Write-Output "=== [3/6] Creating Vivado Project & IPs ==="
& vivado.bat -mode batch -nojournal -nolog -source (Join-Path $repoRoot "vivado\tcl\create_project.tcl")
if ($LASTEXITCODE -ne 0) { throw "Vivado project creation failed!" }

Write-Output "=== [4/6] Running Vivado XSim Simulations ==="
& vivado.bat -mode batch -nojournal -nolog -source (Join-Path $repoRoot "vivado\tcl\run_simulation.tcl")
if ($LASTEXITCODE -ne 0) { throw "Vivado XSim failed!" }

Write-Output "=== [5/6] Running Vivado Synthesis & Implementation (via V: short path for dbg_hub) ==="
subst V: /D 2>$null
subst V: "$repoRoot"
& vivado.bat -mode batch -nojournal -nolog -source "V:\vivado\tcl\run_synthesis.tcl"
if ($LASTEXITCODE -ne 0) { throw "Vivado synthesis failed!" }

& vivado.bat -mode batch -nojournal -nolog -source "V:\vivado\tcl\run_implementation.tcl"
if ($LASTEXITCODE -ne 0) { throw "Vivado implementation failed!" }

Write-Output "=== [6/6] Generating Bitstream & Debug Probes ==="
& vivado.bat -mode batch -nojournal -nolog -source "V:\vivado\tcl\generate_bitstream.tcl"
if ($LASTEXITCODE -ne 0) { throw "Bitstream generation failed!" }

Write-Output "BUILD_ALL_VIVADO_COMPLETE"

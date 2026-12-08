# Open the generated Vivado Project in the GUI (auto-maps V: short path if needed)
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
& (Join-Path $PSScriptRoot "setup_vivado.ps1")

if (-not (Test-Path "V:\vivado\projects\pynq_z2\Automotive_Fault_Recovery_PYNQ_Z2.xpr")) {
    subst V: /D 2>$null
    subst V: "$repoRoot"
}

$xprPath = "V:\vivado\projects\pynq_z2\Automotive_Fault_Recovery_PYNQ_Z2.xpr"
if (-not (Test-Path $xprPath)) {
    Write-Error "Vivado project not found at $xprPath. Run scripts/build_all_vivado.ps1 first."
    exit 1
}

Write-Output "Launching Vivado GUI for: $xprPath"
Start-Process -FilePath "vivado.bat" -ArgumentList "`"$xprPath`""

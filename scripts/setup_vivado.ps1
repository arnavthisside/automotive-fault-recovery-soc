# Setup Vivado environment for current PowerShell session
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$envJsonPath = Join-Path $repoRoot "config\vivado_environment.json"

if (-not (Test-Path $envJsonPath)) {
    & (Join-Path $PSScriptRoot "detect_vivado.ps1")
}

$cfg = Get-Content $envJsonPath -Raw | ConvertFrom-Json
if ($env:PATH -notlike "*$($cfg.vivado_bin)*") {
    $env:PATH = "$($cfg.vivado_bin);$env:PATH"
}
$env:XILINX_VIVADO = $cfg.vivado_root
Write-Output "Vivado environment configured: $($cfg.vivado_version)"

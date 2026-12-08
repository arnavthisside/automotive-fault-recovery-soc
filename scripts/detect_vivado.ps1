# Detect installed AMD/Xilinx Vivado and write config/vivado_environment.json
$ErrorActionPreference = "Stop"

$candidates = @(
    "vivado.bat",
    "C:\Xilinx\Vivado\2025.2\bin\vivado.bat",
    "C:\Xilinx\2025.2\Vivado\bin\vivado.bat",
    "C:\AMD\Vivado\2025.2\bin\vivado.bat"
)

$vivadoBat = $null
foreach ($c in $candidates) {
    if (Test-Path $c) { $vivadoBat = $c; break }
}

if (-not $vivadoBat) {
    $cmd = Get-Command vivado.bat -ErrorAction SilentlyContinue
    if ($cmd) { $vivadoBat = $cmd.Source }
}

if (-not $vivadoBat) {
    Write-Error "Vivado installation not found."
    exit 1
}

$binDir = Split-Path $vivadoBat -Parent
$vivadoRoot = Split-Path $binDir -Parent
$verOut = (& $vivadoBat -version 2>&1) | Out-String
$verLine = ($verOut -split "`n" | Where-Object { $_ -match "Vivado v" } | Select-Object -First 1).Trim()

$envInfo = [ordered]@{
    vivado_version = $verLine
    vivado_bat     = $vivadoBat
    vivado_bin     = $binDir
    vivado_root    = $vivadoRoot
    xvlog_bat      = (Join-Path $binDir "xvlog.bat")
    xelab_bat      = (Join-Path $binDir "xelab.bat")
    xsim_bat       = (Join-Path $binDir "xsim.bat")
    provisional_part = "xc7z020clg400-1"
    provisional_board = "pynq-z2"
    detected_at    = (Get-Date).ToString("o")
}

$outPath = Join-Path (Split-Path $PSScriptRoot -Parent) "config\vivado_environment.json"
$envInfo | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
Write-Output "Detected: $verLine"
Write-Output "Saved: $outPath"

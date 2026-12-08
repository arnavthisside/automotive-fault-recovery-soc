@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
set PY312=python
if not exist "%PY312%" set PY312=python

echo ============================================================================
echo  FINAL VALIDATED AUTOMOTIVE SOC LIVE RTL DEMO (http://127.0.0.1:8095)
echo  Frozen Tag: FINAL_VALIDATED_SOC_DEMO (commit 50dd8bd)
echo ============================================================================
echo [1/3] Stopping any existing server listening on port 8095...
powershell -NoProfile -Command "Get-NetTCPConnection -LocalPort 8095 -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -gt 0 } | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }"

echo [2/3] Launching browser at http://127.0.0.1:8095...
start "" http://127.0.0.1:8095

echo [3/3] Starting FastAPI + Vivado 2025.2 XSim RTL Dashboard...
"%PY312%" -m uvicorn dashboard.backend.dataset_app:app --app-dir V:\ --host 127.0.0.1 --port 8095
pause

@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
set PY312=python
if not exist "%PY312%" set PY312=py -3

echo ============================================================================
echo  STARTING LIVE AUTOMOTIVE RTL DASHBOARD (http://127.0.0.1:8095)
echo  Engine: Vivado 2025.2 XSim (SystemVerilog RTL + PicoRV32 @ 50 MHz)
echo ============================================================================
start "" http://127.0.0.1:8095
"%PY312%" -m uvicorn dashboard.backend.dataset_app:app --app-dir V:\ --host 127.0.0.1 --port 8095
pause

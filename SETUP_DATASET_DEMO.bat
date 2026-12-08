@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
set PY312=python
if not exist "%PY312%" set PY312=py -3

echo ============================================================================
echo  SETUP: Real-World Automotive Dataset Demo (Windows Native)
echo ============================================================================
"%PY312%" -m pip install -r V:\dashboard\backend\requirements.txt httpx -q
if errorlevel 1 (
    "%PY312%" -m pip install fastapi "uvicorn[standard]" pandas scipy websockets pytest matplotlib requests httpx -q
)
echo [1/3] Downloading / verifying real-world datasets (ESOGU-ML5EV + Technion)...
"%PY312%" V:\scripts\acquire_datasets.py
echo [2/3] Converting datasets to RTL 16-bit fixed-point profiles...
"%PY312%" V:\scripts\dataset_adapter.py
echo [3/3] Creating isolated Vivado 2025.2 XSim project (Automotive_Dataset_Demo.xpr)...
call "vivado.bat" -mode batch -nojournal -nolog -source V:\vivado\tcl\create_dataset_vivado.tcl
echo Setup complete!
pause

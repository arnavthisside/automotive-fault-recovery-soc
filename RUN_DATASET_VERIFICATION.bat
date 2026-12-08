@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
set PY312=python
if not exist "%PY312%" set PY312=py -3

echo ============================================================================
echo  RUNNING DATASET DEMO AUTOMATED VERIFICATION SUITE (pytest + XSim)
echo ============================================================================
"%PY312%" -m pytest V:\dashboard\tests\test_dataset_demo.py -v
pause

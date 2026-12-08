@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
set PY312=python
if not exist "%PY312%" set PY312=py -3
set PATH=<XILINX_VIVADO>\bin;%PATH%

echo ============================================================================
echo  BATCH RTL SIMULATION: ESOGU-ML5EV Replay + 7-Fault Verification
echo ============================================================================
pushd V:\vivado\projects\dataset_demo\Automotive_Dataset_Demo.sim\sim_1\behav\xsim
call compile.bat
if errorlevel 1 exit /b 1
call elaborate.bat
if errorlevel 1 exit /b 1
(echo run all & echo quit) | call "xsim.bat" tb_dataset_replay_behav -nolog
copy /Y dataset_replay_results.csv V:\results\dataset_demo\dataset_replay_results.csv >nul
popd
"%PY312%" V:\scripts\generate_dataset_plots.py
echo Results saved to V:\results\dataset_demo\
pause

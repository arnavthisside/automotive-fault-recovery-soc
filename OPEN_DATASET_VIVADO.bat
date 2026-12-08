@echo off
setlocal
if not exist V:\ subst V: "%~dp0."
echo Opening V:\vivado\projects\dataset_demo\Automotive_Dataset_Demo.xpr in Vivado GUI...
start "" "vivado.bat" "V:\vivado\projects\dataset_demo\Automotive_Dataset_Demo.xpr"

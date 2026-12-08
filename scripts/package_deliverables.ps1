# Populate FINAL_DELIVERABLES/ from verified build outputs
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$destRoot = Join-Path $repoRoot "FINAL_DELIVERABLES"

$folders = @(
    "01_Vivado_Project",
    "02_RTL_Source",
    "03_RISC_V_Firmware",
    "04_Simulation_Waveforms",
    "05_Synthesis_Reports",
    "06_Implementation_Reports",
    "07_PYNQ_Z2_Programming_Files",
    "08_PYNQ_Z1_Programming_Files",
    "09_ILA_VIO_Configurations",
    "10_Benchmark_Results",
    "11_Project_Reports",
    "12_User_Operating_Manual",
    "13_Demonstration_Guide",
    "14_Viva_Preparation"
)

foreach ($f in $folders) {
    New-Item -ItemType Directory -Force -Path (Join-Path $destRoot $f) | Out-Null
}

Copy-Item "$repoRoot\vivado\tcl\*.tcl" "$destRoot\01_Vivado_Project\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\rtl\*" "$destRoot\02_RTL_Source\" -Recurse -Force
Copy-Item "$repoRoot\firmware\build\*" "$destRoot\03_RISC_V_Firmware\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\simulation\waveforms\*.vcd" "$destRoot\04_Simulation_Waveforms\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\vivado\reports\synth_*" "$destRoot\05_Synthesis_Reports\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\vivado\reports\impl_*" "$destRoot\06_Implementation_Reports\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\deliverables\pynq_z2\*" "$destRoot\07_PYNQ_Z2_Programming_Files\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\fpga\boards\pynq_z1\*" "$destRoot\08_PYNQ_Z1_Programming_Files\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\docs\VIVADO_ILA_VIO_GUIDE.md" "$destRoot\09_ILA_VIO_Configurations\" -Force
Copy-Item "$repoRoot\results\benchmarks\*" "$destRoot\10_Benchmark_Results\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\results\plots\*" "$destRoot\10_Benchmark_Results\" -Force -ErrorAction SilentlyContinue
Copy-Item "$repoRoot\docs\final_report.md", "$repoRoot\docs\engineering_audit.md", "$repoRoot\docs\requirements_traceability.md", "$repoRoot\docs\PROJECT_EXPLAINED.md" "$destRoot\11_Project_Reports\" -Force
Copy-Item "$repoRoot\docs\VIVADO_USER_GUIDE.md", "$repoRoot\docs\PYNQ_HARDWARE_GUIDE.md", "$repoRoot\docs\VIVADO_SIMULATION_GUIDE.md", "$repoRoot\docs\VIVADO_TROUBLESHOOTING.md", "$repoRoot\docs\VIVADO_LAB_MANUAL.md", "$repoRoot\docs\PYNQ_FIRST_HARDWARE_TEST.md" "$destRoot\12_User_Operating_Manual\" -Force
Copy-Item "$repoRoot\docs\DEMONSTRATION_GUIDE.md" "$destRoot\13_Demonstration_Guide\" -Force
Copy-Item "$repoRoot\docs\viva_questions.md" "$destRoot\14_Viva_Preparation\" -Force

Write-Output "FINAL_DELIVERABLES populated at $destRoot"

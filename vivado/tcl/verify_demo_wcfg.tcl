open_project V:/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr
set_property top tb_vivado_demo [get_filesets sim_1]
set_property verilog_define {} [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation
open_wave_config V:/vivado/waveforms/01_riscv_boot_firmware.wcfg
puts "WAVE_CFG_OPEN_OK"
close_sim
close_project

open_project V:/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr

foreach f {
    V:/rtl/monitoring/signal_preprocessor.sv
    V:/rtl/monitoring/signal_feature_extractor.sv
    V:/rtl/monitoring/automotive_fault_detector.sv
    V:/rtl/monitoring/monitor_fault_event_if.sv
    V:/rtl/monitoring/monitor_reg_bank.sv
    V:/rtl/monitoring/automotive_monitor_top.sv
} {
    if {[llength [get_files -quiet $f]] == 0} { add_files -norecurse -fileset sources_1 $f }
}

foreach tb_f {
    V:/verification/unit/tb_automotive_monitor.sv
    V:/verification/integration/tb_integrated_automotive_demo.sv
} {
    if {[llength [get_files -quiet $tb_f]] == 0} { add_files -norecurse -fileset sim_1 $tb_f }
}

set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
set_property verilog_define {} [get_filesets sim_1]

foreach tb {tb_automotive_monitor tb_integrated_automotive_demo} {
    puts "=== XSIM_MON_START: $tb ==="
    set_property top $tb [get_filesets sim_1]
    update_compile_order -fileset sim_1
    launch_simulation
    close_sim
    puts "=== XSIM_MON_END: $tb ==="
}

set_property top tb_integrated_automotive_demo [get_filesets sim_1]
update_compile_order -fileset sim_1
close_project
puts "MON_XSIM_COMPLETE"

# Run Vivado XSim behavioral simulations for all testbenches
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set xpr_path   "$repo_root/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr"

open_project $xpr_path
set_property -name {xsim.simulate.log_all_signals} -value {false} -objects [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]

foreach tb {tb_recovery_domain tb_axi_bus tb_fault_fifo tb_pynq_board tb_expanded_verification} {
    puts "=== Running XSim: $tb ==="
    set_property top $tb [get_filesets sim_1]
    if {$tb eq "tb_pynq_board"} {
        set_property verilog_define {SIM_BEHAV_CLK} [get_filesets sim_1]
    } else {
        set_property verilog_define {} [get_filesets sim_1]
    }
    update_compile_order -fileset sim_1
    launch_simulation
    close_sim
}

close_project
puts "ALL_XSIM_TESTS_COMPLETE"

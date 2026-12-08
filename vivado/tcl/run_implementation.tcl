# Run Vivado Implementation (opt, place, route) and Timing/DRC/Power Reports
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set xpr_path   "$repo_root/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr"
set rpt_dir    "$repo_root/vivado/reports"
set dcp_dir    "$repo_root/vivado/checkpoints"

open_project $xpr_path
reset_run impl_1
launch_runs impl_1 -jobs 8
wait_on_run impl_1

if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Vivado impl_1 failed!"
}

open_run impl_1
report_utilization -file "$rpt_dir/impl_utilization.rpt"
report_utilization -hierarchical -file "$rpt_dir/impl_utilization_hier.rpt"
report_timing_summary -file "$rpt_dir/impl_timing_summary.rpt"
report_drc -file "$rpt_dir/impl_drc.rpt"
report_power -file "$rpt_dir/impl_power.rpt"
report_clock_interaction -file "$rpt_dir/impl_clock_interaction.rpt"
write_checkpoint -force "$dcp_dir/post_route.dcp"
close_project

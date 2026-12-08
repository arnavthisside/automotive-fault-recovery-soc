# Run Vivado Synthesis on PYNQ-Z2 project (with and without debug cores)
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set xpr_path   "$repo_root/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr"
set rpt_dir    "$repo_root/vivado/reports"
set dcp_dir    "$repo_root/vivado/checkpoints"
file mkdir $rpt_dir
file mkdir $dcp_dir

open_project $xpr_path
reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1

if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Vivado synth_1 failed!"
}

open_run synth_1
report_utilization -file "$rpt_dir/synth_utilization.rpt"
report_utilization -hierarchical -file "$rpt_dir/synth_utilization_hier.rpt"
report_timing_summary -file "$rpt_dir/synth_timing.rpt"
write_checkpoint -force "$dcp_dir/post_synth.dcp"
close_project

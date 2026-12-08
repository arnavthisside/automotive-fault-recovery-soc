# Generate Bitstream (.bit) and Debug Probes (.ltx) for PYNQ-Z2
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set xpr_path   "$repo_root/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr"
set deliv_dir  "$repo_root/deliverables/pynq_z2"
file mkdir $deliv_dir

open_project $xpr_path
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

open_run impl_1
write_debug_probes -force "$deliv_dir/automotive_recovery.ltx"
file copy -force "$repo_root/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.runs/impl_1/pynq_board_top.bit" "$deliv_dir/automotive_recovery.bit"
close_project
puts "Generated: $deliv_dir/automotive_recovery.bit and automotive_recovery.ltx"

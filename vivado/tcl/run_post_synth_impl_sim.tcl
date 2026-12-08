# Run Vivado XSim post-synthesis functional and post-implementation timing simulations
open_project V:/vivado/projects/pynq_z2/Automotive_Fault_Recovery_PYNQ_Z2.xpr

if {[llength [get_files -quiet V:/verification/integration/tb_pynq_post_impl.sv]] == 0} {
    add_files -fileset sim_1 -norecurse V:/verification/integration/tb_pynq_post_impl.sv
}

set_property top tb_pynq_post_impl [get_filesets sim_1]
set_property verilog_define {} [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sim_1

puts "=== POST_SYNTH_FUNC_START ==="
if {[catch {launch_simulation -mode post-synthesis -type functional} err_sf]} {
    puts "POST_SYNTH_FUNC_ERROR: $err_sf"
} else {
    close_sim
    puts "=== POST_SYNTH_FUNC_DONE ==="
}

puts "=== POST_IMPL_TIMING_START ==="
if {[catch {launch_simulation -mode post-implementation -type timing} err_it]} {
    puts "POST_IMPL_TIMING_ERROR: $err_it"
} else {
    close_sim
    puts "=== POST_IMPL_TIMING_DONE ==="
}

set_property top tb_vivado_demo [get_filesets sim_1]
update_compile_order -fileset sim_1
close_project
puts "POST_NETLIST_SIM_COMPLETE"

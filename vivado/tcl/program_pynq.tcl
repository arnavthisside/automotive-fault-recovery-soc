# Vivado Hardware Manager Deployment Script for PYNQ-Z2 / PYNQ-Z1
# Requires physical board connected via JTAG USB and JP4=JTAG.
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set bit_file   "$repo_root/deliverables/pynq_z2/automotive_recovery.bit"
set ltx_file   "$repo_root/deliverables/pynq_z2/automotive_recovery.ltx"

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target

set devs [get_hw_devices xc7z020*]
if {[llength $devs] == 0} {
    error "No xc7z020 FPGA target detected! Check USB cable, power, and JP4=JTAG."
}
set dev [lindex $devs 0]
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE $bit_file $dev
set_property PROBES.FILE  $ltx_file $dev
set_property FULL_PROBES.FILE $ltx_file $dev

program_hw_devices $dev
refresh_hw_device $dev
puts "PYNQ device programmed successfully. Discovering VIO & ILA cores..."
puts "VIO cores: [get_hw_vios]"
puts "ILA cores: [get_hw_ilas]"

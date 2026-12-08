# Isolated Vivado 2025.2 Project for Real-World Dataset-Driven SoC Demo
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set proj_dir   "$repo_root/vivado/projects/dataset_demo"
set proj_name  "Automotive_Dataset_Demo"

file mkdir $proj_dir
create_project -force $proj_name $proj_dir -part xc7z020clg400-1
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]

add_files -norecurse -fileset sources_1 [list \
    "$repo_root/rtl/packages/fault_recovery_pkg.sv" \
    "$repo_root/third_party/riscv_core/picorv32.v" \
    "$repo_root/rtl/bus/axi4lite_master_bridge.sv" \
    "$repo_root/rtl/bus/axi4lite_interconnect.sv" \
    "$repo_root/rtl/memory/instr_rom.sv" \
    "$repo_root/rtl/memory/data_sram.sv" \
    "$repo_root/rtl/peripherals/axi_uart.sv" \
    "$repo_root/rtl/peripherals/axi_timer.sv" \
    "$repo_root/rtl/peripherals/axi_gpio.sv" \
    "$repo_root/rtl/recovery/timestamp_counter.sv" \
    "$repo_root/rtl/recovery/fault_event_if.sv" \
    "$repo_root/rtl/recovery/fault_event_fifo.sv" \
    "$repo_root/rtl/recovery/fault_event_parser.sv" \
    "$repo_root/rtl/recovery/severity_classifier.sv" \
    "$repo_root/rtl/recovery/policy_lookup_engine.sv" \
    "$repo_root/rtl/recovery/recovery_decision_fsm.sv" \
    "$repo_root/rtl/recovery/reconfig_controller.sv" \
    "$repo_root/rtl/recovery/hw_event_logger.sv" \
    "$repo_root/rtl/recovery/interrupt_gen_unit.sv" \
    "$repo_root/rtl/recovery/recovery_reg_bank.sv" \
    "$repo_root/rtl/subsystems/ev_subsystems_model.sv" \
    "$repo_root/rtl/recovery/recovery_domain_top.sv" \
    "$repo_root/rtl/monitoring/signal_preprocessor.sv" \
    "$repo_root/rtl/monitoring/signal_feature_extractor.sv" \
    "$repo_root/rtl/monitoring/automotive_fault_detector.sv" \
    "$repo_root/rtl/monitoring/monitor_fault_event_if.sv" \
    "$repo_root/rtl/monitoring/monitor_reg_bank.sv" \
    "$repo_root/rtl/monitoring/automotive_monitor_top.sv" \
    "$repo_root/rtl/top/automotive_soc_top.sv" \
    "$repo_root/firmware/build/firmware_sim.mem" \
]
set_property file_type {Memory File} [get_files *firmware_sim.mem]
set_property top automotive_soc_top [current_fileset]

add_files -norecurse -fileset sim_1 [list \
    "$repo_root/verification/integration/tb_dataset_replay.sv" \
]
set_property top tb_dataset_replay [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
set_property -name {xsim.elaborate.debug_level} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

launch_simulation
close_sim
close_project
puts "DATASET_VIVADO_PROJECT_AND_SIM_COMPLETE"

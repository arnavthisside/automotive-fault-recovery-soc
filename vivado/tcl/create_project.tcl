# =============================================================================
# Vivado Project Creation Script (Provisional Target: TUL PYNQ-Z2)
# Run: vivado -mode batch -source vivado/tcl/create_project.tcl
# =============================================================================
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/../.."]
set proj_dir   "$repo_root/vivado/projects/pynq_z2"
set proj_name  "Automotive_Fault_Recovery_PYNQ_Z2"

source "$repo_root/fpga/boards/pynq_z2/board_config.tcl"

file mkdir $proj_dir
create_project -force $proj_name $proj_dir -part $FPGA_PART

# Set SystemVerilog & include paths
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]

# Add RTL Sources
set rtl_files [list \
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
    "$repo_root/rtl/wrappers/pynq_board_top.sv" \
]
add_files -norecurse -fileset sources_1 $rtl_files

# Add Firmware Memory Initialization Files
add_files -norecurse -fileset sources_1 [list \
    "$repo_root/firmware/build/firmware_fpga.mem" \
    "$repo_root/firmware/build/firmware_sim.mem" \
]
set_property file_type {Memory File} [get_files *firmware_*.mem]

# Add Constraints
add_files -norecurse -fileset constrs_1 [list "$repo_root/fpga/boards/pynq_z2/pynq_z2.xdc"]

# Create IP: Clocking Wizard (125 MHz -> 50 MHz)
create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz_0
set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {125.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {50.000} \
    CONFIG.USE_RESET {false} \
    CONFIG.USE_LOCKED {true} \
    CONFIG.CLKIN1_JITTER_PS {80.0} \
] [get_ips clk_wiz_0]
generate_target all [get_ips clk_wiz_0]

# Create IP: VIO (12 input probes, 9 output probes)
create_ip -name vio -vendor xilinx.com -library ip -module_name vio_0
set_property -dict [list \
    CONFIG.C_NUM_PROBE_IN {12} \
    CONFIG.C_NUM_PROBE_OUT {9} \
    CONFIG.C_PROBE_IN0_WIDTH {2} \
    CONFIG.C_PROBE_IN1_WIDTH {4} \
    CONFIG.C_PROBE_IN2_WIDTH {1} \
    CONFIG.C_PROBE_IN3_WIDTH {1} \
    CONFIG.C_PROBE_IN4_WIDTH {16} \
    CONFIG.C_PROBE_IN5_WIDTH {1} \
    CONFIG.C_PROBE_IN6_WIDTH {4} \
    CONFIG.C_PROBE_IN7_WIDTH {4} \
    CONFIG.C_PROBE_IN8_WIDTH {8} \
    CONFIG.C_PROBE_IN9_WIDTH {8} \
    CONFIG.C_PROBE_IN10_WIDTH {12} \
    CONFIG.C_PROBE_IN11_WIDTH {16} \
    CONFIG.C_PROBE_OUT0_WIDTH {1} \
    CONFIG.C_PROBE_OUT1_WIDTH {8} \
    CONFIG.C_PROBE_OUT2_WIDTH {4} \
    CONFIG.C_PROBE_OUT3_WIDTH {2} \
    CONFIG.C_PROBE_OUT4_WIDTH {4} \
    CONFIG.C_PROBE_OUT5_WIDTH {1} \
    CONFIG.C_PROBE_OUT6_WIDTH {1} \
    CONFIG.C_PROBE_OUT7_WIDTH {1} \
    CONFIG.C_PROBE_OUT8_WIDTH {16} \
    CONFIG.C_PROBE_OUT8_INIT_VAL {0xA55A} \
] [get_ips vio_0]
generate_target all [get_ips vio_0]

# Create IP: ILA (16 probes, 1024 samples)
create_ip -name ila -vendor xilinx.com -library ip -module_name ila_0
set_property -dict [list \
    CONFIG.C_NUM_OF_PROBES {16} \
    CONFIG.C_DATA_DEPTH {1024} \
    CONFIG.C_PROBE0_WIDTH {1} \
    CONFIG.C_PROBE1_WIDTH {1} \
    CONFIG.C_PROBE2_WIDTH {1} \
    CONFIG.C_PROBE3_WIDTH {1} \
    CONFIG.C_PROBE4_WIDTH {8} \
    CONFIG.C_PROBE5_WIDTH {4} \
    CONFIG.C_PROBE6_WIDTH {2} \
    CONFIG.C_PROBE7_WIDTH {4} \
    CONFIG.C_PROBE8_WIDTH {2} \
    CONFIG.C_PROBE9_WIDTH {1} \
    CONFIG.C_PROBE10_WIDTH {1} \
    CONFIG.C_PROBE11_WIDTH {8} \
    CONFIG.C_PROBE12_WIDTH {4} \
    CONFIG.C_PROBE13_WIDTH {12} \
    CONFIG.C_PROBE14_WIDTH {1} \
    CONFIG.C_PROBE15_WIDTH {16} \
] [get_ips ila_0]
generate_target all [get_ips ila_0]

# Add Simulation Testbenches
set sim_files [list \
    "$repo_root/verification/unit/tb_recovery_domain.sv" \
    "$repo_root/verification/unit/tb_axi_bus.sv" \
    "$repo_root/verification/unit/tb_fault_fifo.sv" \
    "$repo_root/verification/integration/tb_soc_integration.sv" \
    "$repo_root/verification/integration/tb_pynq_board.sv" \
    "$repo_root/verification/integration/tb_expanded_verification.sv" \
    "$repo_root/verification/integration/tb_vivado_demo.sv" \
    "$repo_root/vivado/waveforms/vivado_complete_demo.wcfg" \
]
add_files -norecurse -fileset sim_1 $sim_files

set_property top pynq_board_top [get_filesets sources_1]
set_property top tb_recovery_domain [get_filesets sim_1]
set_property include_dirs [list "$repo_root/rtl/packages"] [get_filesets sources_1]
set_property include_dirs [list "$repo_root/rtl/packages"] [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "Vivado project created successfully at: $proj_dir/$proj_name.xpr"
close_project

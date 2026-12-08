# Standalone Synthesis & Static Timing Evaluation for Integrated 3-Domain SoC
# Target: xc7z020clg400-1 (evaluation target, 50 MHz / 20.0 ns clock)
read_verilog -sv V:/rtl/packages/fault_recovery_pkg.sv
read_verilog V:/third_party/riscv_core/picorv32.v
read_verilog -sv {
    V:/rtl/bus/axi4lite_master_bridge.sv
    V:/rtl/bus/axi4lite_interconnect.sv
    V:/rtl/memory/instr_rom.sv
    V:/rtl/memory/data_sram.sv
    V:/rtl/peripherals/axi_uart.sv
    V:/rtl/peripherals/axi_timer.sv
    V:/rtl/peripherals/axi_gpio.sv
    V:/rtl/recovery/timestamp_counter.sv
    V:/rtl/recovery/fault_event_if.sv
    V:/rtl/recovery/fault_event_fifo.sv
    V:/rtl/recovery/fault_event_parser.sv
    V:/rtl/recovery/severity_classifier.sv
    V:/rtl/recovery/policy_lookup_engine.sv
    V:/rtl/recovery/recovery_decision_fsm.sv
    V:/rtl/recovery/reconfig_controller.sv
    V:/rtl/recovery/hw_event_logger.sv
    V:/rtl/recovery/interrupt_gen_unit.sv
    V:/rtl/recovery/recovery_reg_bank.sv
    V:/rtl/subsystems/ev_subsystems_model.sv
    V:/rtl/recovery/recovery_domain_top.sv
    V:/rtl/monitoring/signal_preprocessor.sv
    V:/rtl/monitoring/signal_feature_extractor.sv
    V:/rtl/monitoring/automotive_fault_detector.sv
    V:/rtl/monitoring/monitor_fault_event_if.sv
    V:/rtl/monitoring/monitor_reg_bank.sv
    V:/rtl/monitoring/automotive_monitor_top.sv
    V:/rtl/top/automotive_soc_top.sv
}
add_files -norecurse V:/firmware/build/firmware_sim.mem
set_property file_type {Memory File} [get_files *firmware_sim.mem]

synth_design -top automotive_soc_top -part xc7z020clg400-1 -generic ENABLE_MONITORING=1
create_clock -name clk_50mhz -period 20.000 [get_ports clk_i]

report_utilization -file V:/results/final_integrated/reports/integrated_synth_utilization.rpt
report_utilization -hierarchical -file V:/results/final_integrated/reports/integrated_synth_utilization_hier.rpt
report_timing_summary -file V:/results/final_integrated/reports/integrated_synth_timing.rpt
puts "INTEGRATED_SYNTH_COMPLETE"

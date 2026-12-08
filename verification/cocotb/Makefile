SIM ?= verilator
TOPLEVEL_LANG ?= verilog
SIM_BUILD ?= /tmp/cocotb_sim_build

VERILOG_SOURCES = \
	../../rtl/packages/fault_recovery_pkg.sv \
	../../rtl/recovery/timestamp_counter.sv \
	../../rtl/recovery/fault_event_if.sv \
	../../rtl/recovery/fault_event_fifo.sv \
	../../rtl/recovery/fault_event_parser.sv \
	../../rtl/recovery/severity_classifier.sv \
	../../rtl/recovery/policy_lookup_engine.sv \
	../../rtl/recovery/recovery_decision_fsm.sv \
	../../rtl/recovery/reconfig_controller.sv \
	../../rtl/recovery/hw_event_logger.sv \
	../../rtl/recovery/interrupt_gen_unit.sv \
	../../rtl/recovery/recovery_reg_bank.sv \
	../../rtl/subsystems/ev_subsystems_model.sv \
	../../rtl/recovery/recovery_domain_top.sv

TOPLEVEL = recovery_domain_top
COCOTB_TEST_MODULES = test_recovery_cocotb
EXTRA_ARGS += -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-TIMESCALEMOD -I../../rtl/packages

include $(shell cocotb-config --makefiles)/Makefile.sim

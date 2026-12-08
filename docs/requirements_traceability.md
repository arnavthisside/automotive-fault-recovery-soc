# Requirements Traceability Matrix

| Req ID | Requirement | Architecture Module | Verification Test |
|---|---|---|---|
| REQ-01 | Standardized packed fault event structure & valid/ready handshake | `fault_recovery_pkg.sv`, `fault_event_if.sv` | `tb_fault_event_if.sv` |
| REQ-02 | Configurable fault event FIFO with overflow & critical bypass | `fault_event_fifo.sv` | `tb_fault_fifo.sv` |
| REQ-03 | Event validation (ID, subsys, channel, severity, repeated/persistent) | `fault_event_parser.sv` | `tb_event_parser.sv` |
| REQ-04 | 4-level severity classification (INFO, WARNING, MAJOR, CRITICAL) | `severity_classifier.sv` | `tb_severity_policy.sv` |
| REQ-05 | Configurable policy lookup with atomic shadow commit & crit lock | `policy_lookup_engine.sv`, `recovery_reg_bank.sv` | `tb_severity_policy.sv`, `tb_soc_integration.sv` |
| REQ-06 | Deterministic hardware Recovery Decision FSM with bounded timeout | `recovery_decision_fsm.sv` | `tb_recovery_fsm.sv` |
| REQ-07 | Channel isolation, break-before-make redundancy switch, derating, mode control | `reconfig_controller.sv` | `tb_reconfig_ctrl.sv` |
| REQ-08 | Synthesizable EV subsystem models (Motor, Sensor, Battery, Comm) | `ev_subsystems_model.sv` | `tb_soc_integration.sv` |
| REQ-09 | Hardware circular event logger (64 entries, sticky overflow, IRQ) | `hw_event_logger.sv` | `tb_event_logger.sv` |
| REQ-10 | RV32I RISC-V CPU + AXI4-Lite interconnect + ROM/SRAM/UART/Timer/GPIO | `picorv32.v`, `axi4lite_master_bridge.sv`, `axi4lite_interconnect.sv` | `tb_axi_bus.sv`, `tb_soc_integration.sv` |
| REQ-11 | Firmware-independent hardware recovery when CPU stalled or IRQ masked | `recovery_domain_top.sv` | `tb_soc_integration.sv` (Tests 21, 22) |
| REQ-12 | Bare-metal C firmware with UART CLI & interrupt handler | `firmware/src/*.c`, `firmware/drivers/*.c` | `tb_soc_integration.sv` (Test 30) |
| REQ-13 | HW vs SW (polling & IRQ) recovery latency benchmarking | `scripts/run_benchmarks.py` | `results/benchmarks/*.csv` |
| REQ-14 | Synthesizable RTL linting & Yosys generic synthesis | `synthesis/yosys/synth.ys` | `make lint`, `make synth` |
| REQ-15 | Interactive FastAPI dashboard connected to Verilator simulation | `dashboard/backend/`, `dashboard/frontend/` | `dashboard/tests/` |

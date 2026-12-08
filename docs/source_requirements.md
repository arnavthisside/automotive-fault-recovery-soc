# Source Requirements Extracted from Phase-1 Presentation

**Source Document:** `COE ppt phase 1.pptx` (Slides 1–15)
**Institution:** RV College of Engineering (RVCE), Dept. of EEE, Centre of Excellence in e-Mobility (CoE-EM)
**Collaboration:** RVCE × Greaves Electric Mobility
**Guide:** Dr. Suresh C

## 1. Problem Statement (Slide 8)
- Automotive EV subsystems (motor drives, sensors, battery management, communication) require fast, deterministic, and configurable fault recovery.
- Software-only recovery introduces unacceptable latency and jitter for time-critical faults.
- Fixed recovery mechanisms cannot adapt to diverse fault types, severities, and operating modes.
- Need a modular, ASIC-oriented SystemVerilog architecture validated via FPGA prototyping, with a RISC-V processor for supervisory control.

## 2. Objectives (Slide 9)
1. Design an ASIC-oriented automotive fault recovery architecture using SystemVerilog.
2. Develop a hardware-based recovery decision engine for different fault events.
3. Implement configurable recovery actions: channel isolation, redundancy switching, and system derating.
4. Integrate a RISC-V processor for supervisory control and configuration management.
5. Evaluate recovery latency, timing performance, and FPGA resource utilization.

## 3. Primary Architecture Specification (Slide 11)
The system is partitioned into two interconnected domains:
1. **RISC-V Control Domain (Programmable Supervisory Layer):**
   - RV32I RISC-V CPU
   - Instruction ROM & Data SRAM
   - AXI4-Lite Bus / Interconnect
   - Peripherals: UART (Logging/Debug), Timer, GPIO (Fault Injection)
   - Connected to Recovery Domain via Memory-Mapped Registers and Interrupts.
2. **Recovery Hardware Domain (Deterministic Recovery Layer):**
   - Fault Event Interface (Register Interface, UART/GPIO, Event Validation)
   - Event Parser & Fault Registers (Decode Event, Store Fault Info, Update Status Registers)
   - Severity / Policy Evaluation (Severity Classification, Configurable Policy Lookup, Determine Recovery Strategy)
   - Recovery Decision Engine FSM (Fault Type Analysis, Select Recovery Action, Generate Control Commands)
   - Reconfiguration Controller (Channel Isolation, Redundancy Switching, Operating Mode Control, Configuration Update)
   - Configuration Registers (Recovery Policies, Thresholds, Operating Modes)
   - Recovery Status & Event Logger (Current System Mode, Recovery Action Taken, Event Log with Timestamp/Status, Interrupt Generation)
3. **Reconfigurable EV Subsystems:**
   - Motor Drive (Primary / Redundant)
   - Sensor Interfaces
   - Battery Management
   - Communication Interfaces

## 4. Expected Outcomes (Slide 12)
- Modular SystemVerilog-based automotive fault recovery architecture.
- RISC-V integrated SoC capable of supervising recovery operations.
- Fault-injection based verification framework.
- Quantitative evaluation of recovery latency, operating frequency, and FPGA resource utilization.
- Reusable ASIC-oriented architecture.

## 5. Additional Engineering Enhancements (Beyond Phase-1 Slides)
The following enhancements are explicitly documented as engineering additions to fulfill the Master Development Prompt:
- Atomic shadow-register policy commit mechanism to prevent mid-recovery policy tearing.
- Independent critical-fault escalation path bypassing FIFO backpressure.
- Synthesizable circular hardware event logger with sticky overflow and sequence numbers.
- Hardware vs. Software (polling and interrupt-driven) recovery latency benchmarking on the same RV32I core.
- Interactive FastAPI + Web dashboard bridged to live Verilator RTL simulation.

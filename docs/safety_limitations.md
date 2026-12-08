# Safety Limitations & ASIC-Oriented Design Considerations

## 1. Educational Prototype Disclaimer
This system is an **educational laboratory proof-of-concept** developed at RV College of Engineering (CoE-EM) in collaboration with Greaves Electric Mobility. It is **NOT**:
- ISO 26262 certified or ASIL-A/B/C/D compliant.
- Validated for production automotive operation.
- Suitable for controlling real traction inverters, high-voltage batteries, or vehicle actuators.
- A replacement for hardware analog protection (e.g., gate-driver desaturation, hardware BMS OV/UV comparators, pyrofuses).

## 2. Dynamic Reconfiguration Clarification
The implemented reconfiguration controller performs **runtime logical reconfiguration** using synchronous SystemVerilog multiplexers, channel enable/isolation registers, break-before-make switching, digital derating outputs, and an operating-mode FSM. It does **not** perform FPGA bitstream-level Dynamic Partial Reconfiguration (DPR / Xilinx DFX).

## 3. ASIC-Oriented Design Considerations
- **Technology-Independent RTL:** Core RTL uses pure synthesizable SystemVerilog without vendor-specific FPGA primitives (no Xilinx BUFG/BRAM/DSP macros in core logic).
- **Clock & Reset Strategy:** Single-clock synchronous design (`50 MHz` nominal) with explicit synchronous/asynchronous reset separation and zero inferred latches (verified with Verilator `-Wall`).
- **Memory Abstraction:** `instr_rom.sv` and `data_sram.sv` use clean single-port synchronous arrays that map cleanly to FPGA BRAM or ASIC SRAM macros.
- **Timing-Critical Paths:** Critical-fault fast path bypasses the FIFO and policy lookup to assert `safe_state_o` in 6 cycles.
- **Future ASIC Hardening:** Future tape-out work would require ECC/parity on SRAM & Event Logger, clock-gating cells, scan-chain DFT insertion, TMR/lockstep on the FSM, and a hardware watchdog timer.

// =============================================================================
// File: fault_event_parser.sv
// Description: Validates incoming fault_event_t packets (fault ID, subsystem ID,
//              channel ID, severity) and detects repeated/persistent faults.
// =============================================================================
module fault_event_parser
    import fault_recovery_pkg::*;
(
    input  fault_event_t event_i,
    input  logic [7:0]   last_fault_id_i [NUM_SUBSYSTEMS],
    input  logic [NUM_SUBSYSTEMS-1:0] subsys_fault_active_i,

    output logic         is_valid_o,
    output logic         is_repeated_o,
    output logic         is_persistent_o,
    output logic [7:0]   fault_id_o,
    output logic [3:0]   subsys_id_o,
    output logic [1:0]   severity_o,
    output logic [3:0]   channel_id_o,
    output logic [31:0]  timestamp_o
);

    logic fid_ok;
    logic subsys_ok;
    logic ch_ok;
    logic sev_ok;
    logic [3:0] exp_subsys;

    always_comb begin
        fid_ok     = is_valid_fault_id(event_i.fault_id);
        exp_subsys = expected_subsys_for_fault(event_i.fault_id);
        subsys_ok  = (event_i.subsys_id < NUM_SUBSYSTEMS[3:0]) &&
                     (event_i.subsys_id == exp_subsys);
        ch_ok      = (event_i.channel_id < CHANNELS_PER_SUBSYS[3:0]);
        sev_ok     = 1'b1; // All 2-bit severity encodings (0..3) are defined

        is_valid_o   = event_i.valid && fid_ok && subsys_ok && ch_ok && sev_ok;
        fault_id_o   = event_i.fault_id;
        subsys_id_o  = event_i.subsys_id;
        severity_o   = event_i.severity;
        channel_id_o = event_i.channel_id;
        timestamp_o  = event_i.timestamp;

        if (is_valid_o && (event_i.subsys_id < NUM_SUBSYSTEMS[3:0])) begin
            is_persistent_o = subsys_fault_active_i[event_i.subsys_id[1:0]];
            is_repeated_o   = is_persistent_o &&
                              (last_fault_id_i[event_i.subsys_id[1:0]] == event_i.fault_id);
        end else begin
            is_persistent_o = 1'b0;
            is_repeated_o   = 1'b0;
        end
    end

endmodule

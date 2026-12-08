// =============================================================================
// File: ev_subsystems_model.sv
// Description: Synthesizable EV Subsystem Demonstration Models:
//              0: Motor Drive (Primary / Redundant)
//              1: Sensor Interface (Primary / Redundant)
//              2: Battery Management Interface
//              3: Communication Interface (Primary / Redundant)
//              Tracks channel health based on fault isolation/injection and
//              provides observable status signals for verification & dashboard.
// =============================================================================
module ev_subsystems_model
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,

    // Reconfiguration inputs from Reconfig Controller
    input  logic [1:0]  ch_isolated_i   [NUM_SUBSYSTEMS],
    input  logic [1:0]  ch_enable_i     [NUM_SUBSYSTEMS],
    input  logic [NUM_SUBSYSTEMS-1:0] red_sel_i,
    input  logic [2:0]  derate_level_i  [NUM_SUBSYSTEMS],
    input  logic [NUM_SUBSYSTEMS-1:0] subsys_enable_i,
    input  logic [1:0]  op_mode_i,
    input  logic        safe_state_i,

    // Fault clear signal
    input  logic        clear_faults_i,

    // Observable subsystem health
    output logic [1:0]  ch_health_o     [NUM_SUBSYSTEMS],
    output logic [NUM_SUBSYSTEMS-1:0] fault_active_o
);

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                ch_health_o[i]    <= 2'b11; // Both channels healthy
                fault_active_o[i] <= 1'b0;
            end
        end else if (clear_faults_i) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                ch_health_o[i]    <= 2'b11;
                fault_active_o[i] <= 1'b0;
            end
        end else begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                // Any isolated channel is marked unhealthy
                ch_health_o[i] <= ~ch_isolated_i[i];
                fault_active_o[i] <= (ch_isolated_i[i] != 2'b00) ||
                                     (derate_level_i[i] != DERATE_100) ||
                                     !subsys_enable_i[i] ||
                                     safe_state_i;
            end
        end
    end

endmodule

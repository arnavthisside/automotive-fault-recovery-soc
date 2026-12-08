// =============================================================================
// File: reconfig_safety_props.sv
// Description: Formal verification wrapper (SymbiYosys) for Reconfiguration
//              Controller safety invariants.
// =============================================================================
module reconfig_safety_props
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        req_i,
    input  logic [7:0]  action_mask_i,
    input  logic [3:0]  subsys_id_i,
    input  logic [3:0]  channel_id_i,
    input  logic [2:0]  target_derate_i,
    input  logic [1:0]  target_mode_i,
    input  logic        latch_crit_i,
    input  logic        clear_req_i,
    input  logic [3:0]  clear_subsys_mask_i,
    input  logic [15:0] clear_auth_key_i,
    input  logic [1:0]  ch_health_i [NUM_SUBSYSTEMS]
);

    logic        ack;
    logic [1:0]  ch_isolated [NUM_SUBSYSTEMS];
    logic [1:0]  ch_enable   [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] red_sel;
    logic [2:0]  derate_level [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] subsys_enable;
    logic [1:0]  op_mode, prev_mode;
    logic        safe_state, crit_latched;

    reconfig_controller dut (
        .clk_i(clk_i), .rst_ni(rst_ni),
        .req_i(req_i), .action_mask_i(action_mask_i),
        .subsys_id_i(subsys_id_i), .channel_id_i(channel_id_i),
        .target_derate_i(target_derate_i), .target_mode_i(target_mode_i),
        .latch_crit_i(latch_crit_i), .ack_o(ack),
        .clear_req_i(clear_req_i), .clear_subsys_mask_i(clear_subsys_mask_i),
        .clear_auth_key_i(clear_auth_key_i),
        .ch_health_i(ch_health_i),
        .ch_isolated_o(ch_isolated), .ch_enable_o(ch_enable),
        .red_sel_o(red_sel), .derate_level_o(derate_level),
        .subsys_enable_o(subsys_enable), .op_mode_o(op_mode),
        .prev_mode_o(prev_mode), .safe_state_o(safe_state),
        .crit_latched_o(crit_latched)
    );

    logic past_valid;
    initial past_valid = 1'b0;
    always @(posedge clk_i) past_valid <= 1'b1;

    // Assume reset active on cycle 0
    always @(posedge clk_i) begin
        if (!past_valid) assume (!rst_ni);
    end

    // Formal Safety Invariants
    always @(posedge clk_i) begin
        if (rst_ni) begin
            // 1. Mutually exclusive primary and redundant channel enables
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                assert (ch_enable[i] != 2'b11);
            end

            // 2. Safe state implies all subsystems & channels disabled
            if (safe_state) begin
                assert (subsys_enable == 4'b0000);
                for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                    assert (ch_enable[i] == 2'b00);
                end
            end

            // 3. Critical latch prevents return to NORMAL without auth key 0xA55A
            if (past_valid && $past(rst_ni) && $past(crit_latched) &&
                !($past(clear_req_i) && ($past(clear_auth_key_i) == CRIT_CLEAR_AUTH_KEY))) begin
                assert (crit_latched == 1'b1);
                assert (op_mode == MODE_SAFE_SHUTDOWN);
            end
        end
    end

endmodule

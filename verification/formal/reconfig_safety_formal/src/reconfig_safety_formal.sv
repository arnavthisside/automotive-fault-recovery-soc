// =============================================================================
// File: reconfig_safety_formal.sv
// Description: Self-contained formal verification wrapper for Reconfiguration
//              Controller safety invariants (compatible with Yosys + SBY + Z3).
// =============================================================================
module reconfig_safety_formal (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        req_i,
    input  logic [7:0]  action_mask_i,
    input  logic [1:0]  subsys_id_i,
    input  logic        channel_id_i,
    input  logic [2:0]  target_derate_i,
    input  logic [1:0]  target_mode_i,
    input  logic        latch_crit_i,
    input  logic        clear_req_i,
    input  logic [15:0] clear_auth_key_i,
    input  logic [7:0]  ch_health_packed_i
);
    localparam logic [1:0] MODE_NORMAL = 2'd0;
    localparam logic [1:0] MODE_SAFE_SHUTDOWN = 2'd3;
    localparam logic [15:0] AUTH_KEY = 16'hA55A;

    logic [7:0] ch_isolated, ch_enable;
    logic [3:0] red_sel, subsys_enable;
    logic [1:0] op_mode;
    logic       safe_state, crit_latched, req_d;
    logic [3:0] bbm_pending, target_red;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            ch_isolated   <= 8'd0;
            ch_enable     <= 8'b01_01_01_01;
            red_sel       <= 4'd0;
            subsys_enable <= 4'b1111;
            bbm_pending   <= 4'd0;
            target_red    <= 4'd0;
            op_mode       <= MODE_NORMAL;
            safe_state    <= 1'b0;
            crit_latched  <= 1'b0;
            req_d         <= 1'b0;
        end else begin
            req_d <= req_i;
            for (int i = 0; i < 4; i++) begin
                if (bbm_pending[i]) begin
                    bbm_pending[i] <= 1'b0;
                    red_sel[i]     <= target_red[i];
                    if (subsys_enable[i] && !safe_state) begin
                        ch_enable[i*2 +: 2] <= target_red[i] ? 2'b10 : 2'b01;
                    end
                end
            end

            if (req_i && !req_d) begin
                if (action_mask_i[1]) begin
                    ch_isolated[subsys_id_i*2 + channel_id_i] <= 1'b1;
                    ch_enable[subsys_id_i*2 + channel_id_i]   <= 1'b0;
                end
                if (action_mask_i[2]) begin
                    if (ch_health_packed_i[subsys_id_i*2 + (~channel_id_i)] &&
                        !ch_isolated[subsys_id_i*2 + (~channel_id_i)]) begin
                        ch_enable[subsys_id_i*2 +: 2] <= 2'b00;
                        bbm_pending[subsys_id_i]      <= 1'b1;
                        target_red[subsys_id_i]       <= ~channel_id_i;
                    end
                end
                if (action_mask_i[5]) begin
                    subsys_enable[subsys_id_i]    <= 1'b0;
                    ch_enable[subsys_id_i*2 +: 2] <= 2'b00;
                end
                if (action_mask_i[4]) begin
                    if (!crit_latched || (target_mode_i == MODE_SAFE_SHUTDOWN)) begin
                        if (target_mode_i >= op_mode) op_mode <= target_mode_i;
                    end
                end
                if (action_mask_i[6] || latch_crit_i) begin
                    safe_state    <= 1'b1;
                    crit_latched  <= 1'b1;
                    op_mode       <= MODE_SAFE_SHUTDOWN;
                    subsys_enable <= 4'b0000;
                    ch_enable     <= 8'd0;
                end
            end else if (clear_req_i) begin
                if (!crit_latched || (clear_auth_key_i == AUTH_KEY)) begin
                    crit_latched  <= 1'b0;
                    safe_state    <= 1'b0;
                    op_mode       <= MODE_NORMAL;
                    ch_isolated   <= 8'd0;
                    red_sel       <= 4'd0;
                    ch_enable     <= 8'b01_01_01_01;
                    subsys_enable <= 4'b1111;
                end
            end
        end
    end

    logic past_valid;
    initial past_valid = 1'b0;
    always @(posedge clk_i) past_valid <= 1'b1;
    always @(posedge clk_i) if (!past_valid) assume (!rst_ni);

    always @(posedge clk_i) begin
        if (rst_ni) begin
            // 1. Mutually exclusive channel enables (never 2'b11)
            for (int i = 0; i < 4; i++) begin
                assert (ch_enable[i*2 +: 2] != 2'b11);
            end
            // 2. Safe state disables all subsystems & channels
            if (safe_state) begin
                assert (subsys_enable == 4'b0000);
                assert (ch_enable == 8'd0);
            end
            // 3. Critical latch cannot clear without auth key 0xA55A
            if (past_valid && $past(rst_ni) && $past(crit_latched) &&
                !($past(clear_req_i) && !$past(req_i && !req_d) && ($past(clear_auth_key_i) == AUTH_KEY))) begin
                assert (crit_latched == 1'b1);
                assert (op_mode == MODE_SAFE_SHUTDOWN);
            end

            // 4. Cover properties (prove non-vacuity: key states are reachable)
            cover (safe_state && crit_latched);
            cover (red_sel[0] == 1'b1);
            cover (ch_isolated[1:0] == 2'b01);
        end
    end
endmodule

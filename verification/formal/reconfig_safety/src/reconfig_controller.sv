// =============================================================================
// File: reconfig_controller.sv
// Description: Runtime logical Dynamic Reconfiguration Controller.
//              Implements Channel Isolation, Break-Before-Make Redundancy
//              Switching, Derating Control, and Operating Mode Management.
//              Note: Logical hardware reconfiguration, NOT FPGA bitstream DPR.
// =============================================================================
module reconfig_controller
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,

    // Command from Recovery Decision FSM
    input  logic        req_i,
    input  logic [7:0]  action_mask_i,
    input  logic [3:0]  subsys_id_i,
    input  logic [3:0]  channel_id_i,
    input  logic [2:0]  target_derate_i,
    input  logic [1:0]  target_mode_i,
    input  logic        latch_crit_i,
    output logic        ack_o,

    // Fault clearance interface (from MMIO register bank)
    input  logic        clear_req_i,
    input  logic [3:0]  clear_subsys_mask_i,
    input  logic [15:0] clear_auth_key_i,

    // Subsystem health input
    input  logic [1:0]  ch_health_i [NUM_SUBSYSTEMS],

    // Outputs to EV Subsystems & Status Registers
    output logic [1:0]  ch_isolated_o [NUM_SUBSYSTEMS],
    output logic [1:0]  ch_enable_o   [NUM_SUBSYSTEMS],
    output logic [NUM_SUBSYSTEMS-1:0] red_sel_o,
    output logic [2:0]  derate_level_o [NUM_SUBSYSTEMS],
    output logic [NUM_SUBSYSTEMS-1:0] subsys_enable_o,
    output logic [1:0]  op_mode_o,
    output logic [1:0]  prev_mode_o,
    output logic        safe_state_o,
    output logic        crit_latched_o
);

    // Break-before-make state per subsystem
    logic [NUM_SUBSYSTEMS-1:0] bbm_pending_q;
    logic [NUM_SUBSYSTEMS-1:0] target_red_q;
    logic                      req_d;

    // Operating mode legality & critical latch
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                ch_isolated_o[i]  <= 2'b00;
                ch_enable_o[i]    <= 2'b01; // Primary enabled by default
                red_sel_o[i]      <= 1'b0;  // Primary selected
                derate_level_o[i] <= DERATE_100;
                subsys_enable_o[i]<= 1'b1;
                bbm_pending_q[i]  <= 1'b0;
                target_red_q[i]   <= 1'b0;
            end
            op_mode_o      <= MODE_NORMAL;
            prev_mode_o    <= MODE_NORMAL;
            safe_state_o   <= 1'b0;
            crit_latched_o <= 1'b0;
            ack_o          <= 1'b0;
            req_d          <= 1'b0;
        end else begin
            req_d <= req_i;
            ack_o <= 1'b0;

            // Complete break-before-make on the next cycle
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                if (bbm_pending_q[i]) begin
                    bbm_pending_q[i] <= 1'b0;
                    red_sel_o[i]     <= target_red_q[i];
                    if (subsys_enable_o[i] && !safe_state_o) begin
                        ch_enable_o[i] <= target_red_q[i] ? 2'b10 : 2'b01;
                    end
                    ack_o <= 1'b1;
                end
            end

            // Execute recovery command on rising edge of req_i
            if (req_i && !req_d) begin
                logic [1:0] sid;
                logic       cid;
                sid = subsys_id_i[1:0];
                cid = channel_id_i[0];

                // 1. Channel Isolation
                if (action_mask_i[1]) begin // ACT_ISOLATE_CHANNEL
                    ch_isolated_o[sid][cid] <= 1'b1;
                    ch_enable_o[sid][cid]   <= 1'b0;
                end

                // 2. Redundancy Switching (Break-Before-Make)
                if (action_mask_i[2]) begin // ACT_SWITCH_REDUNDANT
                    logic alt_ch;
                    alt_ch = ~cid;
                    if (ch_health_i[sid][alt_ch] && !ch_isolated_o[sid][alt_ch]) begin
                        // Break both first
                        ch_enable_o[sid]   <= 2'b00;
                        bbm_pending_q[sid] <= 1'b1;
                        target_red_q[sid]  <= alt_ch;
                    end else begin
                        ack_o <= 1'b1;
                    end
                end else begin
                    ack_o <= 1'b1;
                end

                // 3. Derating
                if (action_mask_i[3]) begin // ACT_APPLY_DERATING
                    derate_level_o[sid] <= target_derate_i;
                end

                // 4. Subsystem Disable
                if (action_mask_i[5]) begin // ACT_DISABLE_SUBSYSTEM
                    subsys_enable_o[sid] <= 1'b0;
                    ch_enable_o[sid]     <= 2'b00;
                end

                // 5. Operating Mode Change (only escalate/degrade, never auto-return to NORMAL if crit latched)
                if (action_mask_i[4]) begin // ACT_CHANGE_MODE
                    if (!crit_latched_o || (target_mode_i == MODE_SAFE_SHUTDOWN)) begin
                        if (target_mode_i >= op_mode_o) begin
                            prev_mode_o <= op_mode_o;
                            op_mode_o   <= target_mode_i;
                        end
                    end
                end

                // 6. Safe-State Assertion
                if (action_mask_i[6] || latch_crit_i) begin // ACT_ASSERT_SAFE_STATE
                    safe_state_o   <= 1'b1;
                    crit_latched_o <= 1'b1;
                    prev_mode_o    <= op_mode_o;
                    op_mode_o      <= MODE_SAFE_SHUTDOWN;
                    for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                        subsys_enable_o[i] <= 1'b0;
                        ch_enable_o[i]     <= 2'b00;
                        derate_level_o[i]  <= DERATE_0;
                    end
                end
            end else if (clear_req_i) begin
                // Authorized Fault Clearance
                // Critical latched fault requires CRIT_CLEAR_AUTH_KEY (0xA55A)
                if (!crit_latched_o || (clear_auth_key_i == CRIT_CLEAR_AUTH_KEY)) begin
                    crit_latched_o <= 1'b0;
                    safe_state_o   <= 1'b0;
                    prev_mode_o    <= op_mode_o;
                    op_mode_o      <= MODE_NORMAL;
                    for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                        if (clear_subsys_mask_i[i] || crit_latched_o) begin
                            ch_isolated_o[i]   <= 2'b00;
                            red_sel_o[i]       <= 1'b0;
                            ch_enable_o[i]     <= 2'b01;
                            derate_level_o[i]  <= DERATE_100;
                            subsys_enable_o[i] <= 1'b1;
                        end
                    end
                end
            end
        end
    end

endmodule

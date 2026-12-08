// =============================================================================
// File: recovery_decision_fsm.sv
// Description: Deterministic hardware Recovery Decision Engine FSM.
//              Executes independently of RISC-V CPU state. Supports critical
//              fault preemption, channel health checks, bounded timeout, and
//              escalation.
// =============================================================================
module recovery_decision_fsm
    import fault_recovery_pkg::*;
(
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         recovery_en_i,
    input  logic         sw_reset_i,
    input  logic [31:0]  timeout_cycles_i,

    // FIFO & Critical Bypass inputs
    input  logic         fifo_valid_i,
    output logic         fifo_ready_o,
    input  fault_event_t fifo_event_i,

    input  logic         crit_bypass_valid_i,
    output logic         crit_bypass_ack_o,
    input  fault_event_t crit_bypass_event_i,

    // Fast critical pulse (even while processing lower-priority event)
    input  logic         crit_fast_pulse_i,

    // Parser / Classifier / Policy interfaces
    output fault_event_t active_event_o,
    input  logic         event_is_valid_i,
    input  logic [1:0]   eff_severity_i,
    input  logic         is_critical_i,
    input  policy_entry_t policy_i,

    // Channel health from subsystems
    input  logic [1:0]   ch_health_i [NUM_SUBSYSTEMS],
    input  logic [NUM_SUBSYSTEMS-1:0] red_sel_i,
    input  logic [1:0]   op_mode_i,

    // Reconfiguration Controller command interface
    output logic         reconfig_req_o,
    output logic [7:0]   reconfig_action_o,
    output logic [3:0]   reconfig_subsys_o,
    output logic [3:0]   reconfig_channel_o,
    output logic [2:0]   reconfig_derate_o,
    output logic [1:0]   reconfig_mode_o,
    output logic         reconfig_latch_crit_o,
    input  logic         reconfig_ack_i,

    // Event Logger write interface
    output logic         log_wr_en_o,
    output event_log_entry_t log_entry_o,

    // Status & Interrupt outputs
    output logic         busy_o,
    output logic [3:0]   fsm_state_o,
    output logic [7:0]   last_action_o,
    output logic [2:0]   last_derate_o,
    output logic [3:0]   last_status_o,
    output logic [15:0]  last_latency_o,
    output logic [15:0]  max_latency_o,
    output logic         irq_fault_rx_o,
    output logic         irq_rec_done_o,
    output logic         irq_crit_fault_o
);

    recovery_fsm_state_e state_q, state_d;
    fault_event_t        evt_q;
    policy_entry_t       pol_q;
    logic [7:0]          eff_action_q;
    logic [2:0]          eff_derate_q;
    logic [1:0]          eff_mode_q;
    logic [1:0]          prev_mode_q;
    logic [3:0]          rec_status_q;
    logic [31:0]         timeout_cnt_q;
    logic [15:0]         lat_cnt_q;
    logic [15:0]         seq_num_q;
    logic                need_red_switch;
    logic                red_available;
    logic                target_ch;

    assign fsm_state_o    = state_q;
    assign busy_o         = (state_q != FSM_IDLE);
    assign active_event_o = evt_q;

    // Check if redundant channel is healthy for the affected subsystem
    always_comb begin
        target_ch = evt_q.channel_id[0];
        // The alternate channel is ~target_ch
        if (evt_q.subsys_id < NUM_SUBSYSTEMS[3:0]) begin
            red_available = ch_health_i[evt_q.subsys_id[1:0]][~target_ch];
        end else begin
            red_available = 1'b0;
        end
        need_red_switch = pol_q.action_mask[2]; // ACT_SWITCH_REDUNDANT
    end

    // Next-state logic
    always_comb begin
        state_d           = state_q;
        fifo_ready_o      = 1'b0;
        crit_bypass_ack_o = 1'b0;
        reconfig_req_o    = 1'b0;
        log_wr_en_o       = 1'b0;
        irq_fault_rx_o    = 1'b0;
        irq_rec_done_o    = 1'b0;
        irq_crit_fault_o  = 1'b0;

        case (state_q)
            FSM_IDLE: begin
                if (recovery_en_i) begin
                    if (crit_bypass_valid_i) begin
                        crit_bypass_ack_o = 1'b1;
                        state_d           = FSM_CAPTURE_EVENT;
                    end else if (fifo_valid_i) begin
                        fifo_ready_o = 1'b1;
                        state_d      = FSM_CAPTURE_EVENT;
                    end
                end
            end

            FSM_CAPTURE_EVENT: begin
                irq_fault_rx_o = 1'b1;
                state_d        = FSM_VALIDATE_EVENT;
            end

            FSM_VALIDATE_EVENT: begin
                if (!event_is_valid_i) begin
                    state_d = FSM_LOG_EVENT;
                end else begin
                    state_d = FSM_CLASSIFY_FAULT;
                end
            end

            FSM_CLASSIFY_FAULT: begin
                if (is_critical_i) begin
                    state_d = FSM_SAFE_STATE;
                end else begin
                    state_d = FSM_LOOKUP_POLICY;
                end
            end

            FSM_LOOKUP_POLICY: begin
                state_d = FSM_CHECK_CHANNEL_HEALTH;
            end

            FSM_CHECK_CHANNEL_HEALTH: begin
                if (need_red_switch && !red_available && pol_q.escalate_if_no_red) begin
                    state_d = FSM_ESCALATE;
                end else begin
                    state_d = FSM_SELECT_ACTION;
                end
            end

            FSM_SELECT_ACTION: begin
                state_d = FSM_EXECUTE_RECOVERY;
            end

            FSM_EXECUTE_RECOVERY: begin
                reconfig_req_o = 1'b1;
                state_d        = FSM_VERIFY_RECOVERY;
            end

            FSM_VERIFY_RECOVERY: begin
                if (reconfig_ack_i) begin
                    state_d = FSM_LOG_EVENT;
                end else if (timeout_cnt_q >= timeout_cycles_i) begin
                    state_d = FSM_ESCALATE;
                end
            end

            FSM_ESCALATE: begin
                reconfig_req_o = 1'b1;
                state_d        = FSM_VERIFY_RECOVERY;
                if (reconfig_ack_i) begin
                    state_d = FSM_LOG_EVENT;
                end
            end

            FSM_SAFE_STATE: begin
                reconfig_req_o   = 1'b1;
                irq_crit_fault_o = 1'b1;
                if (reconfig_ack_i) begin
                    state_d = FSM_LOG_EVENT;
                end
            end

            FSM_LOG_EVENT: begin
                log_wr_en_o = 1'b1;
                state_d     = FSM_COMPLETE;
            end

            FSM_COMPLETE: begin
                irq_rec_done_o = 1'b1;
                state_d        = FSM_IDLE;
            end

            default: state_d = FSM_IDLE;
        endcase

        // Critical bypass preemption if currently handling non-critical event
        if (crit_bypass_valid_i && (state_q != FSM_IDLE) &&
            (state_q != FSM_SAFE_STATE) && (state_q != FSM_LOG_EVENT) &&
            (state_q != FSM_COMPLETE) && !is_critical_i) begin
            crit_bypass_ack_o = 1'b1;
            state_d           = FSM_CAPTURE_EVENT;
        end
    end

    // Sequential datapath
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_q         <= FSM_IDLE;
            evt_q           <= '0;
            pol_q           <= '0;
            eff_action_q    <= 8'h0;
            eff_derate_q    <= 3'd0;
            eff_mode_q      <= 2'd0;
            prev_mode_q     <= 2'd0;
            rec_status_q    <= REC_STS_OK;
            timeout_cnt_q   <= 32'd0;
            lat_cnt_q       <= 16'd0;
            seq_num_q       <= 16'd1;
            last_action_o   <= 8'h0;
            last_derate_o   <= 3'd0;
            last_status_o   <= 4'h0;
            last_latency_o  <= 16'd0;
            max_latency_o   <= 16'd0;
        end else if (sw_reset_i) begin
            state_q         <= FSM_IDLE;
            evt_q           <= '0;
            timeout_cnt_q   <= 32'd0;
            lat_cnt_q       <= 16'd0;
        end else begin
            state_q <= state_d;

            // Latency counter increments while active
            if (state_q != FSM_IDLE && state_q != FSM_COMPLETE) begin
                lat_cnt_q <= lat_cnt_q + 16'd1;
            end

            case (state_q)
                FSM_IDLE: begin
                    lat_cnt_q     <= 16'd0;
                    timeout_cnt_q <= 32'd0;
                    if (recovery_en_i) begin
                        if (crit_bypass_valid_i) begin
                            evt_q       <= crit_bypass_event_i;
                            prev_mode_q <= op_mode_i;
                            lat_cnt_q   <= 16'd1;
                        end else if (fifo_valid_i) begin
                            evt_q       <= fifo_event_i;
                            prev_mode_q <= op_mode_i;
                            lat_cnt_q   <= 16'd1;
                        end
                    end
                end

                FSM_CAPTURE_EVENT: begin
                    timeout_cnt_q <= 32'd0;
                end

                FSM_VALIDATE_EVENT: begin
                    if (!event_is_valid_i) begin
                        eff_action_q <= ACT_LOG_EVENT;
                        eff_derate_q <= DERATE_100;
                        eff_mode_q   <= op_mode_i;
                        rec_status_q <= REC_STS_INVALID_EVENT;
                    end
                end

                FSM_CLASSIFY_FAULT: begin
                    if (is_critical_i) begin
                        pol_q        <= policy_entry_t'(DEFAULT_POLICY_CRITICAL);
                        eff_action_q <= DEFAULT_POLICY_CRITICAL[7:0];
                        eff_derate_q <= DERATE_0;
                        eff_mode_q   <= MODE_SAFE_SHUTDOWN;
                        rec_status_q <= REC_STS_SAFE_STATE;
                    end
                end

                FSM_LOOKUP_POLICY: begin
                    pol_q <= policy_i;
                end

                FSM_CHECK_CHANNEL_HEALTH: begin
                    if (need_red_switch && !red_available && pol_q.escalate_if_no_red) begin
                        eff_action_q <= ACT_LOG_EVENT | ACT_ISOLATE_CHANNEL |
                                        ACT_APPLY_DERATING | ACT_CHANGE_MODE | ACT_DISABLE_SUBSYSTEM;
                        eff_derate_q <= DERATE_0;
                        eff_mode_q   <= MODE_LIMP_HOME;
                        rec_status_q <= REC_STS_NO_REDUNDANT;
                    end
                end

                FSM_SELECT_ACTION: begin
                    eff_action_q <= pol_q.action_mask;
                    eff_derate_q <= pol_q.target_derate;
                    eff_mode_q   <= pol_q.target_mode;
                    if (pol_q.action_mask[2]) begin
                        rec_status_q <= REC_STS_RED_SWITCHED;
                    end else if (pol_q.action_mask[3]) begin
                        rec_status_q <= REC_STS_DERATED;
                    end else begin
                        rec_status_q <= REC_STS_OK;
                    end
                end

                FSM_VERIFY_RECOVERY: begin
                    timeout_cnt_q <= timeout_cnt_q + 32'd1;
                    if (!reconfig_ack_i && (timeout_cnt_q >= timeout_cycles_i)) begin
                        eff_action_q <= ACT_LOG_EVENT | ACT_DISABLE_SUBSYSTEM |
                                        ACT_CHANGE_MODE | ACT_ASSERT_SAFE_STATE;
                        eff_derate_q <= DERATE_0;
                        eff_mode_q   <= MODE_SAFE_SHUTDOWN;
                        rec_status_q <= REC_STS_TIMEOUT;
                    end
                end

                FSM_LOG_EVENT: begin
                    last_action_o  <= eff_action_q;
                    last_derate_o  <= eff_derate_q;
                    last_status_o  <= rec_status_q;
                    last_latency_o <= lat_cnt_q;
                    if (lat_cnt_q > max_latency_o) begin
                        max_latency_o <= lat_cnt_q;
                    end
                    seq_num_q <= seq_num_q + 16'd1;
                end

                default: ;
            endcase

            // Handle preemption event capture
            if (crit_bypass_valid_i && (state_q != FSM_IDLE) &&
                (state_q != FSM_SAFE_STATE) && (state_q != FSM_LOG_EVENT) &&
                (state_q != FSM_COMPLETE) && !is_critical_i) begin
                evt_q       <= crit_bypass_event_i;
                prev_mode_q <= op_mode_i;
                lat_cnt_q   <= 16'd1;
            end
        end
    end

    // Reconfiguration command outputs
    assign reconfig_action_o     = eff_action_q;
    assign reconfig_subsys_o     = evt_q.subsys_id;
    assign reconfig_channel_o    = evt_q.channel_id;
    assign reconfig_derate_o     = eff_derate_q;
    assign reconfig_mode_o       = eff_mode_q;
    assign reconfig_latch_crit_o = (state_q == FSM_SAFE_STATE) || is_critical_i;

    // Event log record assembly
    always_comb begin
        log_entry_o.seq_num        = seq_num_q;
        log_entry_o.fault_id       = evt_q.fault_id;
        log_entry_o.subsys_id      = evt_q.subsys_id;
        log_entry_o.severity       = evt_q.severity;
        log_entry_o.channel_id     = evt_q.channel_id[1:0];
        log_entry_o.timestamp      = evt_q.timestamp;
        log_entry_o.action_mask    = eff_action_q;
        log_entry_o.prev_mode      = prev_mode_q;
        log_entry_o.new_mode       = op_mode_i;
        log_entry_o.rec_status     = rec_status_q;
        log_entry_o.latency_cycles = lat_cnt_q;
    end

endmodule

// =============================================================================
// File: recovery_reg_bank.sv
// Description: AXI4-Lite slave register bank for Recovery Controller (0x4000_0000),
//              Policy Table (0x4000_1000) with atomic shadow commit, and
//              Event Logger (0x4000_2000).
// =============================================================================
module recovery_reg_bank
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,

    // AXI4-Lite Slave Interface (16-bit local offset within 0x4000_0000..0x4000_2FFF)
    input  logic [15:0] s_axi_awaddr_i,
    input  logic        s_axi_awvalid_i,
    output logic        s_axi_awready_o,
    input  logic [31:0] s_axi_wdata_i,
    input  logic [3:0]  s_axi_wstrb_i,
    input  logic        s_axi_wvalid_i,
    output logic        s_axi_wready_o,
    output logic [1:0]  s_axi_bresp_o,
    output logic        s_axi_bvalid_o,
    input  logic        s_axi_bready_i,

    input  logic [15:0] s_axi_araddr_i,
    input  logic        s_axi_arvalid_i,
    output logic        s_axi_arready_o,
    output logic [31:0] s_axi_rdata_o,
    output logic [1:0]  s_axi_rresp_o,
    output logic        s_axi_rvalid_o,
    input  logic        s_axi_rready_i,

    // Control outputs
    output logic        recovery_en_o,
    output logic        sw_reset_o,
    output logic        sw_bench_mode_o,
    output logic [31:0] timeout_cycles_o,
    output logic [3:0]  int_enable_o,
    output logic [3:0]  int_clear_w1c_o,
    output logic [31:0] sw_reconfig_out_o,

    // SW Fault Injection pulse
    output logic        sw_fault_valid_o,
    output logic [7:0]  sw_fault_id_o,
    output logic [3:0]  sw_fault_subsys_o,
    output logic [1:0]  sw_fault_sev_o,
    output logic [3:0]  sw_fault_ch_o,

    // Fault Clearance pulse
    output logic        clear_req_o,
    output logic [3:0]  clear_subsys_mask_o,
    output logic [15:0] clear_auth_key_o,

    // Committed Policy outputs
    output logic [31:0] sev_policy_o [4],
    input  logic [7:0]  lookup_fault_id_i,
    output logic [31:0] fault_ovr_policy_o,
    output logic        fault_ovr_en_o,

    // Event Logger interface
    output logic        log_en_o,
    output logic        log_clear_o,
    output logic        log_overwrite_o,
    output logic [5:0]  log_rd_index_o,
    input  logic [31:0] log_rd_w0_i,
    input  logic [31:0] log_rd_w1_i,
    input  logic [31:0] log_rd_w2_i,
    input  logic [7:0]  log_count_i,
    input  logic        log_empty_i,
    input  logic        log_full_i,
    input  logic        log_ovf_sticky_i,
    input  logic [15:0] log_total_events_i,

    // Live Status inputs
    input  logic        fsm_busy_i,
    input  logic [3:0]  fsm_state_i,
    input  logic        safe_state_i,
    input  logic        crit_latched_i,
    input  logic [NUM_SUBSYSTEMS-1:0] fault_active_i,
    input  logic [1:0]  op_mode_i,
    input  logic [1:0]  prev_mode_i,
    input  fault_event_t active_event_i,
    input  logic [7:0]  last_action_i,
    input  logic [2:0]  last_derate_i,
    input  logic [3:0]  last_status_i,
    input  logic [1:0]  ch_health_i   [NUM_SUBSYSTEMS],
    input  logic [1:0]  ch_isolated_i [NUM_SUBSYSTEMS],
    input  logic [NUM_SUBSYSTEMS-1:0] red_sel_i,
    input  logic [2:0]  derate_level_i[NUM_SUBSYSTEMS],
    input  logic [3:0]  int_status_i,
    input  logic        fifo_empty_i,
    input  logic        fifo_full_i,
    input  logic        fifo_ovf_sticky_i,
    input  logic [4:0]  fifo_count_i,
    input  logic [7:0]  fifo_dropped_i,
    input  logic [15:0] last_latency_i,
    input  logic [15:0] max_latency_i,
    input  logic [63:0] timestamp_i
);

    localparam logic [1:0] AXI_OKAY   = 2'b00;
    localparam logic [1:0] AXI_SLVERR = 2'b10;

    // Control registers
    logic [31:0] global_ctrl_q;
    logic [31:0] timeout_q;
    logic [3:0]  int_enable_q;
    logic [31:0] sw_reconfig_q;
    logic [2:0]  log_ctrl_q;
    logic [5:0]  log_rd_idx_q;

    // Shadow & committed policy registers
    logic [31:0] shadow_sev_pol_q [4];
    logic [31:0] commit_sev_pol_q [4];
    logic [31:0] shadow_ovr_pol_q [64];
    logic [31:0] commit_ovr_pol_q [64];
    logic        shadow_dirty_q;

    assign recovery_en_o     = global_ctrl_q[0];
    assign sw_bench_mode_o   = global_ctrl_q[3];
    assign timeout_cycles_o  = timeout_q;
    assign int_enable_o      = int_enable_q;
    assign sw_reconfig_out_o = sw_reconfig_q;
    assign log_en_o          = log_ctrl_q[0];
    assign log_overwrite_o   = log_ctrl_q[2];
    assign log_rd_index_o    = log_rd_idx_q;

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            sev_policy_o[i] = commit_sev_pol_q[i];
        end
        if (lookup_fault_id_i < 8'd64) begin
            fault_ovr_policy_o = commit_ovr_pol_q[lookup_fault_id_i[5:0]];
            fault_ovr_en_o     = commit_ovr_pol_q[lookup_fault_id_i[5:0]][31];
        end else begin
            fault_ovr_policy_o = 32'd0;
            fault_ovr_en_o     = 1'b0;
        end
    end

    // AXI4-Lite Write Channel
    logic        aw_hs, w_hs;
    logic [15:0] wr_addr;
    logic [31:0] wr_data;
    logic [3:0]  wr_strb;
    logic        wr_en;

    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign wr_en           = s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o;
    assign wr_addr         = s_axi_awaddr_i;
    assign wr_data         = s_axi_wdata_i;
    assign wr_strb         = s_axi_wstrb_i;

    function automatic logic [31:0] apply_wstrb(
        input logic [31:0] old_val,
        input logic [31:0] new_val,
        input logic [3:0]  strb
    );
        logic [31:0] res;
        res = old_val;
        if (strb[0]) res[7:0]   = new_val[7:0];
        if (strb[1]) res[15:8]  = new_val[15:8];
        if (strb[2]) res[23:16] = new_val[23:16];
        if (strb[3]) res[31:24] = new_val[31:24];
        return res;
    endfunction

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            s_axi_bvalid_o      <= 1'b0;
            s_axi_bresp_o       <= AXI_OKAY;
            global_ctrl_q       <= 32'h0000_0001;
            timeout_q           <= DEFAULT_TIMEOUT_CYC;
            int_enable_q        <= 4'hF;
            sw_reconfig_q       <= 32'd0;
            log_ctrl_q          <= 3'b001; // log_en = 1
            log_rd_idx_q        <= 6'd0;
            sw_reset_o          <= 1'b0;
            int_clear_w1c_o     <= 4'd0;
            sw_fault_valid_o    <= 1'b0;
            sw_fault_id_o       <= 8'd0;
            sw_fault_subsys_o   <= 4'd0;
            sw_fault_sev_o      <= 2'd0;
            sw_fault_ch_o       <= 4'd0;
            clear_req_o         <= 1'b0;
            clear_subsys_mask_o <= 4'd0;
            clear_auth_key_o    <= 16'd0;
            log_clear_o         <= 1'b0;
            shadow_dirty_q      <= 1'b0;

            shadow_sev_pol_q[0] <= DEFAULT_POLICY_INFO;
            shadow_sev_pol_q[1] <= DEFAULT_POLICY_WARNING;
            shadow_sev_pol_q[2] <= DEFAULT_POLICY_MAJOR;
            shadow_sev_pol_q[3] <= DEFAULT_POLICY_CRITICAL;
            commit_sev_pol_q[0] <= DEFAULT_POLICY_INFO;
            commit_sev_pol_q[1] <= DEFAULT_POLICY_WARNING;
            commit_sev_pol_q[2] <= DEFAULT_POLICY_MAJOR;
            commit_sev_pol_q[3] <= DEFAULT_POLICY_CRITICAL;

            for (int i = 0; i < 64; i++) begin
                shadow_ovr_pol_q[i] <= 32'd0;
                commit_ovr_pol_q[i] <= 32'd0;
            end
            // Default overrides from recovery_policies.yaml
            shadow_ovr_pol_q[6'h21] <= 32'h8000_1219; // FLT_BAT_UNDERVOLT
            commit_ovr_pol_q[6'h21] <= 32'h8000_1219;
            shadow_ovr_pol_q[6'h24] <= 32'h8000_3339; // FLT_BAT_COMM_FAIL
            commit_ovr_pol_q[6'h24] <= 32'h8000_3339;
        end else begin
            // Self-clearing pulses
            sw_reset_o       <= 1'b0;
            int_clear_w1c_o  <= 4'd0;
            sw_fault_valid_o <= 1'b0;
            clear_req_o      <= 1'b0;
            log_clear_o      <= 1'b0;

            if (s_axi_bvalid_o && s_axi_bready_i) begin
                s_axi_bvalid_o <= 1'b0;
            end

            if (wr_en) begin
                s_axi_bvalid_o <= 1'b1;
                s_axi_bresp_o  <= AXI_OKAY;

                case (wr_addr[15:12])
                    4'h0: begin // RECOVERY_CTRL (0x4000_0000)
                        case (wr_addr[7:0])
                            8'h08: begin
                                global_ctrl_q <= apply_wstrb(global_ctrl_q, wr_data, wr_strb);
                                if (wr_strb[0] && wr_data[1]) sw_reset_o <= 1'b1;
                            end
                            8'h2C: timeout_q <= apply_wstrb(timeout_q, wr_data, wr_strb);
                            8'h30: begin // FAULT_INJECT
                                if (wr_data[31]) begin
                                    sw_fault_valid_o  <= 1'b1;
                                    sw_fault_id_o     <= wr_data[7:0];
                                    sw_fault_subsys_o <= wr_data[11:8];
                                    sw_fault_sev_o    <= wr_data[13:12];
                                    sw_fault_ch_o     <= wr_data[17:14];
                                end
                            end
                            8'h34: begin // FAULT_CLEAR
                                if (wr_data[0]) begin
                                    clear_req_o         <= 1'b1;
                                    clear_subsys_mask_o <= wr_data[4:1];
                                    clear_auth_key_o    <= wr_data[31:16];
                                end
                            end
                            8'h38: if (wr_strb[0]) int_enable_q    <= wr_data[3:0];
                            8'h3C: if (wr_strb[0]) int_clear_w1c_o <= wr_data[3:0];
                            8'h50: begin // POLICY_COMMIT
                                if (wr_strb[0] && wr_data[0]) begin
                                    for (int i = 0; i < 3; i++) begin
                                        commit_sev_pol_q[i] <= shadow_sev_pol_q[i];
                                    end
                                    for (int i = 0; i < 64; i++) begin
                                        commit_ovr_pol_q[i] <= shadow_ovr_pol_q[i];
                                    end
                                    shadow_dirty_q <= 1'b0;
                                end
                            end
                            8'h54: sw_reconfig_q <= apply_wstrb(sw_reconfig_q, wr_data, wr_strb);
                            default: s_axi_bresp_o <= AXI_SLVERR;
                        endcase
                    end

                    4'h1: begin // POLICY_TABLE (0x4000_1000)
                        if (wr_addr[11:0] <= 12'h008) begin
                            shadow_sev_pol_q[wr_addr[3:2]] <= apply_wstrb(shadow_sev_pol_q[wr_addr[3:2]], wr_data, wr_strb);
                            shadow_dirty_q <= 1'b1;
                        end else if (wr_addr[11:0] >= 12'h040 && wr_addr[11:0] < 12'h140) begin
                            logic [5:0] idx;
                            idx = wr_addr[7:2] - 6'd16;
                            shadow_ovr_pol_q[idx] <= apply_wstrb(shadow_ovr_pol_q[idx], wr_data, wr_strb);
                            shadow_dirty_q <= 1'b1;
                        end else begin
                            s_axi_bresp_o <= AXI_SLVERR;
                        end
                    end

                    4'h2: begin // EVENT_LOGGER (0x4000_2000)
                        case (wr_addr[7:0])
                            8'h00: begin
                                if (wr_strb[0]) begin
                                    log_ctrl_q[0] <= wr_data[0];
                                    log_ctrl_q[2] <= wr_data[2];
                                    if (wr_data[1]) log_clear_o <= 1'b1;
                                end
                            end
                            8'h08: if (wr_strb[0]) log_rd_idx_q <= wr_data[5:0];
                            default: s_axi_bresp_o <= AXI_SLVERR;
                        endcase
                    end

                    default: s_axi_bresp_o <= AXI_SLVERR;
                endcase
            end
        end
    end

    // AXI4-Lite Read Channel
    assign s_axi_arready_o = !s_axi_rvalid_o;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            s_axi_rvalid_o <= 1'b0;
            s_axi_rdata_o  <= 32'd0;
            s_axi_rresp_o  <= AXI_OKAY;
        end else begin
            if (s_axi_rvalid_o && s_axi_rready_i) begin
                s_axi_rvalid_o <= 1'b0;
            end

            if (s_axi_arvalid_i && s_axi_arready_o) begin
                s_axi_rvalid_o <= 1'b1;
                s_axi_rresp_o  <= AXI_OKAY;
                s_axi_rdata_o  <= 32'd0;

                case (s_axi_araddr_i[15:12])
                    4'h0: begin // RECOVERY_CTRL
                        case (s_axi_araddr_i[7:0])
                            8'h00: s_axi_rdata_o <= 32'h4156_4652; // "AVFR"
                            8'h04: s_axi_rdata_o <= 32'h0001_0000;
                            8'h08: s_axi_rdata_o <= global_ctrl_q;
                            8'h0C: s_axi_rdata_o <= {24'd0, fsm_state_i, |fault_active_i, crit_latched_i, safe_state_i, fsm_busy_i};
                            8'h10: s_axi_rdata_o <= {28'd0, prev_mode_i, op_mode_i};
                            8'h14: s_axi_rdata_o <= {active_event_i.valid, 13'd0, active_event_i.channel_id, active_event_i.severity, active_event_i.subsys_id, active_event_i.fault_id};
                            8'h18: s_axi_rdata_o <= {16'd0, last_status_i, 1'b0, last_derate_i, last_action_i};
                            8'h1C: s_axi_rdata_o <= {24'd0, ch_health_i[3], ch_health_i[2], ch_health_i[1], ch_health_i[0]};
                            8'h20: s_axi_rdata_o <= {24'd0, ch_isolated_i[3], ch_isolated_i[2], ch_isolated_i[1], ch_isolated_i[0]};
                            8'h24: s_axi_rdata_o <= {28'd0, red_sel_i};
                            8'h28: s_axi_rdata_o <= {16'd0, 1'b0, derate_level_i[3], 1'b0, derate_level_i[2], 1'b0, derate_level_i[1], 1'b0, derate_level_i[0]};
                            8'h2C: s_axi_rdata_o <= timeout_q;
                            8'h38: s_axi_rdata_o <= {28'd0, int_enable_q};
                            8'h3C: s_axi_rdata_o <= {28'd0, int_status_i};
                            8'h40: s_axi_rdata_o <= {16'd0, fifo_dropped_i, fifo_count_i, fifo_ovf_sticky_i, fifo_full_i, fifo_empty_i};
                            8'h44: s_axi_rdata_o <= {max_latency_i, last_latency_i};
                            8'h48: s_axi_rdata_o <= timestamp_i[31:0];
                            8'h4C: s_axi_rdata_o <= timestamp_i[63:32];
                            8'h50: s_axi_rdata_o <= {30'd0, shadow_dirty_q, 1'b0};
                            8'h54: s_axi_rdata_o <= sw_reconfig_q;
                            default: s_axi_rresp_o <= AXI_SLVERR;
                        endcase
                    end

                    4'h1: begin // POLICY_TABLE
                        if (s_axi_araddr_i[11:0] <= 12'h00C) begin
                            s_axi_rdata_o <= commit_sev_pol_q[s_axi_araddr_i[3:2]];
                        end else if (s_axi_araddr_i[11:0] >= 12'h040 && s_axi_araddr_i[11:0] < 12'h140) begin
                            logic [5:0] idx;
                            idx = s_axi_araddr_i[7:2] - 6'd16;
                            s_axi_rdata_o <= commit_ovr_pol_q[idx];
                        end else begin
                            s_axi_rresp_o <= AXI_SLVERR;
                        end
                    end

                    4'h2: begin // EVENT_LOGGER
                        case (s_axi_araddr_i[7:0])
                            8'h00: s_axi_rdata_o <= {29'd0, log_ctrl_q};
                            8'h04: s_axi_rdata_o <= {log_total_events_i, 5'd0, log_ovf_sticky_i, log_full_i, log_empty_i, log_count_i};
                            8'h08: s_axi_rdata_o <= {26'd0, log_rd_idx_q};
                            8'h0C: s_axi_rdata_o <= log_rd_w0_i;
                            8'h10: s_axi_rdata_o <= log_rd_w1_i;
                            8'h14: s_axi_rdata_o <= log_rd_w2_i;
                            default: s_axi_rresp_o <= AXI_SLVERR;
                        endcase
                    end

                    default: s_axi_rresp_o <= AXI_SLVERR;
                endcase
            end
        end
    end

endmodule

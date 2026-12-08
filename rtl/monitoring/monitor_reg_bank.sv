// =============================================================================
// File: monitor_reg_bank.sv
// Description: AXI4-Lite slave register bank for Automotive Monitoring Domain
//              mapped at 0x4000_3000 - 0x4000_3FFF.
// =============================================================================
`timescale 1ns/1ps

module monitor_reg_bank (
    input  logic               clk_i,
    input  logic               rst_ni,

    // AXI4-Lite Slave Interface
    input  logic        [11:0] s_axi_awaddr_i,
    input  logic               s_axi_awvalid_i,
    output logic               s_axi_awready_o,
    input  logic        [31:0] s_axi_wdata_i,
    input  logic        [3:0]  s_axi_wstrb_i,
    input  logic               s_axi_wvalid_i,
    output logic               s_axi_wready_o,
    output logic        [1:0]  s_axi_bresp_o,
    output logic               s_axi_bvalid_o,
    input  logic               s_axi_bready_i,

    input  logic        [11:0] s_axi_araddr_i,
    input  logic               s_axi_arvalid_i,
    output logic               s_axi_arready_o,
    output logic        [31:0] s_axi_rdata_o,
    output logic        [1:0]  s_axi_rresp_o,
    output logic               s_axi_rvalid_o,
    input  logic               s_axi_rready_i,

    // Control & Threshold Outputs
    output logic               mon_enable_o,
    output logic               sw_reset_o,
    output logic               clear_detected_o,
    output logic        [15:0] sample_rate_hz_o,
    output logic        [15:0] thresh_v_ov_o,
    output logic        [15:0] thresh_v_uv_o,
    output logic        [15:0] thresh_i_oc_o,
    output logic        [15:0] thresh_speed_o,
    output logic signed [15:0] thresh_temp_o,
    output logic        [31:0] thresh_imbal_ms_o,
    output logic        [7:0]  persist_limit_o,

    // Telemetry Inputs
    input  logic        [6:0]  active_faults_i,
    input  logic        [6:0]  pending_faults_i,
    input  logic               freq_valid_i,
    input  logic               feat_window_valid_i,
    input  logic        [15:0] v_bus_raw_i,
    input  logic        [15:0] v_bus_filt_i,
    input  logic signed [15:0] i_a_filt_i,
    input  logic signed [15:0] i_b_filt_i,
    input  logic signed [15:0] i_c_filt_i,
    input  logic        [15:0] speed_filt_i,
    input  logic signed [15:0] temp_filt_i,
    input  logic        [31:0] i_a_ms_i,
    input  logic        [31:0] i_b_ms_i,
    input  logic        [31:0] i_c_ms_i,
    input  logic        [15:0] i_a_rms_i,
    input  logic        [15:0] i_peak_i,
    input  logic        [15:0] freq_est_hz_i,
    input  logic        [15:0] zc_period_samples_i,
    input  logic        [31:0] imbalance_ms_i,
    input  logic               last_fault_valid_i,
    input  logic        [7:0]  last_fault_id_i,
    input  logic        [3:0]  last_subsys_id_i,
    input  logic        [1:0]  last_severity_i,
    input  logic        [31:0] det_timestamp_i,
    input  logic        [15:0] det_latency_cyc_i,
    input  logic        [15:0] sample_count_i,
    input  logic        [31:0] event_count_i
);

    logic aw_seen_q, w_seen_q;
    logic [11:0] awaddr_q;
    logic [31:0] wdata_q;
    logic bvalid_q, rvalid_q;

    assign s_axi_awready_o = !aw_seen_q && !bvalid_q;
    assign s_axi_wready_o  = !w_seen_q  && !bvalid_q;
    assign s_axi_bresp_o   = 2'b00;
    assign s_axi_bvalid_o  = bvalid_q;
    assign s_axi_arready_o = !rvalid_q;
    assign s_axi_rresp_o   = 2'b00;
    assign s_axi_rvalid_o  = rvalid_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            aw_seen_q         <= 1'b0;
            w_seen_q          <= 1'b0;
            awaddr_q          <= 12'd0;
            wdata_q           <= 32'd0;
            bvalid_q          <= 1'b0;
            rvalid_q          <= 1'b0;
            s_axi_rdata_o     <= 32'd0;
            mon_enable_o      <= 1'b1; // Enabled by default for autonomous operation
            sw_reset_o        <= 1'b0;
            clear_detected_o  <= 1'b0;
            sample_rate_hz_o  <= 16'd1600; // Default 1.6 kSPS synthetic rate (32 samples/50Hz)
            thresh_v_ov_o     <= 16'd600;  // 60.0 V
            thresh_v_uv_o     <= 16'd360;  // 36.0 V
            thresh_i_oc_o     <= 16'd300;  // 30.0 A
            thresh_speed_o    <= 16'd5000; // 5000 RPM
            thresh_temp_o     <= 16'sd85;  // 85 degC
            thresh_imbal_ms_o <= 32'd10000;// (10.0 A)^2 diff
            persist_limit_o   <= 8'd3;
        end else begin
            sw_reset_o       <= 1'b0;
            clear_detected_o <= 1'b0;

            if (s_axi_awvalid_i && s_axi_awready_o) begin
                aw_seen_q <= 1'b1;
                awaddr_q  <= s_axi_awaddr_i;
            end
            if (s_axi_wvalid_i && s_axi_wready_o) begin
                w_seen_q <= 1'b1;
                wdata_q  <= s_axi_wdata_i;
            end

            if ((aw_seen_q || (s_axi_awvalid_i && s_axi_awready_o)) &&
                (w_seen_q  || (s_axi_wvalid_i  && s_axi_wready_o)) && !bvalid_q) begin
                logic [11:0] waddr;
                logic [31:0] wdat;
                waddr = aw_seen_q ? awaddr_q : s_axi_awaddr_i;
                wdat  = w_seen_q  ? wdata_q  : s_axi_wdata_i;
                aw_seen_q <= 1'b0;
                w_seen_q  <= 1'b0;
                bvalid_q  <= 1'b1;

                case (waddr[7:2])
                    6'h00: begin // MON_CTRL
                        mon_enable_o     <= wdat[0];
                        sw_reset_o       <= wdat[1];
                        clear_detected_o <= wdat[2];
                    end
                    6'h0C: begin // MON_THRESH_V
                        thresh_v_ov_o <= wdat[15:0];
                        thresh_v_uv_o <= wdat[31:16];
                    end
                    6'h0D: begin // MON_THRESH_I_SPD
                        thresh_i_oc_o  <= wdat[15:0];
                        thresh_speed_o <= wdat[31:16];
                    end
                    6'h0E: begin // MON_THRESH_TEMP_PERS
                        thresh_temp_o   <= $signed(wdat[15:0]);
                        persist_limit_o <= wdat[23:16];
                    end
                    6'h0F: begin // MON_THRESH_IMBAL
                        thresh_imbal_ms_o <= wdat;
                    end
                    6'h14: begin // MON_SAMPLE_RATE
                        sample_rate_hz_o <= wdat[15:0];
                    end
                    default: ;
                endcase
            end else if (bvalid_q && s_axi_bready_i) begin
                bvalid_q <= 1'b0;
            end

            if (s_axi_arvalid_i && s_axi_arready_o) begin
                rvalid_q <= 1'b1;
                case (s_axi_araddr_i[7:2])
                    6'h00: s_axi_rdata_o <= {31'd0, mon_enable_o};
                    6'h01: s_axi_rdata_o <= {14'd0, feat_window_valid_i, freq_valid_i, 1'b0, pending_faults_i, 1'b0, active_faults_i};
                    6'h02: s_axi_rdata_o <= {v_bus_raw_i, v_bus_filt_i};
                    6'h03: s_axi_rdata_o <= {i_b_filt_i, i_a_filt_i};
                    6'h04: s_axi_rdata_o <= {16'd0, i_c_filt_i};
                    6'h05: s_axi_rdata_o <= {temp_filt_i, speed_filt_i};
                    6'h06: s_axi_rdata_o <= i_a_ms_i;
                    6'h07: s_axi_rdata_o <= i_b_ms_i;
                    6'h08: s_axi_rdata_o <= i_c_ms_i;
                    6'h09: s_axi_rdata_o <= {i_a_rms_i, i_peak_i};
                    6'h0A: s_axi_rdata_o <= {zc_period_samples_i, freq_est_hz_i};
                    6'h0B: s_axi_rdata_o <= imbalance_ms_i;
                    6'h0C: s_axi_rdata_o <= {thresh_v_uv_o, thresh_v_ov_o};
                    6'h0D: s_axi_rdata_o <= {thresh_speed_o, thresh_i_oc_o};
                    6'h0E: s_axi_rdata_o <= {8'd0, persist_limit_o, thresh_temp_o};
                    6'h0F: s_axi_rdata_o <= thresh_imbal_ms_o;
                    6'h10: s_axi_rdata_o <= {last_fault_valid_i, 17'd0, last_severity_i, last_subsys_id_i, last_fault_id_i};
                    6'h11: s_axi_rdata_o <= det_timestamp_i;
                    6'h12: s_axi_rdata_o <= {sample_count_i, det_latency_cyc_i};
                    6'h13: s_axi_rdata_o <= event_count_i;
                    6'h14: s_axi_rdata_o <= {16'd0, sample_rate_hz_o};
                    default: s_axi_rdata_o <= 32'd0;
                endcase
            end else if (rvalid_q && s_axi_rready_i) begin
                rvalid_q <= 1'b0;
            end
        end
    end

endmodule

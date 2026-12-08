// =============================================================================
// File: signal_feature_extractor.sv
// Description: Fixed-point hardware feature extraction over a power-of-two
//              sample window (default 16 samples):
//              - Mean-square three-phase currents (in (0.1 A)^2) + integer RMS
//              - Safe signed absolute peak current & peak bus voltage
//              - Zero-crossing frequency estimator with hysteresis (Phase A)
//              - Windowed phase-current imbalance (max(I_ms) - min(I_ms))
// =============================================================================
`timescale 1ns/1ps

module signal_feature_extractor #(
    parameter int unsigned WIN_LOG2       = 4,     // 16 samples per feature window
    parameter logic signed [15:0] ZC_HYS  = 16'sd5 // +/- 0.5 A hysteresis for zero-crossing
)(
    input  logic               clk_i,
    input  logic               rst_ni,
    input  logic               enable_i,
    input  logic               sw_reset_i,
    input  logic               proc_valid_i,

    input  logic        [15:0] v_bus_filt_i,
    input  logic signed [15:0] i_a_filt_i,
    input  logic signed [15:0] i_b_filt_i,
    input  logic signed [15:0] i_c_filt_i,
    input  logic        [15:0] sample_rate_hz_i,

    // Feature outputs
    output logic               feat_window_valid_o,
    output logic               feat_window_pulse_o,
    output logic        [31:0] i_a_ms_o,
    output logic        [31:0] i_b_ms_o,
    output logic        [31:0] i_c_ms_o,
    output logic        [15:0] i_a_rms_o,
    output logic        [15:0] i_peak_o,
    output logic        [15:0] v_peak_o,
    output logic        [31:0] imbalance_ms_o,
    output logic        [15:0] zc_period_samples_o,
    output logic        [15:0] freq_est_hz_o,
    output logic               freq_valid_o,
    output logic        [15:0] sample_count_o
);

    localparam int unsigned WIN_SIZE = (1 << WIN_LOG2);

    function automatic logic [15:0] abs_s16(input logic signed [15:0] val);
        if (val == 16'sh8000)      abs_s16 = 16'h7FFF; // Saturate most-negative (-32768 -> 32767)
        else if (val < 16'sd0)     abs_s16 = 16'(-val);
        else                       abs_s16 = 16'(val);
    endfunction

    // Window accumulators
    logic [WIN_LOG2-1:0] win_cnt_q;
    logic [35:0]         acc_a_q, acc_b_q, acc_c_q;
    logic [15:0]         win_ipeak_q, win_vpeak_q;

    logic [15:0] abs_a, abs_b, abs_c, cur_max_abc;
    logic [31:0] sq_a, sq_b, sq_c;
    logic [35:0] acc_a_next, acc_b_next, acc_c_next;
    logic [15:0] ipeak_next, vpeak_next;

    always_comb begin
        abs_a = abs_s16(i_a_filt_i);
        abs_b = abs_s16(i_b_filt_i);
        abs_c = abs_s16(i_c_filt_i);

        cur_max_abc = (abs_a >= abs_b) ? abs_a : abs_b;
        if (abs_c > cur_max_abc) cur_max_abc = abs_c;

        sq_a = {16'd0, abs_a} * {16'd0, abs_a};
        sq_b = {16'd0, abs_b} * {16'd0, abs_b};
        sq_c = {16'd0, abs_c} * {16'd0, abs_c};

        acc_a_next = acc_a_q + {4'd0, sq_a};
        acc_b_next = acc_b_q + {4'd0, sq_b};
        acc_c_next = acc_c_q + {4'd0, sq_c};

        ipeak_next = (cur_max_abc > win_ipeak_q) ? cur_max_abc : win_ipeak_q;
        vpeak_next = (v_bus_filt_i > win_vpeak_q) ? v_bus_filt_i : win_vpeak_q;
    end

    // Zero-crossing period tracker
    logic        zc_armed_q;
    logic [1:0]  zc_count_q;
    logic [15:0] zc_sample_cnt_q;

    // Iterative 16-step integer square root for i_a_rms_o (from i_a_ms_o)
    logic        sqrt_busy_q;
    logic [4:0]  sqrt_step_q;
    logic [31:0] sqrt_rad_q;
    logic [15:0] sqrt_root_q;
    logic [31:0] sqrt_rem_q;

    // Iterative 16-step integer divider for freq_est_hz_o = sample_rate_hz_i / zc_period
    logic        div_busy_q;
    logic [4:0]  div_step_q;
    logic [15:0] div_num_q, div_den_q, div_quot_q, div_rem_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            win_cnt_q           <= '0;
            acc_a_q             <= 36'd0;
            acc_b_q             <= 36'd0;
            acc_c_q             <= 36'd0;
            win_ipeak_q         <= 16'd0;
            win_vpeak_q         <= 16'd0;
            feat_window_valid_o <= 1'b0;
            feat_window_pulse_o <= 1'b0;
            i_a_ms_o            <= 32'd0;
            i_b_ms_o            <= 32'd0;
            i_c_ms_o            <= 32'd0;
            i_a_rms_o           <= 16'd0;
            i_peak_o            <= 16'd0;
            v_peak_o            <= 16'd0;
            imbalance_ms_o      <= 32'd0;
            zc_armed_q          <= 1'b0;
            zc_count_q          <= 2'd0;
            zc_sample_cnt_q     <= 16'd0;
            zc_period_samples_o <= 16'd0;
            freq_est_hz_o       <= 16'd0;
            freq_valid_o        <= 1'b0;
            sample_count_o      <= 16'd0;
            sqrt_busy_q         <= 1'b0;
            sqrt_step_q         <= 5'd0;
            sqrt_rad_q          <= 32'd0;
            sqrt_root_q         <= 16'd0;
            sqrt_rem_q          <= 32'd0;
            div_busy_q          <= 1'b0;
            div_step_q          <= 5'd0;
            div_num_q           <= 16'd0;
            div_den_q           <= 16'd1;
            div_quot_q          <= 16'd0;
            div_rem_q           <= 16'd0;
        end else if (sw_reset_i) begin
            win_cnt_q           <= '0;
            acc_a_q             <= 36'd0;
            acc_b_q             <= 36'd0;
            acc_c_q             <= 36'd0;
            win_ipeak_q         <= 16'd0;
            win_vpeak_q         <= 16'd0;
            feat_window_valid_o <= 1'b0;
            feat_window_pulse_o <= 1'b0;
            zc_armed_q          <= 1'b0;
            zc_count_q          <= 2'd0;
            zc_sample_cnt_q     <= 16'd0;
            freq_valid_o        <= 1'b0;
            sample_count_o      <= 16'd0;
            sqrt_busy_q         <= 1'b0;
            div_busy_q          <= 1'b0;
        end else begin
            feat_window_pulse_o <= 1'b0;

            // Background 16-cycle integer sqrt (runs after each window closes)
            if (sqrt_busy_q) begin
                logic [31:0] next_rem;
                logic [31:0] trial;
                next_rem = {sqrt_rem_q[29:0], sqrt_rad_q[31:30]};
                trial    = {14'd0, sqrt_root_q, 2'b01};
                if (next_rem >= trial) begin
                    sqrt_rem_q  <= next_rem - trial;
                    sqrt_root_q <= {sqrt_root_q[14:0], 1'b1};
                end else begin
                    sqrt_rem_q  <= next_rem;
                    sqrt_root_q <= {sqrt_root_q[14:0], 1'b0};
                end
                sqrt_rad_q <= {sqrt_rad_q[29:0], 2'b00};
                if (sqrt_step_q == 5'd15) begin
                    sqrt_busy_q <= 1'b0;
                    i_a_rms_o   <= (next_rem >= trial) ? {sqrt_root_q[14:0], 1'b1} : {sqrt_root_q[14:0], 1'b0};
                end else begin
                    sqrt_step_q <= sqrt_step_q + 5'd1;
                end
            end

            // Background 16-cycle restoring integer divider (runs on zero-crossing)
            if (div_busy_q) begin
                logic [16:0] sub_res;
                logic [15:0] rem_shifted;
                rem_shifted = {div_rem_q[14:0], div_num_q[15]};
                sub_res     = {1'b0, rem_shifted} - {1'b0, div_den_q};
                if (!sub_res[16]) begin
                    div_rem_q  <= sub_res[15:0];
                    div_quot_q <= {div_quot_q[14:0], 1'b1};
                end else begin
                    div_rem_q  <= rem_shifted;
                    div_quot_q <= {div_quot_q[14:0], 1'b0};
                end
                div_num_q <= {div_num_q[14:0], 1'b0};
                if (div_step_q == 5'd15) begin
                    div_busy_q    <= 1'b0;
                    freq_est_hz_o <= (!sub_res[16]) ? {div_quot_q[14:0], 1'b1} : {div_quot_q[14:0], 1'b0};
                    freq_valid_o  <= 1'b1;
                end else begin
                    div_step_q <= div_step_q + 5'd1;
                end
            end

            // Sample processing
            if (enable_i && proc_valid_i) begin
                sample_count_o <= sample_count_o + 16'd1;

                // 1. Windowed Mean-Square, Peak & Phase Imbalance
                if (win_cnt_q == WIN_LOG2'(WIN_SIZE - 1)) begin
                    logic [31:0] ms_a, ms_b, ms_c, ms_max, ms_min;
                    ms_a = acc_a_next[35:WIN_LOG2];
                    ms_b = acc_b_next[35:WIN_LOG2];
                    ms_c = acc_c_next[35:WIN_LOG2];

                    ms_max = (ms_a >= ms_b) ? ms_a : ms_b;
                    if (ms_c > ms_max) ms_max = ms_c;
                    ms_min = (ms_a <= ms_b) ? ms_a : ms_b;
                    if (ms_c < ms_min) ms_min = ms_c;

                    i_a_ms_o            <= ms_a;
                    i_b_ms_o            <= ms_b;
                    i_c_ms_o            <= ms_c;
                    i_peak_o            <= ipeak_next;
                    v_peak_o            <= vpeak_next;
                    imbalance_ms_o      <= (ms_max >= 32'd100) ? (ms_max - ms_min) : 32'd0;
                    feat_window_valid_o <= 1'b1;
                    feat_window_pulse_o <= 1'b1;

                    // Trigger integer sqrt for i_a_rms_o
                    sqrt_busy_q <= 1'b1;
                    sqrt_step_q <= 5'd0;
                    sqrt_rad_q  <= ms_a;
                    sqrt_root_q <= 16'd0;
                    sqrt_rem_q  <= 32'd0;

                    // Reset window accumulators
                    win_cnt_q   <= '0;
                    acc_a_q     <= 36'd0;
                    acc_b_q     <= 36'd0;
                    acc_c_q     <= 36'd0;
                    win_ipeak_q <= 16'd0;
                    win_vpeak_q <= 16'd0;
                end else begin
                    win_cnt_q   <= win_cnt_q + {{(WIN_LOG2-1){1'b0}}, 1'b1};
                    acc_a_q     <= acc_a_next;
                    acc_b_q     <= acc_b_next;
                    acc_c_q     <= acc_c_next;
                    win_ipeak_q <= ipeak_next;
                    win_vpeak_q <= vpeak_next;
                end

                // 2. Hysteresis Zero-Crossing Frequency Estimator (Phase A)
                zc_sample_cnt_q <= zc_sample_cnt_q + 16'd1;
                if (i_a_filt_i <= -ZC_HYS) begin
                    zc_armed_q <= 1'b1;
                end else if (zc_armed_q && (i_a_filt_i >= ZC_HYS)) begin
                    zc_armed_q      <= 1'b0;
                    zc_sample_cnt_q <= 16'd1;
                    if (zc_count_q < 2'd2) begin
                        zc_count_q <= zc_count_q + 2'd1;
                    end
                    if (zc_count_q >= 2'd1 && zc_sample_cnt_q != 16'd0) begin
                        zc_period_samples_o <= zc_sample_cnt_q;
                        // Launch divider: sample_rate_hz_i / zc_sample_cnt_q
                        div_busy_q <= 1'b1;
                        div_step_q <= 5'd0;
                        div_num_q  <= sample_rate_hz_i;
                        div_den_q  <= zc_sample_cnt_q;
                        div_quot_q <= 16'd0;
                        div_rem_q  <= 16'd0;
                    end
                end
            end
        end
    end

endmodule

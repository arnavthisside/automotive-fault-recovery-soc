// =============================================================================
// File: automotive_fault_detector.sv
// Description: Threshold & rule-based hardware fault detector for 7 automotive
//              conditions. Uses raw bypass (0-sample persistence) for CRITICAL
//              overvoltage/overcurrent, configurable persistence for non-critical
//              faults, hysteresis + edge-triggered pending queue with strict
//              critical priority and ready/valid backpressure handling.
// =============================================================================
`timescale 1ns/1ps

module automotive_fault_detector
    import fault_recovery_pkg::*;
(
    input  logic               clk_i,
    input  logic               rst_ni,
    input  logic               enable_i,
    input  logic               sw_reset_i,
    input  logic               clear_detected_i,
    input  logic        [31:0] timestamp_lo_i,

    // Preprocessed & feature inputs
    input  logic               proc_valid_i,
    input  logic               feat_window_pulse_i,
    input  logic        [15:0] v_bus_raw_i,
    input  logic        [15:0] v_bus_filt_i,
    input  logic signed [15:0] i_a_raw_i,
    input  logic signed [15:0] i_b_raw_i,
    input  logic signed [15:0] i_c_raw_i,
    input  logic        [15:0] speed_filt_i,
    input  logic signed [15:0] temp_filt_i,
    input  logic        [3:0]  sensor_status_i,
    input  logic        [31:0] imbalance_ms_i,

    // Configurable thresholds
    input  logic        [15:0] thresh_v_ov_i,
    input  logic        [15:0] thresh_v_uv_i,
    input  logic        [15:0] thresh_i_oc_i,
    input  logic        [15:0] thresh_speed_i,
    input  logic signed [15:0] thresh_temp_i,
    input  logic        [31:0] thresh_imbal_ms_i,
    input  logic        [7:0]  persist_limit_i,

    // Fault event output (ready/valid to monitor_fault_event_if)
    output logic               fault_valid_o,
    input  logic               fault_ready_i,
    output logic        [7:0]  fault_id_o,
    output logic        [3:0]  subsys_id_o,
    output logic        [1:0]  severity_o,
    output logic        [3:0]  channel_id_o,
    output logic        [13:0] event_info_o,

    // Telemetry / diagnostics
    output logic        [6:0]  active_faults_o,
    output logic        [6:0]  pending_faults_o,
    output logic               last_fault_valid_o,
    output logic        [7:0]  last_fault_id_o,
    output logic        [3:0]  last_subsys_id_o,
    output logic        [1:0]  last_severity_o,
    output logic        [31:0] det_timestamp_o,
    output logic        [15:0] det_latency_cyc_o,
    output logic        [31:0] event_count_o
);

    // Fault indices:
    // 0: BAT_OVERVOLT   (CRITICAL, raw)
    // 1: MTR_OVERCURRENT(CRITICAL, raw)
    // 2: SNS_ABNORMAL   (MAJOR, persist)
    // 3: BAT_UNDERVOLT  (MAJOR, persist)
    // 4: MTR_OVERSPEED  (MAJOR, persist)
    // 5: MTR_PHASE_IMBAL(MAJOR, feature window)
    // 6: MTR_OVERTEMP   (WARNING, persist)

    function automatic logic [15:0] abs_s16(input logic signed [15:0] val);
        if (val == 16'sh8000)      abs_s16 = 16'h7FFF;
        else if (val < 16'sd0)     abs_s16 = 16'(-val);
        else                       abs_s16 = 16'(val);
    endfunction

    logic [15:0] raw_i_max;
    always_comb begin
        logic [15:0] aa, ab, ac;
        aa = abs_s16(i_a_raw_i);
        ab = abs_s16(i_b_raw_i);
        ac = abs_s16(i_c_raw_i);
        raw_i_max = (aa >= ab) ? aa : ab;
        if (ac > raw_i_max) raw_i_max = ac;
    end

    // Raw / filtered condition checks
    logic cond_ov, cond_oc, cond_sns, cond_uv, cond_spd, cond_imbal, cond_tmp;
    assign cond_ov    = (v_bus_raw_i >= thresh_v_ov_i);
    assign cond_oc    = (raw_i_max   >= thresh_i_oc_i);
    assign cond_sns   = (sensor_status_i != 4'b1111);
    assign cond_uv    = (v_bus_filt_i <= thresh_v_uv_i);
    assign cond_spd   = (speed_filt_i >= thresh_speed_i);
    assign cond_imbal = (imbalance_ms_i >= thresh_imbal_ms_i);
    assign cond_tmp   = (temp_filt_i >= thresh_temp_i);

    logic [7:0]  pers_cnt_q [5]; // For sns, uv, spd, tmp (idx 0..3 -> faults 2,3,4,6)
    logic [6:0]  active_q, pending_q;
    logic [13:0] info_q [7];
    logic [31:0] onset_ts_q [7];

    assign active_faults_o  = active_q;
    assign pending_faults_o = pending_q;

    // Priority encoder: 0 (OV) & 1 (OC) are CRITICAL, then 2..6
    logic        has_pending;
    logic [2:0]  next_idx;
    always_comb begin
        has_pending = |pending_q;
        next_idx    = 3'd0;
        if      (pending_q[0]) next_idx = 3'd0;
        else if (pending_q[1]) next_idx = 3'd1;
        else if (pending_q[2]) next_idx = 3'd2;
        else if (pending_q[3]) next_idx = 3'd3;
        else if (pending_q[4]) next_idx = 3'd4;
        else if (pending_q[5]) next_idx = 3'd5;
        else if (pending_q[6]) next_idx = 3'd6;
    end

    function automatic void map_fault(
        input  logic [2:0] idx,
        output logic [7:0] fid,
        output logic [3:0] sub,
        output logic [1:0] sev
    );
        case (idx)
            3'd0: begin fid = FLT_BAT_OVERVOLT;    sub = SUBSYS_BATTERY;     sev = SEV_CRITICAL; end
            3'd1: begin fid = FLT_MTR_OVERCURRENT; sub = SUBSYS_MOTOR_DRIVE; sev = SEV_CRITICAL; end
            3'd2: begin fid = FLT_SNS_PRI_FAIL;    sub = SUBSYS_SENSOR;      sev = SEV_MAJOR;    end
            3'd3: begin fid = FLT_BAT_UNDERVOLT;   sub = SUBSYS_BATTERY;     sev = SEV_MAJOR;    end
            3'd4: begin fid = FLT_MTR_OVERSPEED;   sub = SUBSYS_MOTOR_DRIVE; sev = SEV_MAJOR;    end
            3'd5: begin fid = FLT_MTR_PHASE_IMBAL; sub = SUBSYS_MOTOR_DRIVE; sev = SEV_MAJOR;    end
            3'd6: begin fid = FLT_MTR_OVERTEMP;    sub = SUBSYS_MOTOR_DRIVE; sev = SEV_WARNING;  end
            default: begin fid = FLT_NONE;         sub = SUBSYS_INVALID;     sev = SEV_INFO;     end
        endcase
    endfunction

    logic [2:0] out_idx_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            active_q           <= 7'd0;
            pending_q          <= 7'd0;
            fault_valid_o      <= 1'b0;
            fault_id_o         <= 8'd0;
            subsys_id_o        <= 4'd0;
            severity_o         <= 2'd0;
            channel_id_o       <= 4'd0;
            event_info_o       <= 14'd0;
            out_idx_q          <= 3'd0;
            last_fault_valid_o <= 1'b0;
            last_fault_id_o    <= 8'd0;
            last_subsys_id_o   <= 4'd0;
            last_severity_o    <= 2'd0;
            det_timestamp_o    <= 32'd0;
            det_latency_cyc_o  <= 16'd0;
            event_count_o      <= 32'd0;
            for (int k = 0; k < 5; k++) pers_cnt_q[k] <= 8'd0;
            for (int k = 0; k < 7; k++) begin
                info_q[k]     <= 14'd0;
                onset_ts_q[k] <= 32'd0;
            end
        end else if (sw_reset_i) begin
            active_q           <= 7'd0;
            pending_q          <= 7'd0;
            fault_valid_o      <= 1'b0;
            last_fault_valid_o <= 1'b0;
            event_count_o      <= 32'd0;
            for (int k = 0; k < 5; k++) pers_cnt_q[k] <= 8'd0;
        end else begin
            logic [6:0] next_pending;
            logic [6:0] just_detected;
            next_pending  = pending_q;
            just_detected = 7'd0;

            // Handshake completion
            if (fault_valid_o && fault_ready_i) begin
                fault_valid_o <= 1'b0;
            end

            // Allow re-arming active_q when explicitly cleared
            if (clear_detected_i) begin
                active_q <= 7'd0;
                for (int k = 0; k < 5; k++) pers_cnt_q[k] <= 8'd0;
            end

            // Detection evaluation on processed samples
            if (enable_i && proc_valid_i) begin
                // 0. Battery Overvoltage (CRITICAL, raw, 0 persistence)
                if (cond_ov) begin
                    if (!active_q[0]) begin
                        active_q[0]     <= 1'b1;
                        next_pending[0]  = 1'b1;
                        just_detected[0] = 1'b1;
                        info_q[0]       <= v_bus_raw_i[13:0];
                        onset_ts_q[0]   <= timestamp_lo_i;
                    end
                end else if (v_bus_raw_i + 16'd10 < thresh_v_ov_i) begin
                    active_q[0] <= 1'b0;
                end

                // 1. Motor Overcurrent (CRITICAL, raw, 0 persistence)
                if (cond_oc) begin
                    if (!active_q[1]) begin
                        active_q[1]     <= 1'b1;
                        next_pending[1]  = 1'b1;
                        just_detected[1] = 1'b1;
                        info_q[1]       <= raw_i_max[13:0];
                        onset_ts_q[1]   <= timestamp_lo_i;
                    end
                end else if (raw_i_max + 16'd10 < thresh_i_oc_i) begin
                    active_q[1] <= 1'b0;
                end

                // 2. Sensor Abnormality (MAJOR, persistence >= 2 or persist_limit_i)
                if (cond_sns) begin
                    if (!active_q[2]) begin
                        if (pers_cnt_q[0] + 8'd1 >= ((persist_limit_i > 8'd2) ? 8'd2 : persist_limit_i)) begin
                            active_q[2]     <= 1'b1;
                            next_pending[2]  = 1'b1;
                            just_detected[2] = 1'b1;
                            info_q[2]       <= {10'd0, sensor_status_i};
                            onset_ts_q[2]   <= timestamp_lo_i;
                            pers_cnt_q[0]   <= 8'd0;
                        end else begin
                            pers_cnt_q[0] <= pers_cnt_q[0] + 8'd1;
                        end
                    end
                end else begin
                    pers_cnt_q[0] <= 8'd0;
                    active_q[2]   <= 1'b0;
                end

                // 3. Battery Undervoltage (MAJOR, persistence)
                if (cond_uv) begin
                    if (!active_q[3]) begin
                        if (pers_cnt_q[1] + 8'd1 >= persist_limit_i) begin
                            active_q[3]     <= 1'b1;
                            next_pending[3]  = 1'b1;
                            just_detected[3] = 1'b1;
                            info_q[3]       <= v_bus_filt_i[13:0];
                            onset_ts_q[3]   <= timestamp_lo_i;
                            pers_cnt_q[1]   <= 8'd0;
                        end else begin
                            pers_cnt_q[1] <= pers_cnt_q[1] + 8'd1;
                        end
                    end
                end else begin
                    pers_cnt_q[1] <= 8'd0;
                    if (v_bus_filt_i > thresh_v_uv_i + 16'd10) active_q[3] <= 1'b0;
                end

                // 4. Motor Overspeed (MAJOR, persistence)
                if (cond_spd) begin
                    if (!active_q[4]) begin
                        if (pers_cnt_q[2] + 8'd1 >= persist_limit_i) begin
                            active_q[4]     <= 1'b1;
                            next_pending[4]  = 1'b1;
                            just_detected[4] = 1'b1;
                            info_q[4]       <= speed_filt_i[13:0];
                            onset_ts_q[4]   <= timestamp_lo_i;
                            pers_cnt_q[2]   <= 8'd0;
                        end else begin
                            pers_cnt_q[2] <= pers_cnt_q[2] + 8'd1;
                        end
                    end
                end else begin
                    pers_cnt_q[2] <= 8'd0;
                    if (speed_filt_i + 16'd100 < thresh_speed_i) active_q[4] <= 1'b0;
                end

                // 6. Motor Overtemperature (WARNING, persistence)
                if (cond_tmp) begin
                    if (!active_q[6]) begin
                        if (pers_cnt_q[3] + 8'd1 >= persist_limit_i) begin
                            active_q[6]     <= 1'b1;
                            next_pending[6]  = 1'b1;
                            just_detected[6] = 1'b1;
                            info_q[6]       <= temp_filt_i[13:0];
                            onset_ts_q[6]   <= timestamp_lo_i;
                            pers_cnt_q[3]   <= 8'd0;
                        end else begin
                            pers_cnt_q[3] <= pers_cnt_q[3] + 8'd1;
                        end
                    end
                end else begin
                    pers_cnt_q[3] <= 8'd0;
                    if (temp_filt_i + 16'sd3 < thresh_temp_i) active_q[6] <= 1'b0;
                end
            end

            // 5. Phase-Current Imbalance (evaluated on feature window completion)
            if (enable_i && feat_window_pulse_i) begin
                if (cond_imbal) begin
                    if (!active_q[5]) begin
                        active_q[5]     <= 1'b1;
                        next_pending[5]  = 1'b1;
                        just_detected[5] = 1'b1;
                        info_q[5]       <= imbalance_ms_i[13:0];
                        onset_ts_q[5]   <= timestamp_lo_i;
                    end
                end else begin
                    active_q[5] <= 1'b0;
                end
            end

            // Dispatch next highest-priority pending fault when output port is free
            if ((!fault_valid_o || fault_ready_i) && (|next_pending)) begin
                logic [2:0] pick;
                logic [7:0] fid_w;
                logic [3:0] sub_w;
                logic [1:0] sev_w;
                pick = 3'd0;
                if      (next_pending[0]) pick = 3'd0;
                else if (next_pending[1]) pick = 3'd1;
                else if (next_pending[2]) pick = 3'd2;
                else if (next_pending[3]) pick = 3'd3;
                else if (next_pending[4]) pick = 3'd4;
                else if (next_pending[5]) pick = 3'd5;
                else if (next_pending[6]) pick = 3'd6;

                map_fault(pick, fid_w, sub_w, sev_w);
                next_pending[pick]  = 1'b0;
                fault_valid_o      <= 1'b1;
                fault_id_o         <= fid_w;
                subsys_id_o        <= sub_w;
                severity_o         <= sev_w;
                channel_id_o       <= 4'd0; // Primary channel affected
                event_info_o       <= just_detected[pick] ?
                                      ((pick == 3'd0) ? v_bus_raw_i[13:0] :
                                       (pick == 3'd1) ? raw_i_max[13:0] :
                                       (pick == 3'd2) ? {10'd0, sensor_status_i} :
                                       (pick == 3'd3) ? v_bus_filt_i[13:0] :
                                       (pick == 3'd4) ? speed_filt_i[13:0] :
                                       (pick == 3'd5) ? imbalance_ms_i[13:0] : temp_filt_i[13:0])
                                      : info_q[pick];
                out_idx_q          <= pick;
                last_fault_valid_o <= 1'b1;
                last_fault_id_o    <= fid_w;
                last_subsys_id_o   <= sub_w;
                last_severity_o    <= sev_w;
                det_timestamp_o    <= timestamp_lo_i;
                det_latency_cyc_o  <= just_detected[pick] ? 16'd2 :
                                      ((timestamp_lo_i >= onset_ts_q[pick]) ?
                                       (timestamp_lo_i[15:0] - onset_ts_q[pick][15:0] + 16'd2) : 16'd2);
                event_count_o      <= event_count_o + 32'd1;
            end

            pending_q <= next_pending;
        end
    end

endmodule

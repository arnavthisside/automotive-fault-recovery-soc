// =============================================================================
// File: automotive_monitor_top.sv
// Description: Top-level of Domain B (Real-Time Automotive Signal Monitoring
//              and Hardware-Based Fault Detection).
//              Pipeline: Digitized Samples -> signal_preprocessor (4-tap MA +
//              raw bypass) -> signal_feature_extractor (16-sample MS/RMS, peak,
//              zero-crossing freq, phase imbalance) -> automotive_fault_detector
//              -> Fault Event Output (ready/valid) + AXI4-Lite MMIO.
// =============================================================================
`timescale 1ns/1ps

module automotive_monitor_top
    import fault_recovery_pkg::*;
(
    input  logic               clk_i,
    input  logic               rst_ni,
    input  logic        [31:0] timestamp_lo_i,
    input  logic               ext_clear_pulse_i,

    // Digitized Automotive Signal Interface (50 MHz synchronous)
    input  logic               sample_valid_i,
    input  logic        [15:0] v_bus_i,         // 0.1 V/LSB unsigned
    input  logic signed [15:0] i_phase_a_i,     // 0.1 A/LSB signed
    input  logic signed [15:0] i_phase_b_i,     // 0.1 A/LSB signed
    input  logic signed [15:0] i_phase_c_i,     // 0.1 A/LSB signed
    input  logic        [15:0] motor_speed_i,   // 1 RPM/LSB unsigned
    input  logic signed [15:0] motor_temp_i,    // 1 degC/LSB signed
    input  logic        [3:0]  sensor_status_i, // 4'b1111 = all healthy

    // AXI4-Lite Slave Interface (0x4000_3000 - 0x4000_3FFF)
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

    // Fault Event Output to Recovery Domain
    output logic               mon_fault_valid_o,
    input  logic               mon_fault_ready_i,
    output logic        [7:0]  mon_fault_id_o,
    output logic        [3:0]  mon_subsys_id_o,
    output logic        [1:0]  mon_severity_o,
    output logic        [3:0]  mon_channel_id_o,
    output logic        [13:0] mon_event_info_o,

    // Observable Monitoring Telemetry
    output logic        [6:0]  mon_active_faults_o,
    output logic        [31:0] mon_event_count_o,
    output logic        [15:0] mon_i_peak_o,
    output logic        [15:0] mon_i_a_rms_o,
    output logic        [15:0] mon_freq_est_hz_o,
    output logic               mon_freq_valid_o,
    output logic        [31:0] mon_imbalance_ms_o,
    output logic        [15:0] mon_det_latency_o
);

    logic               mon_enable, sw_reset, clear_reg;
    logic        [15:0] sample_rate_hz;
    logic        [15:0] thresh_v_ov, thresh_v_uv, thresh_i_oc, thresh_speed;
    logic signed [15:0] thresh_temp;
    logic        [31:0] thresh_imbal_ms;
    logic        [7:0]  persist_limit;

    logic               proc_valid, primed;
    logic        [15:0] v_bus_raw, v_bus_filt, speed_filt;
    logic signed [15:0] i_a_raw, i_b_raw, i_c_raw;
    logic signed [15:0] i_a_filt, i_b_filt, i_c_filt, temp_filt;
    logic        [3:0]  sensor_status_s;

    logic               feat_window_valid, feat_window_pulse;
    logic        [31:0] i_a_ms, i_b_ms, i_c_ms;
    logic        [15:0] v_peak, zc_period_samples, sample_count;
    logic        [6:0]  pending_faults;
    logic               last_fault_valid;
    logic        [7:0]  last_fault_id;
    logic        [3:0]  last_subsys_id;
    logic        [1:0]  last_severity;
    logic        [31:0] det_timestamp;

    signal_preprocessor u_preproc (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .enable_i        (mon_enable),
        .sample_valid_i  (sample_valid_i),
        .v_bus_i         (v_bus_i),
        .i_phase_a_i     (i_phase_a_i),
        .i_phase_b_i     (i_phase_b_i),
        .i_phase_c_i     (i_phase_c_i),
        .motor_speed_i   (motor_speed_i),
        .motor_temp_i    (motor_temp_i),
        .sensor_status_i (sensor_status_i),
        .proc_valid_o    (proc_valid),
        .primed_o        (primed),
        .v_bus_raw_o     (v_bus_raw),
        .v_bus_filt_o    (v_bus_filt),
        .i_a_raw_o       (i_a_raw),
        .i_b_raw_o       (i_b_raw),
        .i_c_raw_o       (i_c_raw),
        .i_a_filt_o      (i_a_filt),
        .i_b_filt_o      (i_b_filt),
        .i_c_filt_o      (i_c_filt),
        .speed_filt_o    (speed_filt),
        .temp_filt_o     (temp_filt),
        .sensor_status_o (sensor_status_s)
    );

    signal_feature_extractor u_features (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .enable_i            (mon_enable),
        .sw_reset_i          (sw_reset),
        .proc_valid_i        (proc_valid),
        .v_bus_filt_i        (v_bus_filt),
        .i_a_filt_i          (i_a_filt),
        .i_b_filt_i          (i_b_filt),
        .i_c_filt_i          (i_c_filt),
        .sample_rate_hz_i    (sample_rate_hz),
        .feat_window_valid_o (feat_window_valid),
        .feat_window_pulse_o (feat_window_pulse),
        .i_a_ms_o            (i_a_ms),
        .i_b_ms_o            (i_b_ms),
        .i_c_ms_o            (i_c_ms),
        .i_a_rms_o           (mon_i_a_rms_o),
        .i_peak_o            (mon_i_peak_o),
        .v_peak_o            (v_peak),
        .imbalance_ms_o      (mon_imbalance_ms_o),
        .zc_period_samples_o (zc_period_samples),
        .freq_est_hz_o       (mon_freq_est_hz_o),
        .freq_valid_o        (mon_freq_valid_o),
        .sample_count_o      (sample_count)
    );

    automotive_fault_detector u_detector (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .enable_i            (mon_enable),
        .sw_reset_i          (sw_reset),
        .clear_detected_i    (clear_reg || ext_clear_pulse_i),
        .timestamp_lo_i      (timestamp_lo_i),
        .proc_valid_i        (proc_valid),
        .feat_window_pulse_i (feat_window_pulse),
        .v_bus_raw_i         (v_bus_raw),
        .v_bus_filt_i        (v_bus_filt),
        .i_a_raw_i           (i_a_raw),
        .i_b_raw_i           (i_b_raw),
        .i_c_raw_i           (i_c_raw),
        .speed_filt_i        (speed_filt),
        .temp_filt_i         (temp_filt),
        .sensor_status_i     (sensor_status_s),
        .imbalance_ms_i      (mon_imbalance_ms_o),
        .thresh_v_ov_i       (thresh_v_ov),
        .thresh_v_uv_i       (thresh_v_uv),
        .thresh_i_oc_i       (thresh_i_oc),
        .thresh_speed_i      (thresh_speed),
        .thresh_temp_i       (thresh_temp),
        .thresh_imbal_ms_i   (thresh_imbal_ms),
        .persist_limit_i     (persist_limit),
        .fault_valid_o       (mon_fault_valid_o),
        .fault_ready_i       (mon_fault_ready_i),
        .fault_id_o          (mon_fault_id_o),
        .subsys_id_o         (mon_subsys_id_o),
        .severity_o          (mon_severity_o),
        .channel_id_o        (mon_channel_id_o),
        .event_info_o        (mon_event_info_o),
        .active_faults_o     (mon_active_faults_o),
        .pending_faults_o    (pending_faults),
        .last_fault_valid_o  (last_fault_valid),
        .last_fault_id_o     (last_fault_id),
        .last_subsys_id_o    (last_subsys_id),
        .last_severity_o     (last_severity),
        .det_timestamp_o     (det_timestamp),
        .det_latency_cyc_o   (mon_det_latency_o),
        .event_count_o       (mon_event_count_o)
    );

    monitor_reg_bank u_reg_bank (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .s_axi_awaddr_i      (s_axi_awaddr_i),
        .s_axi_awvalid_i     (s_axi_awvalid_i),
        .s_axi_awready_o     (s_axi_awready_o),
        .s_axi_wdata_i       (s_axi_wdata_i),
        .s_axi_wstrb_i       (s_axi_wstrb_i),
        .s_axi_wvalid_i      (s_axi_wvalid_i),
        .s_axi_wready_o      (s_axi_wready_o),
        .s_axi_bresp_o       (s_axi_bresp_o),
        .s_axi_bvalid_o      (s_axi_bvalid_o),
        .s_axi_bready_i      (s_axi_bready_i),
        .s_axi_araddr_i      (s_axi_araddr_i),
        .s_axi_arvalid_i     (s_axi_arvalid_i),
        .s_axi_arready_o     (s_axi_arready_o),
        .s_axi_rdata_o       (s_axi_rdata_o),
        .s_axi_rresp_o       (s_axi_rresp_o),
        .s_axi_rvalid_o      (s_axi_rvalid_o),
        .s_axi_rready_i      (s_axi_rready_i),
        .mon_enable_o        (mon_enable),
        .sw_reset_o          (sw_reset),
        .clear_detected_o    (clear_reg),
        .sample_rate_hz_o    (sample_rate_hz),
        .thresh_v_ov_o       (thresh_v_ov),
        .thresh_v_uv_o       (thresh_v_uv),
        .thresh_i_oc_o       (thresh_i_oc),
        .thresh_speed_o      (thresh_speed),
        .thresh_temp_o       (thresh_temp),
        .thresh_imbal_ms_o   (thresh_imbal_ms),
        .persist_limit_o     (persist_limit),
        .active_faults_i     (mon_active_faults_o),
        .pending_faults_i    (pending_faults),
        .freq_valid_i        (mon_freq_valid_o),
        .feat_window_valid_i (feat_window_valid),
        .v_bus_raw_i         (v_bus_raw),
        .v_bus_filt_i        (v_bus_filt),
        .i_a_filt_i          (i_a_filt),
        .i_b_filt_i          (i_b_filt),
        .i_c_filt_i          (i_c_filt),
        .speed_filt_i        (speed_filt),
        .temp_filt_i         (temp_filt),
        .i_a_ms_i            (i_a_ms),
        .i_b_ms_i            (i_b_ms),
        .i_c_ms_i            (i_c_ms),
        .i_a_rms_i           (mon_i_a_rms_o),
        .i_peak_i            (mon_i_peak_o),
        .freq_est_hz_i       (mon_freq_est_hz_o),
        .zc_period_samples_i (zc_period_samples),
        .imbalance_ms_i      (mon_imbalance_ms_o),
        .last_fault_valid_i  (last_fault_valid),
        .last_fault_id_i     (last_fault_id),
        .last_subsys_id_i    (last_subsys_id),
        .last_severity_i     (last_severity),
        .det_timestamp_i     (det_timestamp),
        .det_latency_cyc_i   (mon_det_latency_o),
        .sample_count_i      (sample_count),
        .event_count_i       (mon_event_count_o)
    );

endmodule

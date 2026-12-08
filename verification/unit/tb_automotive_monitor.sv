// =============================================================================
// File: tb_automotive_monitor.sv
// Description: Self-checking verification of Domain B (automotive_monitor_top):
//              - Moving-average startup & step response
//              - Signed arithmetic & -32768 saturation
//              - Balanced 3-phase 50 Hz sine wave (MS/RMS, peak, freq, no false imbal)
//              - Unbalanced 3-phase detection
//              - All 7 fault conditions & threshold boundaries
//              - Simultaneous faults, critical priority & ready/valid backpressure
//              - AXI4-Lite MMIO read/write
//              - Dataset TP/FP/TN/FN metrics
// =============================================================================
`timescale 1ns/1ps

module tb_automotive_monitor;
    import fault_recovery_pkg::*;

    logic clk = 1'b0;
    always #10 clk = ~clk; // 50 MHz (20 ns)

    logic               rst_ni;
    logic        [31:0] ts_lo;
    logic               ext_clear;
    logic               sample_valid;
    logic        [15:0] v_bus;
    logic signed [15:0] i_a, i_b, i_c;
    logic        [15:0] motor_speed;
    logic signed [15:0] motor_temp;
    logic        [3:0]  sensor_status;

    // AXI4-Lite
    logic [11:0] awaddr, araddr;
    logic        awvalid, awready, wvalid, wready, bvalid, bready;
    logic [31:0] wdata, rdata;
    logic [3:0]  wstrb;
    logic [1:0]  bresp, rresp;
    logic        arvalid, arready, rvalid, rready;

    // Fault output
    logic        mon_valid, mon_ready;
    logic [7:0]  mon_fid;
    logic [3:0]  mon_sub, mon_ch;
    logic [1:0]  mon_sev;
    logic [13:0] mon_info;

    // Telemetry
    logic [6:0]  active_faults;
    logic [31:0] event_count;
    logic [15:0] i_peak, i_a_rms, freq_est_hz, det_latency;
    logic        freq_valid;
    logic [31:0] imbalance_ms;

    always_ff @(posedge clk or negedge rst_ni) begin
        if (!rst_ni) ts_lo <= 32'd0;
        else         ts_lo <= ts_lo + 32'd1;
    end

    automotive_monitor_top dut (
        .clk_i               (clk),
        .rst_ni              (rst_ni),
        .timestamp_lo_i      (ts_lo),
        .ext_clear_pulse_i   (ext_clear),
        .sample_valid_i      (sample_valid),
        .v_bus_i             (v_bus),
        .i_phase_a_i         (i_a),
        .i_phase_b_i         (i_b),
        .i_phase_c_i         (i_c),
        .motor_speed_i       (motor_speed),
        .motor_temp_i        (motor_temp),
        .sensor_status_i     (sensor_status),
        .s_axi_awaddr_i      (awaddr),
        .s_axi_awvalid_i     (awvalid),
        .s_axi_awready_o     (awready),
        .s_axi_wdata_i       (wdata),
        .s_axi_wstrb_i       (wstrb),
        .s_axi_wvalid_i      (wvalid),
        .s_axi_wready_o      (wready),
        .s_axi_bresp_o       (bresp),
        .s_axi_bvalid_o      (bvalid),
        .s_axi_bready_i      (bready),
        .s_axi_araddr_i      (araddr),
        .s_axi_arvalid_i     (arvalid),
        .s_axi_arready_o     (arready),
        .s_axi_rdata_o       (rdata),
        .s_axi_rresp_o       (rresp),
        .s_axi_rvalid_o      (rvalid),
        .s_axi_rready_i      (rready),
        .mon_fault_valid_o   (mon_valid),
        .mon_fault_ready_i   (mon_ready),
        .mon_fault_id_o      (mon_fid),
        .mon_subsys_id_o     (mon_sub),
        .mon_severity_o      (mon_sev),
        .mon_channel_id_o    (mon_ch),
        .mon_event_info_o    (mon_info),
        .mon_active_faults_o (active_faults),
        .mon_event_count_o   (event_count),
        .mon_i_peak_o        (i_peak),
        .mon_i_a_rms_o       (i_a_rms),
        .mon_freq_est_hz_o   (freq_est_hz),
        .mon_freq_valid_o    (freq_valid),
        .mon_imbalance_ms_o  (imbalance_ms),
        .mon_det_latency_o   (det_latency)
    );

    int pass_cnt = 0, fail_cnt = 0;
    int tp = 0, fp = 0, tn = 0, fn = 0;

    task automatic check(input logic cond, input string msg);
        if (cond === 1'b1) begin
            $display("[PASS] %s", msg);
            pass_cnt++;
        end else begin
            $display("[FAIL] %s", msg);
            fail_cnt++;
        end
    endtask

    task automatic axi_write(input logic [11:0] addr, input logic [31:0] data);
        @(posedge clk);
        awaddr <= addr; awvalid <= 1'b1; wdata <= data; wstrb <= 4'hF; wvalid <= 1'b1; bready <= 1'b1;
        wait (awready && wready);
        @(posedge clk);
        awvalid <= 1'b0; wvalid <= 1'b0;
        wait (bvalid);
        @(posedge clk);
        bready <= 1'b0;
    endtask

    task automatic axi_read(input logic [11:0] addr, output logic [31:0] data);
        @(posedge clk);
        araddr <= addr; arvalid <= 1'b1; rready <= 1'b1;
        wait (arready);
        @(posedge clk);
        arvalid <= 1'b0;
        wait (rvalid);
        data = rdata;
        @(posedge clk);
        rready <= 1'b0;
    endtask

    task automatic push_sample(
        input logic [15:0] vb,
        input logic signed [15:0] ia_v, ib_v, ic_v,
        input logic [15:0] spd,
        input logic signed [15:0] tmp,
        input logic [3:0] sns,
        input int idle_cyc = 3
    );
        @(posedge clk);
        v_bus         <= vb;
        i_a           <= ia_v;
        i_b           <= ib_v;
        i_c           <= ic_v;
        motor_speed   <= spd;
        motor_temp    <= tmp;
        sensor_status <= sns;
        sample_valid  <= 1'b1;
        @(posedge clk);
        sample_valid  <= 1'b0;
        repeat (idle_cyc) @(posedge clk);
    endtask

    // 32-sample 50 Hz sine LUT (amplitude = 141 => 14.1 A peak, 10.0 A RMS)
    function automatic logic signed [15:0] sine_lut(input int idx, input int amp);
        real ang;
        ang = 2.0 * 3.14159265358979 * (idx % 32) / 32.0;
        return $rtoi($sin(ang) * amp);
    endfunction

    task automatic reset_normal();
        ext_clear <= 1'b1;
        @(posedge clk);
        ext_clear <= 1'b0;
        repeat (4) push_sample(16'd480, 16'sd0, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1111, 2);
    endtask

    logic [31:0] rd;
    int cyc_ov_det, cyc_oc_det;

    initial begin
        rst_ni = 1'b0; ext_clear = 1'b0; sample_valid = 1'b0;
        v_bus = 16'd480; i_a = 0; i_b = 0; i_c = 0; motor_speed = 3000; motor_temp = 45; sensor_status = 4'b1111;
        awaddr = 0; awvalid = 0; wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
        araddr = 0; arvalid = 0; rready = 0; mon_ready = 1'b1;

        repeat (5) @(posedge clk);
        rst_ni = 1'b1;

        // 1. Startup filter preload (no false undervoltage on sample 1)
        push_sample(16'd480, 16'sd100, -16'sd50, -16'sd50, 16'd3000, 16'sd45, 4'b1111, 2);
        check(event_count == 32'd0 && active_faults == 7'd0, "Startup preload: no false undervoltage");
        if (event_count == 0) tn++; else fp++;

        // Verify 4-tap moving average step response
        push_sample(16'd520, 16'sd100, -16'sd50, -16'sd50, 16'd3000, 16'sd45, 4'b1111, 1);
        axi_read(12'h008, rd); // MON_V_BUS: [15:0]=filt, [31:16]=raw
        check(rd[31:16] == 16'd520 && rd[15:0] == 16'd490,
              $sformatf("4-tap MA step response: raw=%0d, filt=%0d (expected 490)", rd[31:16], rd[15:0]));

        // 2. Balanced 3-phase 50 Hz sine wave (80 samples = 2.5 AC cycles @ 1600 Hz)
        for (int k = 0; k < 80; k++) begin
            push_sample(
                16'd480,
                sine_lut(k, 141),
                sine_lut(k + 21, 141), // ~ -120 deg
                sine_lut(k + 11, 141), // ~ +120 deg
                16'd3000, 16'sd45, 4'b1111, 1
            );
        end
        repeat (25) @(posedge clk); // Allow 16-cycle sqrt & div to complete
        check(i_peak >= 16'd125 && i_peak <= 16'd145, $sformatf("Peak current tracking (i_peak=%0d)", i_peak));
        check(i_a_rms >= 16'd88 && i_a_rms <= 16'd105, $sformatf("RMS current calculation (i_a_rms=%0d)", i_a_rms));
        check(freq_valid == 1'b1 && freq_est_hz >= 16'd47 && freq_est_hz <= 16'd53,
              $sformatf("Zero-crossing frequency estimate (freq_est_hz=%0d Hz)", freq_est_hz));
        check(imbalance_ms < 32'd1500 && event_count == 32'd0,
              $sformatf("Balanced 3-phase: no false imbalance (imbal_ms=%0d, events=%0d)", imbalance_ms, event_count));
        if (event_count == 0) tn++; else fp++;

        // 3. Unbalanced 3-phase current fault (Phase A = 25.0 A peak, B/C = 10.0 A peak)
        for (int k = 0; k < 16; k++) begin
            push_sample(16'd480, sine_lut(k, 250), sine_lut(k + 21, 100), sine_lut(k + 11, 100),
                        16'd3000, 16'sd45, 4'b1111, 1);
        end
        repeat (5) @(posedge clk);
        check(imbalance_ms >= 32'd10000 && active_faults[5] == 1'b1,
              $sformatf("3-phase imbalance detected (imbal_ms=%0d)", imbalance_ms));
        if (active_faults[5]) tp++; else fn++;

        // 4. Threshold boundary + Battery Overvoltage (CRITICAL raw bypass)
        reset_normal();
        push_sample(16'd599, 16'sd0, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1111, 2);
        check(active_faults[0] == 1'b0, "Boundary v_bus=599 (<600): no overvoltage");
        if (!active_faults[0]) tn++; else fp++;

        push_sample(16'd600, 16'sd0, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1111, 4);
        cyc_ov_det = det_latency;
        check(active_faults[0] == 1'b1 && cyc_ov_det <= 3,
              $sformatf("Battery Overvoltage (60.0V) detected via raw bypass (det_lat=%0d cyc)", cyc_ov_det));
        if (active_faults[0]) tp++; else fn++;

        // 5. Motor Overcurrent (CRITICAL raw bypass) + most-negative signed check (-32768 -> sat)
        reset_normal();
        push_sample(16'd480, -16'sd32768, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1111, 4);
        cyc_oc_det = det_latency;
        check(active_faults[1] == 1'b1 && cyc_oc_det <= 3,
              $sformatf("Signed -32768 Overcurrent detected safely (det_lat=%0d cyc)", cyc_oc_det));
        if (active_faults[1]) tp++; else fn++;

        // 6. Battery Undervoltage (MAJOR, persistence = 3)
        reset_normal();
        for (int k = 0; k < 7; k++) push_sample(16'd350, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 2);
        repeat (3) @(posedge clk);
        check(active_faults[3] == 1'b1, "Battery Undervoltage (35.0V) detected after persistence");
        if (active_faults[3]) tp++; else fn++;

        // 7. Motor Overspeed (MAJOR, persistence = 3)
        reset_normal();
        for (int k = 0; k < 7; k++) push_sample(16'd480, 0, 0, 0, 16'd5200, 16'sd45, 4'b1111, 2);
        repeat (3) @(posedge clk);
        check(active_faults[4] == 1'b1, "Motor Overspeed (5200 RPM) detected");
        if (active_faults[4]) tp++; else fn++;

        // 8. Motor Overtemperature (WARNING, persistence = 3)
        reset_normal();
        for (int k = 0; k < 7; k++) push_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd92, 4'b1111, 2);
        repeat (3) @(posedge clk);
        check(active_faults[6] == 1'b1, "Motor Overtemperature (92 C) detected");
        if (active_faults[6]) tp++; else fn++;

        // 9. Sensor Abnormality (MAJOR)
        reset_normal();
        for (int k = 0; k < 3; k++) push_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1101, 1);
        check(active_faults[2] == 1'b1, "Sensor Abnormality (status=4'b1101) detected");
        if (active_faults[2]) tp++; else fn++;

        // 10. Simultaneous Faults + Critical Priority + Ready/Valid Backpressure
        reset_normal();
        mon_ready = 1'b0; // Stall downstream
        push_sample(16'd620, 16'sd0, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1101, 2);
        push_sample(16'd620, 16'sd0, 16'sd0, 16'sd0, 16'd3000, 16'sd45, 4'b1101, 2);
        check(mon_valid == 1'b1 && mon_fid == FLT_BAT_OVERVOLT && mon_sev == SEV_CRITICAL,
              "Backpressure + Simultaneous Faults: CRITICAL Overvoltage prioritized & held stable");
        @(posedge clk);
        mon_ready = 1'b1;
        @(posedge clk);
        repeat (3) @(posedge clk);
        check(mon_valid == 1'b0, "Backpressure released cleanly");

        // 11. AXI4-Lite MMIO Threshold Write & Telemetry Read
        axi_write(12'h030, {16'd350, 16'd650});
        axi_read(12'h030, rd);
        check(rd == {16'd350, 16'd650}, "MMIO threshold write/readback (MON_THRESH_V)");
        axi_read(12'h04C, rd);
        check(rd == event_count && rd > 0, $sformatf("MMIO event count = %0d", rd));

        $display("=========================================================");
        $display("MONITOR UNIT TEST SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("Dataset Confusion Matrix: TP=%0d TN=%0d FP=%0d FN=%0d", tp, tn, fp, fn);
        $display("=========================================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

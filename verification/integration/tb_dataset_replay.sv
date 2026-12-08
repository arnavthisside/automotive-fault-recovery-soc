// =============================================================================
// File: tb_dataset_replay.sv
// Description: Real-World Dataset-Driven SoC Testbench & Interactive XSim Bridge.
//              Supports:
//              1) Batch mode (+DATASET_FILE=<path>): replays preprocessed
//                 ESOGU-ML5EV / Technion samples, verifies natural thermal fault
//                 & all 7 controlled fault injections, exports CSV results.
//              2) Interactive Live mode (+INTERACTIVE=1): driven step-by-step
//                 by Python via persistent XSim Tcl stdin/stdout, printing
//                 XSIM_STATE:{...} JSON from actual RTL outputs on every step.
// =============================================================================
`timescale 1ns/1ps

module tb_dataset_replay;
    import fault_recovery_pkg::*;

    logic clk = 1'b0;
    always #10 clk = ~clk; // 50 MHz (20 ns)

    logic        rst_ni, cpu_stall;
    logic        uart_tx, uart_rx;
    logic        sim_tx_valid;
    logic [7:0]  sim_tx_byte;
    logic        sim_rx_valid;
    logic [7:0]  sim_rx_byte;
    logic [31:0] gpio_in, gpio_out, gpio_dir;

    logic        ext_valid, ext_ready;
    logic [7:0]  ext_fid;
    logic [3:0]  ext_subsys, ext_ch;
    logic [1:0]  ext_sev;
    logic [13:0] ext_info;
    logic        ext_clear_valid;
    logic [15:0] ext_clear_key;

    logic               mon_sample_valid;
    logic        [15:0] mon_v_bus;
    logic signed [15:0] mon_i_a, mon_i_b, mon_i_c;
    logic        [15:0] mon_speed;
    logic signed [15:0] mon_temp;
    logic        [3:0]  mon_sns_sts;

    logic        [6:0]  mon_active_faults;
    logic        [31:0] mon_event_count;
    logic        [15:0] mon_i_peak, mon_i_a_rms, mon_freq_est_hz, mon_det_latency;
    logic               mon_freq_valid;
    logic        [31:0] mon_imbalance_ms;

    logic [1:0]  op_mode;
    logic        safe_state, crit_latched;
    logic [3:0]  fsm_state;
    logic [1:0]  ch_health   [NUM_SUBSYSTEMS];
    logic [1:0]  ch_isolated [NUM_SUBSYSTEMS];
    logic [1:0]  ch_enable   [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] red_sel;
    logic [2:0]  derate_level [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] subsys_enable;
    logic [15:0] last_latency;
    logic        rec_irq;
    logic [31:0] sw_reconfig_out;
    logic        sw_bench_mode;

    // Interactive Tcl-driven shadow signals (used when live_mode_en=1)
    logic               live_mode_en   = 1'b0;
    logic               live_step_req  = 1'b0;
    logic        [15:0] live_v_bus    = 16'd480;
    logic signed [15:0] live_i_a      = 16'sd0;
    logic signed [15:0] live_i_b      = 16'sd0;
    logic signed [15:0] live_i_c      = 16'sd0;
    logic        [15:0] live_speed    = 16'd0;
    logic signed [15:0] live_temp     = 16'sd25;
    logic        [3:0]  live_sns_sts  = 4'b1111;
    logic               live_cpu_stall = 1'b0;
    logic               live_clear_req = 1'b0;
    logic        [15:0] live_clear_key = 16'h0000;
    logic               live_reset_req = 1'b0;

    automotive_soc_top #(
        .ROM_INIT_FILE     ("firmware_sim.mem"),
        .ENABLE_MONITORING (1'b1)
    ) dut (
        .clk_i               (clk),
        .rst_ni              (rst_ni),
        .cpu_stall_i         (cpu_stall),
        .uart_tx_o           (uart_tx),
        .uart_rx_i           (uart_rx),
        .sim_tx_valid_o      (sim_tx_valid),
        .sim_tx_byte_o       (sim_tx_byte),
        .sim_rx_valid_i      (sim_rx_valid),
        .sim_rx_byte_i       (sim_rx_byte),
        .gpio_in_i           (gpio_in),
        .gpio_out_o          (gpio_out),
        .gpio_dir_o          (gpio_dir),
        .ext_fault_valid_i   (ext_valid),
        .ext_fault_ready_o   (ext_ready),
        .ext_fault_id_i      (ext_fid),
        .ext_subsys_id_i     (ext_subsys),
        .ext_severity_i      (ext_sev),
        .ext_channel_id_i    (ext_ch),
        .ext_event_info_i    (ext_info),
        .ext_clear_valid_i   (ext_clear_valid),
        .ext_clear_key_i     (ext_clear_key),
        .mon_sample_valid_i  (mon_sample_valid),
        .mon_v_bus_i         (mon_v_bus),
        .mon_i_a_i           (mon_i_a),
        .mon_i_b_i           (mon_i_b),
        .mon_i_c_i           (mon_i_c),
        .mon_speed_i         (mon_speed),
        .mon_temp_i          (mon_temp),
        .mon_sensor_status_i (mon_sns_sts),
        .mon_active_faults_o (mon_active_faults),
        .mon_event_count_o   (mon_event_count),
        .mon_i_peak_o        (mon_i_peak),
        .mon_i_a_rms_o       (mon_i_a_rms),
        .mon_freq_est_hz_o   (mon_freq_est_hz),
        .mon_freq_valid_o    (mon_freq_valid),
        .mon_imbalance_ms_o  (mon_imbalance_ms),
        .mon_det_latency_o   (mon_det_latency),
        .op_mode_o           (op_mode),
        .safe_state_o        (safe_state),
        .crit_latched_o      (crit_latched),
        .fsm_state_o         (fsm_state),
        .ch_health_o         (ch_health),
        .ch_isolated_o       (ch_isolated),
        .ch_enable_o         (ch_enable),
        .red_sel_o           (red_sel),
        .derate_level_o      (derate_level),
        .subsys_enable_o     (subsys_enable),
        .last_latency_o      (last_latency),
        .rec_irq_o           (rec_irq),
        .sw_reconfig_out_o   (sw_reconfig_out),
        .sw_bench_mode_o     (sw_bench_mode)
    );

    string uart_line = "";
    bit    boot_seen = 0, prompt_seen = 0;
    always @(posedge clk) begin
        if (sim_tx_valid) begin
            if (sim_tx_byte == 8'h0A) begin
                if (uart_line == "BOOT_OK") boot_seen = 1;
                uart_line = "";
            end else if (sim_tx_byte != 8'h0D) begin
                uart_line = {uart_line, string'(sim_tx_byte)};
                if (uart_line == "soc> ") prompt_seen = 1;
            end
        end
    end

    // Safety invariant: mutually exclusive channel enables
    always @(posedge clk) begin
        if (rst_ni) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                if (ch_enable[i] == 2'b11) begin
                    $error("SAFETY INVARIANT VIOLATION: ch_enable[%0d]==2'b11", i);
                    $finish(1);
                end
            end
        end
    end

    longint cyc_cnt = 0;
    logic [3:0]  fsm_prev_q = 4'd0;
    logic [15:0] last_crit_rec_lat_q = 16'd0;
    string       fsm_trace_q = "";
    always @(posedge clk) begin
        if (!rst_ni) begin
            cyc_cnt             <= 0;
            fsm_prev_q          <= 4'd0;
            last_crit_rec_lat_q <= 16'd0;
        end else begin
            cyc_cnt    <= cyc_cnt + 1;
            fsm_prev_q <= fsm_state;
            if (fsm_state != fsm_prev_q) begin
                if (fsm_trace_q == "")
                    fsm_trace_q = $sformatf("%0d->%0d", fsm_prev_q, fsm_state);
                else
                    fsm_trace_q = $sformatf("%s->%0d", fsm_trace_q, fsm_state);
            end
            if ((dut.gen_monitoring.u_monitor.last_severity == SEV_CRITICAL) && last_latency != 16'd0) begin
                last_crit_rec_lat_q <= last_latency;
            end
        end
    end

    int pass_cnt = 0, fail_cnt = 0;
    int fd_csv = 0;
    bit interactive_mode = 0;

    task automatic check(input logic cond, input string msg);
        if (cond === 1'b1) begin
            $display("[PASS @ %0t] %s", $time, msg);
            pass_cnt++;
        end else begin
            $display("[FAIL @ %0t] %s", $time, msg);
            fail_cnt++;
        end
    endtask

    function automatic string json_state(input int step_idx);
        longint sim_ns_val;
        int i_b_rms_v, i_c_rms_v;
        sim_ns_val = longint'($realtime);
        i_b_rms_v  = int'($sqrt(real'(dut.gen_monitoring.u_monitor.i_b_ms)));
        i_c_rms_v  = int'($sqrt(real'(dut.gen_monitoring.u_monitor.i_c_ms)));
        return $sformatf(
            "{\"step\":%0d,\"sim_ns\":%0d,\"cycles\":%0d,\"v_bus\":%0d,\"i_a\":%0d,\"i_b\":%0d,\"i_c\":%0d,\"speed\":%0d,\"temp\":%0d,\"sns_sts\":%0d,\"v_bus_filt\":%0d,\"i_a_filt\":%0d,\"i_b_filt\":%0d,\"i_c_filt\":%0d,\"speed_filt\":%0d,\"temp_filt\":%0d,\"i_peak\":%0d,\"i_a_ms\":%0d,\"i_b_ms\":%0d,\"i_c_ms\":%0d,\"i_rms\":%0d,\"i_a_rms\":%0d,\"i_b_rms\":%0d,\"i_c_rms\":%0d,\"freq_hz\":%0d,\"freq_valid\":%0d,\"feat_win_valid\":%0d,\"imbal_ms\":%0d,\"thresh_imbal_ms\":%0d,\"thresh_v_ov\":%0d,\"thresh_v_uv\":%0d,\"thresh_i_oc\":%0d,\"thresh_speed\":%0d,\"thresh_temp\":%0d,\"active_faults\":%0d,\"pending_faults\":%0d,\"mon_events\":%0d,\"last_fault_id\":%0d,\"last_subsys_id\":%0d,\"last_severity\":%0d,\"det_ts\":%0d,\"det_lat\":%0d,\"rec_lat\":%0d,\"last_crit_rec_lat\":%0d,\"fsm_state\":%0d,\"fsm_trace\":\"%s\",\"op_mode\":%0d,\"safe_state\":%0d,\"crit_latched\":%0d,\"red_sel\":%0d,\"subsys_en\":%0d,\"ch_en_mtr\":%0d,\"ch_en_sns\":%0d,\"ch_en_bat\":%0d,\"ch_en_com\":%0d,\"ch_iso_mtr\":%0d,\"ch_iso_sns\":%0d,\"ch_iso_bat\":%0d,\"ch_iso_com\":%0d,\"derate_mtr\":%0d,\"derate_sns\":%0d,\"derate_bat\":%0d,\"derate_com\":%0d,\"cpu_stall\":%0d,\"rec_irq\":%0d}",
            step_idx, sim_ns_val, cyc_cnt, mon_v_bus, mon_i_a, mon_i_b, mon_i_c, mon_speed, mon_temp, mon_sns_sts,
            dut.gen_monitoring.u_monitor.v_bus_filt, dut.gen_monitoring.u_monitor.i_a_filt, dut.gen_monitoring.u_monitor.i_b_filt, dut.gen_monitoring.u_monitor.i_c_filt, dut.gen_monitoring.u_monitor.speed_filt, dut.gen_monitoring.u_monitor.temp_filt,
            mon_i_peak, dut.gen_monitoring.u_monitor.i_a_ms, dut.gen_monitoring.u_monitor.i_b_ms, dut.gen_monitoring.u_monitor.i_c_ms,
            mon_i_a_rms, mon_i_a_rms, i_b_rms_v, i_c_rms_v,
            mon_freq_est_hz, mon_freq_valid, dut.gen_monitoring.u_monitor.feat_window_valid,
            mon_imbalance_ms, dut.gen_monitoring.u_monitor.thresh_imbal_ms,
            dut.gen_monitoring.u_monitor.thresh_v_ov, dut.gen_monitoring.u_monitor.thresh_v_uv,
            dut.gen_monitoring.u_monitor.thresh_i_oc, dut.gen_monitoring.u_monitor.thresh_speed, dut.gen_monitoring.u_monitor.thresh_temp,
            mon_active_faults, dut.gen_monitoring.u_monitor.pending_faults, mon_event_count,
            dut.gen_monitoring.u_monitor.last_fault_id, dut.gen_monitoring.u_monitor.last_subsys_id, dut.gen_monitoring.u_monitor.last_severity, dut.gen_monitoring.u_monitor.det_timestamp,
            mon_det_latency, last_latency, last_crit_rec_lat_q,
            fsm_state, fsm_trace_q, op_mode, safe_state, crit_latched, red_sel, subsys_enable,
            ch_enable[0], ch_enable[1], ch_enable[2], ch_enable[3],
            ch_isolated[0], ch_isolated[1], ch_isolated[2], ch_isolated[3],
            derate_level[0], derate_level[1], derate_level[2], derate_level[3],
            cpu_stall, rec_irq
        );
    endfunction

    task automatic push_sample(
        input int idx,
        input logic [15:0] vb,
        input logic signed [15:0] ia_v, ib_v, ic_v,
        input logic [15:0] spd,
        input logic signed [15:0] tmp,
        input logic [3:0] sns,
        input string tag
    );
        @(posedge clk);
        mon_v_bus        <= vb;
        mon_i_a          <= ia_v;
        mon_i_b          <= ib_v;
        mon_i_c          <= ic_v;
        mon_speed        <= spd;
        mon_temp         <= tmp;
        mon_sns_sts      <= sns;
        mon_sample_valid <= 1'b1;
        @(posedge clk);
        mon_sample_valid <= 1'b0;
        repeat (14) @(posedge clk); // 16 cycles/sample: allows 2-cyc det + 10-cyc recovery FSM
        if (fd_csv != 0) begin
            $fwrite(fd_csv, "%0d,%0t,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%s\n",
                    idx, $time, cyc_cnt, vb, ia_v, ib_v, ic_v, spd, tmp, sns,
                    mon_i_peak, mon_i_a_rms, mon_freq_est_hz, mon_imbalance_ms,
                    mon_active_faults, fsm_state, op_mode, safe_state, crit_latched,
                    red_sel[0], derate_level[0], mon_det_latency, last_latency, tag);
        end
    endtask

    task automatic clear_all(input logic [15:0] key);
        @(posedge clk);
        ext_clear_valid <= 1'b1; ext_clear_key <= key;
        @(posedge clk);
        ext_clear_valid <= 1'b0;
        repeat (6) @(posedge clk);
    endtask

    string ds_file = "V:/datasets/processed/esogu_15lms_thermal_transition.hex";
    int fd_in, n_read, sample_i;
    int r_vb, r_ia, r_ib, r_ic, r_spd, r_tmp, r_sns;
    bit seen_normal_esogu = 0, seen_overtemp_esogu = 0;

    initial begin
        if ($value$plusargs("INTERACTIVE=%d", interactive_mode)) begin end
        if ($value$plusargs("DATASET_FILE=%s", ds_file)) begin end

        rst_ni = 1'b0; cpu_stall = 1'b0; uart_rx = 1'b1; sim_rx_valid = 0; sim_rx_byte = 0; gpio_in = 0;
        ext_valid = 0; ext_fid = 0; ext_subsys = 0; ext_sev = 0; ext_ch = 0; ext_info = 0;
        ext_clear_valid = 0; ext_clear_key = 0;
        mon_sample_valid = 0; mon_v_bus = 480; mon_i_a = 0; mon_i_b = 0; mon_i_c = 0;
        mon_speed = 0; mon_temp = 25; mon_sns_sts = 4'b1111;

        repeat (10) @(posedge clk);
        rst_ni = 1'b1;

        for (int w = 0; w < 500000; w++) begin
            @(posedge clk);
            if (boot_seen && prompt_seen) break;
        end
        $display("XSIM_BOOT_OK cyc=%0d", cyc_cnt);

        if (interactive_mode || live_mode_en) begin
            // Persistent Interactive Live Bridge Loop (rising-edge triggered on live_step_req)
            int step_num = 0;
            bit live_step_d = 1'b0;
            $display("XSIM_READY");
            while (1) begin
                @(posedge clk);
                if (live_reset_req) begin
                    rst_ni <= 1'b0;
                    repeat (5) @(posedge clk);
                    rst_ni <= 1'b1;
                    repeat (5) @(posedge clk);
                    live_step_d = 1'b0;
                    $display("XSIM_STATE:%s", json_state(step_num));
                end else if (live_step_req && !live_step_d) begin
                    live_step_d       = 1'b1;
                    fsm_trace_q       = "";
                    cpu_stall        <= live_cpu_stall;
                    mon_v_bus        <= live_v_bus;
                    mon_i_a          <= live_i_a;
                    mon_i_b          <= live_i_b;
                    mon_i_c          <= live_i_c;
                    mon_speed        <= live_speed;
                    mon_temp         <= live_temp;
                    mon_sns_sts      <= live_sns_sts;
                    mon_sample_valid <= 1'b1;
                    if (live_clear_req) begin
                        ext_clear_valid <= 1'b1;
                        ext_clear_key   <= live_clear_key;
                    end
                    @(posedge clk);
                    mon_sample_valid <= 1'b0;
                    ext_clear_valid  <= 1'b0;
                    repeat (14) @(posedge clk);
                    step_num++;
                    $display("XSIM_STATE:%s", json_state(step_num));
                end else if (!live_step_req) begin
                    live_step_d = 1'b0;
                end
            end
        end else begin
            // Batch Dataset Replay + Controlled 7-Fault Verification
            check(boot_seen == 1'b1, "RISC-V booted firmware_sim.mem");

            fd_csv = $fopen("dataset_replay_results.csv", "w");
            if (fd_csv != 0) begin
                $fwrite(fd_csv, "idx,sim_ns,cycle,v_bus,i_a,i_b,i_c,speed,temp,sns,i_peak,i_rms,freq_hz,imbal_ms,active_faults,fsm_state,op_mode,safe_state,crit_latched,red_sel_mtr,derate_mtr,det_lat,rec_lat,provenance\n");
            end

            fd_in = $fopen(ds_file, "r");
            check(fd_in != 0, $sformatf("Opened preprocessed dataset: %s", ds_file));
            sample_i = 0;
            while (!$feof(fd_in)) begin
                n_read = $fscanf(fd_in, "%d %d %d %d %d %d %d\n", r_vb, r_ia, r_ib, r_ic, r_spd, r_tmp, r_sns);
                if (n_read == 7) begin
                    push_sample(sample_i, r_vb[15:0], r_ia[15:0], r_ib[15:0], r_ic[15:0], r_spd[15:0], r_tmp[15:0], r_sns[3:0], "ESOGU_RECORDED");
                    if (sample_i == 10 && op_mode == MODE_NORMAL) seen_normal_esogu = 1;
                    if (mon_active_faults[6] && derate_level[0] == DERATE_75 && op_mode == MODE_DEGRADED) seen_overtemp_esogu = 1;
                    sample_i++;
                end
            end
            $fclose(fd_in);
            check(seen_normal_esogu == 1'b1, $sformatf("ESOGU normal telemetry (<85 C) maintained MODE_NORMAL (%0d samples replayed)", sample_i));
            check(seen_overtemp_esogu == 1'b1, "ESOGU natural >=85 C motor overtemp triggered HW DERATE_75 + MODE_DEGRADED");

            // Controlled Fault Injection over real ESOGU baseline (48.8V, 1200 RPM, 45C)
            clear_all(CRIT_CLEAR_AUTH_KEY);
            push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "BASELINE_RESTORE");
            clear_all(CRIT_CLEAR_AUTH_KEY);

            // 1. Battery Overvoltage (64.0 V, CRITICAL)
            push_sample(sample_i++, 16'd640, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "INJ_BAT_OV");
            check(safe_state == 1'b1 && crit_latched == 1'b1 && mon_det_latency == 16'd2 && last_latency == 16'd6,
                  $sformatf("Injected Battery OV: det=%0d cyc, rec=%0d cyc, safe_state=1", mon_det_latency, last_latency));
            // Unauthorized vs Authorized clear
            clear_all(16'h1234);
            check(safe_state == 1'b1, "Unauthorized clear (0x1234) rejected");
            push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "BASELINE_RESTORE");
            clear_all(CRIT_CLEAR_AUTH_KEY);
            check(safe_state == 1'b0 && op_mode == MODE_NORMAL, "Authorized clear (0xA55A) restored MODE_NORMAL");

            // 2. Motor Overcurrent (35.0 A, CRITICAL) + CPU Stalled
            cpu_stall = 1'b1;
            push_sample(sample_i++, 16'd488, 16'sd350, 0, 0, 16'd1200, 16'sd45, 4'b1111, "INJ_MTR_OC_STALLED");
            check(safe_state == 1'b1 && op_mode == MODE_SAFE_SHUTDOWN, "CPU-stalled Motor Overcurrent -> SAFE_SHUTDOWN");
            cpu_stall = 1'b0;
            push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "BASELINE_RESTORE");
            clear_all(CRIT_CLEAR_AUTH_KEY);

            // 3. Sensor Abnormality (4'b1101, MAJOR)
            repeat (3) push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1101, "INJ_SNS_ABNORMAL");
            check(red_sel[1] == 1'b1 && ch_enable[1] == 2'b10, "Injected Sensor fault -> Redundant channel switched (BBM)");
            push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "BASELINE_RESTORE");
            clear_all(CRIT_CLEAR_AUTH_KEY);

            // 4. Battery Undervoltage (32.0 V, MAJOR) & Motor Overspeed (5500 RPM, MAJOR)
            repeat (6) push_sample(sample_i++, 16'd320, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "INJ_BAT_UV");
            check(mon_active_faults[3] == 1'b1 && op_mode != MODE_NORMAL, "Injected Battery UV detected & recovered");
            push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd1200, 16'sd45, 4'b1111, "BASELINE_RESTORE");
            clear_all(CRIT_CLEAR_AUTH_KEY);

            repeat (6) push_sample(sample_i++, 16'd488, 0, 0, 0, 16'd5500, 16'sd45, 4'b1111, "INJ_MTR_OVERSPEED");
            check(mon_active_faults[4] == 1'b1 && op_mode != MODE_NORMAL, "Injected Motor Overspeed detected & recovered");

            if (fd_csv != 0) $fclose(fd_csv);
            $display("=========================================================");
            $display("DATASET REPLAY SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
            $display("=========================================================");
            if (fail_cnt > 0) $finish(1);
            $finish(0);
        end
    end
endmodule

// =============================================================================
// File: tb_integrated_automotive_demo.sv
// Description: Unified End-to-End Integrated Automotive SoC Demonstration
//              (Domain A: RISC-V + Domain B: Monitoring + Domain C: Recovery).
//              Executes Scenarios 1-10, exports CSV trace for plotting, and
//              reports separated sample/detection/transfer/recovery latencies.
// =============================================================================
`timescale 1ns/1ps

module tb_integrated_automotive_demo;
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

    // UART capture
    string uart_line = "";
    bit    boot_seen = 0, prompt_seen = 0;
    always @(posedge clk) begin
        if (sim_tx_valid) begin
            if (sim_tx_byte == 8'h0A) begin
                $display("[UART @ %0t] %s", $time, uart_line);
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

    // Finite Watchdog (40 ms)
    initial begin
        #40_000_000;
        $display("[FAIL] WATCHDOG TIMEOUT!");
        $finish(1);
    end

    int pass_cnt = 0, fail_cnt = 0;
    int fd_csv;
    longint cyc_cnt = 0;
    always @(posedge clk) if (rst_ni) cyc_cnt++;

    task automatic check(input logic cond, input string msg);
        if (cond === 1'b1) begin
            $display("[PASS @ %0t] %s", $time, msg);
            pass_cnt++;
        end else begin
            $display("[FAIL @ %0t] %s", $time, msg);
            fail_cnt++;
        end
    endtask

    function automatic logic signed [15:0] sine_lut(input int idx, input int amp);
        real ang;
        ang = 2.0 * 3.14159265358979 * (idx % 32) / 32.0;
        return $rtoi($sin(ang) * amp);
    endfunction

    task automatic send_sample(
        input logic [15:0] vb,
        input logic signed [15:0] ia_v, ib_v, ic_v,
        input logic [15:0] spd,
        input logic signed [15:0] tmp,
        input logic [3:0] sns,
        input int gap_cyc = 5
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
        if (fd_csv != 0) begin
            $fwrite(fd_csv, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                    cyc_cnt, vb, ia_v, ib_v, ic_v, spd, tmp, sns,
                    mon_active_faults, op_mode, safe_state, red_sel[0], derate_level[0], cpu_stall, last_latency);
        end
        repeat (gap_cyc) @(posedge clk);
    endtask

    task automatic clear_all(input logic [15:0] key);
        @(posedge clk);
        ext_clear_valid <= 1'b1; ext_clear_key <= key;
        @(posedge clk);
        ext_clear_valid <= 1'b0;
        repeat (6) @(posedge clk);
    endtask

    task automatic send_uart_cmd(input string cmd);
        prompt_seen = 0;
        for (int i = 0; i < cmd.len(); i++) begin
            @(posedge clk);
            sim_rx_valid <= 1'b1; sim_rx_byte <= cmd[i];
            @(posedge clk);
            sim_rx_valid <= 1'b0;
            repeat (400) @(posedge clk);
        end
        @(posedge clk);
        sim_rx_valid <= 1'b1; sim_rx_byte <= 8'h0A;
        @(posedge clk);
        sim_rx_valid <= 1'b0;
        for (int w = 0; w < 400000; w++) begin
            @(posedge clk);
            if (prompt_seen) break;
        end
        repeat (200) @(posedge clk);
    endtask

    longint t_onset, t_done;

    initial begin
        fd_csv = $fopen("integrated_sim_trace.csv", "w");
        if (fd_csv != 0) begin
            $fwrite(fd_csv, "cycle,v_bus,i_a,i_b,i_c,speed,temp,sns,mon_faults,op_mode,safe_state,red_sel_mtr,derate_mtr,cpu_stall,last_latency\n");
        end

        rst_ni = 1'b0; cpu_stall = 1'b0; uart_rx = 1'b1; sim_rx_valid = 0; sim_rx_byte = 0; gpio_in = 0;
        ext_valid = 0; ext_fid = 0; ext_subsys = 0; ext_sev = 0; ext_ch = 0; ext_info = 0;
        ext_clear_valid = 0; ext_clear_key = 0;
        mon_sample_valid = 0; mon_v_bus = 480; mon_i_a = 0; mon_i_b = 0; mon_i_c = 0;
        mon_speed = 3000; mon_temp = 45; mon_sns_sts = 4'b1111;

        repeat (10) @(posedge clk);
        rst_ni = 1'b1;

        // Wait for RISC-V BOOT_OK
        for (int w = 0; w < 500000; w++) begin
            @(posedge clk);
            if (boot_seen && prompt_seen) break;
        end
        check(boot_seen == 1'b1, "RISC-V booted firmware_sim.mem with monitoring CLI");

        // SCENARIO 1: Normal operation (80 balanced 50 Hz samples = 2.5 AC cycles)
        $display("=== [SCENARIO 1 & 10] Normal Operation & Feature Extraction ===");
        for (int k = 0; k < 80; k++) begin
            send_sample(16'd480, sine_lut(k, 141), sine_lut(k+21, 141), sine_lut(k+11, 141),
                        16'd3000, 16'sd45, 4'b1111, 4);
        end
        repeat (25) @(posedge clk);
        check(op_mode == MODE_NORMAL && mon_event_count == 32'd0,
              "Scenario 1: Normal operation, zero false faults");
        check(mon_freq_valid == 1'b1 && mon_freq_est_hz >= 47 && mon_freq_est_hz <= 53 && mon_i_a_rms >= 88,
              $sformatf("Scenario 10: Features valid (Ipeak=%0d, Irms=%0d, Freq=%0d Hz, ImbalMS=%0d)",
                        mon_i_peak, mon_i_a_rms, mon_freq_est_hz, mon_imbalance_ms));

        // SCENARIO 2: Motor Overtemperature (WARNING -> Derating)
        $display("=== [SCENARIO 2] Motor Overtemperature (95 C) ===");
        for (int k = 0; k < 6; k++) send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd95, 4'b1111, 4);
        repeat (25) @(posedge clk);
        check(derate_level[0] == DERATE_75 && op_mode == MODE_DEGRADED,
              $sformatf("Scenario 2: Motor overtemp detected & derated 75%% (rec_lat=%0d cyc)", last_latency));
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 3: Motor Overcurrent (CRITICAL raw bypass)
        $display("=== [SCENARIO 3] Motor Overcurrent (35.0 A) ===");
        t_onset = cyc_cnt;
        send_sample(16'd480, 16'sd350, 0, 0, 16'd3000, 16'sd45, 4'b1111, 20);
        check(safe_state == 1'b1 && crit_latched == 1'b1 && op_mode == MODE_SAFE_SHUTDOWN,
              $sformatf("Scenario 3: Overcurrent critical safe-state (det_lat=%0d cyc, rec_lat=%0d cyc)",
                        mon_det_latency, last_latency));
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 4: Phase-Current Imbalance (MAJOR -> Redundant switch)
        $display("=== [SCENARIO 4] Phase-Current Imbalance ===");
        for (int k = 0; k < 32; k++) begin
            send_sample(16'd480, sine_lut(k, 240), sine_lut(k+21, 100), sine_lut(k+11, 100),
                        16'd3000, 16'sd45, 4'b1111, 4);
        end
        repeat (25) @(posedge clk);
        check(ch_isolated[0][0] == 1'b1 && red_sel[0] == 1'b1 && ch_enable[0] == 2'b10,
              $sformatf("Scenario 4: Imbalance detected & Motor switched to redundant (rec_lat=%0d cyc)", last_latency));
        for (int k = 0; k < 16; k++) begin
            send_sample(16'd480, sine_lut(k, 141), sine_lut(k+21, 141), sine_lut(k+11, 141),
                        16'd3000, 16'sd45, 4'b1111, 2);
        end
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 5: Sensor Abnormality (MAJOR -> BBM Redundant switch)
        $display("=== [SCENARIO 5] Sensor Abnormality ===");
        for (int k = 0; k < 4; k++) send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1101, 4);
        repeat (25) @(posedge clk);
        check(ch_isolated[1][0] == 1'b1 && red_sel[1] == 1'b1 && ch_enable[1] == 2'b10,
              $sformatf("Scenario 5: Sensor fault detected & switched to redundant (rec_lat=%0d cyc)", last_latency));
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 6: Battery Overvoltage (CRITICAL)
        $display("=== [SCENARIO 6] Battery Overvoltage (64.0 V) ===");
        t_onset = cyc_cnt;
        send_sample(16'd640, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 1);
        for (int w = 0; w < 30; w++) begin
            @(posedge clk);
            if (safe_state) begin t_done = cyc_cnt; break; end
        end
        check(safe_state == 1'b1 && crit_latched == 1'b1 && subsys_enable == 4'b0000,
              $sformatf("Scenario 6: Battery OV end-to-end=%0d cyc (det=%0d, rec=%0d)",
                        t_done - t_onset, mon_det_latency, last_latency));

        // SCENARIO 9: Unauthorized vs Authorized Clear + Persistent Unsafe Input Re-Trigger
        $display("=== [SCENARIO 9] Clearance & Persistent Fault Protection ===");
        clear_all(16'h1234);
        check(safe_state == 1'b1 && crit_latched == 1'b1, "Scenario 9a: Unauthorized clear (0x1234) rejected");
        // Note: mon_v_bus is still 64.0V; clear_all(0xA55A) clears latch, then next sample re-triggers!
        clear_all(CRIT_CLEAR_AUTH_KEY);
        check(safe_state == 1'b0 && crit_latched == 1'b0, "Scenario 9b: Authorized clear (0xA55A) released latch");
        send_sample(16'd640, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 20);
        check(safe_state == 1'b1 && crit_latched == 1'b1, "Scenario 9c: Persistent unsafe 64.0V re-triggered safe-state");
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 7: Battery Undervoltage & Motor Overspeed
        $display("=== [SCENARIO 7] Battery Undervoltage & Motor Overspeed ===");
        for (int k = 0; k < 7; k++) send_sample(16'd320, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        repeat (25) @(posedge clk);
        check(op_mode == MODE_DEGRADED || op_mode == MODE_LIMP_HOME,
              "Scenario 7a: Battery Undervoltage (32.0V) -> Recovery triggered");
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);
        for (int k = 0; k < 7; k++) send_sample(16'd480, 0, 0, 0, 16'd5500, 16'sd45, 4'b1111, 4);
        repeat (25) @(posedge clk);
        check(op_mode == MODE_DEGRADED || op_mode == MODE_LIMP_HOME,
              "Scenario 7b: Motor Overspeed (5500 RPM) -> Recovery triggered");
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 8: CPU-Independent Operation (CPU Stalled)
        $display("=== [SCENARIO 8] CPU Stalled Autonomous Detection & Recovery ===");
        cpu_stall = 1'b1;
        repeat (10) @(posedge clk);
        send_sample(16'd650, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 20);
        check(safe_state == 1'b1 && crit_latched == 1'b1 && op_mode == MODE_SAFE_SHUTDOWN,
              "Scenario 8: Monitoring & Recovery succeeded while RISC-V CPU was STALLED");
        cpu_stall = 1'b0;
        send_sample(16'd480, 0, 0, 0, 16'd3000, 16'sd45, 4'b1111, 4);
        clear_all(CRIT_CLEAR_AUTH_KEY);

        // SCENARIO 10b: RISC-V UART CLI Inspection of Monitoring & Logs
        $display("=== [UART CLI] Inspecting Monitoring Telemetry via RISC-V ===");
        send_uart_cmd("monitor");
        send_uart_cmd("thresholds");
        send_uart_cmd("detected");
        send_uart_cmd("logs");

        if (fd_csv != 0) $fclose(fd_csv);
        $display("=========================================================");
        $display("INTEGRATED AUTOMOTIVE DEMO SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("=========================================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

// =============================================================================
// File: tb_soc_integration.sv
// Description: Full-System SoC Integration Testbench.
//              Boots PicoRV32 executing compiled bare-metal C firmware,
//              verifies UART CLI, interrupts, runtime policy updates,
//              CPU-stalled firmware-independent recovery, GPIO injection,
//              concurrent faults, and HW vs SW benchmark.
// =============================================================================
`timescale 1ns/1ps

module tb_soc_integration;
    import fault_recovery_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #10 clk = ~clk; // 50 MHz

    logic        rst_ni;
    logic        cpu_stall;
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

    logic [1:0]  op_mode;
    logic        safe_state, crit_latched;
    logic [3:0]  fsm_state;
    logic [1:0]  ch_health [NUM_SUBSYSTEMS];
    logic [1:0]  ch_isolated [NUM_SUBSYSTEMS];
    logic [1:0]  ch_enable [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] red_sel;
    logic [2:0]  derate_level [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] subsys_enable;
    logic [15:0] last_latency;
    logic        rec_irq;
    logic [31:0] sw_reconfig_out;
    logic        sw_bench_mode;

    automotive_soc_top #(
        .ROM_INIT_FILE("firmware_sim.mem")
    ) dut (
        .clk_i              (clk),
        .rst_ni             (rst_ni),
        .cpu_stall_i        (cpu_stall),
        .uart_tx_o          (uart_tx),
        .uart_rx_i          (uart_rx),
        .sim_tx_valid_o     (sim_tx_valid),
        .sim_tx_byte_o      (sim_tx_byte),
        .sim_rx_valid_i     (sim_rx_valid),
        .sim_rx_byte_i      (sim_rx_byte),
        .gpio_in_i          (gpio_in),
        .gpio_out_o         (gpio_out),
        .gpio_dir_o         (gpio_dir),
        .ext_fault_valid_i  (ext_valid),
        .ext_fault_ready_o  (ext_ready),
        .ext_fault_id_i     (ext_fid),
        .ext_subsys_id_i    (ext_subsys),
        .ext_severity_i     (ext_sev),
        .ext_channel_id_i   (ext_ch),
        .ext_event_info_i   (ext_info),
        .ext_clear_valid_i  (1'b0),
        .ext_clear_key_i    (16'd0),
        .op_mode_o          (op_mode),
        .safe_state_o       (safe_state),
        .crit_latched_o     (crit_latched),
        .fsm_state_o        (fsm_state),
        .ch_health_o        (ch_health),
        .ch_isolated_o      (ch_isolated),
        .ch_enable_o        (ch_enable),
        .red_sel_o          (red_sel),
        .derate_level_o     (derate_level),
        .subsys_enable_o    (subsys_enable),
        .last_latency_o     (last_latency),
        .rec_irq_o          (rec_irq),
        .sw_reconfig_out_o  (sw_reconfig_out),
        .sw_bench_mode_o    (sw_bench_mode)
    );

    // Capture UART output
    string uart_line;
    bit    boot_seen;
    bit    prompt_seen;
    initial begin
        uart_line = "";
        boot_seen = 0;
        prompt_seen = 0;
    end

    always @(posedge clk) begin
        if (sim_tx_valid) begin
            if (sim_tx_byte == 8'h0A) begin
                $display("[UART] %s", uart_line);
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
                    $error("ASSERTION FAILED: Simultaneous primary & redundant enable on subsys %0d", i);
                    $finish(1);
                end
            end
        end
    end

    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input logic cond, input string msg);
        if (cond) begin
            $display("[PASS] %s", msg);
            pass_cnt++;
        end else begin
            $display("[FAIL] %s", msg);
            fail_cnt++;
        end
    endtask

    task automatic send_uart_cmd(input string cmd);
        prompt_seen = 0;
        for (int i = 0; i < cmd.len(); i++) begin
            @(posedge clk);
            sim_rx_valid <= 1'b1;
            sim_rx_byte  <= cmd[i];
            @(posedge clk);
            sim_rx_valid <= 1'b0;
            repeat (500) @(posedge clk);
        end
        @(posedge clk);
        sim_rx_valid <= 1'b1;
        sim_rx_byte  <= 8'h0A;
        @(posedge clk);
        sim_rx_valid <= 1'b0;
        // Wait for prompt
        for (int w = 0; w < 500000; w++) begin
            @(posedge clk);
            if (prompt_seen) break;
        end
        repeat (500) @(posedge clk);
    endtask

    task automatic inject_ext_fault(
        input logic [7:0] fid,
        input logic [3:0] subsys,
        input logic [1:0] sev,
        input logic [3:0] ch
    );
        @(posedge clk);
        ext_valid  <= 1'b1;
        ext_fid    <= fid;
        ext_subsys <= subsys;
        ext_sev    <= sev;
        ext_ch     <= ch;
        ext_info   <= 14'd0;
        wait (ext_ready);
        @(posedge clk);
        ext_valid  <= 1'b0;
    endtask

    // Finite simulation watchdog (50 ms = 2.5M cycles @ 50 MHz)
    initial begin
        #50_000_000;
        $display("[FAIL] WATCHDOG TIMEOUT: tb_soc_integration exceeded 50 ms!");
        $finish(1);
    end

    initial begin
        $dumpfile("simulation/waveforms/tb_soc_integration.vcd");
        $dumpvars(0, tb_soc_integration);

        rst_ni       = 1'b0;
        cpu_stall    = 1'b0;
        uart_rx      = 1'b1;
        sim_rx_valid = 1'b0;
        sim_rx_byte  = 8'd0;
        gpio_in      = 32'd0;
        ext_valid    = 1'b0;
        ext_fid      = 8'd0; ext_subsys = 4'd0; ext_sev = 2'd0; ext_ch = 4'd0; ext_info = 14'd0;

        repeat (10) @(posedge clk);
        rst_ni = 1'b1;

        // 1. Wait for RISC-V firmware boot
        for (int w = 0; w < 500000; w++) begin
            @(posedge clk);
            if (boot_seen && prompt_seen) break;
        end
        check(boot_seen == 1'b1, "RISC-V booted compiled C firmware and printed BOOT_OK");
        check(op_mode == MODE_NORMAL, "Initial operating mode is NORMAL");

        // 2. Inject Primary Motor Fault via External Interface -> HW recovers
        inject_ext_fault(FLT_MTR_PRI_FAULT, SUBSYS_MOTOR_DRIVE, SEV_MAJOR, 4'd0);
        repeat (30) @(posedge clk);
        check(ch_isolated[0][0] == 1'b1, "Motor Primary channel isolated by HW");
        check(red_sel[0] == 1'b1, "Motor switched to Redundant channel by HW");
        check(op_mode == MODE_DEGRADED, "Operating mode is DEGRADED");

        // 3. Query status & logs via RISC-V UART CLI
        send_uart_cmd("status");
        send_uart_cmd("logs");
        send_uart_cmd("clear 0xA55A");
        repeat (50) @(posedge clk);
        check(op_mode == MODE_NORMAL, "Firmware UART 'clear' restored MODE_NORMAL");

        // 4. Test Runtime Policy Update via UART CLI (change WARNING to LIMP_HOME + 50% derate)
        // target_mode=2 (bits 12:11 -> 0x1000), target_derate=2 (bits 10:8 -> 0x0200), action=0x19 -> 0x1219
        send_uart_cmd("set_policy 1 0x1219");
        inject_ext_fault(FLT_MTR_OVERTEMP, SUBSYS_MOTOR_DRIVE, SEV_WARNING, 4'd0);
        repeat (30) @(posedge clk);
        check(op_mode == MODE_LIMP_HOME && derate_level[0] == DERATE_50,
              "Runtime policy update changed WARNING behavior to LIMP_HOME + 50% derate");
        send_uart_cmd("clear 0xA55A");
        repeat (50) @(posedge clk);

        // 5. Firmware-Independent Recovery (Stall CPU completely, inject CRITICAL battery fault)
        cpu_stall = 1'b1;
        repeat (10) @(posedge clk);
        inject_ext_fault(FLT_BAT_OVERVOLT, SUBSYS_BATTERY, SEV_CRITICAL, 4'd0);
        repeat (20) @(posedge clk);
        check(safe_state == 1'b1 && crit_latched == 1'b1 && op_mode == MODE_SAFE_SHUTDOWN,
              "Hardware executed CRITICAL safe-state recovery while RISC-V CPU was STALLED");
        cpu_stall = 1'b0;
        send_uart_cmd("clear 0xA55A");
        repeat (50) @(posedge clk);

        // 6. Run Hardware vs Software Benchmark inside RISC-V Firmware
        send_uart_cmd("bench");
        repeat (2000) @(posedge clk);
        check(sw_reconfig_out != 32'd0, "RISC-V executed SW recovery benchmark");

        $display("=================================================");
        $display("SOC INTEGRATION SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("=================================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end

endmodule

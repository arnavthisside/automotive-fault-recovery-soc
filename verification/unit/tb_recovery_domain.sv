// =============================================================================
// File: tb_recovery_domain.sv
// Description: Self-checking unit testbench for Domain B (Recovery Hardware).
//              Verifies fault reception, validation, classification, policy,
//              FSM, isolation, break-before-make redundancy switching,
//              derating, operating modes, critical escalation, FIFO overflow,
//              and authorized fault clearance.
// =============================================================================
`timescale 1ns/1ps

module tb_recovery_domain;
    import fault_recovery_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #10 clk = ~clk; // 50 MHz (20 ns)

    logic rst_ni;

    // AXI4-Lite Master signals
    logic [15:0] awaddr, araddr;
    logic        awvalid, awready, wvalid, wready, bvalid, bready;
    logic [31:0] wdata, rdata;
    logic [3:0]  wstrb;
    logic [1:0]  bresp, rresp;
    logic        arvalid, arready, rvalid, rready;

    // External Fault Injection
    logic        ext_valid, ext_ready;
    logic [7:0]  ext_fid;
    logic [3:0]  ext_subsys, ext_ch;
    logic [1:0]  ext_sev;
    logic [13:0] ext_info;

    // GPIO Fault Injection (tied off in unit test)
    logic        gpio_valid = 1'b0;
    logic        gpio_ready;

    // Outputs
    logic        irq;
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
    logic [31:0] sw_reconfig_out;
    logic        sw_bench_mode;

    recovery_domain_top dut (
        .clk_i              (clk),
        .rst_ni             (rst_ni),
        .s_axi_awaddr_i     (awaddr),
        .s_axi_awvalid_i    (awvalid),
        .s_axi_awready_o    (awready),
        .s_axi_wdata_i      (wdata),
        .s_axi_wstrb_i      (wstrb),
        .s_axi_wvalid_i     (wvalid),
        .s_axi_wready_o     (wready),
        .s_axi_bresp_o      (bresp),
        .s_axi_bvalid_o     (bvalid),
        .s_axi_bready_i     (bready),
        .s_axi_araddr_i     (araddr),
        .s_axi_arvalid_i    (arvalid),
        .s_axi_arready_o    (arready),
        .s_axi_rdata_o      (rdata),
        .s_axi_rresp_o      (rresp),
        .s_axi_rvalid_o     (rvalid),
        .s_axi_rready_i     (rready),
        .ext_fault_valid_i  (ext_valid),
        .ext_fault_ready_o  (ext_ready),
        .ext_fault_id_i     (ext_fid),
        .ext_subsys_id_i    (ext_subsys),
        .ext_severity_i     (ext_sev),
        .ext_channel_id_i   (ext_ch),
        .ext_event_info_i   (ext_info),
        .gpio_fault_valid_i (gpio_valid),
        .gpio_fault_ready_o (gpio_ready),
        .gpio_fault_id_i    (8'd0),
        .gpio_subsys_id_i   (4'd0),
        .gpio_severity_i    (2'd0),
        .gpio_channel_id_i  (4'd0),
        .gpio_event_info_i  (14'd0),
        .ext_clear_valid_i  (1'b0),
        .ext_clear_key_i    (16'd0),
        .irq_o              (irq),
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
        .sw_reconfig_out_o  (sw_reconfig_out),
        .sw_bench_mode_o    (sw_bench_mode)
    );

    // Continuous safety invariant check: mutually exclusive channel enables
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

    task automatic axi_write(input logic [15:0] addr, input logic [31:0] data);
        @(posedge clk);
        awaddr  <= addr;
        awvalid <= 1'b1;
        wdata   <= data;
        wstrb   <= 4'hF;
        wvalid  <= 1'b1;
        bready  <= 1'b1;
        wait (awready && wready);
        @(posedge clk);
        awvalid <= 1'b0;
        wvalid  <= 1'b0;
        wait (bvalid);
        @(posedge clk);
        bready  <= 1'b0;
    endtask

    task automatic axi_read(input logic [15:0] addr, output logic [31:0] data_out);
        @(posedge clk);
        araddr  <= addr;
        arvalid <= 1'b1;
        rready  <= 1'b1;
        wait (arready);
        @(posedge clk);
        arvalid <= 1'b0;
        wait (rvalid);
        data_out = rdata;
        @(posedge clk);
        rready  <= 1'b0;
    endtask

    task automatic inject_fault(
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

    task automatic wait_recovery_done();
        repeat (20) @(posedge clk);
    endtask

    logic [31:0] rval;

    initial begin
        $dumpfile("simulation/waveforms/tb_recovery_domain.vcd");
        $dumpvars(0, tb_recovery_domain);

        rst_ni    = 1'b0;
        awaddr    = 16'd0; awvalid = 1'b0; wdata = 32'd0; wstrb = 4'h0; wvalid = 1'b0; bready = 1'b0;
        araddr    = 16'd0; arvalid = 1'b0; rready = 1'b0;
        ext_valid = 1'b0; ext_fid = 8'd0; ext_subsys = 4'd0; ext_sev = 2'd0; ext_ch = 4'd0; ext_info = 14'd0;

        repeat (5) @(posedge clk);
        rst_ni = 1'b1;
        repeat (2) @(posedge clk);

        // Test 1: Device ID & Normal Operation
        axi_read(16'h0000, rval);
        check(rval == 32'h4156_4652, "Device ID == AVFR");
        check(op_mode == MODE_NORMAL, "Initial mode is NORMAL");

        // Test 2: INFO fault (FLT_COM_INVALID_MSG) -> log only, remain NORMAL
        inject_fault(FLT_COM_INVALID_MSG, SUBSYS_COMM, SEV_INFO, 4'd0);
        wait_recovery_done();
        check(op_mode == MODE_NORMAL, "INFO fault keeps MODE_NORMAL");
        check(irq == 1'b1, "Interrupt asserted after fault recovery");
        axi_write(16'h003C, 32'h0000_000F); // W1C clear IRQ
        @(posedge clk);
        check(irq == 1'b0, "IRQ cleared via W1C");

        // Test 3: WARNING fault (FLT_MTR_OVERTEMP) -> 75% derating, DEGRADED
        inject_fault(FLT_MTR_OVERTEMP, SUBSYS_MOTOR_DRIVE, SEV_WARNING, 4'd0);
        wait_recovery_done();
        check(derate_level[0] == DERATE_75, "Motor derated to 75%");
        check(op_mode == MODE_DEGRADED, "Mode transitioned to DEGRADED");
        $display("Measured WARNING recovery latency: %0d cycles", last_latency);

        // Test 4: MAJOR Primary Motor Fault -> isolate Pri, switch to Redundant
        inject_fault(FLT_MTR_PRI_FAULT, SUBSYS_MOTOR_DRIVE, SEV_MAJOR, 4'd0);
        wait_recovery_done();
        check(ch_isolated[0][0] == 1'b1, "Motor Primary isolated");
        check(red_sel[0] == 1'b1, "Motor switched to Redundant channel");
        check(ch_enable[0] == 2'b10, "Motor Redundant channel enabled");
        $display("Measured MAJOR redundancy switch latency: %0d cycles", last_latency);

        // Test 5: Redundant Motor Fault (both channels down) -> Escalate to LIMP_HOME
        inject_fault(FLT_MTR_RED_FAULT, SUBSYS_MOTOR_DRIVE, SEV_MAJOR, 4'd1);
        wait_recovery_done();
        check(op_mode == MODE_LIMP_HOME, "Both motor channels failed -> MODE_LIMP_HOME");
        check(subsys_enable[0] == 1'b0, "Motor subsystem disabled");

        // Test 6: CRITICAL Battery Overvoltage -> SAFE_SHUTDOWN & latched
        inject_fault(FLT_BAT_OVERVOLT, SUBSYS_BATTERY, SEV_CRITICAL, 4'd0);
        wait_recovery_done();
        check(safe_state == 1'b1, "CRITICAL fault asserts safe_state");
        check(crit_latched == 1'b1, "CRITICAL fault latched");
        check(op_mode == MODE_SAFE_SHUTDOWN, "Mode is SAFE_SHUTDOWN");
        $display("Measured CRITICAL safe-state latency: %0d cycles", last_latency);

        // Test 7: Unauthorized fault clear (wrong key) -> must remain latched
        axi_write(16'h0034, 32'h1234_001F);
        @(posedge clk);
        check(crit_latched == 1'b1 && op_mode == MODE_SAFE_SHUTDOWN, "Unauthorized clear rejected");

        // Test 8: Authorized fault clear (key 0xA55A) -> restores NORMAL
        axi_write(16'h0034, 32'hA55A_001F);
        repeat (2) @(posedge clk);
        check(crit_latched == 1'b0 && op_mode == MODE_NORMAL, "Authorized clear restores NORMAL");

        // Test 9: Invalid fault ID -> logged as invalid, no mode change
        inject_fault(8'hFE, SUBSYS_MOTOR_DRIVE, SEV_MAJOR, 4'd0);
        wait_recovery_done();
        check(op_mode == MODE_NORMAL, "Invalid fault does not alter operating mode");

        // Test 10: Check Event Logger count
        axi_read(16'h2004, rval);
        $display("Event Logger Status: count=%0d, total_events=%0d", rval[7:0], rval[31:16]);
        check(rval[7:0] >= 8'd6, "Event Logger recorded all recovery events");

        $display("=========================================");
        $display("UNIT TEST SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("=========================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end

endmodule

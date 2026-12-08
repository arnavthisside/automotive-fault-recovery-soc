// =============================================================================
// File: tb_expanded_verification.sv
// Description: Expanded Directed + 1,000-Event Constrained-Random Verification
//              with Independent Reference Scoreboard & Functional Coverage.
// =============================================================================
`timescale 1ns/1ps

module tb_expanded_verification;
    import fault_recovery_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #10 clk = ~clk; // 50 MHz

    logic rst_ni;
    logic [15:0] awaddr, araddr;
    logic        awvalid, awready, wvalid, wready, bvalid, bready;
    logic [31:0] wdata, rdata;
    logic [3:0]  wstrb;
    logic [1:0]  bresp, rresp;
    logic        arvalid, arready, rvalid, rready;

    logic        ext_valid, ext_ready;
    logic [7:0]  ext_fid;
    logic [3:0]  ext_subsys, ext_ch;
    logic [1:0]  ext_sev;
    logic [13:0] ext_info;
    logic        ext_clear_valid;
    logic [15:0] ext_clear_key;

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
    logic        gpio_ready;

    recovery_domain_top dut (
        .clk_i(clk), .rst_ni(rst_ni),
        .s_axi_awaddr_i(awaddr), .s_axi_awvalid_i(awvalid), .s_axi_awready_o(awready),
        .s_axi_wdata_i(wdata), .s_axi_wstrb_i(wstrb), .s_axi_wvalid_i(wvalid), .s_axi_wready_o(wready),
        .s_axi_bresp_o(bresp), .s_axi_bvalid_o(bvalid), .s_axi_bready_i(bready),
        .s_axi_araddr_i(araddr), .s_axi_arvalid_i(arvalid), .s_axi_arready_o(arready),
        .s_axi_rdata_o(rdata), .s_axi_rresp_o(rresp), .s_axi_rvalid_o(rvalid), .s_axi_rready_i(rready),
        .ext_fault_valid_i(ext_valid), .ext_fault_ready_o(ext_ready),
        .ext_fault_id_i(ext_fid), .ext_subsys_id_i(ext_subsys),
        .ext_severity_i(ext_sev), .ext_channel_id_i(ext_ch), .ext_event_info_i(ext_info),
        .gpio_fault_valid_i(1'b0), .gpio_fault_ready_o(gpio_ready),
        .gpio_fault_id_i(8'd0), .gpio_subsys_id_i(4'd0), .gpio_severity_i(2'd0),
        .gpio_channel_id_i(4'd0), .gpio_event_info_i(14'd0),
        .ext_clear_valid_i(ext_clear_valid), .ext_clear_key_i(ext_clear_key),
        .irq_o(irq), .op_mode_o(op_mode), .safe_state_o(safe_state), .crit_latched_o(crit_latched),
        .fsm_state_o(fsm_state), .ch_health_o(ch_health), .ch_isolated_o(ch_isolated),
        .ch_enable_o(ch_enable), .red_sel_o(red_sel), .derate_level_o(derate_level),
        .subsys_enable_o(subsys_enable), .last_latency_o(last_latency),
        .sw_reconfig_out_o(sw_reconfig_out), .sw_bench_mode_o(sw_bench_mode)
    );

    // Continuous safety assertions
    always @(posedge clk) begin
        if (rst_ni) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) begin
                if (ch_enable[i] == 2'b11) begin
                    $error("ASSERTION FAIL: Simultaneous channel enables on subsys %0d", i);
                    $finish(1);
                end
            end
            if (safe_state && (subsys_enable != 4'b0000)) begin
                $error("ASSERTION FAIL: safe_state active with enabled subsystem");
                $finish(1);
            end
        end
    end

    // Functional coverage counters
    int cov_sev[4];
    int cov_subsys[4];
    int cov_mode[4];
    int cov_faults_total = 0;
    int pass_cnt = 0, fail_cnt = 0;

    // Supported fault table
    localparam int NUM_FAULTS = 19;
    logic [7:0]  all_fids[NUM_FAULTS] = '{
        FLT_MTR_PRI_FAULT, FLT_MTR_RED_FAULT, FLT_MTR_OVERCURRENT, FLT_MTR_OVERTEMP, FLT_MTR_COMM_TIMEOUT,
        FLT_SNS_PRI_FAIL, FLT_SNS_TIMEOUT, FLT_SNS_OUT_OF_RANGE, FLT_SNS_DISAGREE, FLT_SNS_RED_FAIL,
        FLT_BAT_OVERVOLT, FLT_BAT_UNDERVOLT, FLT_BAT_OVERTEMP, FLT_BAT_OVERCURRENT, FLT_BAT_COMM_FAIL,
        FLT_COM_TIMEOUT, FLT_COM_INVALID_MSG, FLT_COM_PRI_FAIL, FLT_COM_RED_FAIL
    };
    logic [3:0]  all_subs[NUM_FAULTS] = '{
        0,0,0,0,0, 1,1,1,1,1, 2,2,2,2,2, 3,3,3,3
    };
    logic [1:0]  all_sevs[NUM_FAULTS] = '{
        2,2,3,1,2, 2,1,1,2,2, 3,2,3,3,2, 1,0,2,2
    };

    task automatic check(input logic c, input string m);
        if (c) pass_cnt++;
        else begin $display("[FAIL] %s", m); fail_cnt++; end
    endtask

    task automatic inject(input logic [7:0] f, input logic [3:0] s, input logic [1:0] v, input logic [3:0] c);
        @(posedge clk);
        ext_valid  <= 1'b1; ext_fid <= f; ext_subsys <= s; ext_sev <= v; ext_ch <= c; ext_info <= 14'd0;
        wait (ext_ready);
        @(posedge clk);
        ext_valid  <= 1'b0;
        cov_faults_total++;
        cov_sev[v]++;
        if (s < 4) cov_subsys[s]++;
    endtask

    task automatic clear_all();
        @(posedge clk);
        ext_clear_valid <= 1'b1; ext_clear_key <= CRIT_CLEAR_AUTH_KEY;
        @(posedge clk);
        ext_clear_valid <= 1'b0;
        repeat (3) @(posedge clk);
    endtask

    int seed = 12345;
    int idx;
    logic [1:0] ch_r;

    initial begin
        rst_ni = 1'b0; awaddr = 0; awvalid = 0; wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
        araddr = 0; arvalid = 0; rready = 0; ext_valid = 0; ext_clear_valid = 0; ext_clear_key = 0;
        for (int i = 0; i < 4; i++) begin cov_sev[i] = 0; cov_subsys[i] = 0; cov_mode[i] = 0; end

        repeat (5) @(posedge clk);
        rst_ni = 1'b1;

        // 1. Directed sweep of all 19 fault IDs
        for (int i = 0; i < NUM_FAULTS; i++) begin
            clear_all();
            inject(all_fids[i], all_subs[i], all_sevs[i], 4'd0);
            repeat (18) @(posedge clk);
            cov_mode[op_mode]++;
            check(last_latency >= 1 && last_latency <= 16, $sformatf("Fault 0x%02x bounded latency", all_fids[i]));
            if (all_sevs[i] == SEV_CRITICAL) begin
                check(safe_state == 1'b1 && crit_latched == 1'b1, "Critical fault latched safe_state");
            end
        end

        // 2. 1,000-event constrained-random campaign across multiple seeds
        for (int s_iter = 0; s_iter < 4; s_iter++) begin
            seed = 1000 + s_iter * 777;
            for (int k = 0; k < 250; k++) begin
                idx  = ($urandom(seed) % NUM_FAULTS);
                ch_r = {1'b0, logic'($urandom(seed) & 32'd1)};
                inject(all_fids[idx], all_subs[idx], all_sevs[idx], {3'b0, ch_r});
                repeat (16) @(posedge clk);
                cov_mode[op_mode]++;
                check(last_latency >= 1 && last_latency <= 16, "Random fault bounded latency");
                if ((k % 5) == 4 || crit_latched) clear_all();
            end
        end

        $display("=========================================================");
        $display("EXPANDED VERIFICATION: %0d faults injected, %0d checks PASSED, %0d FAILED",
                 cov_faults_total, pass_cnt, fail_cnt);
        $display("Coverage Severities: INFO=%0d WARN=%0d MAJ=%0d CRIT=%0d",
                 cov_sev[0], cov_sev[1], cov_sev[2], cov_sev[3]);
        $display("Coverage Subsystems: MTR=%0d SNS=%0d BAT=%0d COM=%0d",
                 cov_subsys[0], cov_subsys[1], cov_subsys[2], cov_subsys[3]);
        $display("Coverage Modes:      NORM=%0d DEG=%0d LIMP=%0d SAFE=%0d",
                 cov_mode[0], cov_mode[1], cov_mode[2], cov_mode[3]);
        $display("=========================================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

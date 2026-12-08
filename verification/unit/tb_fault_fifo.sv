// =============================================================================
// File: tb_fault_fifo.sv
// Description: Unit testbench for Fault Event FIFO (overflow, critical bypass).
// =============================================================================
`timescale 1ns/1ps

module tb_fault_fifo;
    import fault_recovery_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #10 clk = ~clk;

    logic rst_ni, sw_clear;
    logic push_valid, push_ready, pop_valid, pop_ready;
    fault_event_t push_evt, pop_evt, crit_evt;
    logic crit_valid, crit_ack;
    logic empty, full, ovf_sticky;
    logic [4:0] count;
    logic [7:0] dropped;

    fault_event_fifo #(.DEPTH(4)) dut (
        .clk_i(clk), .rst_ni(rst_ni), .sw_clear_i(sw_clear),
        .push_valid_i(push_valid), .push_ready_o(push_ready), .push_event_i(push_evt),
        .pop_valid_o(pop_valid), .pop_ready_i(pop_ready), .pop_event_o(pop_evt),
        .crit_bypass_valid_o(crit_valid), .crit_bypass_ack_i(crit_ack), .crit_bypass_event_o(crit_evt),
        .empty_o(empty), .full_o(full), .overflow_sticky_o(ovf_sticky),
        .count_o(count), .dropped_cnt_o(dropped)
    );

    int pass_cnt = 0, fail_cnt = 0;
    task automatic check(input logic c, input string m);
        if (c) begin $display("[PASS] %s", m); pass_cnt++; end
        else   begin $display("[FAIL] %s", m); fail_cnt++; end
    endtask

    initial begin
        rst_ni = 1'b0; sw_clear = 1'b0; push_valid = 1'b0; pop_ready = 1'b0; crit_ack = 1'b0;
        push_evt = '0;
        repeat (3) @(posedge clk);
        rst_ni = 1'b1;
        check(empty == 1'b1, "FIFO initially empty");

        // Fill FIFO (depth 4)
        for (int i = 0; i < 4; i++) begin
            @(posedge clk);
            push_valid <= 1'b1;
            push_evt.valid <= 1'b1;
            push_evt.fault_id <= 8'(i + 1);
            push_evt.severity <= SEV_WARNING;
        end
        @(posedge clk);
        push_valid <= 1'b0;
        @(posedge clk);
        check(full == 1'b1 && count == 5'd4, "FIFO full after 4 pushes");

        // Push non-critical when full -> overflow sticky & dropped=1
        @(posedge clk);
        push_valid <= 1'b1;
        push_evt.fault_id <= 8'h11;
        push_evt.severity <= SEV_INFO;
        @(posedge clk);
        push_valid <= 1'b0;
        @(posedge clk);
        check(ovf_sticky == 1'b1 && dropped == 8'd1, "Non-critical overflow sets sticky flag & dropped=1");

        // Push CRITICAL when full -> must NOT drop, activates crit_bypass_valid
        @(posedge clk);
        push_valid <= 1'b1;
        push_evt.fault_id <= FLT_BAT_OVERVOLT;
        push_evt.severity <= SEV_CRITICAL;
        @(posedge clk);
        push_valid <= 1'b0;
        @(posedge clk);
        check(crit_valid == 1'b1 && crit_evt.fault_id == FLT_BAT_OVERVOLT, "Critical event captured in bypass when FIFO full");

        $display("FIFO UNIT TEST: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

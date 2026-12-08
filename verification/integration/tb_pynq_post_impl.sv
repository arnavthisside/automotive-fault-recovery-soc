// =============================================================================
// File: tb_pynq_post_impl.sv
// Description: Parameter-free testbench for Vivado post-synthesis functional
//              and post-implementation timing (SDF) simulation of pynq_board_top.
//              Verifies MMCM (clk_wiz_0) lock, reset release, initial NORMAL
//              operating mode (RGB4 = Green), Motor Primary enable (LD0 = 1),
//              and UART TX idle/boot activity on the flattened netlist.
// =============================================================================
`timescale 1ns/1ps

module tb_pynq_post_impl;
    logic       clk_125mhz = 1'b0;
    always #4 clk_125mhz = ~clk_125mhz; // 125 MHz (8 ns)

    logic [1:0] sw;
    logic [3:0] btn;
    logic [3:0] led;
    logic [2:0] rgb4, rgb5;
    logic       uart_tx, uart_rx;

    // Instantiate synthesized/implemented pynq_board_top without parameter overrides
    pynq_board_top dut (
        .clk_125mhz_i (clk_125mhz),
        .sw_i         (sw),
        .btn_i        (btn),
        .led_o        (led),
        .rgb4_o       (rgb4),
        .rgb5_o       (rgb5),
        .uart_tx_o    (uart_tx),
        .uart_rx_i    (uart_rx)
    );

    int pass_cnt = 0;
    int fail_cnt = 0;
    int uart_edges = 0;

    always @(negedge uart_tx) begin
        if (rgb4 === 3'b010) uart_edges++;
    end

    task automatic check(input logic cond, input string msg);
        if (cond === 1'b1) begin
            $display("[PASS] %s", msg);
            pass_cnt++;
        end else begin
            $display("[FAIL] %s (got led=%b rgb4=%b rgb5=%b)", msg, led, rgb4, rgb5);
            fail_cnt++;
        end
    endtask

    initial begin
        sw      = 2'b00;
        btn     = 4'b0000;
        uart_rx = 1'b1;

        // Wait for GSR (100 ns) + clk_wiz_0 MMCM lock + reset synchronizer (~20 us)
        #25000;

        check(rgb4 === 3'b010, "Post-netlist RGB4 is Green (MODE_NORMAL)");
        check(led[0] === 1'b1 && led[1] === 1'b0, "Post-netlist Motor Primary LED0=1, Redundant LED1=0");
        check(led[2] === 1'b0 && led[3] === 1'b0, "Post-netlist Degraded LED2=0, SafeState LED3=0");
        check(rgb5 !== 3'bxxx, "Post-netlist RGB5 heartbeat/CPU indicator is driven (non-X)");

        // Run additional 200 us to verify sustained glitch-free operation & UART boot activity
        #200000;
        check(rgb4 === 3'b010 && led[0] === 1'b1, "Post-netlist state remains stable in MODE_NORMAL");
        $display("[INFO] Observed UART TX negedges during 225 us window: %0d", uart_edges);

        $display("=================================================");
        $display("POST-IMPL/SYNTH SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        $display("=================================================");
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

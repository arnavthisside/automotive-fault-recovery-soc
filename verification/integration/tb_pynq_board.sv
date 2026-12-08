// =============================================================================
// File: tb_pynq_board.sv
// Description: XSim / Verilator testbench for pynq_board_top (switches, buttons,
//              debouncing, LEDs, RGB operating mode indicator).
// =============================================================================
`timescale 1ns/1ps

module tb_pynq_board;
    logic       clk_125mhz = 1'b0;
    always #4 clk_125mhz = ~clk_125mhz; // 125 MHz (8 ns)

    logic [1:0] sw;
    logic [3:0] btn;
    logic [3:0] led;
    logic [2:0] rgb4, rgb5;
    logic       uart_tx, uart_rx;

    pynq_board_top #(
        .ROM_INIT_FILE      ("firmware_sim.mem"),
        .DEBOUNCE_CYC       (4),
        .ENABLE_DEBUG_CORES (1'b0)
    ) dut (
        .clk_125mhz_i (clk_125mhz),
        .sw_i         (sw),
        .btn_i        (btn),
        .led_o        (led),
        .rgb4_o       (rgb4),
        .rgb5_o       (rgb5),
        .uart_tx_o    (uart_tx),
        .uart_rx_i    (uart_rx)
    );

    int pass_cnt = 0, fail_cnt = 0;
    task automatic check(input logic c, input string m);
        if (c) begin $display("[PASS] %s", m); pass_cnt++; end
        else   begin $display("[FAIL] %s", m); fail_cnt++; end
    endtask

    initial begin
        sw = 2'b00; btn = 4'b0001; uart_rx = 1'b1; // Hold BTN0 reset
        #200;
        btn = 4'b0000;
        #1000;

        check(rgb4 == 3'b010, "RGB4 is Green (MODE_NORMAL)");
        check(led[0] == 1'b1 && led[1] == 1'b0, "Motor Primary LED0 ON");

        // Press BTN2 (Major fault on Motor)
        btn = 4'b0100; #400; btn = 4'b0000; #1000;
        check(led[0] == 1'b0 && led[1] == 1'b1 && led[2] == 1'b1, "Motor switched to Redundant LED1 ON + Degraded LED2 ON");
        check(rgb4 == 3'b110, "RGB4 is Yellow (MODE_DEGRADED)");

        // Switch to Battery (SW=10) & Press BTN3 (Critical fault)
        sw = 2'b10; #200;
        btn = 4'b1000; #400; btn = 4'b0000; #1000;
        check(led[3] == 1'b1 && rgb4 == 3'b100, "Critical fault -> LED3 ON & RGB4 Red (SAFE_SHUTDOWN)");

        $display("PYNQ BOARD WRAPPER TEST: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

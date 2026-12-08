// =============================================================================
// File: axi_uart.sv
// Description: AXI4-Lite UART peripheral (0x2000_0000) with full TX/RX serial
//              shift registers (2-FF RX sync), configurable baud divider,
//              and simulation fast-path taps.
// =============================================================================
module axi_uart #(
    parameter int unsigned DEFAULT_BAUD_DIV = 434 // 50 MHz / 115200
)(
    input  logic        clk_i,
    input  logic        rst_ni,

    // AXI4-Lite Slave Interface
    input  logic [31:0] s_axi_awaddr_i,
    input  logic        s_axi_awvalid_i,
    output logic        s_axi_awready_o,
    input  logic [31:0] s_axi_wdata_i,
    input  logic [3:0]  s_axi_wstrb_i,
    input  logic        s_axi_wvalid_i,
    output logic        s_axi_wready_o,
    output logic [1:0]  s_axi_bresp_o,
    output logic        s_axi_bvalid_o,
    input  logic        s_axi_bready_i,

    input  logic [31:0] s_axi_araddr_i,
    input  logic        s_axi_arvalid_i,
    output logic        s_axi_arready_o,
    output logic [31:0] s_axi_rdata_o,
    output logic [1:0]  s_axi_rresp_o,
    output logic        s_axi_rvalid_o,
    input  logic        s_axi_rready_i,

    // Serial pins
    output logic        uart_tx_o,
    input  logic        uart_rx_i,

    // Simulation fast-path tap & host RX injection
    output logic        sim_tx_valid_o,
    output logic [7:0]  sim_tx_byte_o,
    input  logic        sim_rx_valid_i,
    input  logic [7:0]  sim_rx_byte_i,

    output logic        irq_o
);

    logic [15:0] baud_div_q;
    logic [31:0] ctrl_q;

    // TX state
    logic [9:0]  tx_shift_q;
    logic [3:0]  tx_bit_cnt_q;
    logic [15:0] tx_baud_cnt_q;
    logic        tx_busy_q;

    // Serial RX deserializer state (2-FF synchronized)
    (* ASYNC_REG = "TRUE" *) logic        rx_sync1_q, rx_sync2_q;
    logic        rx_busy_q;
    logic [3:0]  rx_bit_cnt_q;
    logic [15:0] rx_baud_cnt_q;
    logic [7:0]  rx_shift_q;
    logic        serial_rx_done;
    logic [7:0]  serial_rx_byte;

    // RX FIFO (64-byte)
    logic [7:0]  rx_fifo [0:63];
    logic [5:0]  rx_wr_ptr_q, rx_rd_ptr_q;
    logic [6:0]  rx_count_q;

    wire rx_empty = (rx_count_q == 7'd0);
    wire rx_full  = (rx_count_q == 7'd64);

    assign uart_tx_o = tx_busy_q ? tx_shift_q[0] : 1'b1;
    assign irq_o     = ctrl_q[0] && !rx_empty;

    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign s_axi_bresp_o   = 2'b00;
    assign s_axi_arready_o = !s_axi_rvalid_o;
    assign s_axi_rresp_o   = 2'b00;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            baud_div_q     <= DEFAULT_BAUD_DIV[15:0];
            ctrl_q         <= 32'd0;
            tx_shift_q     <= 10'h3FF;
            tx_bit_cnt_q   <= 4'd0;
            tx_baud_cnt_q  <= 16'd0;
            tx_busy_q      <= 1'b0;
            rx_sync1_q     <= 1'b1;
            rx_sync2_q     <= 1'b1;
            rx_busy_q      <= 1'b0;
            rx_bit_cnt_q   <= 4'd0;
            rx_baud_cnt_q  <= 16'd0;
            rx_shift_q     <= 8'd0;
            serial_rx_done <= 1'b0;
            serial_rx_byte <= 8'd0;
            rx_wr_ptr_q    <= 6'd0;
            rx_rd_ptr_q    <= 6'd0;
            rx_count_q     <= 7'd0;
            s_axi_bvalid_o <= 1'b0;
            s_axi_rvalid_o <= 1'b0;
            s_axi_rdata_o  <= 32'd0;
            sim_tx_valid_o <= 1'b0;
            sim_tx_byte_o  <= 8'd0;
        end else begin
            sim_tx_valid_o <= 1'b0;
            serial_rx_done <= 1'b0;

            rx_sync1_q <= uart_rx_i;
            rx_sync2_q <= rx_sync1_q;

            if (s_axi_bvalid_o && s_axi_bready_i) s_axi_bvalid_o <= 1'b0;
            if (s_axi_rvalid_o && s_axi_rready_i) s_axi_rvalid_o <= 1'b0;

            // TX serializer
            if (tx_busy_q) begin
                if (tx_baud_cnt_q >= baud_div_q - 16'd1) begin
                    tx_baud_cnt_q <= 16'd0;
                    tx_shift_q    <= {1'b1, tx_shift_q[9:1]};
                    if (tx_bit_cnt_q == 4'd9) begin
                        tx_busy_q <= 1'b0;
                    end else begin
                        tx_bit_cnt_q <= tx_bit_cnt_q + 4'd1;
                    end
                end else begin
                    tx_baud_cnt_q <= tx_baud_cnt_q + 16'd1;
                end
            end

            // Serial RX deserializer
            if (!rx_busy_q) begin
                if (rx_sync2_q == 1'b0) begin
                    rx_busy_q     <= 1'b1;
                    rx_bit_cnt_q  <= 4'd0;
                    rx_baud_cnt_q <= {1'b0, baud_div_q[15:1]}; // Half-bit sample
                end
            end else begin
                if (rx_baud_cnt_q >= baud_div_q - 16'd1) begin
                    rx_baud_cnt_q <= 16'd0;
                    if (rx_bit_cnt_q == 4'd0) begin
                        // Start bit check
                        if (rx_sync2_q == 1'b0) rx_bit_cnt_q <= 4'd1;
                        else rx_busy_q <= 1'b0;
                    end else if (rx_bit_cnt_q <= 4'd8) begin
                        rx_shift_q   <= {rx_sync2_q, rx_shift_q[7:1]};
                        rx_bit_cnt_q <= rx_bit_cnt_q + 4'd1;
                    end else begin
                        // Stop bit
                        rx_busy_q <= 1'b0;
                        if (rx_sync2_q == 1'b1) begin
                            serial_rx_done <= 1'b1;
                            serial_rx_byte <= rx_shift_q;
                        end
                    end
                end else begin
                    rx_baud_cnt_q <= rx_baud_cnt_q + 16'd1;
                end
            end

            // Host/sim RX push or Serial RX push
            if ((sim_rx_valid_i || serial_rx_done) && !rx_full) begin
                rx_fifo[rx_wr_ptr_q] <= sim_rx_valid_i ? sim_rx_byte_i : serial_rx_byte;
                rx_wr_ptr_q          <= rx_wr_ptr_q + 6'd1;
                rx_count_q           <= rx_count_q + 7'd1;
            end

            // AXI Write
            if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) begin
                s_axi_bvalid_o <= 1'b1;
                case (s_axi_awaddr_i[4:0])
                    5'h00: begin
                        sim_tx_valid_o <= 1'b1;
                        sim_tx_byte_o  <= s_axi_wdata_i[7:0];
                        if (!tx_busy_q) begin
                            tx_shift_q    <= {1'b1, s_axi_wdata_i[7:0], 1'b0};
                            tx_bit_cnt_q  <= 4'd0;
                            tx_baud_cnt_q <= 16'd0;
                            tx_busy_q     <= 1'b1;
                        end
                    end
                    5'h0C: ctrl_q     <= s_axi_wdata_i;
                    5'h10: baud_div_q <= s_axi_wdata_i[15:0];
                    default: ;
                endcase
            end

            // AXI Read
            if (s_axi_arvalid_i && s_axi_arready_o) begin
                s_axi_rvalid_o <= 1'b1;
                case (s_axi_araddr_i[4:0])
                    5'h04: begin
                        if (!rx_empty) begin
                            s_axi_rdata_o <= {24'd0, rx_fifo[rx_rd_ptr_q]};
                            rx_rd_ptr_q   <= rx_rd_ptr_q + 6'd1;
                            if (!((sim_rx_valid_i || serial_rx_done) && !rx_full)) begin
                                rx_count_q <= rx_count_q - 7'd1;
                            end
                        end else begin
                            s_axi_rdata_o <= 32'd0;
                        end
                    end
                    5'h08: s_axi_rdata_o <= {28'd0, rx_full, !rx_empty, !tx_busy_q, tx_busy_q};
                    5'h0C: s_axi_rdata_o <= ctrl_q;
                    5'h10: s_axi_rdata_o <= {16'd0, baud_div_q};
                    default: s_axi_rdata_o <= 32'd0;
                endcase
            end
        end
    end

endmodule

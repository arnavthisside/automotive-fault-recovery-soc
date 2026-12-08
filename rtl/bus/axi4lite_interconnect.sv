// =============================================================================
// File: axi4lite_interconnect.sv
// Description: 1-Master, 6-Slave AXI4-Lite Interconnect with address decoding
//              and SLVERR response for unmapped regions.
// =============================================================================
module axi4lite_interconnect #(
    parameter int unsigned NUM_SLAVES = 7
)(
    input  logic        clk_i,
    input  logic        rst_ni,

    // Master port (from CPU bridge)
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

    // Slave ports
    output logic [31:0]             m_axi_awaddr_o  [NUM_SLAVES],
    output logic [NUM_SLAVES-1:0]   m_axi_awvalid_o,
    input  logic [NUM_SLAVES-1:0]   m_axi_awready_i,
    output logic [31:0]             m_axi_wdata_o   [NUM_SLAVES],
    output logic [3:0]              m_axi_wstrb_o   [NUM_SLAVES],
    output logic [NUM_SLAVES-1:0]   m_axi_wvalid_o,
    input  logic [NUM_SLAVES-1:0]   m_axi_wready_i,
    input  logic [1:0]              m_axi_bresp_i   [NUM_SLAVES],
    input  logic [NUM_SLAVES-1:0]   m_axi_bvalid_i,
    output logic [NUM_SLAVES-1:0]   m_axi_bready_o,

    output logic [31:0]             m_axi_araddr_o  [NUM_SLAVES],
    output logic [NUM_SLAVES-1:0]   m_axi_arvalid_o,
    input  logic [NUM_SLAVES-1:0]   m_axi_arready_i,
    input  logic [31:0]             m_axi_rdata_i   [NUM_SLAVES],
    input  logic [1:0]              m_axi_rresp_i   [NUM_SLAVES],
    input  logic [NUM_SLAVES-1:0]   m_axi_rvalid_i,
    output logic [NUM_SLAVES-1:0]   m_axi_rready_o
);

    localparam logic [1:0] AXI_SLVERR = 2'b10;

    function automatic logic [2:0] decode_addr(input logic [31:0] addr);
        if (addr[31:15] == 17'h0000_0)                          return 3'd0; // 0x0000_0000 - 0x0000_7FFF: ROM
        else if (addr[31:15] == {16'h1000, 1'b0})                return 3'd1; // 0x1000_0000 - 0x1000_7FFF: SRAM
        else if (addr[31:12] == 20'h2000_0)                     return 3'd2; // 0x2000_0000: UART
        else if (addr[31:12] == 20'h2000_1)                     return 3'd3; // 0x2000_1000: Timer
        else if (addr[31:12] == 20'h2000_2)                     return 3'd4; // 0x2000_2000: GPIO
        else if (addr[31:16] == 16'h4000 && addr[15:12] <= 4'h2)return 3'd5; // 0x4000_0000 - 0x4000_2FFF: Recovery
        else if (addr[31:16] == 16'h4000 && addr[15:12] == 4'h3)return 3'd6; // 0x4000_3000 - 0x4000_3FFF: Monitoring
        else                                                    return 3'd7; // Unmapped
    endfunction

    logic [2:0] wr_sel, rd_sel;
    logic       wr_err_bvalid_q, rd_err_rvalid_q;

    assign wr_sel = decode_addr(s_axi_awaddr_i);
    assign rd_sel = decode_addr(s_axi_araddr_i);

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            wr_err_bvalid_q <= 1'b0;
            rd_err_rvalid_q <= 1'b0;
        end else begin
            if (wr_err_bvalid_q && s_axi_bready_i) wr_err_bvalid_q <= 1'b0;
            else if (s_axi_awvalid_i && s_axi_wvalid_i && (wr_sel == 3'd7)) wr_err_bvalid_q <= 1'b1;

            if (rd_err_rvalid_q && s_axi_rready_i) rd_err_rvalid_q <= 1'b0;
            else if (s_axi_arvalid_i && (rd_sel == 3'd7)) rd_err_rvalid_q <= 1'b1;
        end
    end

    always_comb begin
        for (int i = 0; i < NUM_SLAVES; i++) begin
            m_axi_awaddr_o[i]  = s_axi_awaddr_i;
            m_axi_wdata_o[i]   = s_axi_wdata_i;
            m_axi_wstrb_o[i]   = s_axi_wstrb_i;
            m_axi_araddr_o[i]  = s_axi_araddr_i;
            m_axi_awvalid_o[i] = (wr_sel == i[2:0]) ? s_axi_awvalid_i : 1'b0;
            m_axi_wvalid_o[i]  = (wr_sel == i[2:0]) ? s_axi_wvalid_i  : 1'b0;
            m_axi_bready_o[i]  = (wr_sel == i[2:0]) ? s_axi_bready_i  : 1'b0;
            m_axi_arvalid_o[i] = (rd_sel == i[2:0]) ? s_axi_arvalid_i : 1'b0;
            m_axi_rready_o[i]  = (rd_sel == i[2:0]) ? s_axi_rready_i  : 1'b0;
        end

        if (wr_sel < NUM_SLAVES[2:0]) begin
            s_axi_awready_o = m_axi_awready_i[wr_sel];
            s_axi_wready_o  = m_axi_wready_i[wr_sel];
            s_axi_bresp_o   = m_axi_bresp_i[wr_sel];
            s_axi_bvalid_o  = m_axi_bvalid_i[wr_sel];
        end else begin
            s_axi_awready_o = !wr_err_bvalid_q && s_axi_wvalid_i;
            s_axi_wready_o  = !wr_err_bvalid_q && s_axi_awvalid_i;
            s_axi_bresp_o   = AXI_SLVERR;
            s_axi_bvalid_o  = wr_err_bvalid_q;
        end

        if (rd_sel < NUM_SLAVES[2:0]) begin
            s_axi_arready_o = m_axi_arready_i[rd_sel];
            s_axi_rdata_o   = m_axi_rdata_i[rd_sel];
            s_axi_rresp_o   = m_axi_rresp_i[rd_sel];
            s_axi_rvalid_o  = m_axi_rvalid_i[rd_sel];
        end else begin
            s_axi_arready_o = !rd_err_rvalid_q;
            s_axi_rdata_o   = 32'hDEAD_BEEF;
            s_axi_rresp_o   = AXI_SLVERR;
            s_axi_rvalid_o  = rd_err_rvalid_q;
        end
    end

endmodule

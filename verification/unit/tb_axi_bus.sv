// =============================================================================
// File: tb_axi_bus.sv
// Description: Unit testbench for AXI4-Lite Master Bridge, Interconnect,
//              Data SRAM byte strobes, and SLVERR on ROM write / unmapped addr.
// =============================================================================
`timescale 1ns/1ps

module tb_axi_bus;
    logic clk;
    initial clk = 1'b0;
    always #10 clk = ~clk;

    logic rst_ni;
    logic        mem_valid, mem_instr, mem_ready;
    logic [31:0] mem_addr, mem_wdata, mem_rdata;
    logic [3:0]  mem_wstrb;

    logic [31:0] m_awaddr, m_wdata, m_araddr, m_rdata;
    logic [3:0]  m_wstrb;
    logic [1:0]  m_bresp, m_rresp;
    logic        m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    logic        m_arvalid, m_arready, m_rvalid, m_rready;

    localparam int NUM_SLAVES = 6;
    logic [31:0]           s_awaddr  [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_awvalid, s_awready;
    logic [31:0]           s_wdata   [NUM_SLAVES];
    logic [3:0]            s_wstrb   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_wvalid, s_wready;
    logic [1:0]            s_bresp   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_bvalid, s_bready;
    logic [31:0]           s_araddr  [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_arvalid, s_arready;
    logic [31:0]           s_rdata   [NUM_SLAVES];
    logic [1:0]            s_rresp   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_rvalid, s_rready;

    axi4lite_master_bridge u_bridge (
        .clk_i(clk), .rst_ni(rst_ni),
        .mem_valid_i(mem_valid), .mem_instr_i(mem_instr), .mem_ready_o(mem_ready),
        .mem_addr_i(mem_addr), .mem_wdata_i(mem_wdata), .mem_wstrb_i(mem_wstrb), .mem_rdata_o(mem_rdata),
        .m_axi_awaddr_o(m_awaddr), .m_axi_awvalid_o(m_awvalid), .m_axi_awready_i(m_awready),
        .m_axi_wdata_o(m_wdata), .m_axi_wstrb_o(m_wstrb), .m_axi_wvalid_o(m_wvalid), .m_axi_wready_i(m_wready),
        .m_axi_bresp_i(m_bresp), .m_axi_bvalid_i(m_bvalid), .m_axi_bready_o(m_bready),
        .m_axi_araddr_o(m_araddr), .m_axi_arvalid_o(m_arvalid), .m_axi_arready_i(m_arready),
        .m_axi_rdata_i(m_rdata), .m_axi_rresp_i(m_rresp), .m_axi_rvalid_i(m_rvalid), .m_axi_rready_o(m_rready)
    );

    axi4lite_interconnect #(.NUM_SLAVES(NUM_SLAVES)) u_ic (
        .clk_i(clk), .rst_ni(rst_ni),
        .s_axi_awaddr_i(m_awaddr), .s_axi_awvalid_i(m_awvalid), .s_axi_awready_o(m_awready),
        .s_axi_wdata_i(m_wdata), .s_axi_wstrb_i(m_wstrb), .s_axi_wvalid_i(m_wvalid), .s_axi_wready_o(m_wready),
        .s_axi_bresp_o(m_bresp), .s_axi_bvalid_o(m_bvalid), .s_axi_bready_i(m_bready),
        .s_axi_araddr_i(m_araddr), .s_axi_arvalid_i(m_arvalid), .s_axi_arready_o(m_arready),
        .s_axi_rdata_o(m_rdata), .s_axi_rresp_o(m_rresp), .s_axi_rvalid_o(m_rvalid), .s_axi_rready_i(m_rready),
        .m_axi_awaddr_o(s_awaddr), .m_axi_awvalid_o(s_awvalid), .m_axi_awready_i(s_awready),
        .m_axi_wdata_o(s_wdata), .m_axi_wstrb_o(s_wstrb), .m_axi_wvalid_o(s_wvalid), .m_axi_wready_i(s_wready),
        .m_axi_bresp_i(s_bresp), .m_axi_bvalid_i(s_bvalid), .m_axi_bready_o(s_bready),
        .m_axi_araddr_o(s_araddr), .m_axi_arvalid_o(s_arvalid), .m_axi_arready_i(s_arready),
        .m_axi_rdata_i(s_rdata), .m_axi_rresp_i(s_rresp), .m_axi_rvalid_i(s_rvalid), .m_axi_rready_o(s_rready)
    );

    instr_rom #(.WORDS(1024)) u_rom (
        .clk_i(clk), .rst_ni(rst_ni),
        .s_axi_awaddr_i(s_awaddr[0]), .s_axi_awvalid_i(s_awvalid[0]), .s_axi_awready_o(s_awready[0]),
        .s_axi_wdata_i(s_wdata[0]), .s_axi_wstrb_i(s_wstrb[0]), .s_axi_wvalid_i(s_wvalid[0]), .s_axi_wready_o(s_wready[0]),
        .s_axi_bresp_o(s_bresp[0]), .s_axi_bvalid_o(s_bvalid[0]), .s_axi_bready_i(s_bready[0]),
        .s_axi_araddr_i(s_araddr[0]), .s_axi_arvalid_i(s_arvalid[0]), .s_axi_arready_o(s_arready[0]),
        .s_axi_rdata_o(s_rdata[0]), .s_axi_rresp_o(s_rresp[0]), .s_axi_rvalid_o(s_rvalid[0]), .s_axi_rready_i(s_rready[0])
    );

    data_sram #(.WORDS(1024)) u_sram (
        .clk_i(clk), .rst_ni(rst_ni),
        .s_axi_awaddr_i(s_awaddr[1]), .s_axi_awvalid_i(s_awvalid[1]), .s_axi_awready_o(s_awready[1]),
        .s_axi_wdata_i(s_wdata[1]), .s_axi_wstrb_i(s_wstrb[1]), .s_axi_wvalid_i(s_wvalid[1]), .s_axi_wready_o(s_wready[1]),
        .s_axi_bresp_o(s_bresp[1]), .s_axi_bvalid_o(s_bvalid[1]), .s_axi_bready_i(s_bready[1]),
        .s_axi_araddr_i(s_araddr[1]), .s_axi_arvalid_i(s_arvalid[1]), .s_axi_arready_o(s_arready[1]),
        .s_axi_rdata_o(s_rdata[1]), .s_axi_rresp_o(s_rresp[1]), .s_axi_rvalid_o(s_rvalid[1]), .s_axi_rready_i(s_rready[1])
    );

    // Tie off unused slaves 2..5
    genvar g;
    generate
        for (g = 2; g < 6; g++) begin : gen_tie
            assign s_awready[g] = 1'b1;
            assign s_wready[g]  = 1'b1;
            assign s_bresp[g]   = 2'b00;
            assign s_bvalid[g]  = 1'b0;
            assign s_arready[g] = 1'b1;
            assign s_rdata[g]   = 32'd0;
            assign s_rresp[g]   = 2'b00;
            assign s_rvalid[g]  = 1'b0;
        end
    endgenerate

    int pass_cnt = 0, fail_cnt = 0;
    task automatic check(input logic c, input string m);
        if (c) begin $display("[PASS] %s", m); pass_cnt++; end
        else   begin $display("[FAIL] %s", m); fail_cnt++; end
    endtask

    task automatic bus_tx(input logic [31:0] addr, input logic [31:0] wdata, input logic [3:0] wstrb, output logic [31:0] rdata, output logic [1:0] resp);
        @(posedge clk);
        mem_valid <= 1'b1;
        mem_instr <= 1'b0;
        mem_addr  <= addr;
        mem_wdata <= wdata;
        mem_wstrb <= wstrb;
        wait (mem_ready);
        rdata = mem_rdata;
        resp  = (|wstrb) ? m_bresp : m_rresp;
        @(posedge clk);
        mem_valid <= 1'b0;
    endtask

    logic [31:0] rd;
    logic [1:0]  rsp;

    initial begin
        rst_ni = 1'b0; mem_valid = 1'b0; mem_addr = 32'd0; mem_wdata = 32'd0; mem_wstrb = 4'd0;
        repeat (4) @(posedge clk);
        rst_ni = 1'b1;

        // 1. Write & Read SRAM
        bus_tx(32'h1000_0000, 32'h1234_5678, 4'hF, rd, rsp);
        check(rsp == 2'b00, "SRAM full word write OKAY");
        bus_tx(32'h1000_0000, 32'd0, 4'h0, rd, rsp);
        check(rd == 32'h1234_5678 && rsp == 2'b00, "SRAM readback matches 0x12345678");

        // 2. Partial byte strobe write
        bus_tx(32'h1000_0000, 32'hAABB_CCDD, 4'b0010, rd, rsp);
        bus_tx(32'h1000_0000, 32'd0, 4'h0, rd, rsp);
        check(rd == 32'h1234_CC78, "SRAM byte strobe [1] updated only byte 1");

        // 3. Write to ROM -> SLVERR
        bus_tx(32'h0000_0000, 32'hFFFF_FFFF, 4'hF, rd, rsp);
        check(rsp == 2'b10, "ROM write returns SLVERR");

        // 4. Unmapped address -> SLVERR
        bus_tx(32'hDEAD_0000, 32'd0, 4'h0, rd, rsp);
        check(rsp == 2'b10 && rd == 32'hDEAD_BEEF, "Unmapped read returns SLVERR");

        $display("AXI BUS TEST: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
        if (fail_cnt > 0) $finish(1);
        $finish(0);
    end
endmodule

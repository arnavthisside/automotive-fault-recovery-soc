// =============================================================================
// File: data_sram.sv
// Description: 32 KB (8192 x 32-bit) Data SRAM with byte-write strobes and
//              AXI4-Lite slave interface. Structured for Vivado BRAM inference.
// =============================================================================
module data_sram #(
    parameter int unsigned WORDS = 8192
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
    input  logic        s_axi_rready_i
);

    localparam int unsigned ADDR_W = $clog2(WORDS);
    (* ram_style = "block" *) logic [31:0] mem [0:WORDS-1];

    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign s_axi_bresp_o   = 2'b00;

    wire [ADDR_W-1:0] wr_idx = s_axi_awaddr_i[ADDR_W+1:2];
    wire [ADDR_W-1:0] rd_idx = s_axi_araddr_i[ADDR_W+1:2];

    // Synchronous BRAM write & read (no reset on RAM array or rdata)
    always_ff @(posedge clk_i) begin
        if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) begin
            if (s_axi_wstrb_i[0]) mem[wr_idx][7:0]   <= s_axi_wdata_i[7:0];
            if (s_axi_wstrb_i[1]) mem[wr_idx][15:8]  <= s_axi_wdata_i[15:8];
            if (s_axi_wstrb_i[2]) mem[wr_idx][23:16] <= s_axi_wdata_i[23:16];
            if (s_axi_wstrb_i[3]) mem[wr_idx][31:24] <= s_axi_wdata_i[31:24];
        end
        if (s_axi_arvalid_i && s_axi_arready_o) begin
            s_axi_rdata_o <= mem[rd_idx];
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            s_axi_bvalid_o <= 1'b0;
        end else begin
            if (s_axi_bvalid_o && s_axi_bready_i) s_axi_bvalid_o <= 1'b0;
            else if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) s_axi_bvalid_o <= 1'b1;
        end
    end

    assign s_axi_arready_o = !s_axi_rvalid_o;
    assign s_axi_rresp_o   = 2'b00;

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            s_axi_rvalid_o <= 1'b0;
        end else begin
            if (s_axi_rvalid_o && s_axi_rready_i) s_axi_rvalid_o <= 1'b0;
            else if (s_axi_arvalid_i && s_axi_arready_o) s_axi_rvalid_o <= 1'b1;
        end
    end

endmodule

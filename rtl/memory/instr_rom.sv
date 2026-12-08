// =============================================================================
// File: instr_rom.sv
// Description: 32 KB (8192 x 32-bit) Instruction ROM with AXI4-Lite slave port.
//              Structured for clean Xilinx Block RAM inference.
// =============================================================================
module instr_rom #(
    parameter int unsigned WORDS     = 8192,
    parameter string       INIT_FILE = "firmware_sim.mem"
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

    initial begin
        for (int i = 0; i < WORDS; i++) mem[i] = 32'h0000_0013; // NOP
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem);
        end
    end

    // Reject writes to ROM with SLVERR
    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign s_axi_bresp_o   = 2'b10; // SLVERR

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            s_axi_bvalid_o <= 1'b0;
        end else begin
            if (s_axi_bvalid_o && s_axi_bready_i) s_axi_bvalid_o <= 1'b0;
            else if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) s_axi_bvalid_o <= 1'b1;
        end
    end

    // Synchronous BRAM-friendly read (no reset on data register)
    assign s_axi_arready_o = !s_axi_rvalid_o;
    assign s_axi_rresp_o   = 2'b00;

    always_ff @(posedge clk_i) begin
        if (s_axi_arvalid_i && s_axi_arready_o) begin
            s_axi_rdata_o <= mem[s_axi_araddr_i[ADDR_W+1:2]];
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            s_axi_rvalid_o <= 1'b0;
        end else begin
            if (s_axi_rvalid_o && s_axi_rready_i) begin
                s_axi_rvalid_o <= 1'b0;
            end else if (s_axi_arvalid_i && s_axi_arready_o) begin
                s_axi_rvalid_o <= 1'b1;
            end
        end
    end

endmodule

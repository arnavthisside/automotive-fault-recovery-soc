// =============================================================================
// File: axi_timer.sv
// Description: AXI4-Lite 32-bit Timer peripheral (0x2000_1000) with compare
//              match and interrupt generation.
// =============================================================================
module axi_timer (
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

    output logic        irq_o
);

    logic [31:0] count_q;
    logic [31:0] cmp_q;
    logic [1:0]  ctrl_q; // [0]=enable, [1]=irq_en
    logic        match_q;

    assign irq_o           = ctrl_q[1] && match_q;
    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign s_axi_bresp_o   = 2'b00;
    assign s_axi_arready_o = !s_axi_rvalid_o;
    assign s_axi_rresp_o   = 2'b00;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            count_q        <= 32'd0;
            cmp_q          <= 32'hFFFF_FFFF;
            ctrl_q         <= 2'b01; // enabled by default
            match_q        <= 1'b0;
            s_axi_bvalid_o <= 1'b0;
            s_axi_rvalid_o <= 1'b0;
            s_axi_rdata_o  <= 32'd0;
        end else begin
            if (s_axi_bvalid_o && s_axi_bready_i) s_axi_bvalid_o <= 1'b0;
            if (s_axi_rvalid_o && s_axi_rready_i) s_axi_rvalid_o <= 1'b0;

            if (ctrl_q[0]) begin
                count_q <= count_q + 32'd1;
                if (count_q == cmp_q) begin
                    match_q <= 1'b1;
                end
            end

            if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) begin
                s_axi_bvalid_o <= 1'b1;
                case (s_axi_awaddr_i[3:0])
                    4'h0: count_q <= s_axi_wdata_i;
                    4'h4: cmp_q   <= s_axi_wdata_i;
                    4'h8: ctrl_q  <= s_axi_wdata_i[1:0];
                    4'hC: if (s_axi_wdata_i[0]) match_q <= 1'b0;
                    default: ;
                endcase
            end

            if (s_axi_arvalid_i && s_axi_arready_o) begin
                s_axi_rvalid_o <= 1'b1;
                case (s_axi_araddr_i[3:0])
                    4'h0: s_axi_rdata_o <= count_q;
                    4'h4: s_axi_rdata_o <= cmp_q;
                    4'h8: s_axi_rdata_o <= {30'd0, ctrl_q};
                    4'hC: s_axi_rdata_o <= {31'd0, match_q};
                    default: s_axi_rdata_o <= 32'd0;
                endcase
            end
        end
    end

endmodule

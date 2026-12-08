// =============================================================================
// File: axi4lite_master_bridge.sv
// Description: Protocol-correct bridge from PicoRV32 native memory interface
//              (mem_valid/mem_ready/mem_wstrb) to AXI4-Lite Master.
// =============================================================================
module axi4lite_master_bridge (
    input  logic        clk_i,
    input  logic        rst_ni,

    // PicoRV32 Native Memory Interface
    input  logic        mem_valid_i,
    input  logic        mem_instr_i,
    output logic        mem_ready_o,
    input  logic [31:0] mem_addr_i,
    input  logic [31:0] mem_wdata_i,
    input  logic [3:0]  mem_wstrb_i,
    output logic [31:0] mem_rdata_o,

    // AXI4-Lite Master Interface
    output logic [31:0] m_axi_awaddr_o,
    output logic        m_axi_awvalid_o,
    input  logic        m_axi_awready_i,
    output logic [31:0] m_axi_wdata_o,
    output logic [3:0]  m_axi_wstrb_o,
    output logic        m_axi_wvalid_o,
    input  logic        m_axi_wready_i,
    input  logic [1:0]  m_axi_bresp_i,
    input  logic        m_axi_bvalid_i,
    output logic        m_axi_bready_o,

    output logic [31:0] m_axi_araddr_o,
    output logic        m_axi_arvalid_o,
    input  logic        m_axi_arready_i,
    input  logic [31:0] m_axi_rdata_i,
    input  logic [1:0]  m_axi_rresp_i,
    input  logic        m_axi_rvalid_i,
    output logic        m_axi_rready_o
);

    typedef enum logic [2:0] {
        ST_IDLE    = 3'd0,
        ST_WR_ADDR = 3'd1,
        ST_WR_RESP = 3'd2,
        ST_RD_ADDR = 3'd3,
        ST_RD_DATA = 3'd4
    } bridge_state_e;

    bridge_state_e state_q;
    logic aw_done_q, w_done_q;

    assign m_axi_awaddr_o = mem_addr_i;
    assign m_axi_wdata_o  = mem_wdata_i;
    assign m_axi_wstrb_o  = mem_wstrb_i;
    assign m_axi_araddr_o = mem_addr_i;

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            state_q         <= ST_IDLE;
            aw_done_q       <= 1'b0;
            w_done_q        <= 1'b0;
            mem_ready_o     <= 1'b0;
            mem_rdata_o     <= 32'd0;
            m_axi_awvalid_o <= 1'b0;
            m_axi_wvalid_o  <= 1'b0;
            m_axi_bready_o  <= 1'b0;
            m_axi_arvalid_o <= 1'b0;
            m_axi_rready_o  <= 1'b0;
        end else begin
            mem_ready_o <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    aw_done_q <= 1'b0;
                    w_done_q  <= 1'b0;
                    if (mem_valid_i && !mem_ready_o) begin
                        if (|mem_wstrb_i) begin
                            m_axi_awvalid_o <= 1'b1;
                            m_axi_wvalid_o  <= 1'b1;
                            state_q         <= ST_WR_ADDR;
                        end else begin
                            m_axi_arvalid_o <= 1'b1;
                            state_q         <= ST_RD_ADDR;
                        end
                    end
                end

                ST_WR_ADDR: begin
                    if (m_axi_awvalid_o && m_axi_awready_i) begin
                        m_axi_awvalid_o <= 1'b0;
                        aw_done_q       <= 1'b1;
                    end
                    if (m_axi_wvalid_o && m_axi_wready_i) begin
                        m_axi_wvalid_o <= 1'b0;
                        w_done_q       <= 1'b1;
                    end
                    if ((aw_done_q || (m_axi_awvalid_o && m_axi_awready_i)) &&
                        (w_done_q  || (m_axi_wvalid_o  && m_axi_wready_i))) begin
                        m_axi_bready_o <= 1'b1;
                        state_q        <= ST_WR_RESP;
                    end
                end

                ST_WR_RESP: begin
                    if (m_axi_bvalid_i && m_axi_bready_o) begin
                        m_axi_bready_o <= 1'b0;
                        mem_ready_o    <= 1'b1;
                        state_q        <= ST_IDLE;
                    end
                end

                ST_RD_ADDR: begin
                    if (m_axi_arvalid_o && m_axi_arready_i) begin
                        m_axi_arvalid_o <= 1'b0;
                        m_axi_rready_o  <= 1'b1;
                        state_q         <= ST_RD_DATA;
                    end
                end

                ST_RD_DATA: begin
                    if (m_axi_rvalid_i && m_axi_rready_o) begin
                        m_axi_rready_o <= 1'b0;
                        mem_rdata_o    <= m_axi_rdata_i;
                        mem_ready_o    <= 1'b1;
                        state_q        <= ST_IDLE;
                    end
                end

                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule

// =============================================================================
// File: hw_event_logger.sv
// Description: Synthesizable 64-entry circular Hardware Event Logger.
//              Non-blocking writes, sticky overflow indicator, and MMIO read.
// =============================================================================
module hw_event_logger
    import fault_recovery_pkg::*;
#(
    parameter int unsigned DEPTH = EVENT_LOG_DEPTH
)(
    input  logic             clk_i,
    input  logic             rst_ni,

    // Control
    input  logic             log_en_i,
    input  logic             clear_log_i,
    input  logic             overwrite_on_full_i,

    // Write port (from Recovery Decision FSM)
    input  logic             wr_en_i,
    input  event_log_entry_t wr_entry_i,

    // Read port (from MMIO)
    input  logic [5:0]       rd_index_i,
    output logic [31:0]      rd_w0_o,
    output logic [31:0]      rd_w1_o,
    output logic [31:0]      rd_w2_o,

    // Status & IRQ
    output logic [7:0]       count_o,
    output logic             empty_o,
    output logic             full_o,
    output logic             overflow_sticky_o,
    output logic [15:0]      total_events_o,
    output logic             irq_log_ovf_o
);

    localparam int unsigned ADDR_W = $clog2(DEPTH);

    event_log_entry_t mem [0:DEPTH-1];
    logic [ADDR_W-1:0] wr_ptr_q;
    logic [7:0]        count_q;
    logic              ovf_sticky_q;
    logic [15:0]       total_events_q;

    assign count_o           = count_q;
    assign empty_o           = (count_q == 8'd0);
    assign full_o            = (count_q == DEPTH[7:0]);
    assign overflow_sticky_o = ovf_sticky_q;
    assign total_events_o    = total_events_q;

    // Read mux
    event_log_entry_t rd_entry;
    assign rd_entry = mem[rd_index_i];
    assign rd_w0_o  = rd_entry[95:64];
    assign rd_w1_o  = rd_entry[63:32];
    assign rd_w2_o  = rd_entry[31:0];

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            wr_ptr_q       <= '0;
            count_q        <= 8'd0;
            ovf_sticky_q   <= 1'b0;
            total_events_q <= 16'd0;
            irq_log_ovf_o  <= 1'b0;
        end else if (clear_log_i) begin
            wr_ptr_q       <= '0;
            count_q        <= 8'd0;
            ovf_sticky_q   <= 1'b0;
            total_events_q <= 16'd0;
            irq_log_ovf_o  <= 1'b0;
        end else begin
            irq_log_ovf_o <= 1'b0;

            if (wr_en_i && log_en_i) begin
                total_events_q <= total_events_q + 16'd1;

                if (!full_o) begin
                    mem[wr_ptr_q] <= wr_entry_i;
                    wr_ptr_q      <= wr_ptr_q + 1'b1;
                    count_q       <= count_q + 8'd1;
                end else begin
                    ovf_sticky_q  <= 1'b1;
                    irq_log_ovf_o <= 1'b1;
                    if (overwrite_on_full_i) begin
                        mem[wr_ptr_q] <= wr_entry_i;
                        wr_ptr_q      <= wr_ptr_q + 1'b1;
                    end
                end
            end
        end
    end

endmodule

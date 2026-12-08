// =============================================================================
// File: fault_event_fifo.sv
// Description: Synchronous Fault Event Queue with sticky overflow detection,
//              dropped-event counter, and critical-fault bypass path so
//              critical events are never silently discarded on FIFO full.
// =============================================================================
module fault_event_fifo
    import fault_recovery_pkg::*;
#(
    parameter int unsigned DEPTH = FAULT_FIFO_DEPTH
)(
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         sw_clear_i,

    // Push interface
    input  logic         push_valid_i,
    output logic         push_ready_o,
    input  fault_event_t push_event_i,

    // Pop interface
    output logic         pop_valid_o,
    input  logic         pop_ready_i,
    output fault_event_t pop_event_o,

    // Critical bypass interface (never blocked by full FIFO)
    output logic         crit_bypass_valid_o,
    input  logic         crit_bypass_ack_i,
    output fault_event_t crit_bypass_event_o,

    // Status
    output logic         empty_o,
    output logic         full_o,
    output logic         overflow_sticky_o,
    output logic [4:0]   count_o,
    output logic [7:0]   dropped_cnt_o
);

    localparam int unsigned ADDR_W = $clog2(DEPTH);

    fault_event_t mem [0:DEPTH-1];
    logic [ADDR_W-1:0] wr_ptr, rd_ptr;
    logic [4:0]        cnt;
    logic              ovf_sticky;
    logic [7:0]        drop_cnt;

    logic is_crit_push;
    assign is_crit_push = push_valid_i && (push_event_i.severity == SEV_CRITICAL);

    assign empty_o      = (cnt == 5'd0);
    assign full_o       = (cnt == DEPTH[4:0]);
    assign count_o      = cnt;
    assign overflow_sticky_o = ovf_sticky;
    assign dropped_cnt_o     = drop_cnt;

    // Accept push if not full, OR if critical (routed to bypass when full)
    assign push_ready_o = !full_o;
    assign pop_valid_o  = !empty_o;
    assign pop_event_o  = mem[rd_ptr];

    logic do_push, do_pop;
    assign do_push = push_valid_i && !full_o;
    assign do_pop  = pop_valid_o  && pop_ready_i;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            wr_ptr              <= '0;
            rd_ptr              <= '0;
            cnt                 <= 5'd0;
            ovf_sticky          <= 1'b0;
            drop_cnt            <= 8'd0;
            crit_bypass_valid_o <= 1'b0;
            crit_bypass_event_o <= '0;
        end else if (sw_clear_i) begin
            wr_ptr              <= '0;
            rd_ptr              <= '0;
            cnt                 <= 5'd0;
            ovf_sticky          <= 1'b0;
            drop_cnt            <= 8'd0;
            crit_bypass_valid_o <= 1'b0;
            crit_bypass_event_o <= '0;
        end else begin
            if (do_push) begin
                mem[wr_ptr] <= push_event_i;
                wr_ptr      <= wr_ptr + 1'b1;
            end

            if (do_pop) begin
                rd_ptr <= rd_ptr + 1'b1;
            end

            case ({do_push, do_pop})
                2'b10:   cnt <= cnt + 5'd1;
                2'b01:   cnt <= cnt - 5'd1;
                default: cnt <= cnt;
            endcase

            // Overflow handling
            if (push_valid_i && full_o) begin
                if (is_crit_push) begin
                    // Never drop critical fault: latch into bypass slot
                    crit_bypass_valid_o <= 1'b1;
                    crit_bypass_event_o <= push_event_i;
                end else begin
                    ovf_sticky <= 1'b1;
                    if (drop_cnt != 8'hFF) begin
                        drop_cnt <= drop_cnt + 8'd1;
                    end
                end
            end else if (crit_bypass_ack_i) begin
                crit_bypass_valid_o <= 1'b0;
            end
        end
    end

endmodule

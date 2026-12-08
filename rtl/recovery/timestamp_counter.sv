// =============================================================================
// File: timestamp_counter.sv
// Description: Free-running 64-bit hardware cycle timestamp counter.
// =============================================================================
module timestamp_counter (
    input  logic        clk_i,
    input  logic        rst_ni,
    output logic [63:0] timestamp_o
);
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            timestamp_o <= 64'd0;
        end else begin
            timestamp_o <= timestamp_o + 64'd1;
        end
    end
endmodule

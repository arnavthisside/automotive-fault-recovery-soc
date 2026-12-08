// =============================================================================
// File: interrupt_gen_unit.sv
// Description: Interrupt Generation Unit with Write-1-to-Clear (W1C) status
//              and per-source enable mask.
// =============================================================================
module interrupt_gen_unit (
    input  logic       clk_i,
    input  logic       rst_ni,

    // Event pulses from Recovery Domain
    input  logic       fault_rx_pulse_i,
    input  logic       rec_done_pulse_i,
    input  logic       crit_fault_pulse_i,
    input  logic       log_ovf_pulse_i,

    // MMIO register interface
    input  logic [3:0] int_enable_i,
    input  logic [3:0] int_clear_w1c_i,
    output logic [3:0] int_status_o,

    // Interrupt output to RISC-V CPU
    output logic       irq_o
);

    logic [3:0] status_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            status_q <= 4'b0000;
        end else begin
            // Set on pulse, clear on W1C (set takes priority if simultaneous)
            status_q[0] <= fault_rx_pulse_i   ? 1'b1 : (int_clear_w1c_i[0] ? 1'b0 : status_q[0]);
            status_q[1] <= rec_done_pulse_i   ? 1'b1 : (int_clear_w1c_i[1] ? 1'b0 : status_q[1]);
            status_q[2] <= crit_fault_pulse_i ? 1'b1 : (int_clear_w1c_i[2] ? 1'b0 : status_q[2]);
            status_q[3] <= log_ovf_pulse_i    ? 1'b1 : (int_clear_w1c_i[3] ? 1'b0 : status_q[3]);
        end
    end

    assign int_status_o = status_q;
    assign irq_o        = |(status_q & int_enable_i);

endmodule

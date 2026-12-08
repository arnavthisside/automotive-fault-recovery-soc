// =============================================================================
// File: monitor_fault_event_if.sv
// Description: Ready/valid priority arbiter between Monitoring-generated fault
//              events and External/Testbench fault injection into Recovery
//              Domain. Critical faults take strict priority; winning packet is
//              held stable until accepted by dst_ready_i.
// =============================================================================
`timescale 1ns/1ps

module monitor_fault_event_if
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,

    // Source A: Monitoring Domain
    input  logic        mon_valid_i,
    output logic        mon_ready_o,
    input  logic [7:0]  mon_fault_id_i,
    input  logic [3:0]  mon_subsys_id_i,
    input  logic [1:0]  mon_severity_i,
    input  logic [3:0]  mon_channel_id_i,
    input  logic [13:0] mon_event_info_i,

    // Source B: External / Testbench Fault Injection
    input  logic        ext_valid_i,
    output logic        ext_ready_o,
    input  logic [7:0]  ext_fault_id_i,
    input  logic [3:0]  ext_subsys_id_i,
    input  logic [1:0]  ext_severity_i,
    input  logic [3:0]  ext_channel_id_i,
    input  logic [13:0] ext_event_info_i,

    // Destination: Recovery Domain External Fault Port
    output logic        dst_valid_o,
    input  logic        dst_ready_i,
    output logic [7:0]  dst_fault_id_o,
    output logic [3:0]  dst_subsys_id_o,
    output logic [1:0]  dst_severity_o,
    output logic [3:0]  dst_channel_id_o,
    output logic [13:0] dst_event_info_o
);

    typedef enum logic [1:0] { SEL_NONE = 2'd0, SEL_MON = 2'd1, SEL_EXT = 2'd2 } sel_e;
    sel_e lock_q;
    sel_e active_sel;

    logic mon_is_crit, ext_is_crit;
    assign mon_is_crit = (mon_severity_i == SEV_CRITICAL);
    assign ext_is_crit = (ext_severity_i == SEV_CRITICAL);

    always_comb begin
        // Keep current winner locked until dst_ready_i completes handshake
        if (lock_q == SEL_MON && mon_valid_i) begin
            active_sel = SEL_MON;
        end else if (lock_q == SEL_EXT && ext_valid_i) begin
            active_sel = SEL_EXT;
        end else if (mon_valid_i && ext_valid_i) begin
            // Critical takes priority; external wins ties
            if (mon_is_crit && !ext_is_crit) active_sel = SEL_MON;
            else                             active_sel = SEL_EXT;
        end else if (mon_valid_i) begin
            active_sel = SEL_MON;
        end else if (ext_valid_i) begin
            active_sel = SEL_EXT;
        end else begin
            active_sel = SEL_NONE;
        end

        dst_valid_o      = (active_sel != SEL_NONE);
        mon_ready_o      = (active_sel == SEL_MON) && dst_ready_i;
        ext_ready_o      = (active_sel == SEL_EXT) && dst_ready_i;

        if (active_sel == SEL_MON) begin
            dst_fault_id_o   = mon_fault_id_i;
            dst_subsys_id_o  = mon_subsys_id_i;
            dst_severity_o   = mon_severity_i;
            dst_channel_id_o = mon_channel_id_i;
            dst_event_info_o = mon_event_info_i;
        end else begin
            dst_fault_id_o   = ext_fault_id_i;
            dst_subsys_id_o  = ext_subsys_id_i;
            dst_severity_o   = ext_severity_i;
            dst_channel_id_o = ext_channel_id_i;
            dst_event_info_o = ext_event_info_i;
        end
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            lock_q <= SEL_NONE;
        end else begin
            if (dst_valid_o && !dst_ready_i) begin
                lock_q <= active_sel;
            end else begin
                lock_q <= SEL_NONE;
            end
        end
    end

endmodule

// =============================================================================
// File: fault_event_if.sv
// Description: Standardized Fault Event Interface with multi-source arbitration,
//              timestamp stamping, and valid/ready handshake.
//              Sources: External/TB, SW MMIO injection, GPIO fault injection.
// =============================================================================
module fault_event_if
    import fault_recovery_pkg::*;
(
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic [31:0]  timestamp_lo_i,

    // Source 0: External / Testbench digital fault interface (highest priority)
    input  logic         ext_valid_i,
    output logic         ext_ready_o,
    input  logic [7:0]   ext_fault_id_i,
    input  logic [3:0]   ext_subsys_id_i,
    input  logic [1:0]   ext_severity_i,
    input  logic [3:0]   ext_channel_id_i,
    input  logic [13:0]  ext_event_info_i,

    // Source 1: Software memory-mapped fault injection
    input  logic         sw_valid_i,
    output logic         sw_ready_o,
    input  logic [7:0]   sw_fault_id_i,
    input  logic [3:0]   sw_subsys_id_i,
    input  logic [1:0]   sw_severity_i,
    input  logic [3:0]   sw_channel_id_i,
    input  logic [13:0]  sw_event_info_i,

    // Source 2: GPIO-based fault injection
    input  logic         gpio_valid_i,
    output logic         gpio_ready_o,
    input  logic [7:0]   gpio_fault_id_i,
    input  logic [3:0]   gpio_subsys_id_i,
    input  logic [1:0]   gpio_severity_i,
    input  logic [3:0]   gpio_channel_id_i,
    input  logic [13:0]  gpio_event_info_i,

    // Downstream FIFO interface
    output fault_event_t fifo_event_o,
    output logic         fifo_valid_o,
    input  logic         fifo_ready_i,

    // Critical fault fast-path pulse
    output logic         crit_fast_pulse_o,
    output fault_event_t crit_fast_event_o
);

    fault_event_t mux_event;
    logic         mux_valid;

    // Priority arbitration: External/TB > SW MMIO > GPIO
    always_comb begin
        mux_valid        = 1'b0;
        mux_event        = '0;
        ext_ready_o      = 1'b0;
        sw_ready_o       = 1'b0;
        gpio_ready_o     = 1'b0;

        if (ext_valid_i) begin
            mux_valid            = 1'b1;
            mux_event.valid      = 1'b1;
            mux_event.fault_id   = ext_fault_id_i;
            mux_event.subsys_id  = ext_subsys_id_i;
            mux_event.severity   = ext_severity_i;
            mux_event.channel_id = ext_channel_id_i;
            mux_event.event_info = ext_event_info_i;
            mux_event.timestamp  = timestamp_lo_i;
            ext_ready_o          = fifo_ready_i || (ext_severity_i == SEV_CRITICAL);
        end else if (sw_valid_i) begin
            mux_valid            = 1'b1;
            mux_event.valid      = 1'b1;
            mux_event.fault_id   = sw_fault_id_i;
            mux_event.subsys_id  = sw_subsys_id_i;
            mux_event.severity   = sw_severity_i;
            mux_event.channel_id = sw_channel_id_i;
            mux_event.event_info = sw_event_info_i;
            mux_event.timestamp  = timestamp_lo_i;
            sw_ready_o           = fifo_ready_i || (sw_severity_i == SEV_CRITICAL);
        end else if (gpio_valid_i) begin
            mux_valid            = 1'b1;
            mux_event.valid      = 1'b1;
            mux_event.fault_id   = gpio_fault_id_i;
            mux_event.subsys_id  = gpio_subsys_id_i;
            mux_event.severity   = gpio_severity_i;
            mux_event.channel_id = gpio_channel_id_i;
            mux_event.event_info = gpio_event_info_i;
            mux_event.timestamp  = timestamp_lo_i;
            gpio_ready_o         = fifo_ready_i || (gpio_severity_i == SEV_CRITICAL);
        end
    end

    assign fifo_event_o      = mux_event;
    assign fifo_valid_o      = mux_valid;
    assign crit_fast_pulse_o = mux_valid && (mux_event.severity == SEV_CRITICAL);
    assign crit_fast_event_o = mux_event;

endmodule

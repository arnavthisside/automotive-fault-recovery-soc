// =============================================================================
// File: recovery_domain_top.sv
// Description: Top-level of Domain B (Recovery Hardware Domain) integrated with
//              the EV Subsystems Demonstration Model.
//              Operates deterministically and independently of RISC-V CPU state.
// =============================================================================
module recovery_domain_top
    import fault_recovery_pkg::*;
(
    input  logic        clk_i,
    input  logic        rst_ni,

    // AXI4-Lite Slave Interface (0x4000_0000 .. 0x4000_2FFF)
    input  logic [15:0] s_axi_awaddr_i,
    input  logic        s_axi_awvalid_i,
    output logic        s_axi_awready_o,
    input  logic [31:0] s_axi_wdata_i,
    input  logic [3:0]  s_axi_wstrb_i,
    input  logic        s_axi_wvalid_i,
    output logic        s_axi_wready_o,
    output logic [1:0]  s_axi_bresp_o,
    output logic        s_axi_bvalid_o,
    input  logic        s_axi_bready_i,

    input  logic [15:0] s_axi_araddr_i,
    input  logic        s_axi_arvalid_i,
    output logic        s_axi_arready_o,
    output logic [31:0] s_axi_rdata_o,
    output logic [1:0]  s_axi_rresp_o,
    output logic        s_axi_rvalid_o,
    input  logic        s_axi_rready_i,

    // External / Testbench Fault Injection Interface
    input  logic        ext_fault_valid_i,
    output logic        ext_fault_ready_o,
    input  logic [7:0]  ext_fault_id_i,
    input  logic [3:0]  ext_subsys_id_i,
    input  logic [1:0]  ext_severity_i,
    input  logic [3:0]  ext_channel_id_i,
    input  logic [13:0] ext_event_info_i,

    // GPIO-based Fault Injection Interface
    input  logic        gpio_fault_valid_i,
    output logic        gpio_fault_ready_o,
    input  logic [7:0]  gpio_fault_id_i,
    input  logic [3:0]  gpio_subsys_id_i,
    input  logic [1:0]  gpio_severity_i,
    input  logic [3:0]  gpio_channel_id_i,
    input  logic [13:0] gpio_event_info_i,

    // External / Board Fault Clearance (e.g., from VIO)
    input  logic        ext_clear_valid_i,
    input  logic [15:0] ext_clear_key_i,

    // Interrupt to RISC-V CPU
    output logic        irq_o,

    // Observable Hardware Outputs (for top-level / testbench / dashboard)
    output logic [1:0]  op_mode_o,
    output logic        safe_state_o,
    output logic        crit_latched_o,
    output logic [3:0]  fsm_state_o,
    output logic [1:0]  ch_health_o    [NUM_SUBSYSTEMS],
    output logic [1:0]  ch_isolated_o  [NUM_SUBSYSTEMS],
    output logic [1:0]  ch_enable_o    [NUM_SUBSYSTEMS],
    output logic [NUM_SUBSYSTEMS-1:0] red_sel_o,
    output logic [2:0]  derate_level_o [NUM_SUBSYSTEMS],
    output logic [NUM_SUBSYSTEMS-1:0] subsys_enable_o,
    output logic [15:0] last_latency_o,
    output logic [31:0] sw_reconfig_out_o,
    output logic        sw_bench_mode_o
);

    // Internal wires
    logic [63:0] timestamp;
    logic        recovery_en, sw_reset;
    logic [31:0] timeout_cycles;
    logic [3:0]  int_enable, int_clear_w1c, int_status;

    // SW Fault Injection
    logic        sw_fault_valid, sw_fault_ready;
    logic [7:0]  sw_fault_id;
    logic [3:0]  sw_fault_subsys, sw_fault_ch;
    logic [1:0]  sw_fault_sev;

    // Fault Clear
    logic        clear_req;
    logic [3:0]  clear_subsys_mask;
    logic [15:0] clear_auth_key;

    // FIFO & Critical Bypass
    fault_event_t if_to_fifo_evt, fifo_pop_evt, crit_bypass_evt, crit_fast_evt;
    logic         if_to_fifo_valid, if_to_fifo_ready;
    logic         fifo_pop_valid, fifo_pop_ready;
    logic         crit_bypass_valid, crit_bypass_ack, crit_fast_pulse;
    logic         fifo_empty, fifo_full, fifo_ovf_sticky;
    logic [4:0]   fifo_count;
    logic [7:0]   fifo_dropped;

    // Parser, Classifier, Policy
    fault_event_t active_event;
    logic         evt_is_valid, evt_is_repeated, evt_is_persistent;
    logic [7:0]   parsed_fid;
    logic [3:0]   parsed_subsys, parsed_ch;
    logic [1:0]   parsed_sev, eff_severity;
    logic [31:0]  parsed_ts;
    logic         is_critical;
    logic [31:0]  sev_policy [4];
    logic [31:0]  fault_ovr_policy;
    logic         fault_ovr_en;
    policy_entry_t active_policy;

    // Last fault per subsystem for repeated-fault detection
    logic [7:0]   last_fault_id [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] fault_active;

    // Reconfig & FSM
    logic         reconfig_req, reconfig_ack, reconfig_latch_crit;
    logic [7:0]   reconfig_action;
    logic [3:0]   reconfig_subsys, reconfig_ch;
    logic [2:0]   reconfig_derate;
    logic [1:0]   reconfig_mode, prev_mode;
    logic         fsm_busy;
    logic [7:0]   last_action;
    logic [2:0]   last_derate;
    logic [3:0]   last_status;
    logic [15:0]  max_latency;

    // Event Logger
    logic         log_en, log_clear, log_overwrite, log_wr_en;
    event_log_entry_t log_wr_entry;
    logic [5:0]   log_rd_index;
    logic [31:0]  log_rd_w0, log_rd_w1, log_rd_w2;
    logic [7:0]   log_count;
    logic         log_empty, log_full, log_ovf_sticky;
    logic [15:0]  log_total_events;

    // Interrupt pulses
    logic irq_fault_rx, irq_rec_done, irq_crit_fault, irq_log_ovf;

    // 1. Timestamp Counter
    timestamp_counter u_ts_cnt (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .timestamp_o (timestamp)
    );

    // 2. Fault Event Interface
    fault_event_if u_fault_if (
        .clk_i             (clk_i),
        .rst_ni            (rst_ni),
        .timestamp_lo_i    (timestamp[31:0]),
        .ext_valid_i       (ext_fault_valid_i),
        .ext_ready_o       (ext_fault_ready_o),
        .ext_fault_id_i    (ext_fault_id_i),
        .ext_subsys_id_i   (ext_subsys_id_i),
        .ext_severity_i    (ext_severity_i),
        .ext_channel_id_i  (ext_channel_id_i),
        .ext_event_info_i  (ext_event_info_i),
        .sw_valid_i        (sw_fault_valid),
        .sw_ready_o        (sw_fault_ready),
        .sw_fault_id_i     (sw_fault_id),
        .sw_subsys_id_i    (sw_fault_subsys),
        .sw_severity_i     (sw_fault_sev),
        .sw_channel_id_i   (sw_fault_ch),
        .sw_event_info_i   (14'd0),
        .gpio_valid_i      (gpio_fault_valid_i),
        .gpio_ready_o      (gpio_fault_ready_o),
        .gpio_fault_id_i   (gpio_fault_id_i),
        .gpio_subsys_id_i  (gpio_subsys_id_i),
        .gpio_severity_i   (gpio_severity_i),
        .gpio_channel_id_i (gpio_channel_id_i),
        .gpio_event_info_i (gpio_event_info_i),
        .fifo_event_o      (if_to_fifo_evt),
        .fifo_valid_o      (if_to_fifo_valid),
        .fifo_ready_i      (if_to_fifo_ready),
        .crit_fast_pulse_o (crit_fast_pulse),
        .crit_fast_event_o (crit_fast_evt)
    );

    // 3. Fault Event FIFO
    fault_event_fifo u_fault_fifo (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .sw_clear_i          (sw_reset),
        .push_valid_i        (if_to_fifo_valid),
        .push_ready_o        (if_to_fifo_ready),
        .push_event_i        (if_to_fifo_evt),
        .pop_valid_o         (fifo_pop_valid),
        .pop_ready_i         (fifo_pop_ready),
        .pop_event_o         (fifo_pop_evt),
        .crit_bypass_valid_o (crit_bypass_valid),
        .crit_bypass_ack_i   (crit_bypass_ack),
        .crit_bypass_event_o (crit_bypass_evt),
        .empty_o             (fifo_empty),
        .full_o              (fifo_full),
        .overflow_sticky_o   (fifo_ovf_sticky),
        .count_o             (fifo_count),
        .dropped_cnt_o       (fifo_dropped)
    );

    // Track last fault per subsystem
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) last_fault_id[i] <= 8'd0;
        end else if (clear_req && (!crit_latched_o || (clear_auth_key == CRIT_CLEAR_AUTH_KEY))) begin
            for (int i = 0; i < NUM_SUBSYSTEMS; i++) last_fault_id[i] <= 8'd0;
        end else if (log_wr_en && evt_is_valid && (parsed_subsys < NUM_SUBSYSTEMS[3:0])) begin
            last_fault_id[parsed_subsys[1:0]] <= parsed_fid;
        end
    end

    // 4. Fault Event Parser
    fault_event_parser u_parser (
        .event_i               (active_event),
        .last_fault_id_i       (last_fault_id),
        .subsys_fault_active_i (fault_active),
        .is_valid_o            (evt_is_valid),
        .is_repeated_o         (evt_is_repeated),
        .is_persistent_o       (evt_is_persistent),
        .fault_id_o            (parsed_fid),
        .subsys_id_o           (parsed_subsys),
        .severity_o            (parsed_sev),
        .channel_id_o          (parsed_ch),
        .timestamp_o           (parsed_ts)
    );

    // 5. Severity Classifier
    severity_classifier u_sev_cls (
        .fault_id_i     (parsed_fid),
        .raw_severity_i (parsed_sev),
        .is_repeated_i  (evt_is_repeated),
        .eff_severity_o (eff_severity),
        .is_critical_o  (is_critical)
    );

    // 6. Policy Lookup Engine
    policy_lookup_engine u_policy_lookup (
        .fault_id_i         (parsed_fid),
        .severity_i         (eff_severity),
        .sev_policy_i       (sev_policy),
        .fault_ovr_policy_i (fault_ovr_policy),
        .fault_ovr_en_i     (fault_ovr_en),
        .policy_o           (active_policy)
    );

    // 7. Recovery Decision FSM
    recovery_decision_fsm u_rec_fsm (
        .clk_i                 (clk_i),
        .rst_ni                (rst_ni),
        .recovery_en_i         (recovery_en),
        .sw_reset_i            (sw_reset),
        .timeout_cycles_i      (timeout_cycles),
        .fifo_valid_i          (fifo_pop_valid),
        .fifo_ready_o          (fifo_pop_ready),
        .fifo_event_i          (fifo_pop_evt),
        .crit_bypass_valid_i   (crit_bypass_valid),
        .crit_bypass_ack_o     (crit_bypass_ack),
        .crit_bypass_event_i   (crit_bypass_evt),
        .crit_fast_pulse_i     (crit_fast_pulse),
        .active_event_o        (active_event),
        .event_is_valid_i      (evt_is_valid),
        .eff_severity_i        (eff_severity),
        .is_critical_i         (is_critical),
        .policy_i              (active_policy),
        .ch_health_i           (ch_health_o),
        .red_sel_i             (red_sel_o),
        .op_mode_i             (op_mode_o),
        .reconfig_req_o        (reconfig_req),
        .reconfig_action_o     (reconfig_action),
        .reconfig_subsys_o     (reconfig_subsys),
        .reconfig_channel_o    (reconfig_ch),
        .reconfig_derate_o     (reconfig_derate),
        .reconfig_mode_o       (reconfig_mode),
        .reconfig_latch_crit_o (reconfig_latch_crit),
        .reconfig_ack_i        (reconfig_ack),
        .log_wr_en_o           (log_wr_en),
        .log_entry_o           (log_wr_entry),
        .busy_o                (fsm_busy),
        .fsm_state_o           (fsm_state_o),
        .last_action_o         (last_action),
        .last_derate_o         (last_derate),
        .last_status_o         (last_status),
        .last_latency_o        (last_latency_o),
        .max_latency_o         (max_latency),
        .irq_fault_rx_o        (irq_fault_rx),
        .irq_rec_done_o        (irq_rec_done),
        .irq_crit_fault_o      (irq_crit_fault)
    );

    // 8. Reconfiguration Controller
    logic        eff_clear_req;
    logic [3:0]  eff_clear_mask;
    logic [15:0] eff_clear_key;
    assign eff_clear_req  = clear_req || ext_clear_valid_i;
    assign eff_clear_mask = ext_clear_valid_i ? 4'hF : clear_subsys_mask;
    assign eff_clear_key  = ext_clear_valid_i ? ext_clear_key_i : clear_auth_key;

    reconfig_controller u_reconfig (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .req_i               (reconfig_req),
        .action_mask_i       (reconfig_action),
        .subsys_id_i         (reconfig_subsys),
        .channel_id_i        (reconfig_ch),
        .target_derate_i     (reconfig_derate),
        .target_mode_i       (reconfig_mode),
        .latch_crit_i        (reconfig_latch_crit),
        .ack_o               (reconfig_ack),
        .clear_req_i         (eff_clear_req),
        .clear_subsys_mask_i (eff_clear_mask),
        .clear_auth_key_i    (eff_clear_key),
        .ch_health_i         (ch_health_o),
        .ch_isolated_o       (ch_isolated_o),
        .ch_enable_o         (ch_enable_o),
        .red_sel_o           (red_sel_o),
        .derate_level_o      (derate_level_o),
        .subsys_enable_o     (subsys_enable_o),
        .op_mode_o           (op_mode_o),
        .prev_mode_o         (prev_mode),
        .safe_state_o        (safe_state_o),
        .crit_latched_o      (crit_latched_o)
    );

    // 9. EV Subsystems Demonstration Model
    logic auth_clear_pulse;
    assign auth_clear_pulse = eff_clear_req && (!crit_latched_o || (eff_clear_key == CRIT_CLEAR_AUTH_KEY));

    ev_subsystems_model u_subsystems (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .ch_isolated_i   (ch_isolated_o),
        .ch_enable_i     (ch_enable_o),
        .red_sel_i       (red_sel_o),
        .derate_level_i  (derate_level_o),
        .subsys_enable_i (subsys_enable_o),
        .op_mode_i       (op_mode_o),
        .safe_state_i    (safe_state_o),
        .clear_faults_i  (auth_clear_pulse),
        .ch_health_o     (ch_health_o),
        .fault_active_o  (fault_active)
    );

    // 10. Hardware Event Logger
    hw_event_logger u_logger (
        .clk_i              (clk_i),
        .rst_ni             (rst_ni),
        .log_en_i           (log_en),
        .clear_log_i        (log_clear),
        .overwrite_on_full_i(log_overwrite),
        .wr_en_i            (log_wr_en),
        .wr_entry_i         (log_wr_entry),
        .rd_index_i         (log_rd_index),
        .rd_w0_o            (log_rd_w0),
        .rd_w1_o            (log_rd_w1),
        .rd_w2_o            (log_rd_w2),
        .count_o            (log_count),
        .empty_o            (log_empty),
        .full_o             (log_full),
        .overflow_sticky_o  (log_ovf_sticky),
        .total_events_o     (log_total_events),
        .irq_log_ovf_o      (irq_log_ovf)
    );

    // 11. Interrupt Generation Unit
    interrupt_gen_unit u_irq_gen (
        .clk_i              (clk_i),
        .rst_ni             (rst_ni),
        .fault_rx_pulse_i   (irq_fault_rx),
        .rec_done_pulse_i   (irq_rec_done),
        .crit_fault_pulse_i (irq_crit_fault),
        .log_ovf_pulse_i    (irq_log_ovf),
        .int_enable_i       (int_enable),
        .int_clear_w1c_i    (int_clear_w1c),
        .int_status_o       (int_status),
        .irq_o              (irq_o)
    );

    // 12. Configuration & Status Register Bank (AXI4-Lite Slave)
    recovery_reg_bank u_reg_bank (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .s_axi_awaddr_i      (s_axi_awaddr_i),
        .s_axi_awvalid_i     (s_axi_awvalid_i),
        .s_axi_awready_o     (s_axi_awready_o),
        .s_axi_wdata_i       (s_axi_wdata_i),
        .s_axi_wstrb_i       (s_axi_wstrb_i),
        .s_axi_wvalid_i      (s_axi_wvalid_i),
        .s_axi_wready_o      (s_axi_wready_o),
        .s_axi_bresp_o       (s_axi_bresp_o),
        .s_axi_bvalid_o      (s_axi_bvalid_o),
        .s_axi_bready_i      (s_axi_bready_i),
        .s_axi_araddr_i      (s_axi_araddr_i),
        .s_axi_arvalid_i     (s_axi_arvalid_i),
        .s_axi_arready_o     (s_axi_arready_o),
        .s_axi_rdata_o       (s_axi_rdata_o),
        .s_axi_rresp_o       (s_axi_rresp_o),
        .s_axi_rvalid_o      (s_axi_rvalid_o),
        .s_axi_rready_i      (s_axi_rready_i),
        .recovery_en_o       (recovery_en),
        .sw_reset_o          (sw_reset),
        .sw_bench_mode_o     (sw_bench_mode_o),
        .timeout_cycles_o    (timeout_cycles),
        .int_enable_o        (int_enable),
        .int_clear_w1c_o     (int_clear_w1c),
        .sw_reconfig_out_o   (sw_reconfig_out_o),
        .sw_fault_valid_o    (sw_fault_valid),
        .sw_fault_id_o       (sw_fault_id),
        .sw_fault_subsys_o   (sw_fault_subsys),
        .sw_fault_sev_o      (sw_fault_sev),
        .sw_fault_ch_o       (sw_fault_ch),
        .clear_req_o         (clear_req),
        .clear_subsys_mask_o (clear_subsys_mask),
        .clear_auth_key_o    (clear_auth_key),
        .sev_policy_o        (sev_policy),
        .lookup_fault_id_i   (parsed_fid),
        .fault_ovr_policy_o  (fault_ovr_policy),
        .fault_ovr_en_o      (fault_ovr_en),
        .log_en_o            (log_en),
        .log_clear_o         (log_clear),
        .log_overwrite_o     (log_overwrite),
        .log_rd_index_o      (log_rd_index),
        .log_rd_w0_i         (log_rd_w0),
        .log_rd_w1_i         (log_rd_w1),
        .log_rd_w2_i         (log_rd_w2),
        .log_count_i         (log_count),
        .log_empty_i         (log_empty),
        .log_full_i          (log_full),
        .log_ovf_sticky_i    (log_ovf_sticky),
        .log_total_events_i  (log_total_events),
        .fsm_busy_i          (fsm_busy),
        .fsm_state_i         (fsm_state_o),
        .safe_state_i        (safe_state_o),
        .crit_latched_i      (crit_latched_o),
        .fault_active_i      (fault_active),
        .op_mode_i           (op_mode_o),
        .prev_mode_i         (prev_mode),
        .active_event_i      (active_event),
        .last_action_i       (last_action),
        .last_derate_i       (last_derate),
        .last_status_i       (last_status),
        .ch_health_i         (ch_health_o),
        .ch_isolated_i       (ch_isolated_o),
        .red_sel_i           (red_sel_o),
        .derate_level_i      (derate_level_o),
        .int_status_i        (int_status),
        .fifo_empty_i        (fifo_empty),
        .fifo_full_i         (fifo_full),
        .fifo_ovf_sticky_i   (fifo_ovf_sticky),
        .fifo_count_i        (fifo_count),
        .fifo_dropped_i      (fifo_dropped),
        .last_latency_i      (last_latency_o),
        .max_latency_i       (max_latency),
        .timestamp_i         (timestamp)
    );

endmodule

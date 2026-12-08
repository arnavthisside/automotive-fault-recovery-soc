// =============================================================================
// File: automotive_soc_top.sv
// Description: Top-level SoC integrating Domain A (RISC-V Control Domain) and
//              Domain B (Deterministic Recovery Hardware Domain) + EV Subsystems.
// =============================================================================
module automotive_soc_top
    import fault_recovery_pkg::*;
#(
    parameter string ROM_INIT_FILE     = "firmware_sim.mem",
    parameter bit    ENABLE_MONITORING = 1'b0
)(
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        cpu_stall_i, // Optional verification stall (proves Domain C independence)

    // UART serial pins & simulation taps
    output logic        uart_tx_o,
    input  logic        uart_rx_i,
    output logic        sim_tx_valid_o,
    output logic [7:0]  sim_tx_byte_o,
    input  logic        sim_rx_valid_i,
    input  logic [7:0]  sim_rx_byte_i,

    // GPIO pins
    input  logic [31:0] gpio_in_i,
    output logic [31:0] gpio_out_o,
    output logic [31:0] gpio_dir_o,

    // External / Testbench Fault Injection Interface
    input  logic        ext_fault_valid_i,
    output logic        ext_fault_ready_o,
    input  logic [7:0]  ext_fault_id_i,
    input  logic [3:0]  ext_subsys_id_i,
    input  logic [1:0]  ext_severity_i,
    input  logic [3:0]  ext_channel_id_i,
    input  logic [13:0] ext_event_info_i,
    input  logic        ext_clear_valid_i,
    input  logic [15:0] ext_clear_key_i,

    // Optional Domain B (Monitoring) Digitized Automotive Signal Inputs
    input  logic               mon_sample_valid_i  = 1'b0,
    input  logic        [15:0] mon_v_bus_i         = 16'd480,
    input  logic signed [15:0] mon_i_a_i           = 16'sd0,
    input  logic signed [15:0] mon_i_b_i           = 16'sd0,
    input  logic signed [15:0] mon_i_c_i           = 16'sd0,
    input  logic        [15:0] mon_speed_i         = 16'd0,
    input  logic signed [15:0] mon_temp_i          = 16'sd25,
    input  logic        [3:0]  mon_sensor_status_i = 4'b1111,

    // Observable Monitoring Telemetry
    output logic        [6:0]  mon_active_faults_o,
    output logic        [31:0] mon_event_count_o,
    output logic        [15:0] mon_i_peak_o,
    output logic        [15:0] mon_i_a_rms_o,
    output logic        [15:0] mon_freq_est_hz_o,
    output logic               mon_freq_valid_o,
    output logic        [31:0] mon_imbalance_ms_o,
    output logic        [15:0] mon_det_latency_o,

    // Observable Recovery & EV Subsystem Status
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
    output logic        rec_irq_o,
    output logic [31:0] sw_reconfig_out_o,
    output logic        sw_bench_mode_o
);

    localparam int unsigned NUM_SLAVES = 7;

    // PicoRV32 native memory interface
    logic        cpu_mem_valid, cpu_mem_instr, cpu_mem_ready;
    logic [31:0] cpu_mem_addr, cpu_mem_wdata, cpu_mem_rdata;
    logic [3:0]  cpu_mem_wstrb;
    logic        cpu_trap;
    logic [31:0] cpu_irq;

    // AXI4-Lite Master (from Bridge)
    logic [31:0] m_axi_awaddr, m_axi_wdata, m_axi_araddr, m_axi_rdata;
    logic [3:0]  m_axi_wstrb;
    logic [1:0]  m_axi_bresp, m_axi_rresp;
    logic        m_axi_awvalid, m_axi_awready, m_axi_wvalid, m_axi_wready;
    logic        m_axi_bvalid, m_axi_bready, m_axi_arvalid, m_axi_arready;
    logic        m_axi_rvalid, m_axi_rready;

    // AXI4-Lite Slaves
    logic [31:0]           s_axi_awaddr  [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_axi_awvalid, s_axi_awready;
    logic [31:0]           s_axi_wdata   [NUM_SLAVES];
    logic [3:0]            s_axi_wstrb   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_axi_wvalid, s_axi_wready;
    logic [1:0]            s_axi_bresp   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_axi_bvalid, s_axi_bready;
    logic [31:0]           s_axi_araddr  [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_axi_arvalid, s_axi_arready;
    logic [31:0]           s_axi_rdata   [NUM_SLAVES];
    logic [1:0]            s_axi_rresp   [NUM_SLAVES];
    logic [NUM_SLAVES-1:0] s_axi_rvalid, s_axi_rready;

    // Interrupts
    logic uart_irq, timer_irq;
    assign cpu_irq = {27'd0, rec_irq_o, timer_irq, uart_irq, 2'b00};

    // Gate CPU memory ready when stalled for verification
    logic gated_mem_ready;
    logic gated_mem_valid;
    assign gated_mem_valid = cpu_mem_valid && !cpu_stall_i;
    assign cpu_mem_ready   = gated_mem_ready && !cpu_stall_i;

    // -------------------------------------------------------------------------
    // Domain A: RISC-V Control Domain
    // -------------------------------------------------------------------------
    picorv32 #(
        .ENABLE_COUNTERS     (1),
        .ENABLE_COUNTERS64   (0),
        .ENABLE_REGS_16_31   (1),
        .ENABLE_REGS_DUALPORT(1),
        .LATCHED_MEM_RDATA   (0),
        .TWO_STAGE_SHIFT     (1),
        .BARREL_SHIFTER      (0),
        .TWO_CYCLE_COMPARE   (0),
        .TWO_CYCLE_ALU       (0),
        .COMPRESSED_ISA      (0),
        .CATCH_MISALIGN      (1),
        .CATCH_ILLINSN       (1),
        .ENABLE_PCPI         (0),
        .ENABLE_MUL          (0),
        .ENABLE_FAST_MUL     (0),
        .ENABLE_DIV          (0),
        .ENABLE_IRQ          (1),
        .ENABLE_IRQ_QREGS    (1),
        .ENABLE_IRQ_TIMER    (1),
        .ENABLE_TRACE        (0),
        .REGS_INIT_ZERO      (1),
        .MASKED_IRQ          (32'h0000_0000),
        .LATCHED_IRQ         (32'hFFFF_FFFF),
        .PROGADDR_RESET      (32'h0000_0000),
        .PROGADDR_IRQ        (32'h0000_0010),
        .STACKADDR           (32'h1000_7FF0)
    ) u_cpu (
        .clk       (clk_i),
        .resetn    (rst_ni),
        .trap      (cpu_trap),
        .mem_valid (cpu_mem_valid),
        .mem_instr (cpu_mem_instr),
        .mem_ready (cpu_mem_ready),
        .mem_addr  (cpu_mem_addr),
        .mem_wdata (cpu_mem_wdata),
        .mem_wstrb (cpu_mem_wstrb),
        .mem_rdata (cpu_mem_rdata),
        .irq       (cpu_irq),
        .eoi       (),
        .mem_la_read (),
        .mem_la_write(),
        .mem_la_addr (),
        .mem_la_wdata(),
        .mem_la_wstrb(),
        .pcpi_valid(),
        .pcpi_insn (),
        .pcpi_rs1  (),
        .pcpi_rs2  (),
        .pcpi_wr   (1'b0),
        .pcpi_rd   (32'd0),
        .pcpi_wait (1'b0),
        .pcpi_ready(1'b0),
        .trace_valid(),
        .trace_data ()
    );

    axi4lite_master_bridge u_axi_bridge (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .mem_valid_i     (gated_mem_valid),
        .mem_instr_i     (cpu_mem_instr),
        .mem_ready_o     (gated_mem_ready),
        .mem_addr_i      (cpu_mem_addr),
        .mem_wdata_i     (cpu_mem_wdata),
        .mem_wstrb_i     (cpu_mem_wstrb),
        .mem_rdata_o     (cpu_mem_rdata),
        .m_axi_awaddr_o  (m_axi_awaddr),
        .m_axi_awvalid_o (m_axi_awvalid),
        .m_axi_awready_i (m_axi_awready),
        .m_axi_wdata_o   (m_axi_wdata),
        .m_axi_wstrb_o   (m_axi_wstrb),
        .m_axi_wvalid_o  (m_axi_wvalid),
        .m_axi_wready_i  (m_axi_wready),
        .m_axi_bresp_i   (m_axi_bresp),
        .m_axi_bvalid_i  (m_axi_bvalid),
        .m_axi_bready_o  (m_axi_bready),
        .m_axi_araddr_o  (m_axi_araddr),
        .m_axi_arvalid_o (m_axi_arvalid),
        .m_axi_arready_i (m_axi_arready),
        .m_axi_rdata_i   (m_axi_rdata),
        .m_axi_rresp_i   (m_axi_rresp),
        .m_axi_rvalid_i  (m_axi_rvalid),
        .m_axi_rready_o  (m_axi_rready)
    );

    axi4lite_interconnect #(
        .NUM_SLAVES(NUM_SLAVES)
    ) u_axi_ic (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .s_axi_awaddr_i  (m_axi_awaddr),
        .s_axi_awvalid_i (m_axi_awvalid),
        .s_axi_awready_o (m_axi_awready),
        .s_axi_wdata_i   (m_axi_wdata),
        .s_axi_wstrb_i   (m_axi_wstrb),
        .s_axi_wvalid_i  (m_axi_wvalid),
        .s_axi_wready_o  (m_axi_wready),
        .s_axi_bresp_o   (m_axi_bresp),
        .s_axi_bvalid_o  (m_axi_bvalid),
        .s_axi_bready_i  (m_axi_bready),
        .s_axi_araddr_i  (m_axi_araddr),
        .s_axi_arvalid_i (m_axi_arvalid),
        .s_axi_arready_o (m_axi_arready),
        .s_axi_rdata_o   (m_axi_rdata),
        .s_axi_rresp_o   (m_axi_rresp),
        .s_axi_rvalid_o  (m_axi_rvalid),
        .s_axi_rready_i  (m_axi_rready),
        .m_axi_awaddr_o  (s_axi_awaddr),
        .m_axi_awvalid_o (s_axi_awvalid),
        .m_axi_awready_i (s_axi_awready),
        .m_axi_wdata_o   (s_axi_wdata),
        .m_axi_wstrb_o   (s_axi_wstrb),
        .m_axi_wvalid_o  (s_axi_wvalid),
        .m_axi_wready_i  (s_axi_wready),
        .m_axi_bresp_i   (s_axi_bresp),
        .m_axi_bvalid_i  (s_axi_bvalid),
        .m_axi_bready_o  (s_axi_bready),
        .m_axi_araddr_o  (s_axi_araddr),
        .m_axi_arvalid_o (s_axi_arvalid),
        .m_axi_arready_i (s_axi_arready),
        .m_axi_rdata_i   (s_axi_rdata),
        .m_axi_rresp_i   (s_axi_rresp),
        .m_axi_rvalid_i  (s_axi_rvalid),
        .m_axi_rready_o  (s_axi_rready)
    );

    // Slave 0: Instruction ROM
    instr_rom #(
        .WORDS     (8192),
        .INIT_FILE (ROM_INIT_FILE)
    ) u_rom (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .s_axi_awaddr_i  (s_axi_awaddr[0]),
        .s_axi_awvalid_i (s_axi_awvalid[0]),
        .s_axi_awready_o (s_axi_awready[0]),
        .s_axi_wdata_i   (s_axi_wdata[0]),
        .s_axi_wstrb_i   (s_axi_wstrb[0]),
        .s_axi_wvalid_i  (s_axi_wvalid[0]),
        .s_axi_wready_o  (s_axi_wready[0]),
        .s_axi_bresp_o   (s_axi_bresp[0]),
        .s_axi_bvalid_o  (s_axi_bvalid[0]),
        .s_axi_bready_i  (s_axi_bready[0]),
        .s_axi_araddr_i  (s_axi_araddr[0]),
        .s_axi_arvalid_i (s_axi_arvalid[0]),
        .s_axi_arready_o (s_axi_arready[0]),
        .s_axi_rdata_o   (s_axi_rdata[0]),
        .s_axi_rresp_o   (s_axi_rresp[0]),
        .s_axi_rvalid_o  (s_axi_rvalid[0]),
        .s_axi_rready_i  (s_axi_rready[0])
    );

    // Slave 1: Data SRAM
    data_sram #(
        .WORDS(8192)
    ) u_sram (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .s_axi_awaddr_i  (s_axi_awaddr[1]),
        .s_axi_awvalid_i (s_axi_awvalid[1]),
        .s_axi_awready_o (s_axi_awready[1]),
        .s_axi_wdata_i   (s_axi_wdata[1]),
        .s_axi_wstrb_i   (s_axi_wstrb[1]),
        .s_axi_wvalid_i  (s_axi_wvalid[1]),
        .s_axi_wready_o  (s_axi_wready[1]),
        .s_axi_bresp_o   (s_axi_bresp[1]),
        .s_axi_bvalid_o  (s_axi_bvalid[1]),
        .s_axi_bready_i  (s_axi_bready[1]),
        .s_axi_araddr_i  (s_axi_araddr[1]),
        .s_axi_arvalid_i (s_axi_arvalid[1]),
        .s_axi_arready_o (s_axi_arready[1]),
        .s_axi_rdata_o   (s_axi_rdata[1]),
        .s_axi_rresp_o   (s_axi_rresp[1]),
        .s_axi_rvalid_o  (s_axi_rvalid[1]),
        .s_axi_rready_i  (s_axi_rready[1])
    );

    // Slave 2: UART
    axi_uart u_uart (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .s_axi_awaddr_i  (s_axi_awaddr[2]),
        .s_axi_awvalid_i (s_axi_awvalid[2]),
        .s_axi_awready_o (s_axi_awready[2]),
        .s_axi_wdata_i   (s_axi_wdata[2]),
        .s_axi_wstrb_i   (s_axi_wstrb[2]),
        .s_axi_wvalid_i  (s_axi_wvalid[2]),
        .s_axi_wready_o  (s_axi_wready[2]),
        .s_axi_bresp_o   (s_axi_bresp[2]),
        .s_axi_bvalid_o  (s_axi_bvalid[2]),
        .s_axi_bready_i  (s_axi_bready[2]),
        .s_axi_araddr_i  (s_axi_araddr[2]),
        .s_axi_arvalid_i (s_axi_arvalid[2]),
        .s_axi_arready_o (s_axi_arready[2]),
        .s_axi_rdata_o   (s_axi_rdata[2]),
        .s_axi_rresp_o   (s_axi_rresp[2]),
        .s_axi_rvalid_o  (s_axi_rvalid[2]),
        .s_axi_rready_i  (s_axi_rready[2]),
        .uart_tx_o       (uart_tx_o),
        .uart_rx_i       (uart_rx_i),
        .sim_tx_valid_o  (sim_tx_valid_o),
        .sim_tx_byte_o   (sim_tx_byte_o),
        .sim_rx_valid_i  (sim_rx_valid_i),
        .sim_rx_byte_i   (sim_rx_byte_i),
        .irq_o           (uart_irq)
    );

    // Slave 3: Timer
    axi_timer u_timer (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .s_axi_awaddr_i  (s_axi_awaddr[3]),
        .s_axi_awvalid_i (s_axi_awvalid[3]),
        .s_axi_awready_o (s_axi_awready[3]),
        .s_axi_wdata_i   (s_axi_wdata[3]),
        .s_axi_wstrb_i   (s_axi_wstrb[3]),
        .s_axi_wvalid_i  (s_axi_wvalid[3]),
        .s_axi_wready_o  (s_axi_wready[3]),
        .s_axi_bresp_o   (s_axi_bresp[3]),
        .s_axi_bvalid_o  (s_axi_bvalid[3]),
        .s_axi_bready_i  (s_axi_bready[3]),
        .s_axi_araddr_i  (s_axi_araddr[3]),
        .s_axi_arvalid_i (s_axi_arvalid[3]),
        .s_axi_arready_o (s_axi_arready[3]),
        .s_axi_rdata_o   (s_axi_rdata[3]),
        .s_axi_rresp_o   (s_axi_rresp[3]),
        .s_axi_rvalid_o  (s_axi_rvalid[3]),
        .s_axi_rready_i  (s_axi_rready[3]),
        .irq_o           (timer_irq)
    );

    // Slave 4: GPIO
    logic        gpio_fault_valid, gpio_fault_ready;
    logic [7:0]  gpio_fault_id;
    logic [3:0]  gpio_fault_subsys, gpio_fault_ch;
    logic [1:0]  gpio_fault_sev;

    axi_gpio u_gpio (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .s_axi_awaddr_i      (s_axi_awaddr[4]),
        .s_axi_awvalid_i     (s_axi_awvalid[4]),
        .s_axi_awready_o     (s_axi_awready[4]),
        .s_axi_wdata_i       (s_axi_wdata[4]),
        .s_axi_wstrb_i       (s_axi_wstrb[4]),
        .s_axi_wvalid_i      (s_axi_wvalid[4]),
        .s_axi_wready_o      (s_axi_wready[4]),
        .s_axi_bresp_o       (s_axi_bresp[4]),
        .s_axi_bvalid_o      (s_axi_bvalid[4]),
        .s_axi_bready_i      (s_axi_bready[4]),
        .s_axi_araddr_i      (s_axi_araddr[4]),
        .s_axi_arvalid_i     (s_axi_arvalid[4]),
        .s_axi_arready_o     (s_axi_arready[4]),
        .s_axi_rdata_o       (s_axi_rdata[4]),
        .s_axi_rresp_o       (s_axi_rresp[4]),
        .s_axi_rvalid_o      (s_axi_rvalid[4]),
        .s_axi_rready_i      (s_axi_rready[4]),
        .gpio_in_i           (gpio_in_i),
        .gpio_out_o          (gpio_out_o),
        .gpio_dir_o          (gpio_dir_o),
        .gpio_fault_valid_o  (gpio_fault_valid),
        .gpio_fault_ready_i  (gpio_fault_ready),
        .gpio_fault_id_o     (gpio_fault_id),
        .gpio_fault_subsys_o (gpio_fault_subsys),
        .gpio_fault_sev_o    (gpio_fault_sev),
        .gpio_fault_ch_o     (gpio_fault_ch)
    );

    // -------------------------------------------------------------------------
    // Domain B: Automotive Signal Monitoring & Fault Detection (Optional)
    // -------------------------------------------------------------------------
    logic        arb_fault_valid, arb_fault_ready;
    logic [7:0]  arb_fault_id;
    logic [3:0]  arb_subsys_id, arb_channel_id;
    logic [1:0]  arb_severity;
    logic [13:0] arb_event_info;

    logic [31:0] soc_ts_lo_q;
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) soc_ts_lo_q <= 32'd0;
        else         soc_ts_lo_q <= soc_ts_lo_q + 32'd1;
    end

    generate
        if (ENABLE_MONITORING) begin : gen_monitoring
            logic        mon_flt_valid, mon_flt_ready;
            logic [7:0]  mon_flt_id;
            logic [3:0]  mon_flt_subsys, mon_flt_ch;
            logic [1:0]  mon_flt_sev;
            logic [13:0] mon_flt_info;

            automotive_monitor_top u_monitor (
                .clk_i               (clk_i),
                .rst_ni              (rst_ni),
                .timestamp_lo_i      (soc_ts_lo_q),
                .ext_clear_pulse_i   (ext_clear_valid_i),
                .sample_valid_i      (mon_sample_valid_i),
                .v_bus_i             (mon_v_bus_i),
                .i_phase_a_i         (mon_i_a_i),
                .i_phase_b_i         (mon_i_b_i),
                .i_phase_c_i         (mon_i_c_i),
                .motor_speed_i       (mon_speed_i),
                .motor_temp_i        (mon_temp_i),
                .sensor_status_i     (mon_sensor_status_i),
                .s_axi_awaddr_i      (s_axi_awaddr[6][11:0]),
                .s_axi_awvalid_i     (s_axi_awvalid[6]),
                .s_axi_awready_o     (s_axi_awready[6]),
                .s_axi_wdata_i       (s_axi_wdata[6]),
                .s_axi_wstrb_i       (s_axi_wstrb[6]),
                .s_axi_wvalid_i      (s_axi_wvalid[6]),
                .s_axi_wready_o      (s_axi_wready[6]),
                .s_axi_bresp_o       (s_axi_bresp[6]),
                .s_axi_bvalid_o      (s_axi_bvalid[6]),
                .s_axi_bready_i      (s_axi_bready[6]),
                .s_axi_araddr_i      (s_axi_araddr[6][11:0]),
                .s_axi_arvalid_i     (s_axi_arvalid[6]),
                .s_axi_arready_o     (s_axi_arready[6]),
                .s_axi_rdata_o       (s_axi_rdata[6]),
                .s_axi_rresp_o       (s_axi_rresp[6]),
                .s_axi_rvalid_o      (s_axi_rvalid[6]),
                .s_axi_rready_i      (s_axi_rready[6]),
                .mon_fault_valid_o   (mon_flt_valid),
                .mon_fault_ready_i   (mon_flt_ready),
                .mon_fault_id_o      (mon_flt_id),
                .mon_subsys_id_o     (mon_flt_subsys),
                .mon_severity_o      (mon_flt_sev),
                .mon_channel_id_o    (mon_flt_ch),
                .mon_event_info_o    (mon_flt_info),
                .mon_active_faults_o (mon_active_faults_o),
                .mon_event_count_o   (mon_event_count_o),
                .mon_i_peak_o        (mon_i_peak_o),
                .mon_i_a_rms_o       (mon_i_a_rms_o),
                .mon_freq_est_hz_o   (mon_freq_est_hz_o),
                .mon_freq_valid_o    (mon_freq_valid_o),
                .mon_imbalance_ms_o  (mon_imbalance_ms_o),
                .mon_det_latency_o   (mon_det_latency_o)
            );

            monitor_fault_event_if u_mon_arb (
                .clk_i            (clk_i),
                .rst_ni           (rst_ni),
                .mon_valid_i      (mon_flt_valid),
                .mon_ready_o      (mon_flt_ready),
                .mon_fault_id_i   (mon_flt_id),
                .mon_subsys_id_i  (mon_flt_subsys),
                .mon_severity_i   (mon_flt_sev),
                .mon_channel_id_i (mon_flt_ch),
                .mon_event_info_i (mon_flt_info),
                .ext_valid_i      (ext_fault_valid_i),
                .ext_ready_o      (ext_fault_ready_o),
                .ext_fault_id_i   (ext_fault_id_i),
                .ext_subsys_id_i  (ext_subsys_id_i),
                .ext_severity_i   (ext_severity_i),
                .ext_channel_id_i (ext_channel_id_i),
                .ext_event_info_i (ext_event_info_i),
                .dst_valid_o      (arb_fault_valid),
                .dst_ready_i      (arb_fault_ready),
                .dst_fault_id_o   (arb_fault_id),
                .dst_subsys_id_o  (arb_subsys_id),
                .dst_severity_o   (arb_severity),
                .dst_channel_id_o (arb_channel_id),
                .dst_event_info_o (arb_event_info)
            );
        end else begin : gen_no_monitoring
            assign s_axi_awready[6]    = 1'b1;
            assign s_axi_wready[6]     = 1'b1;
            assign s_axi_bresp[6]      = 2'b00;
            assign s_axi_bvalid[6]     = 1'b0;
            assign s_axi_arready[6]    = 1'b1;
            assign s_axi_rdata[6]      = 32'd0;
            assign s_axi_rresp[6]      = 2'b00;
            assign s_axi_rvalid[6]     = 1'b0;

            assign mon_active_faults_o = 7'd0;
            assign mon_event_count_o   = 32'd0;
            assign mon_i_peak_o        = 16'd0;
            assign mon_i_a_rms_o       = 16'd0;
            assign mon_freq_est_hz_o   = 16'd0;
            assign mon_freq_valid_o    = 1'b0;
            assign mon_imbalance_ms_o  = 32'd0;
            assign mon_det_latency_o   = 16'd0;

            assign arb_fault_valid     = ext_fault_valid_i;
            assign ext_fault_ready_o   = arb_fault_ready;
            assign arb_fault_id        = ext_fault_id_i;
            assign arb_subsys_id       = ext_subsys_id_i;
            assign arb_severity        = ext_severity_i;
            assign arb_channel_id      = ext_channel_id_i;
            assign arb_event_info      = ext_event_info_i;
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Domain C: Deterministic Recovery Hardware Domain + EV Subsystems
    // -------------------------------------------------------------------------
    recovery_domain_top u_recovery_domain (
        .clk_i              (clk_i),
        .rst_ni             (rst_ni),
        .s_axi_awaddr_i     (s_axi_awaddr[5][15:0]),
        .s_axi_awvalid_i    (s_axi_awvalid[5]),
        .s_axi_awready_o    (s_axi_awready[5]),
        .s_axi_wdata_i      (s_axi_wdata[5]),
        .s_axi_wstrb_i      (s_axi_wstrb[5]),
        .s_axi_wvalid_i     (s_axi_wvalid[5]),
        .s_axi_wready_o     (s_axi_wready[5]),
        .s_axi_bresp_o      (s_axi_bresp[5]),
        .s_axi_bvalid_o     (s_axi_bvalid[5]),
        .s_axi_bready_i     (s_axi_bready[5]),
        .s_axi_araddr_i     (s_axi_araddr[5][15:0]),
        .s_axi_arvalid_i    (s_axi_arvalid[5]),
        .s_axi_arready_o    (s_axi_arready[5]),
        .s_axi_rdata_o      (s_axi_rdata[5]),
        .s_axi_rresp_o      (s_axi_rresp[5]),
        .s_axi_rvalid_o     (s_axi_rvalid[5]),
        .s_axi_rready_i     (s_axi_rready[5]),
        .ext_fault_valid_i  (arb_fault_valid),
        .ext_fault_ready_o  (arb_fault_ready),
        .ext_fault_id_i     (arb_fault_id),
        .ext_subsys_id_i    (arb_subsys_id),
        .ext_severity_i     (arb_severity),
        .ext_channel_id_i   (arb_channel_id),
        .ext_event_info_i   (arb_event_info),
        .gpio_fault_valid_i (gpio_fault_valid),
        .gpio_fault_ready_o (gpio_fault_ready),
        .gpio_fault_id_i    (gpio_fault_id),
        .gpio_subsys_id_i   (gpio_fault_subsys),
        .gpio_severity_i    (gpio_fault_sev),
        .gpio_channel_id_i  (gpio_fault_ch),
        .gpio_event_info_i  (14'd0),
        .ext_clear_valid_i  (ext_clear_valid_i),
        .ext_clear_key_i    (ext_clear_key_i),
        .irq_o              (rec_irq_o),
        .op_mode_o          (op_mode_o),
        .safe_state_o       (safe_state_o),
        .crit_latched_o     (crit_latched_o),
        .fsm_state_o        (fsm_state_o),
        .ch_health_o        (ch_health_o),
        .ch_isolated_o      (ch_isolated_o),
        .ch_enable_o        (ch_enable_o),
        .red_sel_o          (red_sel_o),
        .derate_level_o     (derate_level_o),
        .subsys_enable_o    (subsys_enable_o),
        .last_latency_o     (last_latency_o),
        .sw_reconfig_out_o  (sw_reconfig_out_o),
        .sw_bench_mode_o    (sw_bench_mode_o)
    );

endmodule

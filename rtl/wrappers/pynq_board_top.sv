// =============================================================================
// File: pynq_board_top.sv
// Description: Standalone PL Board Wrapper for PYNQ-Z2 / PYNQ-Z1 (xc7z020clg400-1).
//              Instantiates 125->50 MHz Clocking Wizard, reset sync, button
//              debouncers, switch/button fault decoder, automotive_soc_top,
//              LED/RGB status drivers, VIO, and ILA debug cores.
// =============================================================================
module pynq_board_top
    import fault_recovery_pkg::*;
#(
    parameter string       ROM_INIT_FILE      = "firmware_fpga.mem",
    parameter int unsigned DEBOUNCE_CYC       = 1_000_000, // 20 ms @ 50 MHz
    parameter bit          ENABLE_DEBUG_CORES = 1'b1
)(
    input  logic       clk_125mhz_i,
    input  logic [1:0] sw_i,
    input  logic [3:0] btn_i,
    output logic [3:0] led_o,
    output logic [2:0] rgb4_o,
    output logic [2:0] rgb5_o,
    output logic       uart_tx_o,
    input  logic       uart_rx_i
);

    // -------------------------------------------------------------------------
    // 1. Clocking Wizard (125 MHz PL Clock -> 50 MHz System Clock)
    // -------------------------------------------------------------------------
    logic clk_50mhz;
    logic pll_locked;

`ifdef SIM_BEHAV_CLK
    // Behavioral 50 MHz clock divider for fast XSim simulation without MMCM wait
    logic [1:0] div_q = 2'd0;
    always_ff @(posedge clk_125mhz_i) div_q <= div_q + 2'd1;
    assign clk_50mhz  = div_q[0];
    assign pll_locked = 1'b1;
`else
    clk_wiz_0 u_clk_wiz (
        .clk_in1  (clk_125mhz_i),
        .clk_out1 (clk_50mhz),
        .locked   (pll_locked)
    );
`endif

    // -------------------------------------------------------------------------
    // 2. Input Synchronization & Push-Button Debouncing
    // -------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [1:0] sw_sync1_q = 2'd0, sw_sync2_q = 2'd0;
    (* ASYNC_REG = "TRUE" *) logic [3:0] btn_sync1_q = 4'd0, btn_sync2_q = 4'd0;
    logic [3:0] btn_db_q = 4'd0, btn_db_prev_q = 4'd0, btn_pulse;
    logic [19:0] db_cnt [4] = '{default: 20'd0};

    always_ff @(posedge clk_50mhz) begin
        sw_sync1_q  <= sw_i;
        sw_sync2_q  <= sw_sync1_q;
        btn_sync1_q <= btn_i;
        btn_sync2_q <= btn_sync1_q;

        for (int i = 0; i < 4; i++) begin
            if (btn_sync2_q[i] != btn_db_q[i]) begin
                if (db_cnt[i] >= DEBOUNCE_CYC[19:0]) begin
                    btn_db_q[i] <= btn_sync2_q[i];
                    db_cnt[i]   <= 20'd0;
                end else begin
                    db_cnt[i] <= db_cnt[i] + 20'd1;
                end
            end else begin
                db_cnt[i] <= 20'd0;
            end
            btn_db_prev_q[i] <= btn_db_q[i];
        end
    end

    assign btn_pulse = btn_db_q & ~btn_db_prev_q;

    // -------------------------------------------------------------------------
    // 3. VIO & Reset Control
    // -------------------------------------------------------------------------
    logic        vio_inj_trig, vio_inj_prev_q, vio_inj_pulse;
    logic [7:0]  vio_fault_id;
    logic [3:0]  vio_subsys_id, vio_channel_id;
    logic [1:0]  vio_severity;
    logic        vio_cpu_stall, vio_rst_req;
    logic        vio_clr_trig, vio_clr_prev_q, vio_clr_pulse;
    logic [15:0] vio_clr_key;

    (* ASYNC_REG = "TRUE" *) logic rst_sync1_q = 1'b0, rst_sync2_q = 1'b0;
    logic rst_ni;
    wire  raw_rst_n = pll_locked && !btn_db_q[0] && !vio_rst_req;

    always_ff @(posedge clk_50mhz) begin
        rst_sync1_q    <= raw_rst_n;
        rst_sync2_q    <= rst_sync1_q;
        vio_inj_prev_q <= vio_inj_trig;
        vio_clr_prev_q <= vio_clr_trig;
    end
    assign rst_ni        = rst_sync2_q;
    assign vio_inj_pulse = vio_inj_trig && !vio_inj_prev_q;
    assign vio_clr_pulse = vio_clr_trig && !vio_clr_prev_q;

    // -------------------------------------------------------------------------
    // 4. Button / Switch Fault Decoder + VIO Fault Arbiter
    // -------------------------------------------------------------------------
    logic        ext_fault_valid, ext_fault_ready;
    logic [7:0]  ext_fault_id;
    logic [3:0]  ext_subsys_id, ext_channel_id;
    logic [1:0]  ext_severity;

    logic        btn_fault_valid;
    logic [7:0]  btn_fault_id;
    logic [3:0]  btn_subsys_id, btn_channel_id;
    logic [1:0]  btn_severity;

    always_comb begin
        btn_fault_valid = 1'b0;
        btn_fault_id    = FLT_NONE;
        btn_subsys_id   = {2'b00, sw_sync2_q};
        btn_severity    = SEV_INFO;
        btn_channel_id  = 4'd0;

        if (btn_pulse[1]) begin // WARNING
            btn_fault_valid = 1'b1;
            btn_severity    = SEV_WARNING;
            case (sw_sync2_q)
                2'd0: btn_fault_id = FLT_MTR_OVERTEMP;
                2'd1: btn_fault_id = FLT_SNS_OUT_OF_RANGE;
                2'd2: btn_fault_id = FLT_BAT_UNDERVOLT;
                2'd3: btn_fault_id = FLT_COM_INVALID_MSG;
            endcase
        end else if (btn_pulse[2]) begin // MAJOR
            btn_fault_valid = 1'b1;
            btn_severity    = SEV_MAJOR;
            case (sw_sync2_q)
                2'd0: btn_fault_id = FLT_MTR_PRI_FAULT;
                2'd1: btn_fault_id = FLT_SNS_PRI_FAIL;
                2'd2: btn_fault_id = FLT_BAT_COMM_FAIL;
                2'd3: btn_fault_id = FLT_COM_PRI_FAIL;
            endcase
        end else if (btn_pulse[3]) begin // CRITICAL
            btn_fault_valid = 1'b1;
            btn_severity    = SEV_CRITICAL;
            case (sw_sync2_q)
                2'd0: btn_fault_id = FLT_MTR_OVERCURRENT;
                2'd1: btn_fault_id = FLT_SNS_RED_FAIL;
                2'd2: btn_fault_id = FLT_BAT_OVERVOLT;
                2'd3: btn_fault_id = FLT_COM_RED_FAIL;
            endcase
        end
    end

    // Latch single-cycle trigger until accepted by fault_event_if
    always_ff @(posedge clk_50mhz) begin
        if (!rst_ni) begin
            ext_fault_valid <= 1'b0;
            ext_fault_id    <= 8'd0;
            ext_subsys_id   <= 4'd0;
            ext_severity    <= 2'd0;
            ext_channel_id  <= 4'd0;
        end else if (ext_fault_valid && ext_fault_ready) begin
            ext_fault_valid <= 1'b0;
        end else if (btn_fault_valid) begin
            ext_fault_valid <= 1'b1;
            ext_fault_id    <= btn_fault_id;
            ext_subsys_id   <= btn_subsys_id;
            ext_severity    <= btn_severity;
            ext_channel_id  <= btn_channel_id;
        end else if (vio_inj_pulse) begin
            ext_fault_valid <= 1'b1;
            ext_fault_id    <= vio_fault_id;
            ext_subsys_id   <= vio_subsys_id;
            ext_severity    <= vio_severity;
            ext_channel_id  <= vio_channel_id;
        end
    end

    // -------------------------------------------------------------------------
    // 5. Automotive SoC Top (PicoRV32 + Deterministic Recovery Hardware)
    // -------------------------------------------------------------------------
    logic [1:0]  op_mode;
    logic        safe_state, crit_latched;
    logic [3:0]  fsm_state;
    logic [1:0]  ch_health   [NUM_SUBSYSTEMS];
    logic [1:0]  ch_isolated [NUM_SUBSYSTEMS];
    logic [1:0]  ch_enable   [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] red_sel;
    logic [2:0]  derate_level [NUM_SUBSYSTEMS];
    logic [NUM_SUBSYSTEMS-1:0] subsys_enable;
    logic [15:0] last_latency;
    logic        rec_irq;
    logic [31:0] sw_reconfig_out;
    logic        sw_bench_mode;
    logic        sim_tx_valid;
    logic [7:0]  sim_tx_byte;
    logic [31:0] gpio_out, gpio_dir;

    automotive_soc_top #(
        .ROM_INIT_FILE(ROM_INIT_FILE)
    ) u_soc (
        .clk_i              (clk_50mhz),
        .rst_ni             (rst_ni),
        .cpu_stall_i        (vio_cpu_stall),
        .uart_tx_o          (uart_tx_o),
        .uart_rx_i          (uart_rx_i),
        .sim_tx_valid_o     (sim_tx_valid),
        .sim_tx_byte_o      (sim_tx_byte),
        .sim_rx_valid_i     (1'b0),
        .sim_rx_byte_i      (8'd0),
        .gpio_in_i          (32'd0),
        .gpio_out_o         (gpio_out),
        .gpio_dir_o         (gpio_dir),
        .ext_fault_valid_i  (ext_fault_valid),
        .ext_fault_ready_o  (ext_fault_ready),
        .ext_fault_id_i     (ext_fault_id),
        .ext_subsys_id_i    (ext_subsys_id),
        .ext_severity_i     (ext_severity),
        .ext_channel_id_i   (ext_channel_id),
        .ext_event_info_i   (14'd0),
        .ext_clear_valid_i  (vio_clr_pulse),
        .ext_clear_key_i    (vio_clr_key),
        .op_mode_o          (op_mode),
        .safe_state_o       (safe_state),
        .crit_latched_o     (crit_latched),
        .fsm_state_o        (fsm_state),
        .ch_health_o        (ch_health),
        .ch_isolated_o      (ch_isolated),
        .ch_enable_o        (ch_enable),
        .red_sel_o          (red_sel),
        .derate_level_o     (derate_level),
        .subsys_enable_o    (subsys_enable),
        .last_latency_o     (last_latency),
        .rec_irq_o          (rec_irq),
        .sw_reconfig_out_o  (sw_reconfig_out),
        .sw_bench_mode_o    (sw_bench_mode)
    );

    // -------------------------------------------------------------------------
    // 6. LED & RGB Status Outputs + Heartbeat
    // -------------------------------------------------------------------------
    logic [25:0] hb_cnt_q;
    logic [15:0] fault_cnt_q;
    always_ff @(posedge clk_50mhz) begin
        if (!rst_ni) begin
            hb_cnt_q    <= 26'd0;
            fault_cnt_q <= 16'd0;
        end else begin
            hb_cnt_q <= hb_cnt_q + 26'd1;
            if (ext_fault_valid && ext_fault_ready) begin
                fault_cnt_q <= fault_cnt_q + 16'd1;
            end
        end
    end

    // LED0=PriEn, LED1=RedEn for selected subsystem (SW[1:0])
    assign led_o[0] = ch_enable[sw_sync2_q][0];
    assign led_o[1] = ch_enable[sw_sync2_q][1];
    assign led_o[2] = (op_mode == MODE_DEGRADED) || (op_mode == MODE_LIMP_HOME);
    assign led_o[3] = safe_state || crit_latched;

    // RGB4: Operating Mode (R,G,B)
    always_comb begin
        case (op_mode)
            MODE_NORMAL:        rgb4_o = 3'b010; // Green
            MODE_DEGRADED:      rgb4_o = 3'b110; // Yellow
            MODE_LIMP_HOME:     rgb4_o = 3'b001; // Blue
            MODE_SAFE_SHUTDOWN: rgb4_o = 3'b100; // Red
        endcase
    end

    // RGB5: Green heartbeat when CPU running, Red when CPU stalled
    assign rgb5_o = vio_cpu_stall ? 3'b100 : {1'b0, hb_cnt_q[25], 1'b0};

    // Pack arrays for VIO / ILA
    wire [7:0]  ch_health_packed = {ch_health[3], ch_health[2], ch_health[1], ch_health[0]};
    wire [7:0]  ch_enable_packed = {ch_enable[3], ch_enable[2], ch_enable[1], ch_enable[0]};
    wire [11:0] derate_packed    = {derate_level[3], derate_level[2], derate_level[1], derate_level[0]};

    // -------------------------------------------------------------------------
    // 7. Vivado VIO & ILA Debug Cores
    // -------------------------------------------------------------------------
    generate
        if (ENABLE_DEBUG_CORES) begin : gen_debug
            vio_0 u_vio (
                .clk        (clk_50mhz),
                .probe_in0  (op_mode),          // 2b
                .probe_in1  (fsm_state),        // 4b
                .probe_in2  (safe_state),       // 1b
                .probe_in3  (crit_latched),     // 1b
                .probe_in4  (last_latency),     // 16b
                .probe_in5  (rec_irq),          // 1b
                .probe_in6  (subsys_enable),    // 4b
                .probe_in7  (red_sel),          // 4b
                .probe_in8  (ch_health_packed), // 8b
                .probe_in9  (ch_enable_packed), // 8b
                .probe_in10 (derate_packed),    // 12b
                .probe_in11 (fault_cnt_q),      // 16b
                .probe_out0 (vio_inj_trig),     // 1b
                .probe_out1 (vio_fault_id),     // 8b
                .probe_out2 (vio_subsys_id),    // 4b
                .probe_out3 (vio_severity),     // 2b
                .probe_out4 (vio_channel_id),   // 4b
                .probe_out5 (vio_cpu_stall),    // 1b
                .probe_out6 (vio_rst_req),      // 1b
                .probe_out7 (vio_clr_trig),     // 1b
                .probe_out8 (vio_clr_key)       // 16b
            );

            ila_0 u_ila (
                .clk    (clk_50mhz),
                .probe0 (rst_ni),           // 1b
                .probe1 (vio_cpu_stall),    // 1b
                .probe2 (ext_fault_valid),  // 1b
                .probe3 (ext_fault_ready),  // 1b
                .probe4 (ext_fault_id),     // 8b
                .probe5 (ext_subsys_id),    // 4b
                .probe6 (ext_severity),     // 2b
                .probe7 (fsm_state),        // 4b
                .probe8 (op_mode),          // 2b
                .probe9 (safe_state),       // 1b
                .probe10(crit_latched),     // 1b
                .probe11(ch_enable_packed), // 8b
                .probe12(red_sel),          // 4b
                .probe13(derate_packed),    // 12b
                .probe14(rec_irq),          // 1b
                .probe15(last_latency)      // 16b
            );
        end else begin : gen_no_debug
            assign vio_inj_trig   = 1'b0;
            assign vio_fault_id   = 8'd0;
            assign vio_subsys_id  = 4'd0;
            assign vio_severity   = 2'd0;
            assign vio_channel_id = 4'd0;
            assign vio_cpu_stall  = 1'b0;
            assign vio_rst_req    = 1'b0;
            assign vio_clr_trig   = 1'b0;
            assign vio_clr_key    = 16'd0;
        end
    endgenerate

endmodule

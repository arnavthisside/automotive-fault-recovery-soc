// =============================================================================
// File: signal_preprocessor.sv
// Description: Lightweight 4-tap moving-average preprocessor (power-of-two
//              shift) for digitized automotive signals, with startup tap
//              preloading and 1-cycle raw-sample bypass for critical thresholds.
//              Filter window: 4 samples | Latency: 1 clk cycle @ 50 MHz.
// =============================================================================
`timescale 1ns/1ps

module signal_preprocessor (
    input  logic               clk_i,
    input  logic               rst_ni,
    input  logic               enable_i,
    input  logic               sample_valid_i,

    // Raw digitized inputs
    input  logic        [15:0] v_bus_i,       // 0.1 V/LSB unsigned
    input  logic signed [15:0] i_phase_a_i,   // 0.1 A/LSB signed
    input  logic signed [15:0] i_phase_b_i,   // 0.1 A/LSB signed
    input  logic signed [15:0] i_phase_c_i,   // 0.1 A/LSB signed
    input  logic        [15:0] motor_speed_i, // 1 RPM/LSB unsigned
    input  logic signed [15:0] motor_temp_i,  // 1 degC/LSB signed
    input  logic        [3:0]  sensor_status_i,

    // Preprocessed (filtered) & raw bypass outputs
    output logic               proc_valid_o,
    output logic               primed_o,
    output logic        [15:0] v_bus_raw_o,
    output logic        [15:0] v_bus_filt_o,
    output logic signed [15:0] i_a_raw_o,
    output logic signed [15:0] i_b_raw_o,
    output logic signed [15:0] i_c_raw_o,
    output logic signed [15:0] i_a_filt_o,
    output logic signed [15:0] i_b_filt_o,
    output logic signed [15:0] i_c_filt_o,
    output logic        [15:0] speed_filt_o,
    output logic signed [15:0] temp_filt_o,
    output logic        [3:0]  sensor_status_o
);

    // 4-tap delay lines
    logic        [15:0] v_taps   [4];
    logic signed [15:0] ia_taps  [4];
    logic signed [15:0] ib_taps  [4];
    logic signed [15:0] ic_taps  [4];
    logic        [15:0] spd_taps [4];
    logic signed [15:0] tmp_taps [4];

    logic primed_q;
    assign primed_o = primed_q;

    // Combinational 4-tap sums (18-bit width prevents overflow for 4 x 16-bit)
    logic        [17:0] v_sum, spd_sum;
    logic signed [17:0] ia_sum, ib_sum, ic_sum, tmp_sum;

    always_comb begin
        v_sum   = {2'b00, v_taps[0]} + {2'b00, v_taps[1]} + {2'b00, v_taps[2]} + {2'b00, v_taps[3]};
        spd_sum = {2'b00, spd_taps[0]} + {2'b00, spd_taps[1]} + {2'b00, spd_taps[2]} + {2'b00, spd_taps[3]};
        ia_sum  = $signed({{2{ia_taps[0][15]}}, ia_taps[0]}) + $signed({{2{ia_taps[1][15]}}, ia_taps[1]}) +
                  $signed({{2{ia_taps[2][15]}}, ia_taps[2]}) + $signed({{2{ia_taps[3][15]}}, ia_taps[3]});
        ib_sum  = $signed({{2{ib_taps[0][15]}}, ib_taps[0]}) + $signed({{2{ib_taps[1][15]}}, ib_taps[1]}) +
                  $signed({{2{ib_taps[2][15]}}, ib_taps[2]}) + $signed({{2{ib_taps[3][15]}}, ib_taps[3]});
        ic_sum  = $signed({{2{ic_taps[0][15]}}, ic_taps[0]}) + $signed({{2{ic_taps[1][15]}}, ic_taps[1]}) +
                  $signed({{2{ic_taps[2][15]}}, ic_taps[2]}) + $signed({{2{ic_taps[3][15]}}, ic_taps[3]});
        tmp_sum = $signed({{2{tmp_taps[0][15]}}, tmp_taps[0]}) + $signed({{2{tmp_taps[1][15]}}, tmp_taps[1]}) +
                  $signed({{2{tmp_taps[2][15]}}, tmp_taps[2]}) + $signed({{2{tmp_taps[3][15]}}, tmp_taps[3]});
    end

    assign v_bus_filt_o = v_sum[17:2];
    assign speed_filt_o = spd_sum[17:2];
    assign i_a_filt_o   = ia_sum[17:2];
    assign i_b_filt_o   = ib_sum[17:2];
    assign i_c_filt_o   = ic_sum[17:2];
    assign temp_filt_o  = tmp_sum[17:2];

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            primed_q        <= 1'b0;
            proc_valid_o    <= 1'b0;
            v_bus_raw_o     <= 16'd0;
            i_a_raw_o       <= 16'sd0;
            i_b_raw_o       <= 16'sd0;
            i_c_raw_o       <= 16'sd0;
            sensor_status_o <= 4'b1111;
            for (int k = 0; k < 4; k++) begin
                v_taps[k]   <= 16'd0;
                ia_taps[k]  <= 16'sd0;
                ib_taps[k]  <= 16'sd0;
                ic_taps[k]  <= 16'sd0;
                spd_taps[k] <= 16'd0;
                tmp_taps[k] <= 16'sd0;
            end
        end else begin
            proc_valid_o <= 1'b0;
            if (enable_i && sample_valid_i) begin
                proc_valid_o    <= 1'b1;
                v_bus_raw_o     <= v_bus_i;
                i_a_raw_o       <= i_phase_a_i;
                i_b_raw_o       <= i_phase_b_i;
                i_c_raw_o       <= i_phase_c_i;
                sensor_status_o <= sensor_status_i;

                if (!primed_q) begin
                    // Preload all taps on first sample to prevent startup false undervoltage
                    primed_q <= 1'b1;
                    for (int k = 0; k < 4; k++) begin
                        v_taps[k]   <= v_bus_i;
                        ia_taps[k]  <= i_phase_a_i;
                        ib_taps[k]  <= i_phase_b_i;
                        ic_taps[k]  <= i_phase_c_i;
                        spd_taps[k] <= motor_speed_i;
                        tmp_taps[k] <= motor_temp_i;
                    end
                end else begin
                    v_taps[0]   <= v_bus_i;       v_taps[1]   <= v_taps[0];   v_taps[2]   <= v_taps[1];   v_taps[3]   <= v_taps[2];
                    ia_taps[0]  <= i_phase_a_i;   ia_taps[1]  <= ia_taps[0];  ia_taps[2]  <= ia_taps[1];  ia_taps[3]  <= ia_taps[2];
                    ib_taps[0]  <= i_phase_b_i;   ib_taps[1]  <= ib_taps[0];  ib_taps[2]  <= ib_taps[1];  ib_taps[3]  <= ib_taps[2];
                    ic_taps[0]  <= i_phase_c_i;   ic_taps[1]  <= ic_taps[0];  ic_taps[2]  <= ic_taps[1];  ic_taps[3]  <= ic_taps[2];
                    spd_taps[0] <= motor_speed_i; spd_taps[1] <= spd_taps[0]; spd_taps[2] <= spd_taps[1]; spd_taps[3] <= spd_taps[2];
                    tmp_taps[0] <= motor_temp_i;  tmp_taps[1] <= tmp_taps[0]; tmp_taps[2] <= tmp_taps[1]; tmp_taps[3] <= tmp_taps[2];
                end
            end
        end
    end

endmodule

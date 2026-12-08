// =============================================================================
// File: axi_gpio.sv
// Description: AXI4-Lite GPIO peripheral (0x2000_2000) with hardware fault
//              injection trigger support.
// =============================================================================
module axi_gpio (
    input  logic        clk_i,
    input  logic        rst_ni,

    // AXI4-Lite Slave Interface
    input  logic [31:0] s_axi_awaddr_i,
    input  logic        s_axi_awvalid_i,
    output logic        s_axi_awready_o,
    input  logic [31:0] s_axi_wdata_i,
    input  logic [3:0]  s_axi_wstrb_i,
    input  logic        s_axi_wvalid_i,
    output logic        s_axi_wready_o,
    output logic [1:0]  s_axi_bresp_o,
    output logic        s_axi_bvalid_o,
    input  logic        s_axi_bready_i,

    input  logic [31:0] s_axi_araddr_i,
    input  logic        s_axi_arvalid_i,
    output logic        s_axi_arready_o,
    output logic [31:0] s_axi_rdata_o,
    output logic [1:0]  s_axi_rresp_o,
    output logic        s_axi_rvalid_o,
    input  logic        s_axi_rready_i,

    // Physical / external GPIO pins
    input  logic [31:0] gpio_in_i,
    output logic [31:0] gpio_out_o,
    output logic [31:0] gpio_dir_o,

    // GPIO-triggered fault injection to Recovery Domain
    output logic        gpio_fault_valid_o,
    input  logic        gpio_fault_ready_i,
    output logic [7:0]  gpio_fault_id_o,
    output logic [3:0]  gpio_fault_subsys_o,
    output logic [1:0]  gpio_fault_sev_o,
    output logic [3:0]  gpio_fault_ch_o
);

    logic [31:0] out_q, dir_q, fault_inj_en_q;
    logic [31:0] prev_in_q;

    assign gpio_out_o      = out_q;
    assign gpio_dir_o      = dir_q;
    assign s_axi_awready_o = !s_axi_bvalid_o && s_axi_wvalid_i;
    assign s_axi_wready_o  = !s_axi_bvalid_o && s_axi_awvalid_i;
    assign s_axi_bresp_o   = 2'b00;
    assign s_axi_arready_o = !s_axi_rvalid_o;
    assign s_axi_rresp_o   = 2'b00;

    // Rising edge on gpio_in_i[31] triggers fault injection when enabled
    wire trig_edge = fault_inj_en_q[0] && gpio_in_i[31] && !prev_in_q[31];

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            out_q               <= 32'd0;
            dir_q               <= 32'd0;
            fault_inj_en_q      <= 32'd0;
            prev_in_q           <= 32'd0;
            gpio_fault_valid_o  <= 1'b0;
            gpio_fault_id_o     <= 8'd0;
            gpio_fault_subsys_o <= 4'd0;
            gpio_fault_sev_o    <= 2'd0;
            gpio_fault_ch_o     <= 4'd0;
            s_axi_bvalid_o      <= 1'b0;
            s_axi_rvalid_o      <= 1'b0;
            s_axi_rdata_o       <= 32'd0;
        end else begin
            prev_in_q <= gpio_in_i;
            if (s_axi_bvalid_o && s_axi_bready_i) s_axi_bvalid_o <= 1'b0;
            if (s_axi_rvalid_o && s_axi_rready_i) s_axi_rvalid_o <= 1'b0;

            if (gpio_fault_valid_o && gpio_fault_ready_i) begin
                gpio_fault_valid_o <= 1'b0;
            end else if (trig_edge) begin
                gpio_fault_valid_o  <= 1'b1;
                gpio_fault_id_o     <= gpio_in_i[7:0];
                gpio_fault_subsys_o <= gpio_in_i[11:8];
                gpio_fault_sev_o    <= gpio_in_i[13:12];
                gpio_fault_ch_o     <= gpio_in_i[17:14];
            end

            if (s_axi_awvalid_i && s_axi_wvalid_i && !s_axi_bvalid_o) begin
                s_axi_bvalid_o <= 1'b1;
                case (s_axi_awaddr_i[3:0])
                    4'h4: out_q          <= s_axi_wdata_i;
                    4'h8: dir_q          <= s_axi_wdata_i;
                    4'hC: fault_inj_en_q <= s_axi_wdata_i;
                    default: ;
                endcase
            end

            if (s_axi_arvalid_i && s_axi_arready_o) begin
                s_axi_rvalid_o <= 1'b1;
                case (s_axi_araddr_i[3:0])
                    4'h0: s_axi_rdata_o <= gpio_in_i;
                    4'h4: s_axi_rdata_o <= out_q;
                    4'h8: s_axi_rdata_o <= dir_q;
                    4'hC: s_axi_rdata_o <= fault_inj_en_q;
                    default: s_axi_rdata_o <= 32'd0;
                endcase
            end
        end
    end

endmodule

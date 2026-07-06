`timescale 1ns/1ps

module fpga_swd_phy_4x (
    input  wire       pclk,
    input  wire       fclk,
    input  wire       reset,
    input  wire       calib,

    input  wire       swclk_en,
    input  wire       swdio_drive,
    input  wire       swdio_oe_bit,
    input  wire [1:0] sample_sel,
    input  wire       swdio_in,

    output wire       swclk,
    output wire       swdio_out,
    output wire       swdio_oe,
    output reg  [3:0] sample_bits,
    output reg        sample
);
    wire swclk_d0 = swclk_en ? 1'b0 : 1'b1;
    wire swclk_d1 = swclk_en ? 1'b0 : 1'b1;
    wire swclk_d2 = 1'b1;
    wire swclk_d3 = 1'b1;

`ifdef FPGA_BRIDGE_SIM_PHY
    reg swclk_r;
    reg swdio_out_r;
    reg swdio_oe_r;
    reg [1:0] phase;
    reg [3:0] sample_shift;

    assign swclk = swclk_r;
    assign swdio_out = swdio_out_r;
    assign swdio_oe = swdio_oe_r;

    always @(posedge fclk or negedge fclk or posedge reset) begin
        if (reset) begin
            phase <= 2'd0;
            swclk_r <= 1'b1;
            swdio_out_r <= 1'b1;
            swdio_oe_r <= 1'b1;
            sample_shift <= 4'd0;
            sample_bits <= 4'd0;
            sample <= 1'b0;
        end else begin
            case (phase)
                2'd0: begin
                    swclk_r <= swclk_d0;
                    sample_shift[0] <= swdio_in;
                end
                2'd1: begin
                    swclk_r <= swclk_d1;
                    sample_shift[1] <= swdio_in;
                end
                2'd2: begin
                    swclk_r <= swclk_d2;
                    sample_shift[2] <= swdio_in;
                end
                default: begin
                    swclk_r <= swclk_d3;
                    sample_shift[3] <= swdio_in;
                    sample_bits <= {swdio_in, sample_shift[2:0]};
                    case (sample_sel)
                        2'd0: sample <= sample_shift[0];
                        2'd1: sample <= sample_shift[1];
                        2'd2: sample <= sample_shift[2];
                        default: sample <= swdio_in;
                    endcase
                end
            endcase

            swdio_out_r <= swdio_drive;
            swdio_oe_r <= swdio_oe_bit;
            phase <= phase + 2'd1;
        end
    end
`else
    wire ides_q0;
    wire ides_q1;
    wire ides_q2;
    wire ides_q3;

    OSER4 swclk_oser (
        .Q0(swclk),
        .Q1(),
        .D0(swclk_d0),
        .D1(swclk_d1),
        .D2(swclk_d2),
        .D3(swclk_d3),
        .TX0(1'b0),
        .TX1(1'b0),
        .PCLK(pclk),
        .FCLK(fclk),
        .RESET(reset)
    );
    defparam swclk_oser.GSREN = "false";
    defparam swclk_oser.LSREN = "true";
    defparam swclk_oser.HWL = "false";
    defparam swclk_oser.TXCLK_POL = 1'b0;

    OSER4 swdio_out_oser (
        .Q0(swdio_out),
        .Q1(),
        .D0(swdio_drive),
        .D1(swdio_drive),
        .D2(swdio_drive),
        .D3(swdio_drive),
        .TX0(1'b0),
        .TX1(1'b0),
        .PCLK(pclk),
        .FCLK(fclk),
        .RESET(reset)
    );
    defparam swdio_out_oser.GSREN = "false";
    defparam swdio_out_oser.LSREN = "true";
    defparam swdio_out_oser.HWL = "false";
    defparam swdio_out_oser.TXCLK_POL = 1'b0;

    OSER4 swdio_oe_oser (
        .Q0(swdio_oe),
        .Q1(),
        .D0(swdio_oe_bit),
        .D1(swdio_oe_bit),
        .D2(swdio_oe_bit),
        .D3(swdio_oe_bit),
        .TX0(1'b0),
        .TX1(1'b0),
        .PCLK(pclk),
        .FCLK(fclk),
        .RESET(reset)
    );
    defparam swdio_oe_oser.GSREN = "false";
    defparam swdio_oe_oser.LSREN = "true";
    defparam swdio_oe_oser.HWL = "false";
    defparam swdio_oe_oser.TXCLK_POL = 1'b0;

    IDES4 swdio_ides (
        .Q0(ides_q0),
        .Q1(ides_q1),
        .Q2(ides_q2),
        .Q3(ides_q3),
        .D(swdio_in),
        .FCLK(fclk),
        .PCLK(pclk),
        .CALIB(calib),
        .RESET(reset)
    );
    defparam swdio_ides.GSREN = "false";
    defparam swdio_ides.LSREN = "true";

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            sample_bits <= 4'd0;
            sample <= 1'b0;
        end else begin
            sample_bits <= {ides_q3, ides_q2, ides_q1, ides_q0};
            case (sample_sel)
                2'd0: sample <= ides_q0;
                2'd1: sample <= ides_q1;
                2'd2: sample <= ides_q2;
                default: sample <= ides_q3;
            endcase
        end
    end
`endif
endmodule

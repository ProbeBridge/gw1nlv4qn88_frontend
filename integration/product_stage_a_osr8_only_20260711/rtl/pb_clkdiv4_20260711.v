`timescale 1ns / 1ps

module pb_clkdiv4_20260711 (
    input  wire hclkin,
    input  wire reset,
    output wire clkout
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg [1:0] div_count = 2'd0;

    assign clkout = clkout_r;

    always @(posedge hclkin or posedge reset) begin
        if (reset) begin
            clkout_r <= 1'b0;
            div_count <= 2'd0;
        end else begin
            if (div_count == 2'd1) begin
                div_count <= 2'd0;
                clkout_r <= ~clkout_r;
            end else begin
                div_count <= div_count + 2'd1;
            end
        end
    end
`else
    wire gw_gnd = 1'b0;
    wire resetn = ~reset;

    CLKDIV clkdiv_inst (
        .CLKOUT(clkout),
        .CALIB(gw_gnd),
        .HCLKIN(hclkin),
        .RESETN(resetn)
    );

    defparam clkdiv_inst.GSREN = "false";
    defparam clkdiv_inst.DIV_MODE = "4";
`endif
endmodule

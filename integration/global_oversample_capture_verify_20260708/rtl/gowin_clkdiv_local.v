`timescale 1ns/1ps

module gowin_clkdiv_local #(
    parameter DIV_MODE = "4"
) (
    input  wire hclkin,
    input  wire reset,
    output wire clkout
);
`ifdef SIM
    localparam integer DIV_INT =
        (DIV_MODE == "2") ? 2 :
        (DIV_MODE == "4") ? 4 :
        (DIV_MODE == "5") ? 5 : 4;

    reg clkout_r = 1'b0;
    integer div_count = 0;
    assign clkout = clkout_r;

    always @(posedge hclkin or posedge reset) begin
        if (reset) begin
            clkout_r <= 1'b0;
            div_count <= 0;
        end else begin
            if (div_count == ((DIV_INT / 2) - 1)) begin
                div_count <= 0;
                clkout_r <= ~clkout_r;
            end else begin
                div_count <= div_count + 1;
            end
        end
    end
`else
    wire resetn = ~reset;
    wire gw_gnd = 1'b0;

    CLKDIV clkdiv_inst (
        .CLKOUT(clkout),
        .CALIB(gw_gnd),
        .HCLKIN(hclkin),
        .RESETN(resetn)
    );
    defparam clkdiv_inst.GSREN = "false";
    defparam clkdiv_inst.DIV_MODE = DIV_MODE;
`endif
endmodule

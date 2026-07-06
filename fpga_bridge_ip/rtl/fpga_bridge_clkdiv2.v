`timescale 1ns/1ps

module fpga_bridge_clkdiv2 (
    input  wire clk_in,
    input  wire reset,
    output wire clk_out
);
`ifdef SIM
    reg clk_div_r = 1'b0;

    assign clk_out = clk_div_r;

    always @(posedge clk_in or posedge reset) begin
        if (reset) begin
            clk_div_r <= 1'b0;
        end else begin
            clk_div_r <= ~clk_div_r;
        end
    end
`else
    wire gw_gnd = 1'b0;

    CLKDIV clkdiv2_inst (
        .CLKOUT(clk_out),
        .CALIB(gw_gnd),
        .HCLKIN(clk_in),
        .RESETN(~reset)
    );
    defparam clkdiv2_inst.DIV_MODE = "2";
`endif
endmodule

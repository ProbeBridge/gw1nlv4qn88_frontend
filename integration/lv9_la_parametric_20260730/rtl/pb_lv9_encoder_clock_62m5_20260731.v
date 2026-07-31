`timescale 1ns / 1ps

// Divide the CSI PLL's 125 MHz byte clock with one fabric TFF, then promote
// the result onto a global clock network. The only frequency reference remains
// the board's external 50 MHz crystal; no internal oscillator is used.
module pb_lv9_encoder_clock_62m5_20260731 (
    input  wire clk_125m,
    input  wire reset_async,
    output wire clk_62m5
);
    reg clk_div_q = 1'b0;
    always @(posedge clk_125m or posedge reset_async) begin
        if (reset_async)
            clk_div_q <= 1'b0;
        else
            clk_div_q <= ~clk_div_q;
    end

`ifdef SIM
    assign clk_62m5 = clk_div_q;
`else
    BUFG u_encoder_bufg (
        .O(clk_62m5),
        .I(clk_div_q)
    );
`endif
endmodule

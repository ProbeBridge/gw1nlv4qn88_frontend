`timescale 1ns / 1ps

module pb_osr8_filter_20260711 (
    input  wire [7:0] sample_byte,
    input  wire       hold_bit,
    output wire       filtered_bit,
    output wire       tie
);
    wire [3:0] ones =
        sample_byte[0] + sample_byte[1] + sample_byte[2] + sample_byte[3] +
        sample_byte[4] + sample_byte[5] + sample_byte[6] + sample_byte[7];

    assign tie = (ones == 4'd4);
    assign filtered_bit = (ones >= 4'd5) ? 1'b1 :
                          (ones <= 4'd3) ? 1'b0 :
                          hold_bit;
endmodule

`timescale 1ns/1ps

module la_sample_to_channel_major (
    input  wire        pclk,
    input  wire        reset,
    input  wire [127:0] sample_major,
    output reg  [127:0] channel_major
);
    integer ch;
    integer bit_idx;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            channel_major <= 128'd0;
        end else begin
            for (ch = 0; ch < 16; ch = ch + 1) begin
                for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                    channel_major[ch * 8 + bit_idx] <= sample_major[bit_idx * 16 + ch];
                end
            end
        end
    end
endmodule

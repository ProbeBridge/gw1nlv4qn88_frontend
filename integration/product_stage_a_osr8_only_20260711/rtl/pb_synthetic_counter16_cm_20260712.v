`timescale 1ns / 1ps

// Generates eight consecutive 16-bit counter samples on every enabled PCLK.
// channel_major[ch*8 + sample] is bit ch of the corresponding sample.
// The base is always 8-aligned, so only a 13-bit counter/incrementer is needed.
module pb_synthetic_counter16_cm_20260712 (
    input  wire         clk,
    input  wire         reset,
    input  wire         clear,
    input  wire         enable,
    output wire         valid,
    output wire [15:0]  sample_base,
    output wire [127:0] channel_major
);
    reg [12:0] block_count = 13'd0;

    assign valid = enable && !clear && !reset;
    assign sample_base = {block_count, 3'b000};

    // Samples 0..7 directly encode their index in the low three channels.
    assign channel_major[0 * 8 +: 8] = 8'haa;
    assign channel_major[1 * 8 +: 8] = 8'hcc;
    assign channel_major[2 * 8 +: 8] = 8'hf0;

    genvar ch;
    generate
        for (ch = 3; ch < 16; ch = ch + 1) begin : gen_upper_channel
            assign channel_major[ch * 8 +: 8] = {8{block_count[ch - 3]}};
        end
    endgenerate

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            block_count <= 13'd0;
        end else if (clear) begin
            block_count <= 13'd0;
        end else if (enable) begin
            block_count <= block_count + 13'd1;
        end
    end
endmodule

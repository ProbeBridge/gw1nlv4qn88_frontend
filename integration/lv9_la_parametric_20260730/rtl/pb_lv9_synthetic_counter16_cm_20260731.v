`timescale 1ns / 1ps

// Eight consecutive samples of a free-running 16-bit counter, already laid
// out channel-major for the raw-ring writer.
module pb_lv9_synthetic_counter16_cm_20260731 #(
    parameter integer NUM_CHANNELS = 8
) (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         clear,
    input  wire                         enable,
    output wire                         valid,
    output wire [15:0]                  sample_base,
    output wire [NUM_CHANNELS*8-1:0]    channel_major
);
    reg [12:0] block_count;

    assign valid = enable && !clear && !reset;
    assign sample_base = {block_count, 3'b000};
    assign channel_major[0*8 +: 8] = 8'haa;
    assign channel_major[1*8 +: 8] = 8'hcc;
    assign channel_major[2*8 +: 8] = 8'hf0;

    genvar channel_index;
    generate
        for (channel_index = 3; channel_index < NUM_CHANNELS;
             channel_index = channel_index + 1) begin : gen_counter_bit
            assign channel_major[channel_index*8 +: 8] =
                {8{block_count[channel_index-3]}};
        end
    endgenerate

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display("ERROR synthetic counter: NUM_CHANNELS must be 8, 12, or 16");
            $finish;
        end
    end
`endif

    always @(posedge clk or posedge reset) begin
        if (reset)
            block_count <= 13'd0;
        else if (clear)
            block_count <= 13'd0;
        else if (enable)
            block_count <= block_count + 13'd1;
    end
endmodule

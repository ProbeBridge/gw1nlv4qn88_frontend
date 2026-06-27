`timescale 1ns/1ps

module la_frontend_1bitx16_impl_top (
    input  wire [15:0] din,
    input  wire        fclk,
    input  wire        reset,
    input  wire        calib,
    output wire        pclk,
    output wire [7:0]  probe
);
    wire [127:0] sample_major;
    wire [127:0] channel_major;

    la_frontend_1bitx16_core frontend (
        .din(din),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .pclk(pclk),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    la_rle_placeholder rle_placeholder (
        .pclk(pclk),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major),
        .probe(probe)
    );
endmodule

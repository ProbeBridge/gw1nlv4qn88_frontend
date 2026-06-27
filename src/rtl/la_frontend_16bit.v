`timescale 1ns/1ps

module la_frontend_16bit_core (
    input  wire [15:0] din,
    input  wire        fclk,
    input  wire        reset,
    input  wire        calib,
    output wire        pclk,
    output wire [127:0] sample_major,
    output wire [127:0] channel_major
);
    Gowin_DDR ides16 (
        .din(din),
        .fclk(fclk),
        .pclk(pclk),
        .reset(reset),
        .calib(calib),
        .q(sample_major)
    );

    la_sample_to_channel_major transpose (
        .pclk(pclk),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );
endmodule

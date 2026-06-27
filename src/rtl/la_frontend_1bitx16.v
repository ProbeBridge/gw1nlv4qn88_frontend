`timescale 1ns/1ps

module la_frontend_1bitx16_core (
    input  wire [15:0] din,
    input  wire        fclk,
    input  wire        reset,
    input  wire        calib,
    output wire        pclk,
    output wire [127:0] sample_major,
    output wire [127:0] channel_major
);
    wire clkdiv_resetn;

    assign clkdiv_resetn = ~reset;

    CLKDIV clkdiv_inst (
        .CLKOUT(pclk),
        .CALIB(1'b0),
        .HCLKIN(fclk),
        .RESETN(clkdiv_resetn)
    );
    defparam clkdiv_inst.DIV_MODE = "4";

    genvar ch;
    generate
        for (ch = 0; ch < 16; ch = ch + 1) begin : ides8_gen
            wire [7:0] q_lane;

            Gowin_DDR ides8_1bit (
                .din(din[ch +: 1]),
                .fclk(fclk),
                .pclk(pclk),
                .reset(reset),
                .calib(calib),
                .q(q_lane)
            );

            assign sample_major[ch + 16 * 0] = q_lane[0];
            assign sample_major[ch + 16 * 1] = q_lane[1];
            assign sample_major[ch + 16 * 2] = q_lane[2];
            assign sample_major[ch + 16 * 3] = q_lane[3];
            assign sample_major[ch + 16 * 4] = q_lane[4];
            assign sample_major[ch + 16 * 5] = q_lane[5];
            assign sample_major[ch + 16 * 6] = q_lane[6];
            assign sample_major[ch + 16 * 7] = q_lane[7];
        end
    endgenerate

    la_sample_to_channel_major transpose (
        .pclk(pclk),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );
endmodule

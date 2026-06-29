`timescale 1ns/1ps

module la_capture_frontend_lq144 (
    input  wire [15:0] la_din,
    input  wire        fclk,
    input  wire        reset,
    input  wire        calib,
    output wire        pclk_out,
    output reg         capture_valid,
    output reg  [15:0] capture_word
);
    wire [127:0] sample_major;
    wire [127:0] channel_major;
    wire         pclk;

    assign pclk_out = pclk;

    la_frontend_16bit_core frontend (
        .din(la_din),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .pclk(pclk),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    integer ch;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            capture_valid <= 1'b0;
            capture_word  <= 16'd0;
        end else begin
            capture_valid <= 1'b1;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                capture_word[ch] <= ^channel_major[ch * 8 +: 8];
            end
        end
    end
endmodule

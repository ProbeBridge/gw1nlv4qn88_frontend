`timescale 1ns/1ps

module Gowin_DDR (
    input  wire [15:0] din,
    input  wire        fclk,
    output reg         pclk,
    input  wire        reset,
    input  wire        calib,
    output reg  [127:0] q
);
    reg [127:0] sample_buf;
    integer phase;

    initial begin
        pclk = 1'b0;
        q = 128'd0;
        sample_buf = 128'd0;
        phase = 0;
    end

    always @(posedge fclk or negedge fclk or posedge reset) begin
        if (reset) begin
            pclk = 1'b0;
            q = 128'd0;
            sample_buf = 128'd0;
            phase = 0;
        end else begin
            sample_buf[phase * 16 +: 16] = din;

            if (phase == 3) begin
                pclk = 1'b0;
            end

            if (phase == 7) begin
                q = sample_buf;
                phase = 0;
                pclk = 1'b1;
            end else begin
                phase = phase + 1;
            end
        end
    end
endmodule

`timescale 1ns / 1ps

// Starts one 1920-byte x 8-line CSI transport frame once at least one complete
// line is buffered. A following frame is armed only after frame_done.
module pb_lv9_csi_stream_start_ctrl_20260731 #(
    parameter [12:0] LINE_WORDS32 = 13'd480
) (
    input  wire        byteclk,
    input  wire        reset_n,
    input  wire        core_busy,
    input  wire        core_frame_done,
    input  wire [12:0] fifo_rd_level,
    output reg         core_start
);
    reg start_armed;

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            core_start <= 1'b0;
            start_armed <= 1'b1;
        end else begin
            core_start <= 1'b0;
            if (core_frame_done)
                start_armed <= 1'b1;
            if (start_armed && !core_busy &&
                fifo_rd_level >= LINE_WORDS32) begin
                core_start <= 1'b1;
                start_armed <= 1'b0;
            end
        end
    end
endmodule

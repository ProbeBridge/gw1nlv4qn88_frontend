`timescale 1ns / 1ps

module pb_block_descriptor_fifo_20260711 #(
    parameter integer DEPTH_LOG2 = 4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        push_valid,
    input  wire [15:0] push_start_ptr,
    input  wire [15:0] push_word_count,

    output reg  [7:0]  level,
    output reg  [15:0] total_pushed,
    output reg  [15:0] total_overflow,
    output reg  [15:0] last_start_ptr,
    output reg  [15:0] last_word_count,
    output reg         push_toggle
);
    localparam integer DEPTH = (1 << DEPTH_LOG2);
    localparam [7:0] DEPTH_U8 = (1 << DEPTH_LOG2);

    reg [DEPTH_LOG2-1:0] wr_ptr;
    reg [31:0] fifo_mem [0:DEPTH-1];

    always @(posedge clk) begin
        if (reset || clear) begin
            wr_ptr <= {DEPTH_LOG2{1'b0}};
            level <= 8'h00;
            total_pushed <= 16'h0000;
            total_overflow <= 16'h0000;
            last_start_ptr <= 16'h0000;
            last_word_count <= 16'h0000;
            push_toggle <= 1'b0;
        end else if (push_valid) begin
            last_start_ptr <= push_start_ptr;
            last_word_count <= push_word_count;
            total_pushed <= total_pushed + 16'd1;
            push_toggle <= ~push_toggle;

            if (level < DEPTH_U8) begin
                fifo_mem[wr_ptr] <= {push_word_count, push_start_ptr};
                wr_ptr <= wr_ptr + {{(DEPTH_LOG2-1){1'b0}}, 1'b1};
                level <= level + 8'd1;
            end else begin
                total_overflow <= total_overflow + 16'd1;
            end
        end
    end

    wire [31:0] unused_fifo_word0 = fifo_mem[wr_ptr];
endmodule

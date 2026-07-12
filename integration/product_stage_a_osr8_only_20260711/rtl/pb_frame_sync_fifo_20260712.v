`timescale 1ns / 1ps

// Single-clock 32-bit frame FIFO. The encoder, SPI overlay, and both memory
// ports use the same fixed 80 MHz rPLL clock in the product top.
module pb_frame_sync_fifo_20260712 #(
    parameter integer DEPTH_LOG2 = 11
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,

    input  wire        write_en,
    input  wire [31:0] write_data,
    output wire        full,
    output reg         overflow_seen,
    output wire [11:0] level,
    output wire [11:0] free_words,
    output wire        write_accept,

    input  wire        read_en,
    output reg  [31:0] read_data,
    output reg         read_valid,
    output wire        empty,
    output reg         underflow_seen
);
    localparam integer DEPTH = (1 << DEPTH_LOG2);
    localparam [11:0] DEPTH_LEVEL = (12'd1 << DEPTH_LOG2);

    reg [31:0] mem [0:DEPTH-1];
    reg [DEPTH_LOG2-1:0] write_addr;
    reg [DEPTH_LOG2-1:0] read_addr;
    reg [11:0] level_q;

    assign full = (level_q == DEPTH_LEVEL);
    assign empty = (level_q == 12'd0);
    wire can_write = write_en && !full;
    wire can_read = read_en && !empty;
    assign write_accept = can_write;
    assign level = level_q;
    assign free_words = DEPTH_LEVEL - level_q;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            write_addr <= {DEPTH_LOG2{1'b0}};
            read_addr <= {DEPTH_LOG2{1'b0}};
            level_q <= 12'd0;
            overflow_seen <= 1'b0;
            underflow_seen <= 1'b0;
            read_data <= 32'd0;
            read_valid <= 1'b0;
        end else if (clear) begin
            write_addr <= {DEPTH_LOG2{1'b0}};
            read_addr <= {DEPTH_LOG2{1'b0}};
            level_q <= 12'd0;
            overflow_seen <= 1'b0;
            underflow_seen <= 1'b0;
            read_data <= 32'd0;
            read_valid <= 1'b0;
        end else begin
            read_valid <= 1'b0;

            case ({can_write, can_read})
                2'b10: level_q <= level_q + 12'd1;
                2'b01: level_q <= level_q - 12'd1;
                default: begin end
            endcase

            if (can_write) begin
                mem[write_addr] <= write_data;
                write_addr <= write_addr + {{(DEPTH_LOG2-1){1'b0}}, 1'b1};
            end else if (write_en) begin
                overflow_seen <= 1'b1;
            end

            if (can_read) begin
                read_data <= mem[read_addr];
                read_addr <= read_addr + {{(DEPTH_LOG2-1){1'b0}}, 1'b1};
                read_valid <= 1'b1;
            end else if (read_en) begin
                underflow_seen <= 1'b1;
            end
        end
    end
endmodule

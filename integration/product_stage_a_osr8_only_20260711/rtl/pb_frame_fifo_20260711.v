`timescale 1ns / 1ps

module pb_frame_fifo_20260711 #(
    parameter integer DEPTH_LOG2 = 10
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        write_en,
    input  wire [31:0] write_data,
    input  wire        read_en,

    output reg  [31:0] read_data,
    output reg         read_valid,
    output wire        empty,
    output wire        full,
    output reg  [11:0] level,
    output reg         overflow_seen,
    output reg         underflow_seen
);
    localparam integer DEPTH = (1 << DEPTH_LOG2);
    localparam [11:0] DEPTH_LEVEL = (1 << DEPTH_LOG2);

    reg [31:0] mem [0:DEPTH-1];
    reg [DEPTH_LOG2-1:0] wr_ptr;
    reg [DEPTH_LOG2-1:0] rd_ptr;

    wire can_write = write_en && !full;
    wire can_read = read_en && !empty;

    assign empty = (level == 12'd0);
    assign full = (level == DEPTH_LEVEL);

    always @(posedge clk) begin
        if (reset || clear) begin
            wr_ptr <= {DEPTH_LOG2{1'b0}};
            rd_ptr <= {DEPTH_LOG2{1'b0}};
            level <= 12'd0;
            read_data <= 32'h00000000;
            read_valid <= 1'b0;
            overflow_seen <= 1'b0;
            underflow_seen <= 1'b0;
        end else begin
            read_valid <= 1'b0;

            if (can_write) begin
                mem[wr_ptr] <= write_data;
                wr_ptr <= wr_ptr + {{(DEPTH_LOG2-1){1'b0}}, 1'b1};
            end else if (write_en) begin
                overflow_seen <= 1'b1;
            end

            if (can_read) begin
                read_data <= mem[rd_ptr];
                rd_ptr <= rd_ptr + {{(DEPTH_LOG2-1){1'b0}}, 1'b1};
                read_valid <= 1'b1;
            end else if (read_en) begin
                underflow_seen <= 1'b1;
            end

            case ({can_write, can_read})
                2'b10: level <= level + 12'd1;
                2'b01: level <= level - 12'd1;
                default: level <= level;
            endcase
        end
    end
endmodule

`timescale 1ns / 1ps

module pb_frame_async_fifo_20260711 #(
    parameter integer DEPTH_LOG2 = 9
) (
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        reset,
    input  wire        wr_clear,
    input  wire        rd_clear,

    input  wire        write_en,
    input  wire [31:0] write_data,
    output reg         wr_full,
    output reg         wr_overflow_seen,

    input  wire        read_en,
    output reg  [31:0] read_data,
    output reg         read_valid,
    output wire        rd_empty,
    output wire        rd_full,
    output reg  [11:0] rd_level,
    output reg         rd_overflow_seen,
    output reg         rd_underflow_seen
);
    localparam integer DEPTH = (1 << DEPTH_LOG2);
    localparam integer PTR_WIDTH = DEPTH_LOG2 + 1;

    reg [31:0] mem [0:DEPTH-1];
    reg [PTR_WIDTH-1:0] wr_bin;
    reg [PTR_WIDTH-1:0] wr_gray;
    reg [PTR_WIDTH-1:0] rd_bin;
    reg [PTR_WIDTH-1:0] rd_gray;
    reg [PTR_WIDTH-1:0] rd_gray_wr_meta;
    reg [PTR_WIDTH-1:0] rd_gray_wr_sync;
    reg [PTR_WIDTH-1:0] wr_gray_rd_meta;
    reg [PTR_WIDTH-1:0] wr_gray_rd_sync;
    reg wr_overflow_toggle;
    reg wr_overflow_toggle_rd_meta;
    reg wr_overflow_toggle_rd_sync;
    reg wr_overflow_toggle_rd_seen;
    reg [3:0] rd_overflow_clear_hold;

    wire [PTR_WIDTH-1:0] wr_bin_inc = wr_bin + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
    wire [PTR_WIDTH-1:0] wr_gray_inc = (wr_bin_inc >> 1) ^ wr_bin_inc;
    wire can_write = write_en && !wr_full;
    wire can_read = read_en && !rd_empty;
    wire [PTR_WIDTH-1:0] wr_bin_next = can_write ? wr_bin_inc : wr_bin;
    wire [PTR_WIDTH-1:0] wr_gray_next = can_write ? wr_gray_inc : wr_gray;
    wire [PTR_WIDTH-1:0] rd_bin_next = rd_bin + {{(PTR_WIDTH-1){1'b0}}, (read_en && !rd_empty)};
    wire [PTR_WIDTH-1:0] rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;
    wire wr_full_next = (wr_gray_next == {~rd_gray_wr_sync[PTR_WIDTH-1:PTR_WIDTH-2],
                                          rd_gray_wr_sync[PTR_WIDTH-3:0]});

    assign rd_empty = (rd_gray == wr_gray_rd_sync);
    assign rd_full = (rd_level == (12'd1 << DEPTH_LOG2));

    function [PTR_WIDTH-1:0] gray_to_bin;
        input [PTR_WIDTH-1:0] gray;
        integer i;
        begin
            gray_to_bin[PTR_WIDTH-1] = gray[PTR_WIDTH-1];
            for (i = PTR_WIDTH - 2; i >= 0; i = i - 1) begin
                gray_to_bin[i] = gray_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    wire [PTR_WIDTH-1:0] wr_bin_rd = gray_to_bin(wr_gray_rd_sync);
    wire [PTR_WIDTH-1:0] rd_used = wr_bin_rd - rd_bin;

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            wr_bin <= {PTR_WIDTH{1'b0}};
            wr_gray <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_meta <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_sync <= {PTR_WIDTH{1'b0}};
            wr_full <= 1'b0;
            wr_overflow_seen <= 1'b0;
            wr_overflow_toggle <= 1'b0;
        end else if (wr_clear) begin
            wr_bin <= {PTR_WIDTH{1'b0}};
            wr_gray <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_meta <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_sync <= {PTR_WIDTH{1'b0}};
            wr_full <= 1'b0;
            wr_overflow_seen <= 1'b0;
            wr_overflow_toggle <= 1'b0;
        end else begin
            rd_gray_wr_meta <= rd_gray;
            rd_gray_wr_sync <= rd_gray_wr_meta;
            wr_full <= wr_full_next;

            if (can_write) begin
                mem[wr_bin[DEPTH_LOG2-1:0]] <= write_data;
                wr_bin <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end else if (write_en) begin
                wr_overflow_seen <= 1'b1;
                wr_overflow_toggle <= ~wr_overflow_toggle;
            end
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_bin <= {PTR_WIDTH{1'b0}};
            rd_gray <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_meta <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_sync <= {PTR_WIDTH{1'b0}};
            read_data <= 32'h00000000;
            read_valid <= 1'b0;
            rd_level <= 12'd0;
            rd_overflow_seen <= 1'b0;
            rd_underflow_seen <= 1'b0;
            wr_overflow_toggle_rd_meta <= 1'b0;
            wr_overflow_toggle_rd_sync <= 1'b0;
            wr_overflow_toggle_rd_seen <= 1'b0;
            rd_overflow_clear_hold <= 4'h0;
        end else if (rd_clear) begin
            rd_bin <= {PTR_WIDTH{1'b0}};
            rd_gray <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_meta <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_sync <= {PTR_WIDTH{1'b0}};
            read_data <= 32'h00000000;
            read_valid <= 1'b0;
            rd_level <= 12'd0;
            rd_overflow_seen <= 1'b0;
            rd_underflow_seen <= 1'b0;
            wr_overflow_toggle_rd_meta <= 1'b0;
            wr_overflow_toggle_rd_sync <= 1'b0;
            wr_overflow_toggle_rd_seen <= 1'b0;
            rd_overflow_clear_hold <= 4'hf;
        end else begin
            wr_gray_rd_meta <= wr_gray;
            wr_gray_rd_sync <= wr_gray_rd_meta;
            wr_overflow_toggle_rd_meta <= wr_overflow_toggle;
            wr_overflow_toggle_rd_sync <= wr_overflow_toggle_rd_meta;
            read_valid <= 1'b0;
            rd_level <= {{(12-PTR_WIDTH){1'b0}}, rd_used};

            if (rd_overflow_clear_hold != 4'h0) begin
                rd_overflow_clear_hold <= rd_overflow_clear_hold - 4'd1;
                wr_overflow_toggle_rd_seen <= wr_overflow_toggle_rd_sync;
                rd_overflow_seen <= 1'b0;
            end else if (wr_overflow_toggle_rd_sync != wr_overflow_toggle_rd_seen) begin
                wr_overflow_toggle_rd_seen <= wr_overflow_toggle_rd_sync;
                rd_overflow_seen <= 1'b1;
            end

            if (can_read) begin
                read_data <= mem[rd_bin[DEPTH_LOG2-1:0]];
                rd_bin <= rd_bin_next;
                rd_gray <= rd_gray_next;
                read_valid <= 1'b1;
            end else if (read_en) begin
                rd_underflow_seen <= 1'b1;
            end
        end
    end
endmodule

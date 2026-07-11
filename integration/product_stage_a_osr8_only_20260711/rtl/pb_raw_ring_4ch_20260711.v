`timescale 1ns / 1ps

module pb_raw_ring_4ch_20260711 #(
    parameter integer ADDR_WIDTH = 8,
    parameter integer BLOCK_WORDS = 64,
    parameter integer DESC_DEPTH_LOG2 = 4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire [3:0]  byte_valid,
    input  wire [7:0]  byte_ch0,
    input  wire [7:0]  byte_ch1,
    input  wire [7:0]  byte_ch2,
    input  wire [7:0]  byte_ch3,
    input  wire [15:0] debug_read_addr,

    output reg         write_pulse,
    output reg         write_toggle,
    output reg         block_commit_pulse,
    output reg         block_commit_toggle,
    output reg  [15:0] write_count,
    output wire [15:0] write_ptr,
    output wire [15:0] block_count,
    output reg  [7:0]  overflow_count,
    output reg  [7:0]  drop_count,
    output wire [7:0]  status,
    output reg  [31:0] last_word,
    output reg  [31:0] debug_read_word,
    output wire [7:0]  desc_level,
    output wire [7:0]  desc_overflow_count
);
    localparam integer DEPTH = (1 << ADDR_WIDTH);
    localparam [15:0] BLOCK_WORDS_U16 = BLOCK_WORDS;
    localparam [15:0] BLOCK_LAST_U16 = BLOCK_WORDS - 1;

    reg [ADDR_WIDTH-1:0] wr_ptr_q;
    reg [ADDR_WIDTH-1:0] block_start_ptr;
    reg [15:0] block_word_count;
    reg write_seen;
    reg block_seen;
    reg overflow_seen;
    reg drop_seen;
    reg [31:0] ring_mem [0:DEPTH-1];

    wire [15:0] desc_overflow_count_w;
    wire full_group_valid = enable && (byte_valid == 4'hf);
    wire partial_group_valid = enable && (|byte_valid) && (byte_valid != 4'hf);
    wire [31:0] write_word = {byte_ch3, byte_ch2, byte_ch1, byte_ch0};
    wire commit_now = full_group_valid && (block_word_count == BLOCK_LAST_U16);
    wire desc_overflow_seen = |desc_overflow_count;
    wire [15:0] desc_start_ptr = {{(16-ADDR_WIDTH){1'b0}}, block_start_ptr};

    assign write_ptr = {{(16-ADDR_WIDTH){1'b0}}, wr_ptr_q};
    assign status = {
        full_group_valid,
        partial_group_valid,
        enable,
        desc_overflow_seen,
        drop_seen,
        overflow_seen,
        block_seen,
        write_seen
    };

    pb_block_descriptor_fifo_20260711 #(
        .DEPTH_LOG2(DESC_DEPTH_LOG2)
    ) u_desc_fifo (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .push_valid(commit_now),
        .push_start_ptr(desc_start_ptr),
        .push_word_count(BLOCK_WORDS_U16),
        .level(desc_level),
        .total_pushed(block_count),
        .total_overflow(desc_overflow_count_w),
        .last_start_ptr(),
        .last_word_count(),
        .push_toggle()
    );

    assign desc_overflow_count = desc_overflow_count_w[7:0];

    always @(posedge clk) begin
        debug_read_word <= ring_mem[debug_read_addr[ADDR_WIDTH-1:0]];

        if (reset || clear) begin
            wr_ptr_q <= {ADDR_WIDTH{1'b0}};
            block_start_ptr <= {ADDR_WIDTH{1'b0}};
            block_word_count <= 16'h0000;
            write_pulse <= 1'b0;
            write_toggle <= 1'b0;
            block_commit_pulse <= 1'b0;
            block_commit_toggle <= 1'b0;
            write_count <= 16'h0000;
            overflow_count <= 8'h00;
            drop_count <= 8'h00;
            last_word <= 32'h00000000;
            debug_read_word <= 32'h00000000;
            write_seen <= 1'b0;
            block_seen <= 1'b0;
            overflow_seen <= 1'b0;
            drop_seen <= 1'b0;
        end else begin
            write_pulse <= 1'b0;
            block_commit_pulse <= 1'b0;

            if (partial_group_valid) begin
                drop_count <= drop_count + 8'd1;
                drop_seen <= 1'b1;
            end

            if (full_group_valid) begin
                ring_mem[wr_ptr_q] <= write_word;
                last_word <= write_word;
                write_count <= write_count + 16'd1;
                write_pulse <= 1'b1;
                write_toggle <= ~write_toggle;
                write_seen <= 1'b1;

                if (wr_ptr_q == {ADDR_WIDTH{1'b1}}) begin
                    overflow_count <= overflow_count + 8'd1;
                    overflow_seen <= 1'b1;
                end
                wr_ptr_q <= wr_ptr_q + {{(ADDR_WIDTH-1){1'b0}}, 1'b1};

                if (commit_now) begin
                    block_word_count <= 16'h0000;
                    block_start_ptr <= wr_ptr_q + {{(ADDR_WIDTH-1){1'b0}}, 1'b1};
                    block_commit_pulse <= 1'b1;
                    block_commit_toggle <= ~block_commit_toggle;
                    block_seen <= 1'b1;
                end else begin
                    block_word_count <= block_word_count + 16'd1;
                end
            end
        end
    end
endmodule

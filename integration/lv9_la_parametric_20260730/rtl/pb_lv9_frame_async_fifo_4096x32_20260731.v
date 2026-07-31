`timescale 1ns / 1ps

// Fixed-size dual-clock frame FIFO. This is the validated Gray-pointer FIFO
// used by the earlier CSI product build, moved into the LV9 integration so
// the 50 MHz encoder and 125 MHz CSI reader remain independent.
module pb_lv9_frame_async_fifo_4096x32_20260731 (
    input  wire         wr_clk,
    input  wire         rd_clk,
    input  wire         reset,
    input  wire         wr_clear,
    input  wire         rd_clear,

    input  wire         write_en,
    input  wire [31:0]  write_data,
    output reg          wr_full,
    output reg          wr_overflow_seen,
    output reg  [12:0]  wr_level,
    output reg  [12:0]  wr_free_words,
    output wire         write_accept,

    input  wire         read_en,
    output reg  [31:0]  read_data,
    output reg          read_valid,
    output reg          rd_empty,
    output wire         rd_full,
    output reg  [12:0]  rd_level,
    output reg          rd_overflow_seen,
    output reg          rd_underflow_seen
);
    localparam integer ADDR_WIDTH = 12;
    localparam integer PTR_WIDTH = ADDR_WIDTH + 1;
    localparam [12:0] DEPTH_WORDS = 13'd4096;

    (* syn_ramstyle = "block_ram" *)
    reg [31:0] mem [0:4095];

    reg [PTR_WIDTH-1:0] wr_bin;
    reg [PTR_WIDTH-1:0] wr_gray;
    reg [PTR_WIDTH-1:0] rd_bin;
    reg [PTR_WIDTH-1:0] rd_gray;
    reg [PTR_WIDTH-1:0] rd_bin_ahead;
    reg [PTR_WIDTH-1:0] rd_gray_ahead;
    reg [PTR_WIDTH-1:0] rd_bin_ahead2;
    reg [PTR_WIDTH-1:0] rd_gray_ahead2;
    reg rd_ahead2_low_wrap;
    reg rd_eq0_low_q;
    reg rd_eq0_high_q;
    reg rd_eq1_low_q;
    reg rd_eq1_high_q;
    reg rd_eq2_low_q;
    reg rd_eq2_high_q;
    reg rd_advanced_q;

    (* syn_preserve = 1 *) reg [PTR_WIDTH-1:0] rd_gray_wr_meta;
    (* syn_preserve = 1 *) reg [PTR_WIDTH-1:0] rd_gray_wr_sync;
    (* syn_preserve = 1 *) reg [PTR_WIDTH-1:0] wr_gray_rd_meta;
    (* syn_preserve = 1 *) reg [PTR_WIDTH-1:0] wr_gray_rd_sync;

    reg [PTR_WIDTH-1:0] rd_bin_wr_q;
    reg [PTR_WIDTH-1:0] wr_bin_rd_q;
    reg [6:0] wr_bin_high_rd_q;
    reg [5:0] wr_gray_low_rd_q;
    reg wr_overflow_rd_meta;
    reg wr_overflow_rd_sync;
    reg [3:0] rd_overflow_clear_hold;

    // Either domain may request a flush. Assertion is asynchronous, while
    // release is synchronized independently so neither port resumes early.
    wire clear_async = reset || wr_clear || rd_clear;
    reg [2:0] wr_reset_pipe;
    reg [2:0] rd_reset_pipe;
    always @(posedge wr_clk or posedge clear_async) begin
        if (clear_async)
            wr_reset_pipe <= 3'b111;
        else
            wr_reset_pipe <= {wr_reset_pipe[1:0], 1'b0};
    end
    always @(posedge rd_clk or posedge clear_async) begin
        if (clear_async)
            rd_reset_pipe <= 3'b111;
        else
            rd_reset_pipe <= {rd_reset_pipe[1:0], 1'b0};
    end
    wire wr_local_reset = wr_reset_pipe[2];
    wire rd_local_reset = rd_reset_pipe[2];

    function [PTR_WIDTH-1:0] gray_to_bin;
        input [PTR_WIDTH-1:0] gray;
        begin
            gray_to_bin[12] = gray[12];
            gray_to_bin[11] = ^gray[12:11];
            gray_to_bin[10] = ^gray[12:10];
            gray_to_bin[9] = ^gray[12:9];
            gray_to_bin[8] = ^gray[12:8];
            gray_to_bin[7] = ^gray[12:7];
            gray_to_bin[6] = ^gray[12:6];
            gray_to_bin[5] = ^gray[12:5];
            gray_to_bin[4] = ^gray[12:4];
            gray_to_bin[3] = ^gray[12:3];
            gray_to_bin[2] = ^gray[12:2];
            gray_to_bin[1] = ^gray[12:1];
            gray_to_bin[0] = ^gray[12:0];
        end
    endfunction

    function [6:0] gray7_to_bin;
        input [6:0] gray;
        begin
            gray7_to_bin[6] = gray[6];
            gray7_to_bin[5] = ^gray[6:5];
            gray7_to_bin[4] = ^gray[6:4];
            gray7_to_bin[3] = ^gray[6:3];
            gray7_to_bin[2] = ^gray[6:2];
            gray7_to_bin[1] = ^gray[6:1];
            gray7_to_bin[0] = ^gray[6:0];
        end
    endfunction

    wire can_write = write_en && !wr_full;
    wire can_read = read_en && !rd_empty;

    wire [PTR_WIDTH-1:0] wr_bin_next =
        wr_bin + {{(PTR_WIDTH-1){1'b0}}, can_write};
    wire [PTR_WIDTH-1:0] wr_gray_next =
        (wr_bin_next >> 1) ^ wr_bin_next;
    wire [PTR_WIDTH-1:0] rd_bin_next =
        can_read ? rd_bin_ahead : rd_bin;
    wire [PTR_WIDTH-1:0] rd_gray_next =
        can_read ? rd_gray_ahead : rd_gray;
    wire [5:0] rd_ahead2_low_next = rd_bin_ahead2[5:0] + 6'd1;
    wire [6:0] rd_ahead2_high_next = rd_bin_ahead2[12:6] +
                                     {6'd0, rd_ahead2_low_wrap};
    wire [PTR_WIDTH-1:0] rd_bin_ahead2_next =
        {rd_ahead2_high_next, rd_ahead2_low_next};
    wire [PTR_WIDTH-1:0] rd_gray_ahead2_next =
        (rd_bin_ahead2_next >> 1) ^ rd_bin_ahead2_next;

    wire wr_full_next =
        wr_gray_next == {~rd_gray_wr_sync[PTR_WIDTH-1:PTR_WIDTH-2],
                         rd_gray_wr_sync[PTR_WIDTH-3:0]};
    wire rd_hold_equal = rd_advanced_q ?
        (rd_eq1_low_q && rd_eq1_high_q) :
        (rd_eq0_low_q && rd_eq0_high_q);
    wire rd_after_read_equal = rd_advanced_q ?
        (rd_eq2_low_q && rd_eq2_high_q) :
        (rd_eq1_low_q && rd_eq1_high_q);
    assign rd_full = rd_level == DEPTH_WORDS;
    assign write_accept = can_write;

    always @(posedge wr_clk or posedge wr_local_reset) begin
        if (wr_local_reset) begin
            wr_bin <= {PTR_WIDTH{1'b0}};
            wr_gray <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_meta <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_sync <= {PTR_WIDTH{1'b0}};
            rd_bin_wr_q <= {PTR_WIDTH{1'b0}};
            wr_full <= 1'b0;
            wr_overflow_seen <= 1'b0;
            wr_level <= 13'd0;
            wr_free_words <= DEPTH_WORDS;
        end else begin
            rd_gray_wr_meta <= rd_gray;
            rd_gray_wr_sync <= rd_gray_wr_meta;
            rd_bin_wr_q <= gray_to_bin(rd_gray_wr_sync);
            wr_full <= wr_full_next;
            // These status values intentionally trail accepted writes. The
            // integration subtracts a reservation margin before admission.
            wr_level <= wr_bin - rd_bin_wr_q;
            wr_free_words <= DEPTH_WORDS - (wr_bin - rd_bin_wr_q);

            if (can_write) begin
                mem[wr_bin[ADDR_WIDTH-1:0]] <= write_data;
                wr_bin <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end else if (write_en) begin
                wr_overflow_seen <= 1'b1;
            end
        end
    end

    always @(posedge rd_clk or posedge rd_local_reset) begin
        if (rd_local_reset) begin
            rd_bin <= {PTR_WIDTH{1'b0}};
            rd_gray <= {PTR_WIDTH{1'b0}};
            rd_bin_ahead <= {{(PTR_WIDTH-1){1'b0}}, 1'b1};
            rd_gray_ahead <= {{(PTR_WIDTH-1){1'b0}}, 1'b1};
            rd_bin_ahead2 <= {{(PTR_WIDTH-2){1'b0}}, 2'b10};
            rd_gray_ahead2 <= {{(PTR_WIDTH-2){1'b0}}, 2'b11};
            rd_ahead2_low_wrap <= 1'b0;
            rd_eq0_low_q <= 1'b1;
            rd_eq0_high_q <= 1'b1;
            rd_eq1_low_q <= 1'b0;
            rd_eq1_high_q <= 1'b1;
            rd_eq2_low_q <= 1'b0;
            rd_eq2_high_q <= 1'b1;
            rd_advanced_q <= 1'b0;
            wr_gray_rd_meta <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_sync <= {PTR_WIDTH{1'b0}};
            wr_bin_rd_q <= {PTR_WIDTH{1'b0}};
            wr_bin_high_rd_q <= 7'd0;
            wr_gray_low_rd_q <= 6'd0;
            read_data <= 32'd0;
            read_valid <= 1'b0;
            rd_empty <= 1'b1;
            rd_level <= 13'd0;
            rd_overflow_seen <= 1'b0;
            rd_underflow_seen <= 1'b0;
            wr_overflow_rd_meta <= 1'b0;
            wr_overflow_rd_sync <= 1'b0;
            rd_overflow_clear_hold <= 4'hf;
        end else begin
            wr_gray_rd_meta <= wr_gray;
            wr_gray_rd_sync <= wr_gray_rd_meta;
            wr_bin_high_rd_q <= gray7_to_bin(wr_gray_rd_sync[12:6]);
            wr_gray_low_rd_q <= wr_gray_rd_sync[5:0];
            wr_bin_rd_q[12:6] <= wr_bin_high_rd_q;
            wr_bin_rd_q[5] <= wr_bin_high_rd_q[0] ^
                              wr_gray_low_rd_q[5];
            wr_bin_rd_q[4] <= wr_bin_high_rd_q[0] ^
                              ^wr_gray_low_rd_q[5:4];
            wr_bin_rd_q[3] <= wr_bin_high_rd_q[0] ^
                              ^wr_gray_low_rd_q[5:3];
            wr_bin_rd_q[2] <= wr_bin_high_rd_q[0] ^
                              ^wr_gray_low_rd_q[5:2];
            wr_bin_rd_q[1] <= wr_bin_high_rd_q[0] ^
                              ^wr_gray_low_rd_q[5:1];
            wr_bin_rd_q[0] <= wr_bin_high_rd_q[0] ^
                              ^wr_gray_low_rd_q[5:0];
            wr_overflow_rd_meta <= wr_overflow_seen;
            wr_overflow_rd_sync <= wr_overflow_rd_meta;
            read_valid <= can_read;
            // Compare C0/C1/C2 in parallel and remember whether the pointers
            // advanced after that snapshot.  The following cycle selects
            // the aligned result with only a 1-bit mux and 2-input AND.
            rd_eq0_low_q <= rd_gray[5:0] == wr_gray_rd_sync[5:0];
            rd_eq0_high_q <= rd_gray[12:6] == wr_gray_rd_sync[12:6];
            rd_eq1_low_q <=
                rd_gray_ahead[5:0] == wr_gray_rd_sync[5:0];
            rd_eq1_high_q <=
                rd_gray_ahead[12:6] == wr_gray_rd_sync[12:6];
            rd_eq2_low_q <=
                rd_gray_ahead2[5:0] == wr_gray_rd_sync[5:0];
            rd_eq2_high_q <=
                rd_gray_ahead2[12:6] == wr_gray_rd_sync[12:6];
            rd_advanced_q <= can_read;
            if (rd_empty)
                rd_empty <= rd_hold_equal;
            else if (can_read)
                rd_empty <= rd_after_read_equal;
            rd_level <= wr_bin_rd_q - rd_bin;

            if (rd_overflow_clear_hold != 4'd0) begin
                rd_overflow_clear_hold <= rd_overflow_clear_hold - 4'd1;
                rd_overflow_seen <= 1'b0;
            end else if (wr_overflow_rd_sync) begin
                rd_overflow_seen <= 1'b1;
            end

            if (can_read) begin
                read_data <= mem[rd_bin[ADDR_WIDTH-1:0]];
                rd_bin <= rd_bin_next;
                rd_gray <= rd_gray_next;
                rd_bin_ahead <= rd_bin_ahead2;
                rd_gray_ahead <= rd_gray_ahead2;
                rd_bin_ahead2 <= rd_bin_ahead2_next;
                rd_gray_ahead2 <= rd_gray_ahead2_next;
                rd_ahead2_low_wrap <=
                    rd_ahead2_low_next == 6'h3f;
            end else if (read_en) begin
                rd_underflow_seen <= 1'b1;
            end
        end
    end
endmodule

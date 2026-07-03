`timescale 1ns/1ps

/*
 * hb_ch128_rle_raw_stats
 *
 * Statistics stage for CH128_WHOLE_BLOCK_SELECT_RLE_RAW.
 *
 * Input is the row stream from sm128_to_cm128_tile8:
 *
 *   in_data = {odd_channel[63:0], even_channel[63:0]}
 *   in_row  = 0..7 for ch0/1, ch2/3, ... ch14/15
 *
 * One statistics block is BLOCK_TILES tiles. With the default BLOCK_TILES=16,
 * each channel block is 16 * 8 bytes = 128 bytes.
 *
 * For every channel, this module counts byte runs over the whole block. At
 * block end it emits one mode-map bit per channel:
 *
 *   1 = RLE, when run_count * 2 < block_bytes
 *   0 = RAW, otherwise
 *
 * Throughput is one 128-bit row per clk. The pipeline adds fixed latency but
 * never backpressures the input stream.
 */
module hb_ch128_rle_raw_stats #(
    parameter integer BLOCK_TILES = 16,
    parameter         ENABLE_SYNC_CHECK = 1'b0
) (
    input  wire         clk,
    input  wire         reset,

    input  wire         in_valid,
    input  wire         in_tile_start,
    input  wire [2:0]   in_row,
    input  wire [127:0] in_data,

    output reg          stat_valid,
    output reg  [15:0]  stat_mode_map,
    output reg          stat_sync_error
);
    localparam [8:0] BLOCK_BYTES = BLOCK_TILES * 8;
    localparam [8:0] RLE_RUN_THRESHOLD = BLOCK_BYTES >> 1;

    /*
     * Per-row-pair state.
     *
     * Row N owns channel pair {2N, 2N+1}. The state is stored in flattened
     * vectors so the implementation is regular FF/LUT logic rather than an
     * inferred tiny RAM. Pipeline latency is less than eight cycles, so a row's
     * updated state is written back before that row appears again.
     */
    reg [71:0] run_even_vec;
    reg [71:0] run_odd_vec;
    reg [63:0] last_even_vec;
    reg [63:0] last_odd_vec;

    reg [4:0] tile_idx;
    reg [2:0] expected_row;
    reg [15:0] mode_map_work;

    reg         si_valid;
    reg [2:0]   si_row;
    reg [127:0] si_data;
    reg         si_first_tile;
    reg         si_final_tile;
    reg         si_block_end;

    reg        s0_valid;
    reg [2:0]  s0_row;
    reg [63:0] s0_even_word;
    reg [63:0] s0_odd_word;
    reg [8:0]  s0_even_run_base;
    reg [8:0]  s0_odd_run_base;
    reg [7:0]  s0_even_last;
    reg [7:0]  s0_odd_last;
    reg        s0_first_tile;
    reg        s0_final_tile;
    reg        s0_block_end;

    reg        s1_valid;
    reg [2:0]  s1_row;
    reg [8:0]  s1_even_run_base;
    reg [8:0]  s1_odd_run_base;
    reg [6:0]  s1_even_change_mask;
    reg [6:0]  s1_odd_change_mask;
    reg        s1_even_boundary;
    reg        s1_odd_boundary;
    reg [7:0]  s1_even_last_byte;
    reg [7:0]  s1_odd_last_byte;
    reg        s1_final_tile;
    reg        s1_block_end;

    reg        s2_valid;
    reg [2:0]  s2_row;
    reg [8:0]  s2_even_run_base;
    reg [8:0]  s2_odd_run_base;
    reg [3:0]  s2_even_changes;
    reg [3:0]  s2_odd_changes;
    reg        s2_even_boundary;
    reg        s2_odd_boundary;
    reg [7:0]  s2_even_last_byte;
    reg [7:0]  s2_odd_last_byte;
    reg        s2_final_tile;
    reg        s2_block_end;

    reg        s3_valid;
    reg [2:0]  s3_row;
    reg [8:0]  s3_even_run_next;
    reg [8:0]  s3_odd_run_next;
    reg [7:0]  s3_even_last_byte;
    reg [7:0]  s3_odd_last_byte;
    reg        s3_final_tile;
    reg        s3_block_end;

    reg [15:0] mode_map_next;

    function [8:0] select_run;
        input [71:0] vec;
        input [2:0] row;
        begin
            case (row)
                3'd0: select_run = vec[8:0];
                3'd1: select_run = vec[17:9];
                3'd2: select_run = vec[26:18];
                3'd3: select_run = vec[35:27];
                3'd4: select_run = vec[44:36];
                3'd5: select_run = vec[53:45];
                3'd6: select_run = vec[62:54];
                default: select_run = vec[71:63];
            endcase
        end
    endfunction

    function [7:0] select_last;
        input [63:0] vec;
        input [2:0] row;
        begin
            case (row)
                3'd0: select_last = vec[7:0];
                3'd1: select_last = vec[15:8];
                3'd2: select_last = vec[23:16];
                3'd3: select_last = vec[31:24];
                3'd4: select_last = vec[39:32];
                3'd5: select_last = vec[47:40];
                3'd6: select_last = vec[55:48];
                default: select_last = vec[63:56];
            endcase
        end
    endfunction

    function [6:0] change_mask64;
        input [63:0] word64;
        begin
            change_mask64[0] = (word64[15:8]  != word64[7:0]);
            change_mask64[1] = (word64[23:16] != word64[15:8]);
            change_mask64[2] = (word64[31:24] != word64[23:16]);
            change_mask64[3] = (word64[39:32] != word64[31:24]);
            change_mask64[4] = (word64[47:40] != word64[39:32]);
            change_mask64[5] = (word64[55:48] != word64[47:40]);
            change_mask64[6] = (word64[63:56] != word64[55:48]);
        end
    endfunction

    function [3:0] popcount7;
        input [6:0] bits;
        reg [1:0] sum01;
        reg [1:0] sum23;
        reg [1:0] sum45;
        reg [2:0] sum0123;
        reg [2:0] sum456;
        begin
            sum01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            sum23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            sum45 = {1'b0, bits[4]} + {1'b0, bits[5]};
            sum0123 = {1'b0, sum01} + {1'b0, sum23};
            sum456 = {1'b0, sum45} + {2'b00, bits[6]};
            popcount7 = {1'b0, sum0123} + {1'b0, sum456};
        end
    endfunction

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            stat_valid <= 1'b0;
            stat_mode_map <= 16'd0;
            stat_sync_error <= 1'b0;

            run_even_vec <= 72'd0;
            run_odd_vec <= 72'd0;
            last_even_vec <= 64'd0;
            last_odd_vec <= 64'd0;
            tile_idx <= 5'd0;
            expected_row <= 3'd0;
            mode_map_work <= 16'd0;

            si_valid <= 1'b0;
            si_row <= 3'd0;
            si_data <= 128'd0;
            si_first_tile <= 1'b0;
            si_final_tile <= 1'b0;
            si_block_end <= 1'b0;

            s0_valid <= 1'b0;
            s0_row <= 3'd0;
            s0_even_word <= 64'd0;
            s0_odd_word <= 64'd0;
            s0_even_run_base <= 9'd0;
            s0_odd_run_base <= 9'd0;
            s0_even_last <= 8'd0;
            s0_odd_last <= 8'd0;
            s0_first_tile <= 1'b0;
            s0_final_tile <= 1'b0;
            s0_block_end <= 1'b0;

            s1_valid <= 1'b0;
            s1_row <= 3'd0;
            s1_even_run_base <= 9'd0;
            s1_odd_run_base <= 9'd0;
            s1_even_change_mask <= 7'd0;
            s1_odd_change_mask <= 7'd0;
            s1_even_boundary <= 1'b0;
            s1_odd_boundary <= 1'b0;
            s1_even_last_byte <= 8'd0;
            s1_odd_last_byte <= 8'd0;
            s1_final_tile <= 1'b0;
            s1_block_end <= 1'b0;

            s2_valid <= 1'b0;
            s2_row <= 3'd0;
            s2_even_run_base <= 9'd0;
            s2_odd_run_base <= 9'd0;
            s2_even_changes <= 4'd0;
            s2_odd_changes <= 4'd0;
            s2_even_boundary <= 1'b0;
            s2_odd_boundary <= 1'b0;
            s2_even_last_byte <= 8'd0;
            s2_odd_last_byte <= 8'd0;
            s2_final_tile <= 1'b0;
            s2_block_end <= 1'b0;

            s3_valid <= 1'b0;
            s3_row <= 3'd0;
            s3_even_run_next <= 9'd0;
            s3_odd_run_next <= 9'd0;
            s3_even_last_byte <= 8'd0;
            s3_odd_last_byte <= 8'd0;
            s3_final_tile <= 1'b0;
            s3_block_end <= 1'b0;
            mode_map_next <= 16'd0;
        end else begin
            stat_valid <= 1'b0;

            si_valid <= in_valid;
            if (in_valid) begin
                si_row <= in_row;
                si_data <= in_data;
                si_first_tile <= (tile_idx == 5'd0);
                si_final_tile <= (tile_idx == (BLOCK_TILES - 1));
                si_block_end <= (tile_idx == (BLOCK_TILES - 1)) && (in_row == 3'd7);

                if (ENABLE_SYNC_CHECK) begin
                    if (in_row != expected_row) begin
                        stat_sync_error <= 1'b1;
                    end
                    if (in_tile_start != (expected_row == 3'd0)) begin
                        stat_sync_error <= 1'b1;
                    end
                    expected_row <= expected_row + 3'd1;
                end

                if (in_row == 3'd7) begin
                    if (tile_idx == (BLOCK_TILES - 1)) begin
                        tile_idx <= 5'd0;
                    end else begin
                        tile_idx <= tile_idx + 5'd1;
                    end
                end
            end

            s0_valid <= si_valid;
            if (si_valid) begin
                s0_row <= si_row;
                s0_even_word <= si_data[63:0];
                s0_odd_word <= si_data[127:64];
                s0_first_tile <= si_first_tile;
                s0_final_tile <= si_final_tile;
                s0_block_end <= si_block_end;

                if (si_first_tile) begin
                    s0_even_run_base <= 9'd0;
                    s0_odd_run_base <= 9'd0;
                end else begin
                    s0_even_run_base <= select_run(run_even_vec, si_row);
                    s0_odd_run_base <= select_run(run_odd_vec, si_row);
                end
                s0_even_last <= select_last(last_even_vec, si_row);
                s0_odd_last <= select_last(last_odd_vec, si_row);
            end

            s1_valid <= s0_valid;
            if (s0_valid) begin
                s1_row <= s0_row;
                s1_even_run_base <= s0_even_run_base;
                s1_odd_run_base <= s0_odd_run_base;
                s1_even_change_mask <= change_mask64(s0_even_word);
                s1_odd_change_mask <= change_mask64(s0_odd_word);
                s1_even_boundary <= s0_first_tile || (s0_even_word[7:0] != s0_even_last);
                s1_odd_boundary <= s0_first_tile || (s0_odd_word[7:0] != s0_odd_last);
                s1_even_last_byte <= s0_even_word[63:56];
                s1_odd_last_byte <= s0_odd_word[63:56];
                s1_final_tile <= s0_final_tile;
                s1_block_end <= s0_block_end;
            end

            s2_valid <= s1_valid;
            if (s1_valid) begin
                s2_row <= s1_row;
                s2_even_run_base <= s1_even_run_base;
                s2_odd_run_base <= s1_odd_run_base;
                s2_even_changes <= popcount7(s1_even_change_mask);
                s2_odd_changes <= popcount7(s1_odd_change_mask);
                s2_even_boundary <= s1_even_boundary;
                s2_odd_boundary <= s1_odd_boundary;
                s2_even_last_byte <= s1_even_last_byte;
                s2_odd_last_byte <= s1_odd_last_byte;
                s2_final_tile <= s1_final_tile;
                s2_block_end <= s1_block_end;
            end

            s3_valid <= s2_valid;
            if (s2_valid) begin
                s3_row <= s2_row;
                s3_even_run_next <= s2_even_run_base +
                                    {5'd0, s2_even_changes} +
                                    {8'd0, s2_even_boundary};
                s3_odd_run_next <= s2_odd_run_base +
                                   {5'd0, s2_odd_changes} +
                                   {8'd0, s2_odd_boundary};
                s3_even_last_byte <= s2_even_last_byte;
                s3_odd_last_byte <= s2_odd_last_byte;
                s3_final_tile <= s2_final_tile;
                s3_block_end <= s2_block_end;
            end

            if (s3_valid) begin
                case (s3_row)
                    3'd0: begin
                        run_even_vec[8:0] <= s3_even_run_next;
                        run_odd_vec[8:0] <= s3_odd_run_next;
                        last_even_vec[7:0] <= s3_even_last_byte;
                        last_odd_vec[7:0] <= s3_odd_last_byte;
                    end
                    3'd1: begin
                        run_even_vec[17:9] <= s3_even_run_next;
                        run_odd_vec[17:9] <= s3_odd_run_next;
                        last_even_vec[15:8] <= s3_even_last_byte;
                        last_odd_vec[15:8] <= s3_odd_last_byte;
                    end
                    3'd2: begin
                        run_even_vec[26:18] <= s3_even_run_next;
                        run_odd_vec[26:18] <= s3_odd_run_next;
                        last_even_vec[23:16] <= s3_even_last_byte;
                        last_odd_vec[23:16] <= s3_odd_last_byte;
                    end
                    3'd3: begin
                        run_even_vec[35:27] <= s3_even_run_next;
                        run_odd_vec[35:27] <= s3_odd_run_next;
                        last_even_vec[31:24] <= s3_even_last_byte;
                        last_odd_vec[31:24] <= s3_odd_last_byte;
                    end
                    3'd4: begin
                        run_even_vec[44:36] <= s3_even_run_next;
                        run_odd_vec[44:36] <= s3_odd_run_next;
                        last_even_vec[39:32] <= s3_even_last_byte;
                        last_odd_vec[39:32] <= s3_odd_last_byte;
                    end
                    3'd5: begin
                        run_even_vec[53:45] <= s3_even_run_next;
                        run_odd_vec[53:45] <= s3_odd_run_next;
                        last_even_vec[47:40] <= s3_even_last_byte;
                        last_odd_vec[47:40] <= s3_odd_last_byte;
                    end
                    3'd6: begin
                        run_even_vec[62:54] <= s3_even_run_next;
                        run_odd_vec[62:54] <= s3_odd_run_next;
                        last_even_vec[55:48] <= s3_even_last_byte;
                        last_odd_vec[55:48] <= s3_odd_last_byte;
                    end
                    default: begin
                        run_even_vec[71:63] <= s3_even_run_next;
                        run_odd_vec[71:63] <= s3_odd_run_next;
                        last_even_vec[63:56] <= s3_even_last_byte;
                        last_odd_vec[63:56] <= s3_odd_last_byte;
                    end
                endcase

                if (s3_final_tile) begin
                    mode_map_next = mode_map_work;
                    mode_map_next[{s3_row, 1'b0}] = (s3_even_run_next < RLE_RUN_THRESHOLD);
                    mode_map_next[{s3_row, 1'b1}] = (s3_odd_run_next < RLE_RUN_THRESHOLD);
                    mode_map_work <= mode_map_next;
                end

                if (s3_block_end) begin
                    stat_valid <= 1'b1;
                    stat_mode_map <= mode_map_next;
                    mode_map_work <= 16'd0;
                end
            end
        end
    end
endmodule

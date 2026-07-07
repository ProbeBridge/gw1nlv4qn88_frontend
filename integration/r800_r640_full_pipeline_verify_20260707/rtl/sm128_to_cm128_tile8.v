`timescale 1ns/1ps

/*
 * sm128_to_cm128_tile8
 *
 * Realtime 128-bit sample-major to channel-major tile row streamer.
 *
 * This module contains no RAM. It is shaped like the proven bank128 writer:
 * after a tile is accumulated, one queue row is shifted out every clk. The hot
 * output path is wr_queue[0] -> cm_data, not an 8-way 128-bit row mux.
 *
 * Input format, one sm_data beat:
 *
 *   sm_data is 8 samples x 16 channels = 128 bits.
 *   sm_data[sample_idx * 16 + ch_idx]
 *
 * Output format, one cm_data row:
 *
 *   cm_row 0: cm_data = {ch1[63:0],  ch0[63:0]}
 *   cm_row 1: cm_data = {ch3[63:0],  ch2[63:0]}
 *   ...
 *   cm_row 7: cm_data = {ch15[63:0], ch14[63:0]}
 *
 * For a channel word chN[63:0]:
 *
 *   chN[7:0]    = channel byte from tile beat 0
 *   chN[15:8]   = channel byte from tile beat 1
 *   ...
 *   chN[63:56]  = channel byte from tile beat 7
 *
 * Timing:
 *
 *   With ce tied high, cm_valid is low for the first 8 accepted beats after
 *   reset, then high continuously.
 */
module sm128_to_cm128_tile8 (
    input  wire         clk,
    input  wire         reset,
    input  wire         ce,

    input  wire [127:0] sm_data,

    output reg          cm_valid,
    output reg  [2:0]   cm_row,
    output reg  [127:0] cm_data,
    output reg          tile_start
);
    reg [2:0] cap_phase;
    reg [127:0] active_pair [0:7];
    reg [127:0] wr_queue [0:7];
    reg       wr_busy;
    reg       writer_free_q;
    reg [2:0] wr_count;

    integer i;
    integer pair_idx;
    integer sample_idx;
    reg [127:0] pair_next;
    reg [7:0] low_byte;
    reg [7:0] high_byte;

    wire writer_free_next = !wr_busy || (wr_count == 3'd6) || (wr_count == 3'd7);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            cap_phase <= 3'd0;
            cm_valid <= 1'b0;
            cm_row <= 3'd0;
            cm_data <= 128'd0;
            tile_start <= 1'b0;
            wr_busy <= 1'b0;
            writer_free_q <= 1'b1;
            wr_count <= 3'd0;
            for (i = 0; i < 8; i = i + 1) begin
                active_pair[i] <= 128'd0;
                wr_queue[i] <= 128'd0;
            end
        end else if (ce) begin
            writer_free_q <= writer_free_next;

            cm_valid <= wr_busy;
            cm_row <= wr_count;
            cm_data <= wr_queue[0];
            tile_start <= wr_busy && (wr_count == 3'd0);

            if (wr_busy) begin
                for (i = 0; i < 7; i = i + 1) begin
                    wr_queue[i] <= wr_queue[i + 1];
                end

                if (wr_count == 3'd7) begin
                    wr_busy <= 1'b0;
                end else begin
                    wr_count <= wr_count + 3'd1;
                end
            end

            for (pair_idx = 0; pair_idx < 8; pair_idx = pair_idx + 1) begin
                low_byte = 8'd0;
                high_byte = 8'd0;
                for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin
                    low_byte[sample_idx] = sm_data[sample_idx * 16 + (pair_idx * 2)];
                    high_byte[sample_idx] = sm_data[sample_idx * 16 + (pair_idx * 2) + 1];
                end

                pair_next = active_pair[pair_idx];
                pair_next[63:0] = {low_byte, active_pair[pair_idx][63:8]};
                pair_next[127:64] = {high_byte, active_pair[pair_idx][127:72]};
                active_pair[pair_idx] <= pair_next;

                if ((cap_phase == 3'd7) && writer_free_q) begin
                    wr_queue[pair_idx] <= pair_next;
                end
            end

            if (cap_phase == 3'd7) begin
                if (writer_free_q) begin
                    wr_busy <= 1'b1;
                    wr_count <= 3'd0;
                end
                cap_phase <= 3'd0;
            end else begin
                cap_phase <= cap_phase + 3'd1;
            end
        end
    end
endmodule

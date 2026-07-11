`timescale 1ns / 1ps

module pb_replay_encoder_pipe_20260711 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_active,
    input  wire [1:0]  osr_mode,
    input  wire [15:0] channel_enable,
    input  wire [63:0] group_block_count,
    input  wire [127:0] group_last_word,
    input  wire [3:0]  group_commit_toggle,
    input  wire        frame_fifo_full,

    output reg         frame_fifo_write,
    output reg  [31:0] frame_fifo_wdata,
    output reg         desc_pop_pulse,
    output reg         desc_pop_toggle,
    output reg         frame_write_pulse,
    output reg         frame_write_toggle,
    output reg         release_pulse,
    output reg         release_toggle,
    output reg  [15:0] frame_word_count,
    output reg  [15:0] frame_release_count,
    output reg  [15:0] desc_pop_count
);
    localparam [2:0] ST_IDLE  = 3'd0;
    localparam [2:0] ST_WORD0 = 3'd1;
    localparam [2:0] ST_WORD1 = 3'd2;
    localparam [2:0] ST_WORD2 = 3'd3;
    localparam [2:0] ST_WORD3 = 3'd4;

    reg [2:0] state;
    reg [3:0] pending;
    reg [3:0] commit_seen;
    reg [1:0] poll_group;

    reg [15:0] pending_block0;
    reg [15:0] pending_block1;
    reg [15:0] pending_block2;
    reg [15:0] pending_block3;
    reg [31:0] pending_word0;
    reg [31:0] pending_word1;
    reg [31:0] pending_word2;
    reg [31:0] pending_word3;

    reg sched_valid;
    reg [1:0] sched_group;
    reg [1:0] sched_mode;
    reg [15:0] sched_block;
    reg [31:0] sched_word;
    reg [3:0] sched_ch_mask;
    reg [3:0] sched_rle_mask;

    reg [1:0] active_group;
    reg [1:0] active_mode;
    reg [15:0] active_block;
    reg [31:0] active_word;
    reg [3:0] active_ch_mask;
    reg [3:0] active_rle_mask;

    wire [15:0] cur_block0 = group_block_count[15:0];
    wire [15:0] cur_block1 = group_block_count[31:16];
    wire [15:0] cur_block2 = group_block_count[47:32];
    wire [15:0] cur_block3 = group_block_count[63:48];
    wire [31:0] cur_word0 = group_last_word[31:0];
    wire [31:0] cur_word1 = group_last_word[63:32];
    wire [31:0] cur_word2 = group_last_word[95:64];
    wire [31:0] cur_word3 = group_last_word[127:96];

    function [31:0] frame_word0;
        input [1:0] group_index;
        input [1:0] mode;
        input [3:0] ch_mask;
        input [15:0] block_count;
        begin
            frame_word0 = {8'hf7, 4'h0, group_index, mode, 4'h0, ch_mask, block_count[7:0]};
        end
    endfunction

    function [31:0] frame_raw_meta;
        input [1:0] group_index;
        input [15:0] block_count;
        begin
            frame_raw_meta = {8'he1, 6'b000000, group_index, block_count};
        end
    endfunction

    function is_rle_byte;
        input [7:0] value;
        begin
            is_rle_byte = (value == 8'h00) || (value == 8'hff);
        end
    endfunction

    function [3:0] mix_rle_mask;
        input [31:0] word;
        input [3:0] ch_mask;
        begin
            mix_rle_mask = {
                ch_mask[3] && is_rle_byte(word[31:24]),
                ch_mask[2] && is_rle_byte(word[23:16]),
                ch_mask[1] && is_rle_byte(word[15:8]),
                ch_mask[0] && is_rle_byte(word[7:0])
            };
        end
    endfunction

    function [31:0] frame_mix_meta;
        input [3:0] rle_mask;
        input [15:0] block_count;
        begin
            frame_mix_meta = {8'he2, 4'h0, rle_mask, block_count};
        end
    endfunction

    function [15:0] frame_slot;
        input [7:0] value;
        input       is_rle;
        begin
            frame_slot = {value, is_rle ? 8'h3f : 8'h00};
        end
    endfunction

    function [31:0] frame_mix_word01;
        input [31:0] word;
        input [3:0] rle_mask;
        begin
            frame_mix_word01 = {
                frame_slot(word[15:8], rle_mask[1]),
                frame_slot(word[7:0], rle_mask[0])
            };
        end
    endfunction

    function [31:0] frame_mix_word23;
        input [31:0] word;
        input [3:0] rle_mask;
        begin
            frame_mix_word23 = {
                frame_slot(word[31:24], rle_mask[3]),
                frame_slot(word[23:16], rle_mask[2])
            };
        end
    endfunction

    wire can_schedule = (state == ST_IDLE) && !sched_valid && !frame_fifo_full;
    wire can_issue = !frame_fifo_full;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            pending <= 4'h0;
            commit_seen <= 4'h0;
            poll_group <= 2'd0;
            pending_block0 <= 16'h0000;
            pending_block1 <= 16'h0000;
            pending_block2 <= 16'h0000;
            pending_block3 <= 16'h0000;
            pending_word0 <= 32'h00000000;
            pending_word1 <= 32'h00000000;
            pending_word2 <= 32'h00000000;
            pending_word3 <= 32'h00000000;
            sched_valid <= 1'b0;
            sched_group <= 2'd0;
            sched_mode <= 2'd0;
            sched_block <= 16'h0000;
            sched_word <= 32'h00000000;
            sched_ch_mask <= 4'h0;
            sched_rle_mask <= 4'h0;
            active_group <= 2'd0;
            active_mode <= 2'd0;
            active_block <= 16'h0000;
            active_word <= 32'h00000000;
            active_ch_mask <= 4'h0;
            active_rle_mask <= 4'h0;
            frame_fifo_write <= 1'b0;
            frame_fifo_wdata <= 32'h00000000;
            desc_pop_pulse <= 1'b0;
            desc_pop_toggle <= 1'b0;
            frame_write_pulse <= 1'b0;
            frame_write_toggle <= 1'b0;
            release_pulse <= 1'b0;
            release_toggle <= 1'b0;
        end else if (clear) begin
            state <= ST_IDLE;
            pending <= 4'h0;
            commit_seen <= group_commit_toggle;
            poll_group <= 2'd0;
            sched_valid <= 1'b0;
            sched_rle_mask <= 4'h0;
            active_rle_mask <= 4'h0;
            frame_fifo_write <= 1'b0;
            frame_fifo_wdata <= 32'h00000000;
            desc_pop_pulse <= 1'b0;
            frame_write_pulse <= 1'b0;
            release_pulse <= 1'b0;
        end else begin
            frame_fifo_write <= 1'b0;
            desc_pop_pulse <= 1'b0;
            frame_write_pulse <= 1'b0;
            release_pulse <= 1'b0;
            poll_group <= poll_group + 2'd1;

            if (can_schedule) begin
                if (pending[0]) begin
                    sched_valid <= 1'b1;
                    sched_group <= 2'd0;
                    sched_mode <= osr_mode;
                    sched_block <= pending_block0;
                    sched_word <= pending_word0;
                    sched_ch_mask <= channel_enable[3:0];
                    sched_rle_mask <= mix_rle_mask(pending_word0, channel_enable[3:0]);
                    pending[0] <= 1'b0;
                end else if (pending[1]) begin
                    sched_valid <= 1'b1;
                    sched_group <= 2'd1;
                    sched_mode <= osr_mode;
                    sched_block <= pending_block1;
                    sched_word <= pending_word1;
                    sched_ch_mask <= channel_enable[7:4];
                    sched_rle_mask <= mix_rle_mask(pending_word1, channel_enable[7:4]);
                    pending[1] <= 1'b0;
                end else if (pending[2]) begin
                    sched_valid <= 1'b1;
                    sched_group <= 2'd2;
                    sched_mode <= osr_mode;
                    sched_block <= pending_block2;
                    sched_word <= pending_word2;
                    sched_ch_mask <= channel_enable[11:8];
                    sched_rle_mask <= mix_rle_mask(pending_word2, channel_enable[11:8]);
                    pending[2] <= 1'b0;
                end else if (pending[3]) begin
                    sched_valid <= 1'b1;
                    sched_group <= 2'd3;
                    sched_mode <= osr_mode;
                    sched_block <= pending_block3;
                    sched_word <= pending_word3;
                    sched_ch_mask <= channel_enable[15:12];
                    sched_rle_mask <= mix_rle_mask(pending_word3, channel_enable[15:12]);
                    pending[3] <= 1'b0;
                end
            end

            if (capture_active) begin
                case (poll_group)
                    2'd0: begin
                        if ((group_commit_toggle[0] != commit_seen[0]) && !pending[0]) begin
                            commit_seen[0] <= group_commit_toggle[0];
                            pending[0] <= 1'b1;
                            pending_block0 <= cur_block0;
                            pending_word0 <= cur_word0;
                        end
                    end
                    2'd1: begin
                        if ((group_commit_toggle[1] != commit_seen[1]) && !pending[1]) begin
                            commit_seen[1] <= group_commit_toggle[1];
                            pending[1] <= 1'b1;
                            pending_block1 <= cur_block1;
                            pending_word1 <= cur_word1;
                        end
                    end
                    2'd2: begin
                        if ((group_commit_toggle[2] != commit_seen[2]) && !pending[2]) begin
                            commit_seen[2] <= group_commit_toggle[2];
                            pending[2] <= 1'b1;
                            pending_block2 <= cur_block2;
                            pending_word2 <= cur_word2;
                        end
                    end
                    default: begin
                        if ((group_commit_toggle[3] != commit_seen[3]) && !pending[3]) begin
                            commit_seen[3] <= group_commit_toggle[3];
                            pending[3] <= 1'b1;
                            pending_block3 <= cur_block3;
                            pending_word3 <= cur_word3;
                        end
                    end
                endcase
            end else begin
                commit_seen <= group_commit_toggle;
            end

            if ((state == ST_IDLE) && sched_valid && can_issue) begin
                sched_valid <= 1'b0;
                active_group <= sched_group;
                active_mode <= sched_mode;
                active_block <= sched_block;
                active_word <= sched_word;
                active_ch_mask <= sched_ch_mask;
                active_rle_mask <= sched_rle_mask;
                state <= ST_WORD0;
            end else if (can_issue) begin
                case (state)
                    ST_WORD0: begin
                        frame_fifo_write <= 1'b1;
                        frame_fifo_wdata <= frame_word0(active_group, active_mode, active_ch_mask, active_block);
                        desc_pop_pulse <= 1'b1;
                        desc_pop_toggle <= ~desc_pop_toggle;
                        frame_write_pulse <= 1'b1;
                        frame_write_toggle <= ~frame_write_toggle;
                        state <= ST_WORD1;
                    end

                    ST_WORD1: begin
                        frame_fifo_write <= 1'b1;
                        if (active_rle_mask == 4'h0) begin
                            frame_fifo_wdata <= frame_raw_meta(active_group, active_block);
                        end else begin
                            frame_fifo_wdata <= frame_mix_meta(active_rle_mask, active_block);
                        end
                        frame_write_pulse <= 1'b1;
                        frame_write_toggle <= ~frame_write_toggle;
                        state <= ST_WORD2;
                    end

                    ST_WORD2: begin
                        frame_fifo_write <= 1'b1;
                        if (active_rle_mask == 4'h0) begin
                            frame_fifo_wdata <= active_word;
                            release_pulse <= 1'b1;
                            release_toggle <= ~release_toggle;
                            state <= ST_IDLE;
                        end else begin
                            frame_fifo_wdata <= frame_mix_word01(active_word, active_rle_mask);
                            state <= ST_WORD3;
                        end
                        frame_write_pulse <= 1'b1;
                        frame_write_toggle <= ~frame_write_toggle;
                    end

                    ST_WORD3: begin
                        frame_fifo_write <= 1'b1;
                        frame_fifo_wdata <= frame_mix_word23(active_word, active_rle_mask);
                        frame_write_pulse <= 1'b1;
                        frame_write_toggle <= ~frame_write_toggle;
                        release_pulse <= 1'b1;
                        release_toggle <= ~release_toggle;
                        state <= ST_IDLE;
                    end

                    default: begin
                        state <= ST_IDLE;
                    end
                endcase
            end
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset || clear) begin
            frame_word_count <= 16'h0000;
            frame_release_count <= 16'h0000;
            desc_pop_count <= 16'h0000;
        end else begin
            if (frame_fifo_write) begin
                frame_word_count <= frame_word_count + 16'd1;
            end
            if (release_pulse) begin
                frame_release_count <= frame_release_count + 16'd1;
            end
            if (desc_pop_pulse) begin
                desc_pop_count <= desc_pop_count + 16'd1;
            end
        end
    end
endmodule

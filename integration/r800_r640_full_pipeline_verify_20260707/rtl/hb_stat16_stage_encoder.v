`timescale 1ns/1ps

/*
 * Stats-driven 16-channel time-multiplexed stage encoder.
 *
 * This block is the boundary after the per-group RAW block rings. A captured
 * block has already been classified by statistics. The encoder visits the 16
 * channels one at a time, but the whole block uses one mode: either all
 * channels emit compact RLE tokens from the stats result, or all channels burst
 * RAW 32-bit words from the upstream block ring read port.
 *
 * The encoded words are written to a single 512x36 stage buffer split into
 * logical pages by hb_mix32_stage_sdpb_pages. A page is patched and committed
 * only after its final length is known.
 */

module hb_stat16_stage_encoder #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32,
    parameter integer SRC_READ_DELAY = 2
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         start,
    input  wire         block_rle,
    input  wire [1:0]   block_slot,
    input  wire [127:0] stat_rle_values,

    output reg          src_rd_en,
    output reg  [3:0]   src_rd_ch,
    output reg  [1:0]   src_rd_slot,
    output reg  [5:0]   src_rd_word_idx,
    input  wire [31:0]  src_rd_data,

    input  wire [3:0]   stage_page_busy,
    output reg          stage_wr_en,
    output reg  [1:0]   stage_wr_page,
    output reg  [8:0]   stage_wr_index,
    output reg  [3:0]   stage_wr_tag,
    output reg  [31:0]  stage_wr_data,
    output reg          stage_commit_en,
    output reg  [1:0]   stage_commit_page,
    output reg  [8:0]   stage_commit_words,

    output reg          busy,
    output reg          done,
    output reg          overflow,
    output reg  [15:0]  channels_encoded,
    output reg  [15:0]  frames_committed,
    output reg  [31:0]  raw_words_read,
    output reg  [31:0]  encoded_words,
    output reg  [31:0]  physical_writes,
    output reg  [31:0]  page_wait_cycles,
    output reg  [1:0]   current_page
);
    localparam integer PAGE_WORDS = 512 / STAGE_PAGES;
    localparam integer HEADER_WORDS = 4;

    localparam [3:0] TAG_HEADER = 4'hf;
    localparam [3:0] TAG_RAW    = 4'h1;
    localparam [3:0] TAG_RLE    = 4'h2;

    localparam [3:0] S_IDLE      = 4'd0;
    localparam [3:0] S_INIT      = 4'd1;
    localparam [3:0] S_NEXT_CH   = 4'd2;
    localparam [3:0] S_UNUSED    = 4'd3;
    localparam [3:0] S_RLE       = 4'd4;
    localparam [3:0] S_RAW_START = 4'd5;
    localparam [3:0] S_RAW_BURST = 4'd6;
    localparam [3:0] S_PATCH     = 4'd7;
    localparam [3:0] S_COMMIT    = 4'd8;
    localparam [3:0] S_NEXT_PAGE = 4'd9;
    localparam [3:0] S_DONE      = 4'd10;

    localparam [8:0] PAGE_WORDS_9 = PAGE_WORDS[8:0];
    localparam [8:0] RAW_WORDS_9 = RAW_WORDS_PER_CH[8:0];
    localparam [15:0] RAW_BYTES_PER_CH_16 = (RAW_WORDS_PER_CH * 4);

    reg [3:0] state;
    reg [2:0] init_idx;
    reg [2:0] patch_idx;
    reg [8:0] page_word_count;
    reg [15:0] page_seq;
    reg [3:0] ch_idx;
    reg [5:0] raw_issue_idx;
    reg [5:0] raw_write_count;
    reg [3:0] raw_valid_pipe;
    reg       raw_write_valid;
    reg [31:0] raw_write_data;
    reg [127:0] stat_values_shift;
    reg       commit_final;
    reg       all_channels_done;
    reg [1:0] next_page_r;
    reg       stage_wr_payload;
    reg [3:0] stage_page_busy_q;

    reg        wr_req_en;
    reg [1:0]  wr_req_page;
    reg [8:0]  wr_req_index;
    reg [3:0]  wr_req_tag;
    reg [31:0] wr_req_data;
    reg        commit_req_en;
    reg [1:0]  commit_req_page;
    reg [8:0]  commit_req_words;

    reg        wr_pipe_en;
    reg [1:0]  wr_pipe_page;
    reg [8:0]  wr_pipe_index;
    reg [3:0]  wr_pipe_tag;
    reg [31:0] wr_pipe_data;
    reg        wr_pipe_payload;
    reg        commit_pipe_en;
    reg [1:0]  commit_pipe_page;
    reg [8:0]  commit_pipe_words;

    wire [8:0] needed_words = block_rle ? 9'd1 : RAW_WORDS_9;
    wire [9:0] page_space = {1'b0, PAGE_WORDS_9} - {1'b0, page_word_count};
    wire need_new_page_for_ch = (page_space < {1'b0, needed_words});
    wire raw_capture_valid = raw_valid_pipe[SRC_READ_DELAY - 1];

    function [7:0] stat_value_for_ch;
        input [127:0] values;
        input [3:0] ch;
        begin
            case (ch)
                4'd0: stat_value_for_ch = values[7:0];
                4'd1: stat_value_for_ch = values[15:8];
                4'd2: stat_value_for_ch = values[23:16];
                4'd3: stat_value_for_ch = values[31:24];
                4'd4: stat_value_for_ch = values[39:32];
                4'd5: stat_value_for_ch = values[47:40];
                4'd6: stat_value_for_ch = values[55:48];
                4'd7: stat_value_for_ch = values[63:56];
                4'd8: stat_value_for_ch = values[71:64];
                4'd9: stat_value_for_ch = values[79:72];
                4'd10: stat_value_for_ch = values[87:80];
                4'd11: stat_value_for_ch = values[95:88];
                4'd12: stat_value_for_ch = values[103:96];
                4'd13: stat_value_for_ch = values[111:104];
                4'd14: stat_value_for_ch = values[119:112];
                default: stat_value_for_ch = values[127:120];
            endcase
        end
    endfunction

    function [1:0] next_page_num;
        input [1:0] page;
        begin
            if (STAGE_PAGES == 2) begin
                next_page_num = {1'b0, ~page[0]};
            end else begin
                next_page_num = page + 2'd1;
            end
        end
    endfunction

    function [31:0] make_header;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: make_header = 32'h5331_3650; // "S16P"
                3'd1: make_header = {7'd0, commit_final, page_word_count};
                3'd2: make_header = {page_seq, 15'd0, block_rle};
                default: make_header = {channels_encoded, frames_committed};
            endcase
        end
    endfunction

    function [31:0] make_rle_token;
        input [3:0] ch;
        input [7:0] value;
        begin
            make_rle_token = {value, RAW_BYTES_PER_CH_16, ch, 4'h0};
        end
    endfunction

    always @* begin
        src_rd_en = 1'b0;
        src_rd_ch = ch_idx;
        src_rd_slot = block_slot;
        src_rd_word_idx = raw_issue_idx;

        wr_req_en = 1'b0;
        wr_req_page = current_page;
        wr_req_index = page_word_count;
        wr_req_tag = 4'd0;
        wr_req_data = 32'd0;

        commit_req_en = 1'b0;
        commit_req_page = current_page;
        commit_req_words = page_word_count;

        case (state)
            S_RLE: begin
                wr_req_en = 1'b1;
                wr_req_tag = TAG_RLE;
                wr_req_data = make_rle_token(ch_idx, stat_values_shift[7:0]);
            end

            S_RAW_BURST: begin
                src_rd_en = (raw_issue_idx < RAW_WORDS_PER_CH[5:0]);
                src_rd_ch = ch_idx;
                src_rd_slot = block_slot;
                src_rd_word_idx = raw_issue_idx;
                if (raw_write_valid) begin
                    wr_req_en = 1'b1;
                    wr_req_tag = TAG_RAW;
                    wr_req_data = raw_write_data;
                end
            end

            S_PATCH: begin
                wr_req_en = 1'b1;
                wr_req_index = {6'd0, patch_idx};
                wr_req_tag = TAG_HEADER;
                wr_req_data = make_header(patch_idx);
            end

            S_COMMIT: begin
                commit_req_en = 1'b1;
            end

            default: begin
            end
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            init_idx <= 3'd0;
            patch_idx <= 3'd0;
            page_word_count <= 9'd0;
            page_seq <= 16'd0;
            ch_idx <= 4'd0;
            raw_issue_idx <= 6'd0;
            raw_write_count <= 6'd0;
            raw_valid_pipe <= 4'd0;
            raw_write_valid <= 1'b0;
            raw_write_data <= 32'd0;
            stat_values_shift <= 128'd0;
            commit_final <= 1'b0;
            all_channels_done <= 1'b0;
            next_page_r <= 2'd0;
            stage_wr_payload <= 1'b0;
            stage_page_busy_q <= 4'd0;
            busy <= 1'b0;
            done <= 1'b0;
            overflow <= 1'b0;
            channels_encoded <= 16'd0;
            frames_committed <= 16'd0;
            raw_words_read <= 32'd0;
            encoded_words <= 32'd0;
            physical_writes <= 32'd0;
            page_wait_cycles <= 32'd0;
            current_page <= 2'd0;
            stage_wr_en <= 1'b0;
            stage_wr_page <= 2'd0;
            stage_wr_index <= 9'd0;
            stage_wr_tag <= 4'd0;
            stage_wr_data <= 32'd0;
            stage_commit_en <= 1'b0;
            stage_commit_page <= 2'd0;
            stage_commit_words <= 9'd0;
            wr_pipe_en <= 1'b0;
            wr_pipe_page <= 2'd0;
            wr_pipe_index <= 9'd0;
            wr_pipe_tag <= 4'd0;
            wr_pipe_data <= 32'd0;
            wr_pipe_payload <= 1'b0;
            commit_pipe_en <= 1'b0;
            commit_pipe_page <= 2'd0;
            commit_pipe_words <= 9'd0;
        end else begin
            stage_page_busy_q <= stage_page_busy;
            raw_write_data <= src_rd_data;

            wr_pipe_en <= wr_req_en;
            wr_pipe_payload <= wr_req_en && (state != S_PATCH);
            if (wr_req_en) begin
                wr_pipe_page <= wr_req_page;
                wr_pipe_index <= wr_req_index;
                wr_pipe_tag <= wr_req_tag;
                wr_pipe_data <= wr_req_data;
            end

            stage_wr_en <= wr_pipe_en;
            stage_wr_payload <= wr_pipe_payload;
            if (wr_pipe_en) begin
                stage_wr_page <= wr_pipe_page;
                stage_wr_index <= wr_pipe_index;
                stage_wr_tag <= wr_pipe_tag;
                stage_wr_data <= wr_pipe_data;
            end

            commit_pipe_en <= commit_req_en;
            if (commit_req_en) begin
                commit_pipe_page <= commit_req_page;
                commit_pipe_words <= commit_req_words;
            end

            stage_commit_en <= commit_pipe_en;
            if (commit_pipe_en) begin
                stage_commit_page <= commit_pipe_page;
                stage_commit_words <= commit_pipe_words;
            end

            if (stage_wr_en) begin
                physical_writes <= physical_writes + 32'd1;
                if (stage_wr_payload) begin
                    encoded_words <= encoded_words + 32'd1;
                end
            end

            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    done <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        overflow <= 1'b0;
                        init_idx <= 3'd0;
                        patch_idx <= 3'd0;
                        page_word_count <= 9'd0;
                        page_seq <= 16'd0;
                        ch_idx <= 4'd0;
                        raw_issue_idx <= 6'd0;
                        raw_write_count <= 6'd0;
                        raw_valid_pipe <= 4'd0;
                        raw_write_valid <= 1'b0;
                        stat_values_shift <= stat_rle_values;
                        commit_final <= 1'b0;
                        all_channels_done <= 1'b0;
                        next_page_r <= 2'd0;
                        stage_wr_payload <= 1'b0;
                        stage_wr_en <= 1'b0;
                        stage_commit_en <= 1'b0;
                        wr_pipe_en <= 1'b0;
                        wr_pipe_payload <= 1'b0;
                        commit_pipe_en <= 1'b0;
                        channels_encoded <= 16'd0;
                        frames_committed <= 16'd0;
                        raw_words_read <= 32'd0;
                        encoded_words <= 32'd0;
                        physical_writes <= 32'd0;
                        page_wait_cycles <= 32'd0;
                        current_page <= 2'd0;
                        if (stage_page_busy_q[0]) begin
                            overflow <= 1'b1;
                            state <= S_DONE;
                        end else begin
                            state <= S_INIT;
                        end
                    end
                end

                S_INIT: begin
                    page_word_count <= HEADER_WORDS[8:0];
                    state <= S_NEXT_CH;
                end

                S_NEXT_CH: begin
                    if (all_channels_done) begin
                        commit_final <= 1'b1;
                        patch_idx <= 3'd0;
                        state <= S_PATCH;
                    end else if (need_new_page_for_ch) begin
                        if (page_word_count <= HEADER_WORDS[8:0]) begin
                            overflow <= 1'b1;
                            state <= S_DONE;
                        end else begin
                            commit_final <= 1'b0;
                            patch_idx <= 3'd0;
                            state <= S_PATCH;
                        end
                    end else if (block_rle) begin
                        state <= S_RLE;
                    end else begin
                        state <= S_RAW_START;
                    end
                end

                S_RLE: begin
                    page_word_count <= page_word_count + 9'd1;
                    channels_encoded <= channels_encoded + 16'd1;
                    if (ch_idx == 4'd15) begin
                        all_channels_done <= 1'b1;
                    end
                    ch_idx <= ch_idx + 4'd1;
                    stat_values_shift <= {8'd0, stat_values_shift[127:8]};
                    state <= S_NEXT_CH;
                end

                S_RAW_START: begin
                    raw_issue_idx <= 6'd0;
                    raw_write_count <= 6'd0;
                    raw_valid_pipe <= 4'd0;
                    raw_write_valid <= 1'b0;
                    state <= S_RAW_BURST;
                end

                S_RAW_BURST: begin
                    raw_valid_pipe <= {raw_valid_pipe[2:0], src_rd_en};
                    raw_write_valid <= raw_capture_valid;
                    if (src_rd_en) begin
                        raw_issue_idx <= raw_issue_idx + 6'd1;
                        raw_words_read <= raw_words_read + 32'd1;
                    end
                    if (raw_write_valid) begin
                        page_word_count <= page_word_count + 9'd1;
                        raw_write_count <= raw_write_count + 6'd1;
                        if (raw_write_count == (RAW_WORDS_PER_CH[5:0] - 6'd1)) begin
                            channels_encoded <= channels_encoded + 16'd1;
                            if (ch_idx == 4'd15) begin
                                all_channels_done <= 1'b1;
                            end
                            ch_idx <= ch_idx + 4'd1;
                            raw_valid_pipe <= 4'd0;
                            raw_write_valid <= 1'b0;
                            state <= S_NEXT_CH;
                        end
                    end
                end

                S_PATCH: begin
                    if (patch_idx == (HEADER_WORDS - 1)) begin
                        patch_idx <= 3'd0;
                        state <= S_COMMIT;
                    end else begin
                        patch_idx <= patch_idx + 3'd1;
                        state <= S_PATCH;
                    end
                end

                S_COMMIT: begin
                    frames_committed <= frames_committed + 16'd1;
                    page_seq <= page_seq + 16'd1;
                    if (commit_final) begin
                        done <= 1'b1;
                        busy <= 1'b0;
                        state <= S_DONE;
                    end else begin
                        next_page_r <= next_page_num(current_page);
                        state <= S_NEXT_PAGE;
                    end
                end

                S_NEXT_PAGE: begin
                    if (!stage_page_busy_q[next_page_r]) begin
                        current_page <= next_page_r;
                        page_word_count <= 9'd0;
                        init_idx <= 3'd0;
                        state <= S_INIT;
                    end else begin
                        page_wait_cycles <= page_wait_cycles + 32'd1;
                    end
                end

                S_DONE: begin
                    busy <= 1'b0;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule

module hb_sm16_block_stats_decider #(
    parameter integer BLOCK_SAMPLES = 1024
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         start,
    input  wire         sm_valid,
    input  wire [15:0]  sm_bits,
    output reg          busy,
    output reg          done,
    output reg          block_rle,
    output reg  [15:0]  change_mask,
    output reg  [127:0] rle_values
);
    localparam [15:0] BLOCK_SAMPLES_M1 = BLOCK_SAMPLES - 1;

    reg [15:0] sample_idx;
    reg [15:0] first_bits;
    reg [15:0] change_mask_next;
    integer i;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            busy <= 1'b0;
            done <= 1'b0;
            block_rle <= 1'b0;
            change_mask <= 16'd0;
            rle_values <= 128'd0;
            sample_idx <= 16'd0;
            first_bits <= 16'd0;
        end else begin
            done <= 1'b0;

            if (start) begin
                busy <= 1'b1;
                block_rle <= 1'b0;
                change_mask <= 16'd0;
                rle_values <= 128'd0;
                sample_idx <= 16'd0;
                first_bits <= 16'd0;
            end else if (busy && sm_valid) begin
                if (sample_idx == 16'd0) begin
                    first_bits <= sm_bits;
                    change_mask <= 16'd0;
                end else begin
                    change_mask <= change_mask | (sm_bits ^ first_bits);
                end

                if (sample_idx == BLOCK_SAMPLES_M1) begin
                    change_mask_next = (sample_idx == 16'd0) ?
                                       16'd0 :
                                       (change_mask | (sm_bits ^ first_bits));
                    busy <= 1'b0;
                    done <= 1'b1;
                    block_rle <= (change_mask_next == 16'd0);
                    change_mask <= change_mask_next;
                    for (i = 0; i < 16; i = i + 1) begin
                        rle_values[i*8 +: 8] <= {8{first_bits[i]}};
                    end
                end else begin
                    sample_idx <= sample_idx + 16'd1;
                end
            end
        end
    end
endmodule

module hb_stat16_stage_encoder_fast #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32,
    parameter integer CHANNELS = 16,
    parameter integer SRC_READ_DELAY = 3
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         start,
    input  wire         block_rle,
    input  wire [1:0]   block_slot,
    input  wire [127:0] stat_rle_values,

    output reg          src_rd_en,
    output reg  [3:0]   src_rd_ch,
    output wire [1:0]   src_rd_slot,
    output reg  [5:0]   src_rd_word_idx,
    input  wire [31:0]  src_rd_data,

    output reg          stage_wr_en,
    output reg  [1:0]   stage_wr_page,
    output reg  [8:0]   stage_wr_index,
    output reg  [3:0]   stage_wr_tag,
    output reg  [31:0]  stage_wr_data,
    output reg          stage_commit_en,
    output reg  [1:0]   stage_commit_page,
    output reg  [8:0]   stage_commit_words,

    output reg          busy,
    output reg          done,
    output reg  [1:0]   current_page
);
    localparam integer PAGE_WORDS = 512 / STAGE_PAGES;
    localparam [8:0] PAGE_WORDS_9 = PAGE_WORDS[8:0];
    localparam [8:0] PAGE_LAST_9 = PAGE_WORDS[8:0] - 9'd1;
    localparam [5:0] RAW_WORDS_6 = RAW_WORDS_PER_CH[5:0];
    localparam [5:0] RAW_LAST_6 = RAW_WORDS_PER_CH[5:0] - 6'd1;
    localparam [15:0] RAW_BYTES_PER_CH_16 = RAW_WORDS_PER_CH * 4;
    localparam [3:0] LAST_CH_4 = CHANNELS - 1;

    localparam [2:0] S_IDLE   = 3'd0;
    localparam [2:0] S_RLE    = 3'd1;
    localparam [2:0] S_RAW    = 3'd2;
    localparam [2:0] S_COMMIT = 3'd3;
    localparam [2:0] S_DONE   = 3'd4;

    localparam [3:0] TAG_RAW = 4'h1;
    localparam [3:0] TAG_RLE = 4'h2;

    reg [2:0] state;
    reg [3:0] ch_idx;
    reg [5:0] raw_issue_idx;
    reg [5:0] raw_write_idx;
    reg [8:0] page_index;
    reg [3:0] raw_valid_pipe;
    reg [127:0] stat_values_shift;
    reg [1:0] commit_page_q;
    reg [8:0] commit_words_q;
    reg       commit_final_q;

    wire raw_capture_valid = raw_valid_pipe[SRC_READ_DELAY - 1];
    wire raw_channel_last = (raw_write_idx == RAW_LAST_6);
    wire raw_frame_last = (ch_idx == LAST_CH_4) && raw_channel_last;
    wire rle_frame_last = (ch_idx == LAST_CH_4);
    wire page_last = (page_index == PAGE_LAST_9);

    assign src_rd_slot = block_slot;

    function [1:0] next_page_num;
        input [1:0] page;
        begin
            if (STAGE_PAGES == 2) begin
                next_page_num = {1'b0, ~page[0]};
            end else begin
                next_page_num = page + 2'd1;
            end
        end
    endfunction

    function [31:0] make_rle_token;
        input [3:0] ch;
        input [7:0] value;
        begin
            make_rle_token = {value, RAW_BYTES_PER_CH_16, ch, 4'h0};
        end
    endfunction

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            ch_idx <= 4'd0;
            raw_issue_idx <= 6'd0;
            raw_write_idx <= 6'd0;
            page_index <= 9'd0;
            raw_valid_pipe <= 4'd0;
            stat_values_shift <= 128'd0;
            commit_page_q <= 2'd0;
            commit_words_q <= 9'd0;
            commit_final_q <= 1'b0;
            src_rd_en <= 1'b0;
            src_rd_ch <= 4'd0;
            src_rd_word_idx <= 6'd0;
            stage_wr_en <= 1'b0;
            stage_wr_page <= 2'd0;
            stage_wr_index <= 9'd0;
            stage_wr_tag <= 4'd0;
            stage_wr_data <= 32'd0;
            stage_commit_en <= 1'b0;
            stage_commit_page <= 2'd0;
            stage_commit_words <= 9'd0;
            busy <= 1'b0;
            done <= 1'b0;
            current_page <= 2'd0;
        end else begin
            src_rd_en <= 1'b0;
            stage_wr_en <= 1'b0;
            stage_commit_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        ch_idx <= 4'd0;
                        raw_issue_idx <= 6'd0;
                        raw_write_idx <= 6'd0;
                        raw_valid_pipe <= 4'd0;
                        page_index <= 9'd0;
                        current_page <= 2'd0;
                        stat_values_shift <= stat_rle_values;
                        state <= block_rle ? S_RLE : S_RAW;
                    end
                end

                S_RLE: begin
                    stage_wr_en <= 1'b1;
                    stage_wr_page <= current_page;
                    stage_wr_index <= page_index;
                    stage_wr_tag <= TAG_RLE;
                    stage_wr_data <= make_rle_token(ch_idx, stat_values_shift[7:0]);
                    stat_values_shift <= {8'd0, stat_values_shift[127:8]};
                    if (page_last || rle_frame_last) begin
                        commit_page_q <= current_page;
                        commit_words_q <= page_index + 9'd1;
                        commit_final_q <= rle_frame_last;
                        state <= S_COMMIT;
                    end else begin
                        page_index <= page_index + 9'd1;
                    end
                    if (!rle_frame_last) begin
                        ch_idx <= ch_idx + 4'd1;
                    end
                end

                S_RAW: begin
                    if (raw_issue_idx < RAW_WORDS_6) begin
                        src_rd_en <= 1'b1;
                        src_rd_ch <= ch_idx;
                        src_rd_word_idx <= raw_issue_idx;
                        raw_issue_idx <= raw_issue_idx + 6'd1;
                    end
                    raw_valid_pipe <= {raw_valid_pipe[2:0],
                                       (raw_issue_idx < RAW_WORDS_6)};

                    if (raw_capture_valid) begin
                        stage_wr_en <= 1'b1;
                        stage_wr_page <= current_page;
                        stage_wr_index <= page_index;
                        stage_wr_tag <= TAG_RAW;
                        stage_wr_data <= src_rd_data;

                        if (page_last || raw_frame_last) begin
                            commit_page_q <= current_page;
                            commit_words_q <= page_index + 9'd1;
                            commit_final_q <= raw_frame_last;
                            state <= S_COMMIT;
                        end else begin
                            page_index <= page_index + 9'd1;
                        end

                        if (!raw_frame_last) begin
                            if (raw_channel_last) begin
                                ch_idx <= ch_idx + 4'd1;
                                raw_issue_idx <= 6'd0;
                                raw_write_idx <= 6'd0;
                                raw_valid_pipe <= 4'd0;
                            end else begin
                                raw_write_idx <= raw_write_idx + 6'd1;
                            end
                        end
                    end
                end

                S_COMMIT: begin
                    stage_commit_en <= 1'b1;
                    stage_commit_page <= commit_page_q;
                    stage_commit_words <= commit_words_q;
                    page_index <= 9'd0;
                    if (commit_final_q) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        state <= S_DONE;
                    end else begin
                        current_page <= next_page_num(commit_page_q);
                        state <= block_rle ? S_RLE : S_RAW;
                    end
                end

                default: begin
                    busy <= 1'b0;
                end
            endcase
        end
    end
endmodule

module hb_stat_sdp36_rm #(
    parameter READ_MODE = 1'b1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [35:0] wr_data,
    input  wire [8:0]  rd_addr,
    output wire [35:0] rd_data
);
`ifdef SIM
    reg [35:0] mem [0:511];
    reg [35:0] rd_q;
    reg [35:0] rd_pipe_q;
    integer i;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rd_q <= 36'd0;
            rd_pipe_q <= 36'd0;
            for (i = 0; i < 512; i = i + 1) begin
                mem[i] <= 36'd0;
            end
        end else begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            rd_q <= mem[rd_addr];
            rd_pipe_q <= rd_q;
        end
    end

    assign rd_data = READ_MODE ? rd_pipe_q : rd_q;
`else
    SDPX9B ram (
        .DO(rd_data),
        .DI(wr_data),
        .CLKA(clk),
        .CEA(wr_en),
        .RESETA(reset),
        .CLKB(clk),
        .CEB(1'b1),
        .RESETB(reset),
        .OCE(1'b1),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({wr_addr, 5'b00000}),
        .ADB({rd_addr, 5'b00000})
    );
    defparam ram.READ_MODE = READ_MODE;
    defparam ram.BIT_WIDTH_0 = 36;
    defparam ram.BIT_WIDTH_1 = 36;
    defparam ram.BLK_SEL_0 = 3'b000;
    defparam ram.BLK_SEL_1 = 3'b000;
    defparam ram.RESET_MODE = "ASYNC";
`endif
endmodule

module hb_stat16_lean_stage_buffer #(
    parameter integer STAGE_PAGES = 4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [1:0]  wr_page,
    input  wire [8:0]  wr_index,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,
    input  wire        commit_en,
    input  wire [1:0]  commit_page,
    input  wire [8:0]  commit_words,
    output wire [3:0]  page_busy,
    output reg  [15:0] frames_committed,
    output reg  [31:0] read_digest
);
    reg [8:0] rd_addr;
    wire [35:0] rd_word;
    wire [8:0] wr_addr = page_addr(wr_page, wr_index);

    assign page_busy = 4'b0000;

    function [8:0] page_addr;
        input [1:0] page;
        input [8:0] index;
        begin
            if (STAGE_PAGES == 2) begin
                page_addr = {page[0], index[7:0]};
            end else begin
                page_addr = {page[1:0], index[6:0]};
            end
        end
    endfunction

    hb_stat_sdp36_rm #(
        .READ_MODE(1'b1)
    ) stage_ram (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({wr_tag, wr_data}),
        .rd_addr(rd_addr),
        .rd_data(rd_word)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rd_addr <= 9'd0;
            frames_committed <= 16'd0;
            read_digest <= 32'd0;
        end else begin
            rd_addr <= rd_addr + 9'd1;
            read_digest <= {read_digest[26:0], read_digest[31:27]} ^
                           rd_word[31:0] ^
                           {rd_word[35:32], commit_page, commit_words, 17'd0};
            if (commit_en) begin
                frames_committed <= frames_committed + 16'd1;
            end
        end
    end
endmodule

module hb_stat16_commit_stage_reader #(
    parameter integer STAGE_PAGES = 4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [1:0]  wr_page,
    input  wire [8:0]  wr_index,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,
    input  wire        commit_en,
    input  wire [1:0]  commit_page,
    input  wire [8:0]  commit_words,
    output wire [3:0]  page_busy,
    output reg  [15:0] frames_committed,
    output reg  [31:0] read_digest
);
    reg        rd_active;
    reg [1:0]  rd_page;
    reg [8:0]  rd_index;
    reg [8:0]  rd_left;
    reg [1:0]  rd_valid_pipe;
    reg        q0_valid;
    reg [1:0]  q0_page;
    reg [8:0]  q0_words;
    reg        q1_valid;
    reg [1:0]  q1_page;
    reg [8:0]  q1_words;
    reg [1:0]  next_q_page;
    reg [8:0]  next_q_words;

    wire [8:0] wr_addr = page_addr(wr_page, wr_index);
    wire [8:0] rd_addr = page_addr(rd_page, rd_index);
    wire [35:0] rd_word;
    wire rd_issue = rd_active && (rd_left != 9'd0);

    assign page_busy = 4'b0000;

    function [8:0] page_addr;
        input [1:0] page;
        input [8:0] index;
        begin
            if (STAGE_PAGES == 2) begin
                page_addr = {page[0], index[7:0]};
            end else begin
                page_addr = {page[1:0], index[6:0]};
            end
        end
    endfunction

    hb_stat_sdp36_rm #(
        .READ_MODE(1'b1)
    ) stage_ram (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({wr_tag, wr_data}),
        .rd_addr(rd_addr),
        .rd_data(rd_word)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rd_active <= 1'b0;
            rd_page <= 2'd0;
            rd_index <= 9'd0;
            rd_left <= 9'd0;
            rd_valid_pipe <= 2'd0;
            q0_valid <= 1'b0;
            q0_page <= 2'd0;
            q0_words <= 9'd0;
            q1_valid <= 1'b0;
            q1_page <= 2'd0;
            q1_words <= 9'd0;
            next_q_page <= 2'd0;
            next_q_words <= 9'd0;
            frames_committed <= 16'd0;
            read_digest <= 32'd0;
        end else begin
            rd_valid_pipe <= {rd_valid_pipe[0], rd_issue};

            if (commit_en) begin
                frames_committed <= frames_committed + 16'd1;
                if (!q0_valid) begin
                    q0_valid <= 1'b1;
                    q0_page <= commit_page;
                    q0_words <= commit_words;
                end else if (!q1_valid) begin
                    q1_valid <= 1'b1;
                    q1_page <= commit_page;
                    q1_words <= commit_words;
                end
            end

            if (!rd_active && q0_valid) begin
                next_q_page = q1_page;
                next_q_words = q1_words;
                rd_active <= 1'b1;
                rd_page <= q0_page;
                rd_index <= 9'd0;
                rd_left <= q0_words;
                q0_valid <= q1_valid;
                q0_page <= next_q_page;
                q0_words <= next_q_words;
                q1_valid <= 1'b0;
            end else if (rd_issue) begin
                rd_index <= rd_index + 9'd1;
                rd_left <= rd_left - 9'd1;
                if (rd_left == 9'd1) begin
                    rd_active <= 1'b0;
                end
            end

            if (rd_valid_pipe[1]) begin
                read_digest <= {read_digest[26:0], read_digest[31:27]} ^
                               rd_word[31:0] ^
                               {rd_word[35:32], rd_page, rd_index, 17'd0};
            end
        end
    end
endmodule

module hb_stat8_mask_stage_encoder #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32,
    parameter integer CHANNEL_BASE = 0,
    parameter integer SRC_READ_DELAY = 3
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [1:0]  block_slot,
    input  wire [7:0]  rle_mask,
    input  wire [63:0] rle_values,

    output reg         src_rd_en,
    output reg  [3:0]  src_rd_ch,
    output wire [1:0]  src_rd_slot,
    output reg  [5:0]  src_rd_word_idx,
    input  wire [31:0] src_rd_data,

    output reg         stage_wr_en,
    output reg  [1:0]  stage_wr_page,
    output reg  [8:0]  stage_wr_index,
    output reg  [3:0]  stage_wr_tag,
    output reg  [31:0] stage_wr_data,
    output reg         stage_commit_en,
    output reg  [1:0]  stage_commit_page,
    output reg  [8:0]  stage_commit_words,

    output reg         busy,
    output reg         done,
    output reg  [1:0]  current_page,
    output reg  [8:0]  payload_words
);
    localparam integer PAGE_WORDS = 512 / STAGE_PAGES;
    localparam [8:0] PAGE_WORDS_9 = PAGE_WORDS[8:0];
    localparam [8:0] PAGE_LAST_9 = PAGE_WORDS[8:0] - 9'd1;
    localparam [5:0] RAW_WORDS_6 = RAW_WORDS_PER_CH[5:0];
    localparam [15:0] RAW_BYTES_PER_CH_16 = RAW_WORDS_PER_CH * 4;
    localparam [3:0] CHANNEL_BASE_4 = CHANNEL_BASE;

    localparam [2:0] S_IDLE      = 3'd0;
    localparam [2:0] S_CH_START  = 3'd1;
    localparam [2:0] S_RLE_WRITE = 3'd2;
    localparam [2:0] S_RAW_CHUNK = 3'd3;
    localparam [2:0] S_COMMIT    = 3'd4;
    localparam [2:0] S_DONE      = 3'd5;

    localparam [3:0] TAG_RAW = 4'h1;
    localparam [3:0] TAG_RLE = 4'h2;

    reg [2:0] state;
    reg [2:0] ch_idx;
    reg [8:0] page_index;
    reg [5:0] segment_words_left;
    reg [5:0] chunk_issue_left;
    reg [5:0] chunk_write_left;
    reg [5:0] raw_word_idx;
    reg [3:0] raw_valid_pipe;
    reg       chunk_page_full;
    reg       continue_segment_q;
    reg       commit_final_q;
    reg [1:0] commit_page_q;
    reg [7:0] rle_mask_q;
    reg [63:0] rle_values_q;

    wire raw_capture_valid = raw_valid_pipe[SRC_READ_DELAY - 1];
    wire rle_selected = rle_mask_q[ch_idx];
    wire segment_last_word = (segment_words_left == 6'd1);
    wire chunk_last_word = (chunk_write_left == 6'd1);
    wire last_channel = (ch_idx == 3'd7);

    assign src_rd_slot = block_slot;

    function [1:0] next_page_num;
        input [1:0] page;
        begin
            if (STAGE_PAGES == 2) begin
                next_page_num = {1'b0, ~page[0]};
            end else begin
                next_page_num = page + 2'd1;
            end
        end
    endfunction

    function [5:0] chunk_words_for;
        input [5:0] words_left;
        input [8:0] page_idx;
        reg [8:0] page_free;
        begin
            page_free = PAGE_WORDS_9 - page_idx;
            if ({3'd0, words_left} < page_free) begin
                chunk_words_for = words_left;
            end else begin
                chunk_words_for = page_free[5:0];
            end
        end
    endfunction

    function chunk_fills_page;
        input [5:0] words_left;
        input [8:0] page_idx;
        reg [8:0] page_free;
        begin
            page_free = PAGE_WORDS_9 - page_idx;
            chunk_fills_page = (page_free <= {3'd0, words_left});
        end
    endfunction

    function [7:0] rle_value_at;
        input [2:0] ch;
        input [63:0] values;
        begin
            case (ch)
                3'd0: rle_value_at = values[7:0];
                3'd1: rle_value_at = values[15:8];
                3'd2: rle_value_at = values[23:16];
                3'd3: rle_value_at = values[31:24];
                3'd4: rle_value_at = values[39:32];
                3'd5: rle_value_at = values[47:40];
                3'd6: rle_value_at = values[55:48];
                default: rle_value_at = values[63:56];
            endcase
        end
    endfunction

    function [31:0] make_rle_token8;
        input [2:0] ch;
        input [7:0] value;
        begin
            make_rle_token8 = {value, RAW_BYTES_PER_CH_16,
                               CHANNEL_BASE_4 + {1'b0, ch}, 4'h0};
        end
    endfunction

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            ch_idx <= 3'd0;
            page_index <= 9'd0;
            segment_words_left <= 6'd0;
            chunk_issue_left <= 6'd0;
            chunk_write_left <= 6'd0;
            raw_word_idx <= 6'd0;
            raw_valid_pipe <= 4'd0;
            chunk_page_full <= 1'b0;
            continue_segment_q <= 1'b0;
            commit_final_q <= 1'b0;
            commit_page_q <= 2'd0;
            rle_mask_q <= 8'd0;
            rle_values_q <= 64'd0;
            src_rd_en <= 1'b0;
            src_rd_ch <= 4'd0;
            src_rd_word_idx <= 6'd0;
            stage_wr_en <= 1'b0;
            stage_wr_page <= 2'd0;
            stage_wr_index <= 9'd0;
            stage_wr_tag <= 4'd0;
            stage_wr_data <= 32'd0;
            stage_commit_en <= 1'b0;
            stage_commit_page <= 2'd0;
            stage_commit_words <= 9'd0;
            busy <= 1'b0;
            done <= 1'b0;
            current_page <= 2'd0;
            payload_words <= 9'd0;
        end else begin
            src_rd_en <= 1'b0;
            stage_wr_en <= 1'b0;
            stage_commit_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        ch_idx <= 3'd0;
                        page_index <= 9'd0;
                        current_page <= 2'd0;
                        payload_words <= 9'd0;
                        stage_commit_words <= 9'd0;
                        rle_mask_q <= rle_mask;
                        rle_values_q <= rle_values;
                        state <= S_CH_START;
                    end
                end

                S_CH_START: begin
                    raw_valid_pipe <= 4'd0;
                    if (rle_selected) begin
                        segment_words_left <= 6'd1;
                        state <= S_RLE_WRITE;
                    end else begin
                        segment_words_left <= RAW_WORDS_6;
                        raw_word_idx <= 6'd0;
                        chunk_issue_left <= chunk_words_for(RAW_WORDS_6, page_index);
                        chunk_write_left <= chunk_words_for(RAW_WORDS_6, page_index);
                        chunk_page_full <= chunk_fills_page(RAW_WORDS_6, page_index);
                        state <= S_RAW_CHUNK;
                    end
                end

                S_RLE_WRITE: begin
                    stage_wr_en <= 1'b1;
                    stage_wr_page <= current_page;
                    stage_wr_index <= page_index;
                    stage_wr_tag <= TAG_RLE;
                    stage_wr_data <= make_rle_token8(ch_idx, rle_value_at(ch_idx, rle_values_q));
                    page_index <= page_index + 9'd1;
                    payload_words <= payload_words + 9'd1;
                    commit_page_q <= current_page;

                    if ((page_index == PAGE_LAST_9) || last_channel) begin
                        commit_final_q <= last_channel;
                        continue_segment_q <= 1'b0;
                        if (!last_channel) begin
                            ch_idx <= ch_idx + 3'd1;
                        end
                        state <= S_COMMIT;
                    end else begin
                        ch_idx <= ch_idx + 3'd1;
                        state <= S_CH_START;
                    end
                end

                S_RAW_CHUNK: begin
                    if (chunk_issue_left != 6'd0) begin
                        src_rd_en <= 1'b1;
                        src_rd_ch <= {1'b0, ch_idx};
                        src_rd_word_idx <= raw_word_idx;
                        raw_word_idx <= raw_word_idx + 6'd1;
                        chunk_issue_left <= chunk_issue_left - 6'd1;
                    end
                    raw_valid_pipe <= {raw_valid_pipe[2:0],
                                       (chunk_issue_left != 6'd0)};

                    if (raw_capture_valid) begin
                        stage_wr_en <= 1'b1;
                        stage_wr_page <= current_page;
                        stage_wr_index <= page_index;
                        stage_wr_tag <= TAG_RAW;
                        stage_wr_data <= src_rd_data;
                        page_index <= page_index + 9'd1;
                        payload_words <= payload_words + 9'd1;
                        chunk_write_left <= chunk_write_left - 6'd1;
                        segment_words_left <= segment_words_left - 6'd1;
                        commit_page_q <= current_page;

                        if (chunk_last_word) begin
                            raw_valid_pipe <= 4'd0;
                            if (chunk_page_full || (segment_last_word && last_channel)) begin
                                commit_final_q <= segment_last_word && last_channel;
                                continue_segment_q <= !segment_last_word;
                                if (segment_last_word && !last_channel) begin
                                    ch_idx <= ch_idx + 3'd1;
                                end
                                state <= S_COMMIT;
                            end else if (segment_last_word) begin
                                ch_idx <= ch_idx + 3'd1;
                                state <= S_CH_START;
                            end
                        end
                    end
                end

                S_COMMIT: begin
                    stage_commit_en <= 1'b1;
                    stage_commit_page <= commit_page_q;
                    stage_commit_words <= page_index;
                    page_index <= 9'd0;
                    if (commit_final_q) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        state <= S_DONE;
                    end else begin
                        current_page <= next_page_num(commit_page_q);
                        if (continue_segment_q) begin
                            chunk_issue_left <= chunk_words_for(segment_words_left, 9'd0);
                            chunk_write_left <= chunk_words_for(segment_words_left, 9'd0);
                            chunk_page_full <= chunk_fills_page(segment_words_left, 9'd0);
                            raw_valid_pipe <= 4'd0;
                            state <= S_RAW_CHUNK;
                        end else begin
                            state <= S_CH_START;
                        end
                    end
                end

                default: begin
                    busy <= 1'b0;
                end
            endcase
        end
    end
endmodule

module hb_stat8_mask_frame_encoder #(
    parameter integer RAW_WORDS_PER_CH = 32,
    parameter integer CHANNEL_BASE = 0,
    parameter integer SRC_READ_DELAY = 3
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [1:0]  block_slot,
    input  wire [7:0]  rle_mask,
    input  wire [63:0] rle_values,

    output reg         src_rd_en,
    output reg  [3:0]  src_rd_ch,
    output wire [1:0]  src_rd_slot,
    output reg  [5:0]  src_rd_word_idx,
    input  wire [31:0] src_rd_data,

    input  wire        fifo_almost_full,
    input  wire        fifo_empty,
    output reg         fifo_wr_en,
    output reg  [3:0]  fifo_wr_tag,
    output reg  [31:0] fifo_wr_data,
    output reg         frame_commit_en,
    output reg  [8:0]  frame_commit_words,

    output reg         capture_stop_req,
    output reg         overflow_error,
    output reg         error_frame_sent,
    output reg         busy,
    output reg         done,
    output reg  [8:0]  payload_words,
    output reg  [8:0]  frame_words
);
    localparam [5:0] RAW_WORDS_6 = RAW_WORDS_PER_CH[5:0];
    localparam [15:0] RAW_BYTES_PER_CH_16 = RAW_WORDS_PER_CH * 4;
    localparam [3:0] CHANNEL_BASE_4 = CHANNEL_BASE;

    localparam [3:0] S_IDLE         = 4'd0;
    localparam [3:0] S_HEADER       = 4'd1;
    localparam [3:0] S_CH_PREP      = 4'd2;
    localparam [3:0] S_CH_START     = 4'd3;
    localparam [3:0] S_RLE_WRITE    = 4'd4;
    localparam [3:0] S_RAW_BURST    = 4'd5;
    localparam [3:0] S_WAIT_DRAIN   = 4'd6;
    localparam [3:0] S_ERROR_HEADER = 4'd7;
    localparam [3:0] S_ERROR_BODY   = 4'd8;
    localparam [3:0] S_DONE         = 4'd9;

    localparam [3:0] TAG_HEADER = 4'hf;
    localparam [3:0] TAG_RAW    = 4'h1;
    localparam [3:0] TAG_RLE    = 4'h2;
    localparam [3:0] TAG_ERROR  = 4'he;
    localparam [2:0] FRAME_NORMAL = 3'd0;
    localparam [2:0] FRAME_ERROR  = 3'd7;
    localparam [8:0] ERROR_FRAME_WORDS = 9'd2;

    reg [3:0]  state;
    reg [2:0]  ch_idx;
    reg [5:0]  raw_issue_left;
    reg [5:0]  raw_write_left;
    reg [5:0]  raw_word_idx;
    reg [3:0]  raw_valid_pipe;
    reg [1:0]  block_slot_q;
    reg [7:0]  rle_mask_q;
    reg [63:0] rle_values_q;
    reg [8:0]  error_needed_words;
    reg [8:0]  error_flags;
    reg [8:0]  current_payload_words;
    reg [8:0]  current_frame_words;
    reg        current_frame_rle;

    wire raw_capture_valid = raw_valid_pipe[SRC_READ_DELAY - 1];
    wire raw_last_word = (raw_write_left == 6'd1);
    wire last_channel = (ch_idx == 3'd7);
    wire rle_selected = rle_mask_q[ch_idx];
    wire normal_frame_fits = !fifo_almost_full;
    wire error_frame_fits = !fifo_almost_full;
    wire [8:0] channel_payload_words =
        rle_selected ? 9'd1 : {3'd0, RAW_WORDS_6};
    wire [8:0] channel_frame_words = channel_payload_words + 9'd1;

    assign src_rd_slot = block_slot_q;

    function [7:0] rle_value_at;
        input [2:0] ch;
        input [63:0] values;
        begin
            case (ch)
                3'd0: rle_value_at = values[7:0];
                3'd1: rle_value_at = values[15:8];
                3'd2: rle_value_at = values[23:16];
                3'd3: rle_value_at = values[31:24];
                3'd4: rle_value_at = values[39:32];
                3'd5: rle_value_at = values[47:40];
                3'd6: rle_value_at = values[55:48];
                default: rle_value_at = values[63:56];
            endcase
        end
    endfunction

    function [31:0] make_rle_token8;
        input [2:0] ch;
        input [7:0] value;
        begin
            make_rle_token8 = {value, RAW_BYTES_PER_CH_16,
                               CHANNEL_BASE_4 + {1'b0, ch}, 4'h0};
        end
    endfunction

    function [31:0] make_header;
        input [2:0] ch;
        input [8:0] words;
        input mode_rle;
        input [2:0] frame_type;
        begin
            make_header = {8'hf8, CHANNEL_BASE_4 + {1'b0, ch},
                           frame_type, words, 7'd0, mode_rle};
        end
    endfunction

    function [31:0] make_error_word;
        input [8:0] needed;
        input [8:0] flags;
        begin
            make_error_word = {8'hee, CHANNEL_BASE_4, 2'd0, needed, flags};
        end
    endfunction

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            ch_idx <= 3'd0;
            raw_issue_left <= 6'd0;
            raw_write_left <= 6'd0;
            raw_word_idx <= 6'd0;
            raw_valid_pipe <= 4'd0;
            block_slot_q <= 2'd0;
            rle_mask_q <= 8'd0;
            rle_values_q <= 64'd0;
            error_needed_words <= 9'd0;
            error_flags <= 9'd0;
            current_payload_words <= 9'd0;
            current_frame_words <= 9'd0;
            current_frame_rle <= 1'b0;
            src_rd_en <= 1'b0;
            src_rd_ch <= 4'd0;
            src_rd_word_idx <= 6'd0;
            fifo_wr_en <= 1'b0;
            fifo_wr_tag <= 4'd0;
            fifo_wr_data <= 32'd0;
            frame_commit_en <= 1'b0;
            frame_commit_words <= 9'd0;
            capture_stop_req <= 1'b0;
            overflow_error <= 1'b0;
            error_frame_sent <= 1'b0;
            busy <= 1'b0;
            done <= 1'b0;
            payload_words <= 9'd0;
            frame_words <= 9'd0;
        end else begin
            src_rd_en <= 1'b0;
            fifo_wr_en <= 1'b0;
            frame_commit_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        ch_idx <= 3'd0;
                        raw_valid_pipe <= 4'd0;
                        block_slot_q <= block_slot;
                        rle_mask_q <= rle_mask;
                        rle_values_q <= rle_values;
                        payload_words <= 9'd0;
                        frame_words <= 9'd0;
                        frame_commit_words <= 9'd0;
                        current_payload_words <= 9'd0;
                        current_frame_words <= 9'd0;
                        current_frame_rle <= 1'b0;
                        state <= S_CH_PREP;
                    end
                end

                S_CH_PREP: begin
                    raw_valid_pipe <= 4'd0;
                    current_payload_words <= channel_payload_words;
                    current_frame_words <= channel_frame_words;
                    current_frame_rle <= rle_selected;
                    frame_commit_words <= channel_frame_words;
                    raw_word_idx <= 6'd0;
                    raw_issue_left <= RAW_WORDS_6;
                    raw_write_left <= RAW_WORDS_6;
                    state <= S_CH_START;
                end

                S_CH_START: begin
                    if (normal_frame_fits) begin
                        state <= S_HEADER;
                    end else begin
                        capture_stop_req <= 1'b1;
                        overflow_error <= 1'b1;
                        error_needed_words <= current_frame_words;
                        error_flags <= {7'd0, fifo_empty, fifo_almost_full};
                        payload_words <= 9'd1;
                        frame_words <= ERROR_FRAME_WORDS;
                        frame_commit_words <= ERROR_FRAME_WORDS;
                        state <= S_WAIT_DRAIN;
                    end
                end

                S_HEADER: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_HEADER;
                    fifo_wr_data <= make_header(ch_idx, current_payload_words,
                                                current_frame_rle, FRAME_NORMAL);
                    if (current_frame_rle) begin
                        state <= S_RLE_WRITE;
                    end else begin
                        state <= S_RAW_BURST;
                    end
                end

                S_RLE_WRITE: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_RLE;
                    fifo_wr_data <= make_rle_token8(ch_idx, rle_value_at(ch_idx, rle_values_q));

                    if (last_channel) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        frame_commit_en <= 1'b1;
                        payload_words <= payload_words + current_payload_words;
                        frame_words <= frame_words + current_frame_words;
                        state <= S_DONE;
                    end else begin
                        frame_commit_en <= 1'b1;
                        payload_words <= payload_words + current_payload_words;
                        frame_words <= frame_words + current_frame_words;
                        ch_idx <= ch_idx + 3'd1;
                        state <= S_CH_PREP;
                    end
                end

                S_RAW_BURST: begin
                    if (raw_issue_left != 6'd0) begin
                        src_rd_en <= 1'b1;
                        src_rd_ch <= {1'b0, ch_idx};
                        src_rd_word_idx <= raw_word_idx;
                        raw_word_idx <= raw_word_idx + 6'd1;
                        raw_issue_left <= raw_issue_left - 6'd1;
                    end
                    raw_valid_pipe <= {raw_valid_pipe[2:0],
                                       (raw_issue_left != 6'd0)};

                    if (raw_capture_valid) begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_RAW;
                        fifo_wr_data <= src_rd_data;
                        raw_write_left <= raw_write_left - 6'd1;

                        if (raw_last_word) begin
                            raw_valid_pipe <= 4'd0;
                            if (last_channel) begin
                                busy <= 1'b0;
                                done <= 1'b1;
                                frame_commit_en <= 1'b1;
                                payload_words <= payload_words + current_payload_words;
                                frame_words <= frame_words + current_frame_words;
                                state <= S_DONE;
                            end else begin
                                frame_commit_en <= 1'b1;
                                payload_words <= payload_words + current_payload_words;
                                frame_words <= frame_words + current_frame_words;
                                ch_idx <= ch_idx + 3'd1;
                                state <= S_CH_PREP;
                            end
                        end
                    end
                end

                S_WAIT_DRAIN: begin
                    raw_valid_pipe <= 4'd0;
                    if (fifo_empty && error_frame_fits) begin
                        state <= S_ERROR_HEADER;
                    end
                end

                S_ERROR_HEADER: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_HEADER;
                    fifo_wr_data <= make_header(ch_idx, 9'd1, 1'b0, FRAME_ERROR);
                    state <= S_ERROR_BODY;
                end

                S_ERROR_BODY: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_ERROR;
                    fifo_wr_data <= make_error_word(error_needed_words, error_flags);
                    frame_commit_en <= 1'b1;
                    error_frame_sent <= 1'b1;
                    busy <= 1'b0;
                    done <= 1'b1;
                    state <= S_DONE;
                end

                S_DONE: begin
                    busy <= 1'b0;
                    state <= S_IDLE;
                end

                default: begin
                    busy <= 1'b0;
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule

module hb_frame_fifo_probe #(
    parameter integer ALMOST_FULL_RESERVE_WORDS = 33
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,
    input  wire        drain_en,
    input  wire        commit_en,
    input  wire [8:0]  commit_words,
    output wire [9:0]  space_words,
    output reg         empty,
    output reg         full,
    output reg         almost_full,
    output reg  [15:0] frames_committed,
    output reg  [15:0] words_written,
    output reg         write_blocked,
    output reg  [31:0] read_digest
);
    reg [8:0] wr_addr;
    reg [8:0] rd_addr;
    reg [9:0] used_words;
    reg       rd_fire_q;
    wire [35:0] rd_word;
    wire wr_fire = wr_en;
    wire rd_fire = drain_en && !empty;
    reg [9:0] next_used_words;

    localparam [9:0] ALMOST_FULL_USED = (512 - ALMOST_FULL_RESERVE_WORDS);

    assign space_words = 10'd512 - used_words;

    always @* begin
        next_used_words = used_words;
        case ({wr_fire, rd_fire})
            2'b10: next_used_words = used_words + 10'd1;
            2'b01: next_used_words = used_words - 10'd1;
            default: next_used_words = used_words;
        endcase
    end

    hb_stat_sdp36_rm #(
        .READ_MODE(1'b1)
    ) frame_ram (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_fire),
        .wr_addr(wr_addr),
        .wr_data({wr_tag, wr_data}),
        .rd_addr(rd_addr),
        .rd_data(rd_word)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_addr <= 9'd0;
            rd_addr <= 9'd0;
            used_words <= 10'd0;
            rd_fire_q <= 1'b0;
            empty <= 1'b1;
            full <= 1'b0;
            almost_full <= 1'b0;
            frames_committed <= 16'd0;
            words_written <= 16'd0;
            write_blocked <= 1'b0;
            read_digest <= 32'd0;
        end else begin
            rd_fire_q <= rd_fire;
            write_blocked <= write_blocked | (wr_en && full);

            if (wr_fire) begin
                wr_addr <= wr_addr + 9'd1;
                words_written <= words_written + 16'd1;
            end

            if (rd_fire) begin
                rd_addr <= rd_addr + 9'd1;
            end

            used_words <= next_used_words;
            empty <= (used_words == 10'd0);
            full <= (used_words == 10'd512);
            almost_full <= (used_words >= ALMOST_FULL_USED);

            if (commit_en) begin
                frames_committed <= frames_committed + 16'd1;
            end

            if (rd_fire_q) begin
                read_digest <= {read_digest[26:0], read_digest[31:27]} ^
                               rd_word[31:0] ^
                               {rd_word[35:32], wr_addr, commit_words, 10'd0};
            end
        end
    end
endmodule

module hb_stat8x2_mask_frame_fifo_pr_top #(
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg       src0_rd_group_d0;
    reg       src0_rd_group_d1;
    reg       src0_rd_group_d2;
    reg       src1_rd_group_d0;
    reg       src1_rd_group_d1;
    reg       src1_rd_group_d2;
    reg [31:0] src0_rd_data_q;
    reg [31:0] src1_rd_data_q;
    reg [7:0] status_r;
    reg       done0_seen;
    reg       done1_seen;
    reg       error0_seen;
    reg       error1_seen;
    reg       digest_seen;

    wire [7:0] rle_mask0 = test_mode ? 8'b1010_0101 : 8'b0010_1100;
    wire [7:0] rle_mask1 = test_mode ? 8'b0101_1010 : 8'b1101_0011;
    wire [63:0] rle_values0 = test_mode ?
                               64'hf7_e6_d5_c4_b3_a2_91_80 :
                               64'h08_19_2a_3b_4c_5d_6e_7f;
    wire [63:0] rle_values1 = test_mode ?
                               64'h70_61_52_43_34_25_16_07 :
                               64'h87_96_a5_b4_c3_d2_e1_f0;

    wire src0_rd_en;
    wire [3:0] src0_rd_ch;
    wire [1:0] src0_rd_slot;
    wire [5:0] src0_rd_word_idx;
    wire [8:0] raw0_rd_addr = {src0_rd_ch[1:0], src0_rd_slot, src0_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;

    wire src1_rd_en;
    wire [3:0] src1_rd_ch;
    wire [1:0] src1_rd_slot;
    wire [5:0] src1_rd_word_idx;
    wire [8:0] raw1_rd_addr = {src1_rd_ch[1:0], src1_rd_slot, src1_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    wire fifo0_wr_en;
    wire [3:0] fifo0_wr_tag;
    wire [31:0] fifo0_wr_data;
    wire fifo0_commit_en;
    wire [8:0] fifo0_commit_words;
    wire [9:0] fifo0_space_words;
    wire fifo0_empty;
    wire fifo0_full;
    wire fifo0_almost_full;
    wire [15:0] fifo0_frames_committed;
    wire [15:0] fifo0_words_written;
    wire fifo0_write_blocked;
    wire [31:0] fifo0_read_digest;
    wire enc0_capture_stop_req;
    wire enc0_overflow_error;
    wire enc0_error_frame_sent;
    wire enc0_busy;
    wire enc0_done;
    wire [8:0] payload0_words;
    wire [8:0] frame0_words;

    wire fifo1_wr_en;
    wire [3:0] fifo1_wr_tag;
    wire [31:0] fifo1_wr_data;
    wire fifo1_commit_en;
    wire [8:0] fifo1_commit_words;
    wire [9:0] fifo1_space_words;
    wire fifo1_empty;
    wire fifo1_full;
    wire fifo1_almost_full;
    wire [15:0] fifo1_frames_committed;
    wire [15:0] fifo1_words_written;
    wire fifo1_write_blocked;
    wire [31:0] fifo1_read_digest;
    wire enc1_capture_stop_req;
    wire enc1_overflow_error;
    wire enc1_error_frame_sent;
    wire enc1_busy;
    wire enc1_done;
    wire [8:0] payload1_words;
    wire [8:0] frame1_words;

    assign status = status_r;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 20'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data2)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat8_mask_frame_encoder #(
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNEL_BASE(0),
        .SRC_READ_DELAY(3)
    ) encoder0 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_slot(2'd0),
        .rle_mask(rle_mask0),
        .rle_values(rle_values0),
        .src_rd_en(src0_rd_en),
        .src_rd_ch(src0_rd_ch),
        .src_rd_slot(src0_rd_slot),
        .src_rd_word_idx(src0_rd_word_idx),
        .src_rd_data(src0_rd_data_q),
        .fifo_almost_full(fifo0_almost_full),
        .fifo_empty(fifo0_empty),
        .fifo_wr_en(fifo0_wr_en),
        .fifo_wr_tag(fifo0_wr_tag),
        .fifo_wr_data(fifo0_wr_data),
        .frame_commit_en(fifo0_commit_en),
        .frame_commit_words(fifo0_commit_words),
        .capture_stop_req(enc0_capture_stop_req),
        .overflow_error(enc0_overflow_error),
        .error_frame_sent(enc0_error_frame_sent),
        .busy(enc0_busy),
        .done(enc0_done),
        .payload_words(payload0_words),
        .frame_words(frame0_words)
    );

    hb_stat8_mask_frame_encoder #(
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNEL_BASE(8),
        .SRC_READ_DELAY(3)
    ) encoder1 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_slot(2'd0),
        .rle_mask(rle_mask1),
        .rle_values(rle_values1),
        .src_rd_en(src1_rd_en),
        .src_rd_ch(src1_rd_ch),
        .src_rd_slot(src1_rd_slot),
        .src_rd_word_idx(src1_rd_word_idx),
        .src_rd_data(src1_rd_data_q),
        .fifo_almost_full(fifo1_almost_full),
        .fifo_empty(fifo1_empty),
        .fifo_wr_en(fifo1_wr_en),
        .fifo_wr_tag(fifo1_wr_tag),
        .fifo_wr_data(fifo1_wr_data),
        .frame_commit_en(fifo1_commit_en),
        .frame_commit_words(fifo1_commit_words),
        .capture_stop_req(enc1_capture_stop_req),
        .overflow_error(enc1_overflow_error),
        .error_frame_sent(enc1_error_frame_sent),
        .busy(enc1_busy),
        .done(enc1_done),
        .payload_words(payload1_words),
        .frame_words(frame1_words)
    );

    hb_frame_fifo_probe #(
        .ALMOST_FULL_RESERVE_WORDS(33)
    ) fifo0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(fifo0_wr_en),
        .wr_tag(fifo0_wr_tag),
        .wr_data(fifo0_wr_data),
        .drain_en(1'b1),
        .commit_en(fifo0_commit_en),
        .commit_words(fifo0_commit_words),
        .space_words(fifo0_space_words),
        .empty(fifo0_empty),
        .full(fifo0_full),
        .almost_full(fifo0_almost_full),
        .frames_committed(fifo0_frames_committed),
        .words_written(fifo0_words_written),
        .write_blocked(fifo0_write_blocked),
        .read_digest(fifo0_read_digest)
    );

    hb_frame_fifo_probe #(
        .ALMOST_FULL_RESERVE_WORDS(33)
    ) fifo1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(fifo1_wr_en),
        .wr_tag(fifo1_wr_tag),
        .wr_data(fifo1_wr_data),
        .drain_en(1'b1),
        .commit_en(fifo1_commit_en),
        .commit_words(fifo1_commit_words),
        .space_words(fifo1_space_words),
        .empty(fifo1_empty),
        .full(fifo1_full),
        .almost_full(fifo1_almost_full),
        .frames_committed(fifo1_frames_committed),
        .words_written(fifo1_words_written),
        .write_blocked(fifo1_write_blocked),
        .read_digest(fifo1_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src0_rd_group_d0 <= 1'b0;
            src0_rd_group_d1 <= 1'b0;
            src0_rd_group_d2 <= 1'b0;
            src1_rd_group_d0 <= 1'b0;
            src1_rd_group_d1 <= 1'b0;
            src1_rd_group_d2 <= 1'b0;
            src0_rd_data_q <= 32'd0;
            src1_rd_data_q <= 32'd0;
            status_r <= 8'd0;
            done0_seen <= 1'b0;
            done1_seen <= 1'b0;
            error0_seen <= 1'b0;
            error1_seen <= 1'b0;
            digest_seen <= 1'b0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src0_rd_en) begin
                src0_rd_group_d0 <= src0_rd_ch[2];
            end
            src0_rd_group_d1 <= src0_rd_group_d0;
            src0_rd_group_d2 <= src0_rd_group_d1;
            src0_rd_data_q <= src0_rd_group_d2 ?
                              raw_rd_data1[31:0] :
                              raw_rd_data0[31:0];

            if (src1_rd_en) begin
                src1_rd_group_d0 <= src1_rd_ch[2];
            end
            src1_rd_group_d1 <= src1_rd_group_d0;
            src1_rd_group_d2 <= src1_rd_group_d1;
            src1_rd_data_q <= src1_rd_group_d2 ?
                              raw_rd_data3[31:0] :
                              raw_rd_data2[31:0];

            done0_seen <= done0_seen | enc0_done;
            done1_seen <= done1_seen | enc1_done;
            error0_seen <= error0_seen | enc0_overflow_error | enc0_error_frame_sent;
            error1_seen <= error1_seen | enc1_overflow_error | enc1_error_frame_sent;
            digest_seen <= digest_seen ^ fifo0_read_digest[0] ^ fifo1_read_digest[0];
            status_r <= {pll_lock, fill_done, encoder_started,
                         error1_seen, error0_seen, digest_seen,
                         done1_seen, done0_seen};
        end
    end
endmodule

module hb_stat16_stage_encoder_lean_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg [1:0] src_rd_group_d0;
    reg [1:0] src_rd_group_d1;
    reg [1:0] src_rd_group_d2;
    reg [1:0] src_rd_group_d3;
    reg [31:0] src_rd_data_lo_q;
    reg [31:0] src_rd_data_hi_q;
    reg [31:0] src_rd_data_q;
    reg [7:0] status_r;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire [31:0] src_rd_data;
    wire [8:0] raw_rd_addr = {src_rd_ch[1:0], src_rd_slot, src_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire [15:0] lean_frames_committed;
    wire [31:0] lean_read_digest;

    wire enc_busy;
    wire enc_done;
    wire enc_overflow;
    wire [15:0] channels_encoded;
    wire [15:0] frames_committed;
    wire [31:0] raw_words_read;
    wire [31:0] encoded_words;
    wire [31:0] physical_writes;
    wire [31:0] page_wait_cycles;
    wire [1:0] current_page;

    assign status = status_r;
    assign src_rd_data = src_rd_data_q;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 20'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data2)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat16_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .SRC_READ_DELAY(3)
    ) encoder (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_rle(test_mode),
        .block_slot(2'd0),
        .stat_rle_values(128'hff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data),
        .stage_page_busy(stage_page_busy),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .busy(enc_busy),
        .done(enc_done),
        .overflow(enc_overflow),
        .channels_encoded(channels_encoded),
        .frames_committed(frames_committed),
        .raw_words_read(raw_words_read),
        .encoded_words(encoded_words),
        .physical_writes(physical_writes),
        .page_wait_cycles(page_wait_cycles),
        .current_page(current_page)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .frames_committed(lean_frames_committed),
        .read_digest(lean_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src_rd_group_d0 <= 2'd0;
            src_rd_group_d1 <= 2'd0;
            src_rd_group_d2 <= 2'd0;
            src_rd_group_d3 <= 2'd0;
            src_rd_data_lo_q <= 32'd0;
            src_rd_data_hi_q <= 32'd0;
            src_rd_data_q <= 32'd0;
            status_r <= 8'd0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src_rd_en) begin
                src_rd_group_d0 <= src_rd_ch[3:2];
            end
            src_rd_group_d1 <= src_rd_group_d0;
            src_rd_group_d2 <= src_rd_group_d1;
            src_rd_group_d3 <= src_rd_group_d2;

            src_rd_data_lo_q <= src_rd_group_d2[0] ?
                                raw_rd_data1[31:0] :
                                raw_rd_data0[31:0];
            src_rd_data_hi_q <= src_rd_group_d2[0] ?
                                raw_rd_data3[31:0] :
                                raw_rd_data2[31:0];
            src_rd_data_q <= src_rd_group_d3[1] ?
                             src_rd_data_hi_q :
                             src_rd_data_lo_q;

            status_r <= lean_read_digest[7:0] ^
                        raw_words_read[7:0] ^
                        encoded_words[7:0] ^
                        physical_writes[7:0] ^
                        {enc_overflow, enc_done, enc_busy,
                         current_page, lean_frames_committed[2:0]};
        end
    end
endmodule

module hb_stat16_stage_encoder_fast_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg [1:0] src_rd_group_d0;
    reg [1:0] src_rd_group_d1;
    reg [1:0] src_rd_group_d2;
    reg [1:0] src_rd_group_d3;
    reg [31:0] src_rd_data_lo_q;
    reg [31:0] src_rd_data_hi_q;
    reg [31:0] src_rd_data_q;
    reg [7:0] status_r;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire [31:0] src_rd_data;
    wire [8:0] raw_rd_addr = {src_rd_ch[1:0], src_rd_slot, src_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire [15:0] lean_frames_committed;
    wire [31:0] lean_read_digest;

    wire enc_busy;
    wire enc_done;
    wire [1:0] current_page;

    assign status = status_r;
    assign src_rd_data = src_rd_data_q;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 20'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data2)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat16_stage_encoder_fast #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .SRC_READ_DELAY(3)
    ) encoder (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_rle(1'b0),
        .block_slot(2'd0),
        .stat_rle_values(128'hff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .busy(enc_busy),
        .done(enc_done),
        .current_page(current_page)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .frames_committed(lean_frames_committed),
        .read_digest(lean_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src_rd_group_d0 <= 2'd0;
            src_rd_group_d1 <= 2'd0;
            src_rd_group_d2 <= 2'd0;
            src_rd_group_d3 <= 2'd0;
            src_rd_data_lo_q <= 32'd0;
            src_rd_data_hi_q <= 32'd0;
            src_rd_data_q <= 32'd0;
            status_r <= 8'd0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src_rd_en) begin
                src_rd_group_d0 <= src_rd_ch[3:2];
            end
            src_rd_group_d1 <= src_rd_group_d0;
            src_rd_group_d2 <= src_rd_group_d1;
            src_rd_group_d3 <= src_rd_group_d2;

            src_rd_data_lo_q <= src_rd_group_d2[0] ?
                                raw_rd_data1[31:0] :
                                raw_rd_data0[31:0];
            src_rd_data_hi_q <= src_rd_group_d2[0] ?
                                raw_rd_data3[31:0] :
                                raw_rd_data2[31:0];
            src_rd_data_q <= src_rd_group_d3[1] ?
                             src_rd_data_hi_q :
                             src_rd_data_lo_q;

            status_r <= lean_read_digest[7:0] ^
                        {enc_done, enc_busy, current_page,
                         lean_frames_committed[3:0]};
        end
    end
endmodule

module hb_stat8_mask_stage_encoder_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg       src_rd_group_d0;
    reg       src_rd_group_d1;
    reg       src_rd_group_d2;
    reg [31:0] src_rd_data_q;
    reg [7:0] status_r;

    wire [7:0] rle_mask = test_mode ? 8'b1010_0101 : 8'b0010_1100;
    wire [63:0] rle_values = test_mode ?
                              64'hf7_e6_d5_c4_b3_a2_91_80 :
                              64'h08_19_2a_3b_4c_5d_6e_7f;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire [8:0] raw_rd_addr = {src_rd_ch[1:0], src_rd_slot, src_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire [15:0] stage_frames_committed;
    wire [31:0] stage_read_digest;
    wire enc_busy;
    wire enc_done;
    wire [1:0] enc_current_page;
    wire [8:0] payload_words;

    assign status = status_r;

    function [31:0] raw_ring_pattern;
        input group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 21'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(1'b0, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(1'b1, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat8_mask_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .SRC_READ_DELAY(3)
    ) encoder (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_slot(2'd0),
        .rle_mask(rle_mask),
        .rle_values(rle_values),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data_q),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .busy(enc_busy),
        .done(enc_done),
        .current_page(enc_current_page),
        .payload_words(payload_words)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .frames_committed(stage_frames_committed),
        .read_digest(stage_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src_rd_group_d0 <= 1'b0;
            src_rd_group_d1 <= 1'b0;
            src_rd_group_d2 <= 1'b0;
            src_rd_data_q <= 32'd0;
            status_r <= 8'd0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src_rd_en) begin
                src_rd_group_d0 <= src_rd_ch[2];
            end
            src_rd_group_d1 <= src_rd_group_d0;
            src_rd_group_d2 <= src_rd_group_d1;
            src_rd_data_q <= src_rd_group_d2 ?
                              raw_rd_data1[31:0] :
                              raw_rd_data0[31:0];

            status_r <= stage_read_digest[7:0] ^
                        stage_frames_committed[7:0] ^
                        payload_words[7:0] ^
                        {enc_done, enc_busy, enc_current_page, rle_mask[3:0]};
        end
    end
endmodule

module hb_stat8x2_mask_stage_encoder_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg       src0_rd_group_d0;
    reg       src0_rd_group_d1;
    reg       src0_rd_group_d2;
    reg       src1_rd_group_d0;
    reg       src1_rd_group_d1;
    reg       src1_rd_group_d2;
    reg [31:0] src0_rd_data_q;
    reg [31:0] src1_rd_data_q;
    reg [7:0] status_r;

    wire [7:0] rle_mask0 = test_mode ? 8'b1010_0101 : 8'b0010_1100;
    wire [7:0] rle_mask1 = test_mode ? 8'b0101_1010 : 8'b1101_0011;
    wire [63:0] rle_values0 = test_mode ?
                               64'hf7_e6_d5_c4_b3_a2_91_80 :
                               64'h08_19_2a_3b_4c_5d_6e_7f;
    wire [63:0] rle_values1 = test_mode ?
                               64'h70_61_52_43_34_25_16_07 :
                               64'h87_96_a5_b4_c3_d2_e1_f0;

    wire src0_rd_en;
    wire [3:0] src0_rd_ch;
    wire [1:0] src0_rd_slot;
    wire [5:0] src0_rd_word_idx;
    wire [8:0] raw0_rd_addr = {src0_rd_ch[1:0], src0_rd_slot, src0_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;

    wire src1_rd_en;
    wire [3:0] src1_rd_ch;
    wire [1:0] src1_rd_slot;
    wire [5:0] src1_rd_word_idx;
    wire [8:0] raw1_rd_addr = {src1_rd_ch[1:0], src1_rd_slot, src1_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    wire stage0_wr_en;
    wire [1:0] stage0_wr_page;
    wire [8:0] stage0_wr_index;
    wire [3:0] stage0_wr_tag;
    wire [31:0] stage0_wr_data;
    wire stage0_commit_en;
    wire [1:0] stage0_commit_page;
    wire [8:0] stage0_commit_words;
    wire [3:0] stage0_page_busy;
    wire [15:0] stage0_frames_committed;
    wire [31:0] stage0_read_digest;
    wire enc0_busy;
    wire enc0_done;
    wire [1:0] enc0_current_page;
    wire [8:0] payload0_words;

    wire stage1_wr_en;
    wire [1:0] stage1_wr_page;
    wire [8:0] stage1_wr_index;
    wire [3:0] stage1_wr_tag;
    wire [31:0] stage1_wr_data;
    wire stage1_commit_en;
    wire [1:0] stage1_commit_page;
    wire [8:0] stage1_commit_words;
    wire [3:0] stage1_page_busy;
    wire [15:0] stage1_frames_committed;
    wire [31:0] stage1_read_digest;
    wire enc1_busy;
    wire enc1_done;
    wire [1:0] enc1_current_page;
    wire [8:0] payload1_words;

    assign status = status_r;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 20'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data2)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat8_mask_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNEL_BASE(0),
        .SRC_READ_DELAY(3)
    ) encoder0 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_slot(2'd0),
        .rle_mask(rle_mask0),
        .rle_values(rle_values0),
        .src_rd_en(src0_rd_en),
        .src_rd_ch(src0_rd_ch),
        .src_rd_slot(src0_rd_slot),
        .src_rd_word_idx(src0_rd_word_idx),
        .src_rd_data(src0_rd_data_q),
        .stage_wr_en(stage0_wr_en),
        .stage_wr_page(stage0_wr_page),
        .stage_wr_index(stage0_wr_index),
        .stage_wr_tag(stage0_wr_tag),
        .stage_wr_data(stage0_wr_data),
        .stage_commit_en(stage0_commit_en),
        .stage_commit_page(stage0_commit_page),
        .stage_commit_words(stage0_commit_words),
        .busy(enc0_busy),
        .done(enc0_done),
        .current_page(enc0_current_page),
        .payload_words(payload0_words)
    );

    hb_stat8_mask_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNEL_BASE(8),
        .SRC_READ_DELAY(3)
    ) encoder1 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_slot(2'd0),
        .rle_mask(rle_mask1),
        .rle_values(rle_values1),
        .src_rd_en(src1_rd_en),
        .src_rd_ch(src1_rd_ch),
        .src_rd_slot(src1_rd_slot),
        .src_rd_word_idx(src1_rd_word_idx),
        .src_rd_data(src1_rd_data_q),
        .stage_wr_en(stage1_wr_en),
        .stage_wr_page(stage1_wr_page),
        .stage_wr_index(stage1_wr_index),
        .stage_wr_tag(stage1_wr_tag),
        .stage_wr_data(stage1_wr_data),
        .stage_commit_en(stage1_commit_en),
        .stage_commit_page(stage1_commit_page),
        .stage_commit_words(stage1_commit_words),
        .busy(enc1_busy),
        .done(enc1_done),
        .current_page(enc1_current_page),
        .payload_words(payload1_words)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage0_wr_en),
        .wr_page(stage0_wr_page),
        .wr_index(stage0_wr_index),
        .wr_tag(stage0_wr_tag),
        .wr_data(stage0_wr_data),
        .commit_en(stage0_commit_en),
        .commit_page(stage0_commit_page),
        .commit_words(stage0_commit_words),
        .page_busy(stage0_page_busy),
        .frames_committed(stage0_frames_committed),
        .read_digest(stage0_read_digest)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage1_wr_en),
        .wr_page(stage1_wr_page),
        .wr_index(stage1_wr_index),
        .wr_tag(stage1_wr_tag),
        .wr_data(stage1_wr_data),
        .commit_en(stage1_commit_en),
        .commit_page(stage1_commit_page),
        .commit_words(stage1_commit_words),
        .page_busy(stage1_page_busy),
        .frames_committed(stage1_frames_committed),
        .read_digest(stage1_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src0_rd_group_d0 <= 1'b0;
            src0_rd_group_d1 <= 1'b0;
            src0_rd_group_d2 <= 1'b0;
            src1_rd_group_d0 <= 1'b0;
            src1_rd_group_d1 <= 1'b0;
            src1_rd_group_d2 <= 1'b0;
            src0_rd_data_q <= 32'd0;
            src1_rd_data_q <= 32'd0;
            status_r <= 8'd0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src0_rd_en) begin
                src0_rd_group_d0 <= src0_rd_ch[2];
            end
            src0_rd_group_d1 <= src0_rd_group_d0;
            src0_rd_group_d2 <= src0_rd_group_d1;
            src0_rd_data_q <= src0_rd_group_d2 ?
                              raw_rd_data1[31:0] :
                              raw_rd_data0[31:0];

            if (src1_rd_en) begin
                src1_rd_group_d0 <= src1_rd_ch[2];
            end
            src1_rd_group_d1 <= src1_rd_group_d0;
            src1_rd_group_d2 <= src1_rd_group_d1;
            src1_rd_data_q <= src1_rd_group_d2 ?
                              raw_rd_data3[31:0] :
                              raw_rd_data2[31:0];

            status_r <= stage0_read_digest[7:0] ^
                        stage1_read_digest[7:0] ^
                        payload0_words[7:0] ^
                        payload1_words[7:0] ^
                        stage0_frames_committed[3:0] ^
                        stage1_frames_committed[3:0] ^
                        {enc1_done, enc0_done, enc1_busy, enc0_busy,
                         enc1_current_page, enc0_current_page};
        end
    end
endmodule

module hb_stat8x2_stage_encoder_fast_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg encoder_start;
    reg encoder_started;
    reg [8:0] fill_addr;
    reg       fill_done;
    reg       src0_rd_group_d0;
    reg       src0_rd_group_d1;
    reg       src0_rd_group_d2;
    reg       src1_rd_group_d0;
    reg       src1_rd_group_d1;
    reg       src1_rd_group_d2;
    reg [31:0] src0_rd_data_q;
    reg [31:0] src1_rd_data_q;
    reg [7:0] status_r;

    wire src0_rd_en;
    wire [3:0] src0_rd_ch;
    wire [1:0] src0_rd_slot;
    wire [5:0] src0_rd_word_idx;
    wire [8:0] raw0_rd_addr = {src0_rd_ch[1:0], src0_rd_slot, src0_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;

    wire src1_rd_en;
    wire [3:0] src1_rd_ch;
    wire [1:0] src1_rd_slot;
    wire [5:0] src1_rd_word_idx;
    wire [8:0] raw1_rd_addr = {src1_rd_ch[1:0], src1_rd_slot, src1_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    wire stage0_wr_en;
    wire [1:0] stage0_wr_page;
    wire [8:0] stage0_wr_index;
    wire [3:0] stage0_wr_tag;
    wire [31:0] stage0_wr_data;
    wire stage0_commit_en;
    wire [1:0] stage0_commit_page;
    wire [8:0] stage0_commit_words;
    wire [3:0] stage0_page_busy;
    wire [15:0] stage0_frames_committed;
    wire [31:0] stage0_read_digest;
    wire enc0_busy;
    wire enc0_done;
    wire [1:0] enc0_current_page;

    wire stage1_wr_en;
    wire [1:0] stage1_wr_page;
    wire [8:0] stage1_wr_index;
    wire [3:0] stage1_wr_tag;
    wire [31:0] stage1_wr_data;
    wire stage1_commit_en;
    wire [1:0] stage1_commit_page;
    wire [8:0] stage1_commit_words;
    wire [3:0] stage1_page_busy;
    wire [15:0] stage1_frames_committed;
    wire [31:0] stage1_read_digest;
    wire enc1_busy;
    wire enc1_done;
    wire [1:0] enc1_current_page;

    assign status = status_r;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        begin
            raw_ring_pattern = {group, mode, 20'd0, addr};
        end
    endfunction

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data0)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw0_rd_addr),
        .rd_data(raw_rd_data1)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data2)
    );

    hb_stat_sdp36_rm #(.READ_MODE(1'b1)) raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw1_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat16_stage_encoder_fast #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNELS(8),
        .SRC_READ_DELAY(3)
    ) encoder0 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_rle(1'b0),
        .block_slot(2'd0),
        .stat_rle_values(128'hff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00),
        .src_rd_en(src0_rd_en),
        .src_rd_ch(src0_rd_ch),
        .src_rd_slot(src0_rd_slot),
        .src_rd_word_idx(src0_rd_word_idx),
        .src_rd_data(src0_rd_data_q),
        .stage_wr_en(stage0_wr_en),
        .stage_wr_page(stage0_wr_page),
        .stage_wr_index(stage0_wr_index),
        .stage_wr_tag(stage0_wr_tag),
        .stage_wr_data(stage0_wr_data),
        .stage_commit_en(stage0_commit_en),
        .stage_commit_page(stage0_commit_page),
        .stage_commit_words(stage0_commit_words),
        .busy(enc0_busy),
        .done(enc0_done),
        .current_page(enc0_current_page)
    );

    hb_stat16_stage_encoder_fast #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH),
        .CHANNELS(8),
        .SRC_READ_DELAY(3)
    ) encoder1 (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_rle(1'b0),
        .block_slot(2'd0),
        .stat_rle_values(128'h00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff_00_ff),
        .src_rd_en(src1_rd_en),
        .src_rd_ch(src1_rd_ch),
        .src_rd_slot(src1_rd_slot),
        .src_rd_word_idx(src1_rd_word_idx),
        .src_rd_data(src1_rd_data_q),
        .stage_wr_en(stage1_wr_en),
        .stage_wr_page(stage1_wr_page),
        .stage_wr_index(stage1_wr_index),
        .stage_wr_tag(stage1_wr_tag),
        .stage_wr_data(stage1_wr_data),
        .stage_commit_en(stage1_commit_en),
        .stage_commit_page(stage1_commit_page),
        .stage_commit_words(stage1_commit_words),
        .busy(enc1_busy),
        .done(enc1_done),
        .current_page(enc1_current_page)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage0_wr_en),
        .wr_page(stage0_wr_page),
        .wr_index(stage0_wr_index),
        .wr_tag(stage0_wr_tag),
        .wr_data(stage0_wr_data),
        .commit_en(stage0_commit_en),
        .commit_page(stage0_commit_page),
        .commit_words(stage0_commit_words),
        .page_busy(stage0_page_busy),
        .frames_committed(stage0_frames_committed),
        .read_digest(stage0_read_digest)
    );

    hb_stat16_lean_stage_buffer #(
        .STAGE_PAGES(STAGE_PAGES)
    ) lean_stage1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage1_wr_en),
        .wr_page(stage1_wr_page),
        .wr_index(stage1_wr_index),
        .wr_tag(stage1_wr_tag),
        .wr_data(stage1_wr_data),
        .commit_en(stage1_commit_en),
        .commit_page(stage1_commit_page),
        .commit_words(stage1_commit_words),
        .page_busy(stage1_page_busy),
        .frames_committed(stage1_frames_committed),
        .read_digest(stage1_read_digest)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src0_rd_group_d0 <= 1'b0;
            src0_rd_group_d1 <= 1'b0;
            src0_rd_group_d2 <= 1'b0;
            src1_rd_group_d0 <= 1'b0;
            src1_rd_group_d1 <= 1'b0;
            src1_rd_group_d2 <= 1'b0;
            src0_rd_data_q <= 32'd0;
            src1_rd_data_q <= 32'd0;
            status_r <= 8'd0;
        end else begin
            encoder_start <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end else if (!encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src0_rd_en) begin
                src0_rd_group_d0 <= src0_rd_ch[2];
            end
            src0_rd_group_d1 <= src0_rd_group_d0;
            src0_rd_group_d2 <= src0_rd_group_d1;
            src0_rd_data_q <= src0_rd_group_d2 ?
                              raw_rd_data1[31:0] :
                              raw_rd_data0[31:0];

            if (src1_rd_en) begin
                src1_rd_group_d0 <= src1_rd_ch[2];
            end
            src1_rd_group_d1 <= src1_rd_group_d0;
            src1_rd_group_d2 <= src1_rd_group_d1;
            src1_rd_data_q <= src1_rd_group_d2 ?
                              raw_rd_data3[31:0] :
                              raw_rd_data2[31:0];

            status_r <= stage0_read_digest[7:0] ^
                        stage1_read_digest[7:0] ^
                        stage0_frames_committed[7:0] ^
                        stage1_frames_committed[7:0] ^
                        {enc1_done, enc0_done, enc1_busy, enc0_busy,
                         enc1_current_page, enc0_current_page};
        end
    end
endmodule

module hb_stat16_stage_encoder_pr_top #(
    parameter integer STAGE_PAGES = 4,
    parameter integer RAW_WORDS_PER_CH = 32
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       test_mode,
    output wire [7:0] status
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg stats_start;
    reg stats_started;
    reg encoder_start;
    reg encoder_started;
    reg sm_valid;
    reg [15:0] sm_bits;
    reg [15:0] sm_gen_idx;

    wire stats_busy;
    wire stats_done;
    wire stats_block_rle;
    wire [15:0] stats_change_mask;
    wire [127:0] stats_rle_values;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire [31:0] src_rd_data;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire stage_drain_valid;
    wire [1:0] stage_drain_page;
    wire [8:0] stage_drain_index;
    wire [3:0] stage_drain_tag;
    wire [31:0] stage_drain_data;
    wire [15:0] stage_frames_drained;
    wire [31:0] stage_words_drained;

    wire enc_busy;
    wire enc_done;
    wire enc_overflow;
    wire [15:0] channels_encoded;
    wire [15:0] frames_committed;
    wire [31:0] raw_words_read;
    wire [31:0] encoded_words;
    wire [31:0] physical_writes;
    wire [31:0] page_wait_cycles;
    wire [1:0] current_page;

    reg [8:0] fill_addr;
    reg       fill_done;
    reg [1:0] src_rd_group_d;
    reg [31:0] src_rd_data_q;
    wire [8:0] raw_rd_addr = {src_rd_ch[1:0], src_rd_slot, src_rd_word_idx[4:0]};
    wire [35:0] raw_rd_data0;
    wire [35:0] raw_rd_data1;
    wire [35:0] raw_rd_data2;
    wire [35:0] raw_rd_data3;

    reg [31:0] digest;
    reg [7:0] status_r;

    assign status = status_r;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    assign src_rd_data = src_rd_data_q;

    function [31:0] raw_ring_pattern;
        input [1:0] group;
        input [8:0] addr;
        input mode;
        reg [31:0] x;
        begin
            x = {group, addr[8:7], addr[4:0], addr[6:5],
                 group ^ addr[8:7], addr[4:0], 12'ha7c};
            raw_ring_pattern = mode ? (x ^ {x[15:0], x[31:16]}) :
                                      (x ^ 32'h6d2b_79f5);
        end
    endfunction

    function [15:0] sm_pattern;
        input [15:0] idx;
        input mode;
        begin
            if (mode) begin
                sm_pattern = 16'h33cc;
            end else begin
                sm_pattern = 16'h33cc ^ {idx[7:0], idx[7:0]} ^ 16'h0081;
            end
        end
    endfunction

    hb_sm16_block_stats_decider #(
        .BLOCK_SAMPLES(RAW_WORDS_PER_CH * 32)
    ) stats (
        .clk(clk_125m),
        .reset(reset),
        .start(stats_start),
        .sm_valid(sm_valid),
        .sm_bits(sm_bits),
        .busy(stats_busy),
        .done(stats_done),
        .block_rle(stats_block_rle),
        .change_mask(stats_change_mask),
        .rle_values(stats_rle_values)
    );

    la_board_sdp36 raw_ring0 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h0, raw_ring_pattern(2'd0, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data0)
    );

    la_board_sdp36 raw_ring1 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h1, raw_ring_pattern(2'd1, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data1)
    );

    la_board_sdp36 raw_ring2 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h2, raw_ring_pattern(2'd2, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data2)
    );

    la_board_sdp36 raw_ring3 (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'h3, raw_ring_pattern(2'd3, fill_addr, test_mode)}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data3)
    );

    hb_stat16_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH)
    ) encoder (
        .clk(clk_125m),
        .reset(reset),
        .start(encoder_start),
        .block_rle(stats_block_rle),
        .block_slot(2'd0),
        .stat_rle_values(stats_rle_values),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data),
        .stage_page_busy(stage_page_busy),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .busy(enc_busy),
        .done(enc_done),
        .overflow(enc_overflow),
        .channels_encoded(channels_encoded),
        .frames_committed(frames_committed),
        .raw_words_read(raw_words_read),
        .encoded_words(encoded_words),
        .physical_writes(physical_writes),
        .page_wait_cycles(page_wait_cycles),
        .current_page(current_page)
    );

    hb_mix32_stage_sdpb_pages #(
        .STAGE_PAGES(STAGE_PAGES)
    ) stage_buffer (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .drain_valid(stage_drain_valid),
        .drain_page(stage_drain_page),
        .drain_index(stage_drain_index),
        .drain_tag(stage_drain_tag),
        .drain_data(stage_drain_data),
        .frames_drained(stage_frames_drained),
        .words_drained(stage_words_drained)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            stats_start <= 1'b0;
            stats_started <= 1'b0;
            encoder_start <= 1'b0;
            encoder_started <= 1'b0;
            sm_valid <= 1'b0;
            sm_bits <= 16'd0;
            sm_gen_idx <= 16'd0;
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src_rd_group_d <= 2'd0;
            src_rd_data_q <= 32'd0;
            digest <= 32'd0;
            status_r <= 8'd0;
        end else begin
            stats_start <= 1'b0;
            encoder_start <= 1'b0;
            sm_valid <= 1'b0;

            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end

            if (fill_done && !stats_started) begin
                stats_start <= 1'b1;
                stats_started <= 1'b1;
                sm_gen_idx <= 16'd0;
            end else if (stats_busy) begin
                sm_valid <= 1'b1;
                sm_bits <= sm_pattern(sm_gen_idx, test_mode);
                sm_gen_idx <= sm_gen_idx + 16'd1;
            end

            if (stats_done && !encoder_started) begin
                encoder_start <= 1'b1;
                encoder_started <= 1'b1;
            end

            if (src_rd_en) begin
                src_rd_group_d <= src_rd_ch[3:2];
            end

            src_rd_data_q <=
                (src_rd_group_d == 2'd0) ? raw_rd_data0[31:0] :
                (src_rd_group_d == 2'd1) ? raw_rd_data1[31:0] :
                (src_rd_group_d == 2'd2) ? raw_rd_data2[31:0] :
                                           raw_rd_data3[31:0];

            if (stage_drain_valid) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          stage_drain_data ^
                          {stage_drain_tag, stage_drain_page,
                           stage_drain_index[8:0], 17'd0};
            end

            status_r <= digest[7:0] ^ digest[15:8] ^
                        raw_words_read[7:0] ^ encoded_words[7:0] ^
                        stats_change_mask[7:0] ^
                        {enc_overflow, enc_done, enc_busy,
                         current_page, stage_page_busy[2:0]};
        end
    end
endmodule

`timescale 1ns/1ps

/*
 * Timing-oriented 32-bit streaming RAW/RLE encoder pressure core.
 *
 * The output side deliberately uses two fixed token slots instead of a dynamic
 * FIFO: out_token plus one pending token. Random RAW can sustain one input word
 * per clock while run/raw transitions expose real stalls.
 */
module hb_mix32_encoder_core #(
    parameter integer STAGE_PAGES = 4,
    parameter integer FRAME_INPUT_WORDS = 96,
    parameter integer RUN_MAX = 4092
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        in_valid,
    output wire        in_ready,
    input  wire [31:0] in_data,
    input  wire [3:0]  in_ch,
    input  wire        in_last,

    input  wire [3:0]  stage_page_busy,
    output reg         stage_wr_en,
    output reg  [1:0]  stage_wr_page,
    output reg  [8:0]  stage_wr_index,
    output reg  [3:0]  stage_wr_tag,
    output reg  [31:0] stage_wr_data,
    output reg         stage_commit_en,
    output reg  [1:0]  stage_commit_page,
    output reg  [8:0]  stage_commit_words,

    output reg         done,
    output reg         overflow,
    output reg  [31:0] input_words,
    output reg  [31:0] payload_words,
    output reg  [31:0] stage_words,
    output reg  [15:0] frames_committed,
    output reg  [2:0]  max_queue_level,
    output reg  [1:0]  current_page
);
    localparam integer PAGE_WORDS = 512 / STAGE_PAGES;
    localparam [8:0] PAGE_WORDS_9 = PAGE_WORDS;
    localparam integer HEADER_WORDS = 4;
    localparam integer PAGE_GUARD = 8;

    localparam [2:0] ST_INIT   = 3'd0;
    localparam [2:0] ST_RUN    = 3'd1;
    localparam [2:0] ST_FLUSH  = 3'd2;
    localparam [2:0] ST_DRAIN  = 3'd3;
    localparam [2:0] ST_PATCH  = 3'd4;
    localparam [2:0] ST_COMMIT = 3'd5;
    localparam [2:0] ST_DONE   = 3'd6;

    localparam [3:0] TAG_HEADER = 4'hf;
    localparam [3:0] TAG_RAW    = 4'h1;
    localparam [3:0] TAG_RLE    = 4'h2;

    reg [2:0] state;
    reg [2:0] init_idx;
    reg [2:0] patch_idx;
    reg [8:0] page_word_count;
    reg [15:0] frame_seq;
    reg [15:0] frame_input_count;
    reg finish_after_commit;

    reg        s_valid;
    reg [31:0] s_data;
    reg [3:0]  s_ch;
    reg        s_last;

    reg        run_active;
    reg [7:0]  run_value;
    reg [15:0] run_len;
    reg [3:0]  run_ch;

    reg        out_valid;
    reg [3:0]  out_tag;
    reg [31:0] out_data;
    reg        pend_valid;
    reg [3:0]  pend_tag;
    reg [31:0] pend_data;

    reg        emit0_valid;
    reg [3:0]  emit0_tag;
    reg [31:0] emit0_data;
    reg        emit1_valid;
    reg [3:0]  emit1_tag;
    reg [31:0] emit1_data;

    reg        out_valid_next;
    reg [3:0]  out_tag_next;
    reg [31:0] out_data_next;
    reg        pend_valid_next;
    reg [3:0]  pend_tag_next;
    reg [31:0] pend_data_next;
    reg [1:0]  token_level_next;

    reg        tok0_valid;
    reg [3:0]  tok0_tag;
    reg [31:0] tok0_data;
    reg        tok1_valid;
    reg [3:0]  tok1_tag;
    reg [31:0] tok1_data;
    reg        flush_token_enq;

    wire [7:0] b0 = s_data[7:0];
    wire [7:0] b1 = s_data[15:8];
    wire [7:0] b2 = s_data[23:16];
    wire [7:0] b3 = s_data[31:24];
    wire word_same = (b0 == b1) && (b0 == b2) && (b0 == b3);
    wire [1:0] slots_after_write =
        write_payload ? (pend_valid ? 2'd1 : 2'd2) :
        (!out_valid ? 2'd2 : (!pend_valid ? 2'd1 : 2'd0));
    wire [1:0] emit_count = {1'b0, emit0_valid} + {1'b0, emit1_valid};
    wire emit_will_consume =
        (emit_count == 2'd0) ||
        ((emit_count == 2'd1) && (slots_after_write >= 2'd1)) ||
        ((emit_count == 2'd2) && (slots_after_write >= 2'd2));
    wire process = (state == ST_RUN) && s_valid && emit_will_consume;
    wire process_will_finalize =
        process && (s_last || (frame_input_count == (FRAME_INPUT_WORDS - 1)));
    wire write_payload = ((state == ST_RUN) || (state == ST_FLUSH) ||
                          (state == ST_DRAIN)) &&
                         out_valid && (page_word_count < PAGE_WORDS_9);
    wire have_two_token_slots = !pend_valid && (!out_valid || write_payload);
    wire accept = in_valid && in_ready;
    wire [1:0] next_page =
        (STAGE_PAGES == 2) ? {1'b0, ~current_page[0]} : (current_page + 2'd1);

    assign in_ready = (state == ST_RUN) && !done && !overflow &&
                      have_two_token_slots && emit_will_consume &&
                      !process_will_finalize &&
                      (page_word_count < (PAGE_WORDS - PAGE_GUARD));

    function [31:0] make_rle_token;
        input [7:0] value;
        input [15:0] length;
        input [3:0] ch;
        begin
            make_rle_token = {value, length, ch, 4'h0};
        end
    endfunction

    function [31:0] make_header;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: make_header = 32'h4d58_3332;
                3'd1: make_header = {16'd0, 7'd0, page_word_count};
                3'd2: make_header = {frame_seq, frame_input_count};
                default: make_header = {14'd0, frames_committed, current_page};
            endcase
        end
    endfunction

    task append_token;
        input [3:0] tag;
        input [31:0] data;
        begin
            if (!out_valid_next) begin
                out_valid_next = 1'b1;
                out_tag_next = tag;
                out_data_next = data;
            end else if (!pend_valid_next) begin
                pend_valid_next = 1'b1;
                pend_tag_next = tag;
                pend_data_next = data;
            end
        end
    endtask

    always @* begin
        tok0_valid = 1'b0;
        tok0_tag = 4'd0;
        tok0_data = 32'd0;
        tok1_valid = 1'b0;
        tok1_tag = 4'd0;
        tok1_data = 32'd0;

        if (state == ST_RUN && process) begin
            if (word_same) begin
                if (run_active && (run_value == b0) && (run_ch == s_ch)) begin
                    if (run_len >= (RUN_MAX - 4)) begin
                        tok0_valid = 1'b1;
                        tok0_tag = TAG_RLE;
                        tok0_data = make_rle_token(run_value, run_len, run_ch);
                    end
                end else if (run_active) begin
                    tok0_valid = 1'b1;
                    tok0_tag = TAG_RLE;
                    tok0_data = make_rle_token(run_value, run_len, run_ch);
                end
            end else begin
                if (run_active) begin
                    tok0_valid = 1'b1;
                    tok0_tag = TAG_RLE;
                    tok0_data = make_rle_token(run_value, run_len, run_ch);
                    tok1_valid = 1'b1;
                    tok1_tag = TAG_RAW;
                    tok1_data = s_data;
                end else begin
                    tok0_valid = 1'b1;
                    tok0_tag = TAG_RAW;
                    tok0_data = s_data;
                end
            end
        end else if (state == ST_FLUSH && run_active && emit_will_consume) begin
            tok0_valid = 1'b1;
            tok0_tag = TAG_RLE;
            tok0_data = make_rle_token(run_value, run_len, run_ch);
        end
    end

    always @* begin
        out_valid_next = out_valid;
        out_tag_next = out_tag;
        out_data_next = out_data;
        pend_valid_next = pend_valid;
        pend_tag_next = pend_tag;
        pend_data_next = pend_data;
        flush_token_enq = 1'b0;

        if (write_payload) begin
            if (pend_valid) begin
                out_valid_next = 1'b1;
                out_tag_next = pend_tag;
                out_data_next = pend_data;
                pend_valid_next = 1'b0;
                pend_tag_next = 4'd0;
                pend_data_next = 32'd0;
            end else begin
                out_valid_next = 1'b0;
                out_tag_next = 4'd0;
                out_data_next = 32'd0;
            end
        end

        if (emit_will_consume && emit0_valid) begin
            append_token(emit0_tag, emit0_data);
            if (emit1_valid) begin
                append_token(emit1_tag, emit1_data);
            end
        end

        token_level_next = {1'b0, out_valid_next} + {1'b0, pend_valid_next};
        if (state == ST_FLUSH && tok0_valid) begin
            flush_token_enq = 1'b1;
        end
    end

    always @* begin
        stage_wr_en = 1'b0;
        stage_wr_page = current_page;
        stage_wr_index = page_word_count;
        stage_wr_tag = 4'd0;
        stage_wr_data = 32'd0;
        stage_commit_en = 1'b0;
        stage_commit_page = current_page;
        stage_commit_words = page_word_count;

        if (state == ST_INIT) begin
            stage_wr_en = 1'b1;
            stage_wr_index = {6'd0, init_idx};
            stage_wr_tag = TAG_HEADER;
            stage_wr_data = 32'd0;
        end else if (write_payload) begin
            stage_wr_en = 1'b1;
            stage_wr_index = page_word_count;
            stage_wr_tag = out_tag;
            stage_wr_data = out_data;
        end else if (state == ST_PATCH) begin
            stage_wr_en = 1'b1;
            stage_wr_index = {6'd0, patch_idx};
            stage_wr_tag = TAG_HEADER;
            stage_wr_data = make_header(patch_idx);
        end else if (state == ST_COMMIT) begin
            stage_commit_en = 1'b1;
            stage_commit_page = current_page;
            stage_commit_words = page_word_count;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_INIT;
            init_idx <= 3'd0;
            patch_idx <= 3'd0;
            page_word_count <= 9'd0;
            frame_seq <= 16'd0;
            frame_input_count <= 16'd0;
            finish_after_commit <= 1'b0;
            s_valid <= 1'b0;
            s_data <= 32'd0;
            s_ch <= 4'd0;
            s_last <= 1'b0;
            run_active <= 1'b0;
            run_value <= 8'd0;
            run_len <= 16'd0;
            run_ch <= 4'd0;
            out_valid <= 1'b0;
            out_tag <= 4'd0;
            out_data <= 32'd0;
            pend_valid <= 1'b0;
            pend_tag <= 4'd0;
            pend_data <= 32'd0;
            emit0_valid <= 1'b0;
            emit0_tag <= 4'd0;
            emit0_data <= 32'd0;
            emit1_valid <= 1'b0;
            emit1_tag <= 4'd0;
            emit1_data <= 32'd0;
            done <= 1'b0;
            overflow <= 1'b0;
            input_words <= 32'd0;
            payload_words <= 32'd0;
            stage_words <= 32'd0;
            frames_committed <= 16'd0;
            max_queue_level <= 3'd0;
            current_page <= 2'd0;
        end else begin
            out_valid <= out_valid_next;
            out_tag <= out_tag_next;
            out_data <= out_data_next;
            pend_valid <= pend_valid_next;
            pend_tag <= pend_tag_next;
            pend_data <= pend_data_next;
            if (emit_will_consume) begin
                emit0_valid <= tok0_valid;
                emit0_tag <= tok0_tag;
                emit0_data <= tok0_data;
                emit1_valid <= tok1_valid;
                emit1_tag <= tok1_tag;
                emit1_data <= tok1_data;
            end
            if ({1'b0, token_level_next} > max_queue_level) begin
                max_queue_level <= {1'b0, token_level_next};
            end
            if (stage_wr_en) begin
                stage_words <= stage_words + 32'd1;
            end
            if (write_payload) begin
                page_word_count <= page_word_count + 9'd1;
                payload_words <= payload_words + 32'd1;
            end

            case (state)
                ST_INIT: begin
                    if (stage_page_busy[current_page]) begin
                        overflow <= 1'b1;
                    end
                    page_word_count <= page_word_count + 9'd1;
                    if (init_idx == (HEADER_WORDS - 1)) begin
                        init_idx <= 3'd0;
                        state <= ST_RUN;
                    end else begin
                        init_idx <= init_idx + 3'd1;
                    end
                end

                ST_RUN: begin
                    if (process) begin
                        input_words <= input_words + 32'd1;
                        frame_input_count <= frame_input_count + 16'd1;
                        if (s_last || (frame_input_count == (FRAME_INPUT_WORDS - 1))) begin
                            finish_after_commit <= s_last;
                            state <= ST_FLUSH;
                        end
                        if (word_same) begin
                            if (run_active && (run_value == b0) && (run_ch == s_ch)) begin
                                if (run_len >= (RUN_MAX - 4)) begin
                                    run_len <= 16'd4;
                                end else begin
                                    run_len <= run_len + 16'd4;
                                end
                            end else begin
                                run_active <= 1'b1;
                                run_value <= b0;
                                run_len <= 16'd4;
                                run_ch <= s_ch;
                            end
                        end else begin
                            run_active <= 1'b0;
                            run_len <= 16'd0;
                        end
                    end
                    if (accept) begin
                        s_valid <= 1'b1;
                        s_data <= in_data;
                        s_ch <= in_ch;
                        s_last <= in_last;
                    end else if (process) begin
                        s_valid <= 1'b0;
                    end
                    if (page_word_count >= (PAGE_WORDS - 1)) begin
                        overflow <= 1'b1;
                    end
                end

                ST_FLUSH: begin
                    s_valid <= 1'b0;
                    if (!run_active) begin
                        state <= ST_DRAIN;
                    end else if (flush_token_enq) begin
                        run_active <= 1'b0;
                        run_len <= 16'd0;
                        state <= ST_DRAIN;
                    end
                end

                ST_DRAIN: begin
                    if (token_level_next == 2'd0) begin
                        state <= ST_PATCH;
                    end
                end

                ST_PATCH: begin
                    if (patch_idx == (HEADER_WORDS - 1)) begin
                        patch_idx <= 3'd0;
                        state <= ST_COMMIT;
                    end else begin
                        patch_idx <= patch_idx + 3'd1;
                    end
                end

                ST_COMMIT: begin
                    frames_committed <= frames_committed + 16'd1;
                    frame_seq <= frame_seq + 16'd1;
                    frame_input_count <= 16'd0;
                    page_word_count <= 9'd0;
                    finish_after_commit <= 1'b0;
                    if (finish_after_commit) begin
                        done <= 1'b1;
                        state <= ST_DONE;
                    end else begin
                        if (stage_page_busy[next_page]) begin
                            overflow <= 1'b1;
                        end
                        current_page <= next_page;
                        state <= ST_INIT;
                    end
                end

                default: begin
                    state <= ST_DONE;
                end
            endcase
        end
    end
endmodule

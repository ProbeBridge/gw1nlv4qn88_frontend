`timescale 1ns / 1ps

// Four-channel E3 encoder optimized for one complete 32-bit ring word per
// clock. RAW forwards one word per response. RLE detects all four byte
// boundaries in parallel and packs completed run tokens into a block-RAM
// entry queue, allowing one 32-bit token pair to reach the frame FIFO every
// clock without a three-write-port register array.
module pb_lv9_c4_block_encoder_fast_20260731 #(
    parameter integer TRIGGER_TAG_ENABLE = 1,
    parameter integer RLE_MAX_RUNS = 63,
    parameter integer KEEP_RUNTIME_CHECKS = 1,
    parameter integer DIRECT_RUN_STATS = 0
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         clear,

    input  wire         job_valid,
    output wire         job_ready,
    input  wire [2:0]   job_slot,
    input  wire [1:0]   job_group,
    input  wire [15:0]  job_block_id,
    input  wire [3:0]   job_channel_mask,
    input  wire         job_trigger,
    input  wire         job_source_synthetic,
    output reg          job_done,
    output reg  [2:0]   job_done_slot,
    output reg  [1:0]   job_done_group,
    output reg  [15:0]  job_done_block_id,

    input  wire [35:0]  ring_rd_data,
    input  wire         ring_rd_valid,
    input  wire [2:0]   ring_rd_within_changes,
    output reg          ring_rd_en,
    output wire [9:0]   ring_rd_addr,
    input  wire [23:0]  ring_stat_rd_data,
    input  wire         ring_stat_rd_valid,
    input  wire         ring_stat_rd_ready,
    output wire         ring_stat_rd_en,

    input  wire [11:0]  frame_free_words,
    input  wire         frame_ready,
    output reg          frame_valid,
    output reg  [31:0]  frame_data,

    output wire         busy,
    output reg          capacity_stop,
    output wire         error,
    output reg  [31:0]  frame_word_count,
    output reg  [15:0]  frame_count,
    output reg  [15:0]  raw_channel_count,
    output reg  [15:0]  rle_channel_count
);
    localparam [4:0] ST_IDLE          = 5'd0;
    localparam [4:0] ST_META          = 5'd1;
    localparam [4:0] ST_META_DECODE   = 5'd2;
    localparam [4:0] ST_META_CLASSIFY = 5'd3;
    localparam [4:0] ST_META_PAIR_SUM = 5'd4;
    localparam [4:0] ST_META_TOTAL    = 5'd5;
    localparam [4:0] ST_META_ADMIT    = 5'd6;
    localparam [4:0] ST_HDR0          = 5'd7;
    localparam [4:0] ST_HDR1          = 5'd8;
    localparam [4:0] ST_HDR2          = 5'd9;
    localparam [4:0] ST_CH_SELECT     = 5'd10;
    localparam [4:0] ST_RAW           = 5'd11;
    localparam [4:0] ST_RLE           = 5'd12;
    localparam [4:0] ST_RLE_DRAIN     = 5'd13;
    localparam [4:0] ST_RLE_CHECK     = 5'd14;
    localparam [4:0] ST_FRAME_DRAIN   = 5'd15;
    localparam [4:0] ST_FRAME_CHECK   = 5'd16;

    function [2:0] popcount5;
        input [4:0] value;
        reg [1:0] count01;
        reg [1:0] count23;
        reg [2:0] count03;
        begin
            count01 = {1'b0, value[0]} + {1'b0, value[1]};
            count23 = {1'b0, value[2]} + {1'b0, value[3]};
            count03 = {1'b0, count01} + {1'b0, count23};
            popcount5 = count03 + {2'd0, value[4]};
        end
    endfunction

    function [79:0] compact_tokens;
        input [4:0] mask;
        input [79:0] tokens;
        integer source_index;
        reg [2:0] destination_index;
        reg [79:0] compacted;
        begin
            compacted = 80'd0;
            destination_index = 3'd0;
            for (source_index = 0; source_index < 5;
                 source_index = source_index + 1) begin
                if (mask[source_index]) begin
                    case (destination_index)
                        3'd0: compacted[15:0] =
                            tokens[source_index*16 +: 16];
                        3'd1: compacted[31:16] =
                            tokens[source_index*16 +: 16];
                        3'd2: compacted[47:32] =
                            tokens[source_index*16 +: 16];
                        3'd3: compacted[63:48] =
                            tokens[source_index*16 +: 16];
                        default: compacted[79:64] =
                            tokens[source_index*16 +: 16];
                    endcase
                    destination_index = destination_index + 3'd1;
                end
            end
            compact_tokens = compacted;
        end
    endfunction

    function [5:0] decode_run_minus1;
        input [35:0] word30;
        input [35:0] word31;
        reg tail_change0;
        reg tail_change1;
        reg tail_change2;
        reg tail_change3;
        reg [1:0] tail_pair01;
        reg [1:0] tail_pair23;
        reg [2:0] tail_changes;
        reg [3:0] low_nibble;
        begin
            tail_change0 = word30[31:24] != word31[7:0];
            tail_change1 = word31[7:0] != word31[15:8];
            tail_change2 = word31[15:8] != word31[23:16];
            tail_change3 = word31[23:16] != word31[31:24];
            tail_pair01 = {1'b0, tail_change0} +
                          {1'b0, tail_change1};
            tail_pair23 = {1'b0, tail_change2} +
                          {1'b0, tail_change3};
            tail_changes = {1'b0, tail_pair01} +
                           {1'b0, tail_pair23};
            low_nibble = word30[35:32] + tail_changes;
            decode_run_minus1 = word31[34] ? 6'h3f :
                                {word31[33:32], low_nibble};
        end
    endfunction

    function choose_rle;
        input [5:0] run_minus1;
        begin
            choose_rle =
                run_minus1 != 6'h3f &&
                ({1'b0, run_minus1} + 7'd1) <= RLE_MAX_RUNS;
        end
    endfunction

    function [15:0] last_token;
        input [2:0] count;
        input [95:0] tokens;
        begin
            case (count)
                3'd1: last_token = tokens[15:0];
                3'd2: last_token = tokens[31:16];
                3'd3: last_token = tokens[47:32];
                3'd4: last_token = tokens[63:48];
                3'd5: last_token = tokens[79:64];
                default: last_token = tokens[95:80];
            endcase
        end
    endfunction

    (* syn_preserve = 1 *) reg payload_error_q;
    (* syn_preserve = 1 *) reg rle_error_q;
    (* syn_preserve = 1 *) reg frame_error_q;
    (* syn_preserve = 1 *) reg state_error_q;
    reg [4:0] state;
    (* syn_preserve = 1 *) reg capacity_clear_q;
    (* syn_preserve = 1 *) reg [2:0] active_slot_q;
    (* syn_preserve = 1 *) reg [1:0] active_group_q;
    (* syn_preserve = 1 *) reg [15:0] active_block_id_q;
    (* syn_preserve = 1 *) reg [3:0] active_ch_mask_q;
    (* syn_preserve = 1 *) reg active_trigger_q;
    (* syn_preserve = 1 *) reg active_source_q;

    reg [35:0] meta_word30_q;
    reg [35:0] meta_word31_q;
    reg        meta_pair_valid_q;
    reg [1:0]  meta_pair_channel_q;
    reg [5:0]  meta_decode_value_q;
    reg        meta_decode_valid_q;
    reg [1:0]  meta_decode_channel_q;
    reg [3:0] meta_issue_count_q;
    reg [3:0] meta_response_count_q;

    reg [5:0] decoded0_q;
    reg [5:0] decoded1_q;
    reg [5:0] decoded2_q;
    reg [5:0] decoded3_q;
    reg [3:0] rle_mask_q;
    reg [7:0] size0_q;
    reg [7:0] size1_q;
    reg [7:0] size2_q;
    reg [7:0] size3_q;
    reg [5:0] words0_q;
    reg [5:0] words1_q;
    reg [5:0] words2_q;
    reg [5:0] words3_q;
    reg [8:0] payload_bytes01_q;
    reg [8:0] payload_bytes23_q;
    reg [6:0] frame_words01_q;
    reg [6:0] frame_words23_q;
    reg [9:0] payload_bytes_q;
    reg [7:0] frame_words_q;
    reg [7:0] frame_words_issued_q;

    reg [1:0] payload_channel_q;
    reg [5:0] read_issue_count_q;
    reg [5:0] read_response_count_q;
    reg [1:0] ring_rd_channel_q;
    reg [4:0] ring_rd_word_q;
    (* syn_preserve = 1 *) reg channel_start_q;

    reg rle_started_q;
    reg [7:0] rle_value_q;
    reg [7:0] rle_length_q;
    reg [6:0] rle_token_count_q;
    reg rle_half_valid_q;
    reg [15:0] rle_half_token_q;

    reg ring_response_valid_q;
    reg ring_response_rle_q;
    reg [35:0] ring_response_data_q;
    reg [2:0] ring_response_within_changes_q;
    reg scan_pipe_valid_q;
    reg scan_pipe_final_q;
    reg [4:0] scan_pipe_mask_q;
    reg [79:0] scan_pipe_tokens_q;
    reg [2:0] scan_pipe_token_count_q;
    reg compact_pipe_valid_q;
    reg compact_pipe_final_q;
    reg [79:0] compact_pipe_tokens_q;
    reg [2:0] compact_pipe_token_count_q;
    reg payload_enqueue_valid_q;
    reg [1:0] payload_enqueue_count_q;
    reg [95:0] payload_enqueue_data_q;

    assign job_ready = state == ST_IDLE;
    assign busy = state != ST_IDLE;
    assign error = (KEEP_RUNTIME_CHECKS != 0) ?
                   (payload_error_q || rle_error_q ||
                    frame_error_q || state_error_q) : 1'b0;
    assign ring_rd_addr = {
        active_slot_q, ring_rd_channel_q, ring_rd_word_q
    };
    wire emit_can_load = !frame_valid || frame_ready;
    wire [3:0] meta_request_count =
        (DIRECT_RUN_STATS != 0) ? 4'd1 : 4'd8;
    wire meta_response_valid =
        (DIRECT_RUN_STATS != 0) ?
            ring_stat_rd_valid : ring_rd_valid;
    assign ring_stat_rd_en =
        (DIRECT_RUN_STATS != 0) && state == ST_META &&
        meta_issue_count_q == 4'd0;

    wire calc_rle0 = active_ch_mask_q[0] && choose_rle(decoded0_q);
    wire calc_rle1 = active_ch_mask_q[1] && choose_rle(decoded1_q);
    wire calc_rle2 = active_ch_mask_q[2] && choose_rle(decoded2_q);
    wire calc_rle3 = active_ch_mask_q[3] && choose_rle(decoded3_q);
    wire [7:0] calc_size0 = !active_ch_mask_q[0] ? 8'd0 :
        (calc_rle0 ? (({2'd0, decoded0_q} + 8'd1) << 1) : 8'd128);
    wire [7:0] calc_size1 = !active_ch_mask_q[1] ? 8'd0 :
        (calc_rle1 ? (({2'd0, decoded1_q} + 8'd1) << 1) : 8'd128);
    wire [7:0] calc_size2 = !active_ch_mask_q[2] ? 8'd0 :
        (calc_rle2 ? (({2'd0, decoded2_q} + 8'd1) << 1) : 8'd128);
    wire [7:0] calc_size3 = !active_ch_mask_q[3] ? 8'd0 :
        (calc_rle3 ? (({2'd0, decoded3_q} + 8'd1) << 1) : 8'd128);
    wire [5:0] calc_words0 = !active_ch_mask_q[0] ? 6'd0 :
        (calc_rle0 ? ({1'b0, decoded0_q[5:1]} + 6'd1) : 6'd32);
    wire [5:0] calc_words1 = !active_ch_mask_q[1] ? 6'd0 :
        (calc_rle1 ? ({1'b0, decoded1_q[5:1]} + 6'd1) : 6'd32);
    wire [5:0] calc_words2 = !active_ch_mask_q[2] ? 6'd0 :
        (calc_rle2 ? ({1'b0, decoded2_q[5:1]} + 6'd1) : 6'd32);
    wire [5:0] calc_words3 = !active_ch_mask_q[3] ? 6'd0 :
        (calc_rle3 ? ({1'b0, decoded3_q[5:1]} + 6'd1) : 6'd32);

    wire payload_enabled =
        (payload_channel_q == 2'd0) ? active_ch_mask_q[0] :
        (payload_channel_q == 2'd1) ? active_ch_mask_q[1] :
        (payload_channel_q == 2'd2) ? active_ch_mask_q[2] :
                                      active_ch_mask_q[3];
    wire payload_rle =
        (payload_channel_q == 2'd0) ? rle_mask_q[0] :
        (payload_channel_q == 2'd1) ? rle_mask_q[1] :
        (payload_channel_q == 2'd2) ? rle_mask_q[2] :
                                      rle_mask_q[3];
    wire next_payload_enabled =
        (payload_channel_q == 2'd0) ? active_ch_mask_q[1] :
        (payload_channel_q == 2'd1) ? active_ch_mask_q[2] :
        (payload_channel_q == 2'd2) ? active_ch_mask_q[3] : 1'b0;
    wire next_payload_rle =
        (payload_channel_q == 2'd0) ? rle_mask_q[1] :
        (payload_channel_q == 2'd1) ? rle_mask_q[2] :
        (payload_channel_q == 2'd2) ? rle_mask_q[3] : 1'b0;
    wire [5:0] payload_meta =
        (payload_channel_q == 2'd0) ? decoded0_q :
        (payload_channel_q == 2'd1) ? decoded1_q :
        (payload_channel_q == 2'd2) ? decoded2_q : decoded3_q;

    wire [7:0] scan_b0 = ring_response_data_q[7:0];
    wire [7:0] scan_b1 = ring_response_data_q[15:8];
    wire [7:0] scan_b2 = ring_response_data_q[23:16];
    wire [7:0] scan_b3 = ring_response_data_q[31:24];
    wire scan_d0 = rle_started_q && scan_b0 != rle_value_q;
    wire scan_d1 = ring_response_within_changes_q[0];
    wire scan_d2 = ring_response_within_changes_q[1];
    wire scan_d3 = ring_response_within_changes_q[2];
    wire scan_final = read_response_count_q == 6'd31;
    wire [4:0] scan_mask = {
        scan_final, scan_d3, scan_d2, scan_d1, scan_d0
    };
    wire [7:0] scan_len0 = rle_length_q - 8'd1;
    wire [7:0] scan_len1 =
        (rle_started_q && !scan_d0) ? rle_length_q : 8'd0;
    wire [7:0] scan_len2 = scan_d1 ? 8'd0 :
        ((rle_started_q && !scan_d0) ?
            (rle_length_q + 8'd1) : 8'd1);
    wire [7:0] scan_len3 = scan_d2 ? 8'd0 :
        (scan_d1 ? 8'd1 :
            ((rle_started_q && !scan_d0) ?
                (rle_length_q + 8'd2) : 8'd2));
    wire [7:0] scan_len4 = scan_d3 ? 8'd0 :
        (scan_d2 ? 8'd1 :
            (scan_d1 ? 8'd2 :
                ((rle_started_q && !scan_d0) ?
                    (rle_length_q + 8'd3) : 8'd3)));
    wire [7:0] scan_length_next = scan_d3 ? 8'd1 :
        (scan_d2 ? 8'd2 :
            (scan_d1 ? 8'd3 :
                ((scan_d0 || !rle_started_q) ? 8'd4 :
                    (rle_length_q + 8'd4))));
    wire [79:0] scan_tokens = {
        {scan_b3, scan_len4}, {scan_b2, scan_len3},
        {scan_b1, scan_len2}, {scan_b0, scan_len1},
        {rle_value_q, scan_len0}
    };
    wire [2:0] scan_token_count = popcount5(scan_mask);
    wire [79:0] compact_tokens_calc =
        compact_tokens(scan_pipe_mask_q, scan_pipe_tokens_q);
    wire [95:0] pack_merged = rle_half_valid_q ?
        {compact_pipe_tokens_q, rle_half_token_q} :
        {16'd0, compact_pipe_tokens_q};
    wire [2:0] pack_merged_count =
        compact_pipe_token_count_q + {2'd0, rle_half_valid_q};
    wire [2:0] pack_enqueue_words =
        {1'b0, pack_merged_count[2:1]} +
        {2'd0, compact_pipe_final_q && pack_merged_count[0]};
    wire pack_next_half_valid =
        !compact_pipe_final_q && pack_merged_count[0];
    wire [15:0] pack_next_half_token =
        last_token(pack_merged_count, pack_merged);

    wire raw_response_event =
        ring_response_valid_q && !ring_response_rle_q;
    wire rle_response_event =
        ring_response_valid_q && ring_response_rle_q;
    wire payload_queue_enqueue_ready;
    wire payload_queue_out_valid;
    wire [31:0] payload_queue_out_data;
    // The frame FIFO's ready is already registered in this clock domain.
    // Using it directly avoids feeding the encoder's output-hold state back
    // through the payload queue's prefetch and occupancy control.
    wire payload_queue_out_ready = frame_ready;
    wire [6:0] payload_queue_word_level;
    wire [5:0] payload_queue_entry_level;
    wire payload_queue_error;
    wire payload_fifo_dequeue =
        payload_queue_out_valid && payload_queue_out_ready;
    wire payload_pipeline_busy =
        ring_response_valid_q || scan_pipe_valid_q ||
        compact_pipe_valid_q ||
        payload_enqueue_valid_q;

    pb_lv9_payload_entry_fifo_20260731 u_payload_queue (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .enqueue_valid(payload_enqueue_valid_q),
        .enqueue_count(payload_enqueue_count_q),
        .enqueue_words(payload_enqueue_data_q),
        .enqueue_ready(payload_queue_enqueue_ready),
        .out_valid(payload_queue_out_valid),
        .out_data(payload_queue_out_data),
        .out_ready(payload_queue_out_ready),
        .word_level(payload_queue_word_level),
        .entry_level(payload_queue_entry_level),
        .error(payload_queue_error)
    );

    always @(posedge clk or posedge reset) begin
        if (reset)
            capacity_clear_q <= 1'b0;
        else
            capacity_clear_q <= clear;
    end

    // Keep the sticky status paths independent of the main state/data block.
    // This prevents the status muxes from being shared into state and request
    // next-value logic by synthesis.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            payload_error_q <= 1'b0;
        end else if (clear) begin
            payload_error_q <= 1'b0;
        end else if (KEEP_RUNTIME_CHECKS != 0 &&
                     (payload_queue_error ||
                      (payload_enqueue_valid_q &&
                       !payload_queue_enqueue_ready))) begin
            payload_error_q <= 1'b1;
`ifdef SIM
            $display("ERROR fast C4 encoder: payload FIFO overflow queue_error=%0d enqueue_valid=%0d enqueue_ready=%0d entries=%0d words=%0d",
                     payload_queue_error,
                     payload_enqueue_valid_q,
                     payload_queue_enqueue_ready,
                     payload_queue_entry_level,
                     payload_queue_word_level);
            $stop;
`endif
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_error_q <= 1'b0;
        end else if (clear) begin
            rle_error_q <= 1'b0;
        end else if (KEEP_RUNTIME_CHECKS != 0 &&
                     state == ST_RLE_CHECK &&
                     rle_token_count_q !=
                     ({1'b0, payload_meta} + 7'd1)) begin
            rle_error_q <= 1'b1;
`ifdef SIM
            $display("ERROR fast C4 encoder: RLE token/meta mismatch expected=%0d got=%0d",
                     payload_meta + 6'd1,
                     rle_token_count_q);
            $stop;
`endif
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            frame_error_q <= 1'b0;
        end else if (clear) begin
            frame_error_q <= 1'b0;
        end else if (KEEP_RUNTIME_CHECKS != 0 &&
                     state == ST_FRAME_CHECK &&
                     frame_words_issued_q != frame_words_q) begin
            frame_error_q <= 1'b1;
`ifdef SIM
            $display("ERROR fast C4 encoder: frame words expected=%0d got=%0d",
                     frame_words_q,
                     frame_words_issued_q);
            $stop;
`endif
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state_error_q <= 1'b0;
        end else if (clear) begin
            state_error_q <= 1'b0;
        end else if (state > ST_FRAME_CHECK) begin
            state_error_q <= 1'b1;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            capacity_stop <= 1'b0;
        end else if (capacity_clear_q) begin
            capacity_stop <= 1'b0;
        end else if (state == ST_META_ADMIT &&
                     frame_free_words < {4'd0, frame_words_q}) begin
            capacity_stop <= 1'b1;
        end
    end

    // Preserve the accepted job as an explicit cross-module register
    // boundary. These fields stay constant until the frame completes.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            active_slot_q <= 3'd0;
            active_group_q <= 2'd0;
            active_block_id_q <= 16'd0;
            active_ch_mask_q <= 4'd0;
            active_trigger_q <= 1'b0;
            active_source_q <= 1'b0;
        end else if (state == ST_IDLE && job_valid &&
                     job_channel_mask != 4'd0) begin
            active_slot_q <= job_slot;
            active_group_q <= job_group;
            active_block_id_q <= job_block_id;
            active_ch_mask_q <= job_channel_mask;
            active_trigger_q <=
                (TRIGGER_TAG_ENABLE != 0) && job_trigger;
            active_source_q <= job_source_synthetic;
        end
    end

    generate
        if (DIRECT_RUN_STATS != 0) begin : gen_direct_run_stats
            // The phase ring returns all four final run counts in one word.
            // meta_decode_valid_q keeps the response-to-classification
            // boundary explicit without four request/counter iterations.
            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    meta_pair_valid_q <= 1'b0;
                    meta_decode_valid_q <= 1'b0;
                    meta_decode_value_q <= 6'd0;
                    meta_decode_channel_q <= 2'd0;
                end else if (clear) begin
                    meta_pair_valid_q <= 1'b0;
                    meta_decode_valid_q <= 1'b0;
                    meta_decode_value_q <= 6'd0;
                    meta_decode_channel_q <= 2'd0;
                end else begin
                    meta_pair_valid_q <= 1'b0;
                    meta_decode_valid_q <= 1'b0;
                    meta_decode_value_q <= 6'd0;
                    meta_decode_channel_q <= 2'd0;
                end
            end
        end else begin : gen_legacy_run_stats
            // Legacy metadata responses are ordered word30/word31 for each
            // channel. A two-stage pair/decode pipeline avoids retaining all
            // eight words while keeping arithmetic out of the destination
            // register mux.
            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    meta_pair_valid_q <= 1'b0;
                    meta_decode_valid_q <= 1'b0;
                end else if (clear) begin
                    meta_pair_valid_q <= 1'b0;
                    meta_decode_valid_q <= 1'b0;
                end else begin
                    meta_pair_valid_q <= 1'b0;
                    if (state == ST_META && ring_rd_valid &&
                        meta_response_count_q < 4'd8) begin
                        if (meta_response_count_q[0]) begin
                            meta_word31_q <= ring_rd_data;
                            meta_pair_channel_q <=
                                meta_response_count_q[2:1];
                            meta_pair_valid_q <= 1'b1;
                        end else begin
                            meta_word30_q <= ring_rd_data;
                        end
                    end

                    meta_decode_valid_q <= meta_pair_valid_q;
                    if (meta_pair_valid_q) begin
                        meta_decode_value_q <= decode_run_minus1(
                            meta_word30_q, meta_word31_q);
                        meta_decode_channel_q <= meta_pair_channel_q;
                    end
                end
            end
        end
    endgenerate

    // Payload channel and ring accounting are kept together, but separate
    // from the state and RLE datapath registers.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            payload_channel_q <= 2'd0;
            read_issue_count_q <= 6'd0;
            read_response_count_q <= 6'd0;
        end else if (clear) begin
            read_issue_count_q <= 6'd0;
            read_response_count_q <= 6'd0;
        end else begin
            case (state)
                ST_HDR1: begin
                    if (emit_can_load) begin
                        payload_channel_q <= 2'd0;
                        read_issue_count_q <= 6'd1;
                        read_response_count_q <= 6'd0;
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        payload_channel_q <= 2'd0;
                        read_issue_count_q <= 6'd2;
                    end
                end

                ST_CH_SELECT: begin
                    read_issue_count_q <= 6'd1;
                    read_response_count_q <= 6'd0;
                    if (!payload_enabled) begin
                        if (payload_channel_q != 2'd3)
                            payload_channel_q <=
                                payload_channel_q + 2'd1;
                    end
                end

                ST_RAW: begin
                    if (read_issue_count_q < 6'd32 && frame_ready)
                        read_issue_count_q <=
                            read_issue_count_q + 6'd1;
                    if (raw_response_event) begin
                        read_response_count_q <=
                            read_response_count_q + 6'd1;
                        if (read_response_count_q == 6'd31 &&
                            payload_channel_q != 2'd3) begin
                            payload_channel_q <=
                                payload_channel_q + 2'd1;
                            read_issue_count_q <= 6'd1;
                            read_response_count_q <= 6'd0;
                        end
                    end
                end

                ST_RLE: begin
                    if (read_issue_count_q < 6'd32)
                        read_issue_count_q <=
                            read_issue_count_q + 6'd1;
                    if (rle_response_event)
                        read_response_count_q <=
                            read_response_count_q + 6'd1;
                end

                ST_RLE_CHECK: begin
                    if (payload_channel_q != 2'd3) begin
                        payload_channel_q <=
                            payload_channel_q + 2'd1;
                        read_issue_count_q <= 6'd1;
                        read_response_count_q <= 6'd0;
                    end
                end

                default: begin end
            endcase
        end
    end

    // A channel-start pulse is deliberately consumed one cycle after the
    // word-zero request. Ring response registration provides at least one
    // further cycle before the first RLE word is scanned.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_started_q <= 1'b0;
            rle_value_q <= 8'd0;
            rle_length_q <= 8'd0;
        end else if (clear) begin
            rle_started_q <= 1'b0;
        end else if (channel_start_q) begin
            rle_started_q <= 1'b0;
        end else if (rle_response_event) begin
            rle_started_q <= 1'b1;
            rle_value_q <= scan_b3;
            rle_length_q <= scan_length_next;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_token_count_q <= 7'd0;
        end else if (!clear) begin
            if (channel_start_q)
                rle_token_count_q <= 7'd0;
            else if (scan_pipe_valid_q)
                rle_token_count_q <= rle_token_count_q +
                    {4'd0, scan_pipe_token_count_q};
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_half_valid_q <= 1'b0;
            rle_half_token_q <= 16'd0;
        end else if (clear) begin
            rle_half_valid_q <= 1'b0;
        end else if (channel_start_q) begin
            rle_half_valid_q <= 1'b0;
        end else if (compact_pipe_valid_q) begin
            rle_half_valid_q <= pack_next_half_valid;
            rle_half_token_q <= pack_next_half_token;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            ring_response_valid_q <= 1'b0;
            ring_response_rle_q <= 1'b0;
            ring_response_data_q <= 36'd0;
            ring_response_within_changes_q <= 3'd0;
        end else if (clear) begin
            ring_response_valid_q <= 1'b0;
        end else begin
            ring_response_valid_q <= 1'b0;
            if (ring_rd_valid &&
                (state == ST_RAW || state == ST_RLE)) begin
                ring_response_valid_q <= 1'b1;
                ring_response_rle_q <= state == ST_RLE;
                ring_response_data_q <= ring_rd_data;
                ring_response_within_changes_q <=
                    ring_rd_within_changes;
            end
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scan_pipe_valid_q <= 1'b0;
            scan_pipe_final_q <= 1'b0;
            scan_pipe_mask_q <= 5'd0;
            scan_pipe_tokens_q <= 80'd0;
            scan_pipe_token_count_q <= 3'd0;
        end else if (clear) begin
            scan_pipe_valid_q <= 1'b0;
        end else begin
            scan_pipe_valid_q <= 1'b0;
            if (rle_response_event) begin
                scan_pipe_valid_q <= 1'b1;
                scan_pipe_final_q <= scan_final;
                scan_pipe_mask_q <= scan_mask;
                scan_pipe_tokens_q <= scan_tokens;
                scan_pipe_token_count_q <= scan_token_count;
            end
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            compact_pipe_valid_q <= 1'b0;
            compact_pipe_final_q <= 1'b0;
            compact_pipe_tokens_q <= 80'd0;
            compact_pipe_token_count_q <= 3'd0;
        end else if (clear) begin
            compact_pipe_valid_q <= 1'b0;
        end else begin
            compact_pipe_valid_q <= 1'b0;
            if (scan_pipe_valid_q) begin
                compact_pipe_valid_q <= 1'b1;
                compact_pipe_final_q <= scan_pipe_final_q;
                compact_pipe_tokens_q <= compact_tokens_calc;
                compact_pipe_token_count_q <=
                    scan_pipe_token_count_q;
            end
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            payload_enqueue_valid_q <= 1'b0;
            payload_enqueue_count_q <= 2'd0;
            payload_enqueue_data_q <= 96'd0;
        end else if (clear) begin
            payload_enqueue_valid_q <= 1'b0;
        end else begin
            payload_enqueue_valid_q <= 1'b0;
            if (compact_pipe_valid_q) begin
                payload_enqueue_valid_q <=
                    pack_enqueue_words != 3'd0;
                payload_enqueue_count_q <=
                    pack_enqueue_words[1:0];
                payload_enqueue_data_q <= pack_merged;
            end else if (raw_response_event) begin
                payload_enqueue_valid_q <= 1'b1;
                payload_enqueue_count_q <= 2'd1;
                payload_enqueue_data_q <=
                    {64'd0, ring_response_data_q[31:0]};
            end
        end
    end

    // Isolate the synchronous ring request port from the large encoder state
    // update mux. The streaming states still issue one 32-bit word per clock,
    // and channel handoff retains the word-zero prefetch.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            ring_rd_en <= 1'b0;
            ring_rd_channel_q <= 2'd0;
            ring_rd_word_q <= 5'd0;
            channel_start_q <= 1'b0;
        end else if (clear) begin
            ring_rd_en <= 1'b0;
            ring_rd_channel_q <= 2'd0;
            ring_rd_word_q <= 5'd0;
            channel_start_q <= 1'b0;
        end else begin
            ring_rd_en <= 1'b0;
            channel_start_q <= 1'b0;
            case (state)
                ST_META: begin
                    if ((DIRECT_RUN_STATS == 0) &&
                        meta_issue_count_q < 4'd8) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <=
                            meta_issue_count_q[2:1];
                        ring_rd_word_q <=
                            meta_issue_count_q[0] ? 5'd31 : 5'd30;
                    end
                end

                ST_HDR1: begin
                    if (emit_can_load) begin
                        ring_rd_channel_q <= 2'd0;
                        ring_rd_word_q <= 5'd0;
                        if (active_ch_mask_q[0]) begin
                            ring_rd_en <= 1'b1;
                            channel_start_q <= 1'b1;
                        end
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        ring_rd_channel_q <= 2'd0;
                        ring_rd_word_q <= 5'd1;
                        if (active_ch_mask_q[0])
                            ring_rd_en <= 1'b1;
                    end
                end

                ST_CH_SELECT: begin
                    ring_rd_channel_q <= payload_channel_q;
                    ring_rd_word_q <= 5'd0;
                    if (payload_enabled) begin
                        ring_rd_en <= 1'b1;
                        channel_start_q <= 1'b1;
                    end
                end

                ST_RAW: begin
                    if (raw_response_event &&
                        read_response_count_q == 6'd31 &&
                        payload_channel_q != 2'd3) begin
                        ring_rd_channel_q <=
                            payload_channel_q + 2'd1;
                        ring_rd_word_q <= 5'd0;
                        if (next_payload_enabled) begin
                            ring_rd_en <= 1'b1;
                            channel_start_q <= 1'b1;
                        end
                    end else if (read_issue_count_q < 6'd32 &&
                                 frame_ready) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel_q;
                        ring_rd_word_q <=
                            read_issue_count_q[4:0];
                    end
                end

                ST_RLE: begin
                    if (read_issue_count_q < 6'd32) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel_q;
                        ring_rd_word_q <=
                            read_issue_count_q[4:0];
                    end
                end

                ST_RLE_CHECK: begin
                    if (payload_channel_q != 2'd3) begin
                        ring_rd_channel_q <=
                            payload_channel_q + 2'd1;
                        ring_rd_word_q <= 5'd0;
                        if (next_payload_enabled) begin
                            ring_rd_en <= 1'b1;
                            channel_start_q <= 1'b1;
                        end
                    end
                end

                default: begin end
            endcase
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            meta_issue_count_q <= 4'd0;
            meta_response_count_q <= 4'd0;
            decoded0_q <= 6'd0;
            decoded1_q <= 6'd0;
            decoded2_q <= 6'd0;
            decoded3_q <= 6'd0;
            rle_mask_q <= 4'd0;
            size0_q <= 8'd0;
            size1_q <= 8'd0;
            size2_q <= 8'd0;
            size3_q <= 8'd0;
            words0_q <= 6'd0;
            words1_q <= 6'd0;
            words2_q <= 6'd0;
            words3_q <= 6'd0;
            payload_bytes01_q <= 9'd0;
            payload_bytes23_q <= 9'd0;
            frame_words01_q <= 7'd0;
            frame_words23_q <= 7'd0;
            payload_bytes_q <= 10'd0;
            frame_words_q <= 8'd0;
            frame_words_issued_q <= 8'd0;
            frame_valid <= 1'b0;
            frame_data <= 32'd0;
            job_done <= 1'b0;
            job_done_slot <= 3'd0;
            job_done_group <= 2'd0;
            job_done_block_id <= 16'd0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
        end else if (clear) begin
            state <= ST_IDLE;
            meta_issue_count_q <= 4'd0;
            meta_response_count_q <= 4'd0;
            frame_words_issued_q <= 8'd0;
            frame_valid <= 1'b0;
            job_done <= 1'b0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
        end else begin
            job_done <= 1'b0;

            if ((DIRECT_RUN_STATS != 0) && state == ST_META &&
                ring_stat_rd_valid) begin
                decoded0_q <= ring_stat_rd_data[5:0];
                decoded1_q <= ring_stat_rd_data[11:6];
                decoded2_q <= ring_stat_rd_data[17:12];
                decoded3_q <= ring_stat_rd_data[23:18];
            end else if (meta_decode_valid_q) begin
                case (meta_decode_channel_q)
                    2'd0: decoded0_q <= meta_decode_value_q;
                    2'd1: decoded1_q <= meta_decode_value_q;
                    2'd2: decoded2_q <= meta_decode_value_q;
                    default: decoded3_q <= meta_decode_value_q;
                endcase
            end

            if (frame_valid && frame_ready) begin
                frame_valid <= 1'b0;
                frame_words_issued_q <= frame_words_issued_q + 8'd1;
            end

            // The payload queue is global across all four channels. This is
            // essential for late-boundary RLE data: the next channel keeps
            // the ring producer busy while the FIFO consumer drains tokens
            // from the previous channel in strict payload order.
            if (payload_fifo_dequeue) begin
                frame_valid <= 1'b1;
                frame_data <= payload_queue_out_data;
                frame_word_count <= frame_word_count + 32'd1;
            end
            case (state)
                ST_IDLE: begin
                    if (job_valid) begin
                        if (job_channel_mask == 4'd0) begin
                            job_done <= 1'b1;
                            job_done_slot <= job_slot;
                            job_done_group <= job_group;
                            job_done_block_id <= job_block_id;
                        end else begin
                            meta_issue_count_q <= 4'd0;
                            meta_response_count_q <= 4'd0;
                            frame_words_issued_q <= 8'd0;
                            state <= ST_META;
                        end
                    end
                end

                ST_META: begin
                    if (((DIRECT_RUN_STATS != 0) &&
                         ring_stat_rd_en && ring_stat_rd_ready) ||
                        ((DIRECT_RUN_STATS == 0) &&
                         meta_issue_count_q < 4'd8)) begin
                        meta_issue_count_q <=
                            meta_issue_count_q + 4'd1;
                    end
                    if (meta_response_valid) begin
                        if (meta_response_count_q ==
                            meta_request_count - 4'd1)
                            state <= (DIRECT_RUN_STATS != 0) ?
                                ST_META_CLASSIFY : ST_META_DECODE;
                        meta_response_count_q <=
                            meta_response_count_q + 4'd1;
                    end
                end

                ST_META_DECODE: begin
                    if (meta_decode_valid_q)
                        state <= ST_META_CLASSIFY;
                end

                ST_META_CLASSIFY: begin
                    rle_mask_q <= {
                        calc_rle3, calc_rle2, calc_rle1, calc_rle0
                    };
                    size0_q <= calc_size0;
                    size1_q <= calc_size1;
                    size2_q <= calc_size2;
                    size3_q <= calc_size3;
                    words0_q <= calc_words0;
                    words1_q <= calc_words1;
                    words2_q <= calc_words2;
                    words3_q <= calc_words3;
                    state <= ST_META_PAIR_SUM;
                end

                ST_META_PAIR_SUM: begin
                    payload_bytes01_q <=
                        {1'b0, size0_q} + {1'b0, size1_q};
                    payload_bytes23_q <=
                        {1'b0, size2_q} + {1'b0, size3_q};
                    frame_words01_q <=
                        {1'b0, words0_q} + {1'b0, words1_q};
                    frame_words23_q <=
                        {1'b0, words2_q} + {1'b0, words3_q};
                    state <= ST_META_TOTAL;
                end

                ST_META_TOTAL: begin
                    payload_bytes_q <=
                        {1'b0, payload_bytes01_q} +
                        {1'b0, payload_bytes23_q};
                    frame_words_q <=
                        8'd3 + {1'b0, frame_words01_q} +
                        {1'b0, frame_words23_q};
                    state <= ST_META_ADMIT;
                end

                ST_META_ADMIT: begin
                    if (frame_free_words >= {4'd0, frame_words_q})
                        state <= ST_HDR0;
                end

                ST_HDR0: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {
                            8'hf7, active_trigger_q, active_source_q,
                            active_group_q, active_ch_mask_q,
                            active_block_id_q
                        };
                        frame_word_count <= frame_word_count + 32'd1;
                        state <= ST_HDR1;
                    end
                end

                ST_HDR1: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {
                            8'he3, rle_mask_q, active_slot_q[1:0],
                            frame_words_q, payload_bytes_q
                        };
                        frame_word_count <= frame_word_count + 32'd1;
                        // Start the first payload read while the remaining
                        // headers are emitted. The registered ring response
                        // arrives after HDR2, when the payload state is live.
                        if (active_ch_mask_q[0]) begin
                            if (rle_mask_q[0])
                                rle_channel_count <=
                                    rle_channel_count + 16'd1;
                            else
                                raw_channel_count <=
                                    raw_channel_count + 16'd1;
                        end
                        state <= ST_HDR2;
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {
                            size3_q, size2_q, size1_q, size0_q
                        };
                        frame_word_count <= frame_word_count + 32'd1;
                        if (active_ch_mask_q[0]) begin
                            state <= rle_mask_q[0] ?
                                     ST_RLE : ST_RAW;
                        end else begin
                            state <= ST_CH_SELECT;
                        end
                    end
                end

                ST_CH_SELECT: begin
                    if (!payload_enabled) begin
                        if (payload_channel_q == 2'd3)
                            state <= ST_FRAME_DRAIN;
                    end else begin
                        if (payload_rle) begin
                            rle_channel_count <=
                                rle_channel_count + 16'd1;
                            state <= ST_RLE;
                        end else begin
                            raw_channel_count <=
                                raw_channel_count + 16'd1;
                            state <= ST_RAW;
                        end
                    end
                end

                ST_RAW: begin
                    if (raw_response_event) begin
                        if (read_response_count_q == 6'd31) begin
                            if (payload_channel_q == 2'd3)
                                state <= ST_FRAME_DRAIN;
                            else if (next_payload_enabled) begin
                                if (next_payload_rle) begin
                                    rle_channel_count <=
                                        rle_channel_count + 16'd1;
                                    state <= ST_RLE;
                                end else begin
                                    raw_channel_count <=
                                        raw_channel_count + 16'd1;
                                    state <= ST_RAW;
                                end
                            end else begin
                                state <= ST_CH_SELECT;
                            end
                        end
                    end
                end

                ST_RLE: begin
                    if (rle_response_event) begin
                        if (scan_final)
                            state <= ST_RLE_DRAIN;
                    end
                end

                ST_RLE_DRAIN: begin
                    if (compact_pipe_valid_q &&
                        compact_pipe_final_q) begin
                        state <= ST_RLE_CHECK;
                    end
                end

                ST_RLE_CHECK: begin
                        if (payload_channel_q == 2'd3) begin
                            state <= ST_FRAME_DRAIN;
                        end else if (next_payload_enabled) begin
                            if (next_payload_rle) begin
                                rle_channel_count <=
                                    rle_channel_count + 16'd1;
                                state <= ST_RLE;
                            end else begin
                                raw_channel_count <=
                                    raw_channel_count + 16'd1;
                                state <= ST_RAW;
                            end
                        end else begin
                            state <= ST_CH_SELECT;
                        end
                end

                ST_FRAME_DRAIN: begin
                    if (!payload_pipeline_busy &&
                        payload_queue_word_level == 7'd0 &&
                        emit_can_load) begin
                        state <= ST_FRAME_CHECK;
                    end
                end

                ST_FRAME_CHECK: begin
                        frame_count <= frame_count + 16'd1;
                        job_done <= 1'b1;
                        job_done_slot <= active_slot_q;
                        job_done_group <= active_group_q;
                        job_done_block_id <= active_block_id_q;
                        state <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

    wire unused_queue_entry_level = ^payload_queue_entry_level;
endmodule

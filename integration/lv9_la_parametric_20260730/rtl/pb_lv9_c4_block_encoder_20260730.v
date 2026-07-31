`timescale 1ns / 1ps

// Ownership-free encoder for one four-channel, 128-byte-per-channel ring block.
//
// A scheduler presents one stable job while job_ready is high. The encoder
// reads the selected slot, emits one complete frame atomically, then pulses
// job_done with the same identity metadata. Ring word 30 carries the partial
// run_minus_1 low nibble through byte 123; word 31 carries the final high bits
// and saturation flag. Bytes 123..127 repair the low nibble before selection.
// frame_free_words reserves the complete frame before HDR0. frame_ready may
// delay HDR0, but the reserved FIFO write port must remain ready until the
// frame completes; this preserves the golden encoder's pipelined read rate.
// W0: F7, trigger, source, group[1:0], channel_mask[3:0], block_id[15:0].
// W1: E3, rle_mask[3:0], slot[1:0], frame_words[7:0], payload_bytes[9:0].
// W2: encoded byte sizes for channels 3..0. Payload then follows by channel.
module pb_lv9_c4_block_encoder_20260730 #(
    parameter integer TRIGGER_TAG_ENABLE = 1,
    parameter integer RLE_MAX_RUNS = 63,
    parameter integer KEEP_RUNTIME_CHECKS = 1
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
    localparam [3:0] ST_IDLE        = 4'd0;
    localparam [3:0] ST_GROUP       = 4'd1;
    localparam [3:0] ST_META_REQ    = 4'd2;
    localparam [3:0] ST_META_WAIT   = 4'd3;
    localparam [3:0] ST_CALC        = 4'd4;
    localparam [3:0] ST_HDR0        = 4'd5;
    localparam [3:0] ST_HDR1        = 4'd6;
    localparam [3:0] ST_HDR2        = 4'd7;
    localparam [3:0] ST_CH_SELECT   = 4'd8;
    localparam [3:0] ST_RAW_RUN     = 4'd9;
    localparam [3:0] ST_RLE_SCAN    = 4'd10;
    localparam [3:0] ST_META_DECODE = 4'd11;
    localparam [3:0] ST_FRAME_DRAIN = 4'd12;
    localparam [3:0] ST_META_APPLY  = 4'd13;
    localparam [3:0] ST_ADMIT       = 4'd14;

    function [79:0] compact_bundle_tokens;
        input [4:0] mask;
        input [79:0] tokens;
        integer input_index;
        reg [2:0] output_index;
        reg [79:0] compact;
        begin
            compact = 80'd0;
            output_index = 3'd0;
            for (input_index = 0; input_index < 5;
                 input_index = input_index + 1) begin
                if (mask[input_index]) begin
                    case (output_index)
                        3'd0: compact[15:0] =
                            tokens[(input_index * 16) +: 16];
                        3'd1: compact[31:16] =
                            tokens[(input_index * 16) +: 16];
                        3'd2: compact[47:32] =
                            tokens[(input_index * 16) +: 16];
                        3'd3: compact[63:48] =
                            tokens[(input_index * 16) +: 16];
                        default: compact[79:64] =
                            tokens[(input_index * 16) +: 16];
                    endcase
                    output_index = output_index + 3'd1;
                end
            end
            compact_bundle_tokens = compact;
        end
    endfunction

    function [2:0] popcount5;
        input [4:0] value;
        reg [1:0] pair01;
        reg [1:0] pair23;
        begin
            pair01 = {1'b0, value[0]} + {1'b0, value[1]};
            pair23 = {1'b0, value[2]} + {1'b0, value[3]};
            popcount5 = {1'b0, pair01} + {1'b0, pair23} +
                        {2'd0, value[4]};
        end
    endfunction

    function byte_changed;
        input [7:0] lhs;
        input [7:0] rhs;
        reg [7:0] delta;
        begin
            delta = lhs ^ rhs;
            byte_changed = (|delta[3:0]) || (|delta[7:4]);
        end
    endfunction

    function [3:0] count_to_onehot;
        input [1:0] count;
        begin
            case (count)
                2'd0: count_to_onehot = 4'b0001;
                2'd1: count_to_onehot = 4'b0010;
                2'd2: count_to_onehot = 4'b0100;
                default: count_to_onehot = 4'b1000;
            endcase
        end
    endfunction

    reg       encoder_error;
    reg [3:0] state;

    reg [2:0] active_slot_q;
    reg [1:0] active_group_q;
    reg [15:0] active_block_id_q;
    reg       active_slot_trigger;
    reg       active_source_synthetic_q;
    reg [3:0] active_ch_mask_q;
    reg [1:0] payload_channel;

    reg [1:0] meta_channel;
    reg       meta_word31;
    reg [35:0] meta_word30_q;
    reg [35:0] meta_word31_q;
    reg [3:0] meta_tail_change_q;
    reg [3:0] meta_issue_index_q;
    reg [3:0] meta_response_index_q;
    reg [3:0] meta_base0_q;
    reg [3:0] meta_base1_q;
    reg [3:0] meta_base2_q;
    reg [3:0] meta_base3_q;
    reg [7:0] meta_prev0_q;
    reg [7:0] meta_prev1_q;
    reg [7:0] meta_prev2_q;
    reg [7:0] meta_prev3_q;
    reg [3:0] meta_change0_q;
    reg [3:0] meta_change1_q;
    reg [3:0] meta_change2_q;
    reg [3:0] meta_change3_q;
    reg [1:0] meta_high0_q;
    reg [1:0] meta_high1_q;
    reg [1:0] meta_high2_q;
    reg [1:0] meta_high3_q;
    reg       meta_sat0_q;
    reg       meta_sat1_q;
    reg       meta_sat2_q;
    reg       meta_sat3_q;
    reg [5:0] meta_decoded0_q;
    reg [5:0] meta_decoded1_q;
    reg [5:0] meta_decoded2_q;
    reg [5:0] meta_decoded3_q;
    reg [1:0] meta_apply_channel;
    reg [5:0] meta_decoded_q;
    reg       meta_prefetch_pending;
    reg       meta_apply_done;
    reg       meta_apply_enabled_q;
    reg       meta_use_rle_q;
    reg [7:0] meta_size_q;
    reg [5:0] meta_words_q;
    reg [5:0] meta0;
    reg [5:0] meta1;
    reg [5:0] meta2;
    reg [5:0] meta3;
    reg [7:0] size0;
    reg [7:0] size1;
    reg [7:0] size2;
    reg [7:0] size3;
    reg [3:0] rle_mask;
    reg [9:0] payload_bytes;
    reg [7:0] frame_words;
    reg [7:0] frame_words_issued;
    reg [11:0] frame_free_words_q;
    reg        admission_ok_q;

    reg [5:0] read_issue_count;
    reg [5:0] read_response_count;
    reg [1:0] ring_rd_channel_q;
    reg [4:0] ring_rd_word_q;
    reg       ring_response_valid_q;
    reg [35:0] ring_response_data_q;

    reg        raw_word_valid;
    reg [31:0] raw_word_data;

    reg        rle_started;
    reg [7:0]  rle_value;
    reg [7:0]  rle_length;
    reg [5:0]  rle_token_count;
    reg [2:0]  rle_scan_count_q;
    reg        rle_scan_count_valid;
    reg        rle_half_valid;
    reg [15:0] rle_half_token;
    reg [3:0]  rle_bundle_count_oh;
    reg [79:0] rle_bundle_tokens;
    reg [2:0]  rle_pending_count;
    reg [79:0] rle_pending_tokens;
    reg [1:0]  rle_outstanding_count;
    reg        rle_scan_done;
    reg        rle_word_valid_q;
    reg [31:0] rle_word_data_q;
    reg [3:0]  rle_word_change_q;
    reg        rle_word_pending_valid_q;
    reg [31:0] rle_word_pending_data_q;
    reg [3:0]  rle_word_pending_change_q;
    reg [1:0]  rle_word_buffer_count_q;
    reg [7:0]  rle_rx_last_byte_q;
    reg        rle_rx_started_q;
    reg [3:0]  ring_response_changes_q;
    reg        rle_mode_q;
    reg        rle_pair_high_q;
    reg [5:0]  rle_processed_word_count_q;
    reg        rle_pair_result_valid_q;
    reg [2:0]  rle_pair_result_mask_q;
    reg [47:0] rle_pair_result_tokens_q;
    reg        rle_pair_result2_valid_q;
    reg [2:0]  rle_pair_result2_mask_q;
    reg [47:0] rle_pair_result2_tokens_q;
    reg        scan_compact_valid_q;
    reg [2:0]  scan_compact_count_q;
    reg [4:0]  scan_compact_mask_q;
    reg [79:0] scan_compact_tokens_q;
    reg        scan_word_valid_q;
    reg [31:0] scan_word_data_q;
    reg        scan_started_q;
    reg [7:0]  scan_prev_value_q;
    reg        scan_d0_q;
    reg        scan_d1_q;
    reg        scan_d2_q;
    reg        scan_d3_q;
    reg        scan_final_q;

    assign job_ready = (state == ST_IDLE);
    assign busy = (state != ST_IDLE);
    assign error = KEEP_RUNTIME_CHECKS ? encoder_error : 1'b0;
    assign ring_rd_addr = {
        active_slot_q, ring_rd_channel_q, ring_rd_word_q};
    wire emit_can_load = !frame_valid || frame_ready;

    wire [5:0] current_meta =
        (payload_channel == 2'd0) ? meta0 :
        (payload_channel == 2'd1) ? meta1 :
        (payload_channel == 2'd2) ? meta2 : meta3;

    wire [2:0] meta_delta0 =
        ({2'd0, meta_change0_q[0]} + {2'd0, meta_change0_q[1]}) +
        ({2'd0, meta_change0_q[2]} + {2'd0, meta_change0_q[3]});
    wire [2:0] meta_delta1 =
        ({2'd0, meta_change1_q[0]} + {2'd0, meta_change1_q[1]}) +
        ({2'd0, meta_change1_q[2]} + {2'd0, meta_change1_q[3]});
    wire [2:0] meta_delta2 =
        ({2'd0, meta_change2_q[0]} + {2'd0, meta_change2_q[1]}) +
        ({2'd0, meta_change2_q[2]} + {2'd0, meta_change2_q[3]});
    wire [2:0] meta_delta3 =
        ({2'd0, meta_change3_q[0]} + {2'd0, meta_change3_q[1]}) +
        ({2'd0, meta_change3_q[2]} + {2'd0, meta_change3_q[3]});
    wire [5:0] meta_decode0 = meta_sat0_q ? 6'h3f :
        {meta_high0_q, meta_base0_q + {1'b0, meta_delta0}};
    wire [5:0] meta_decode1 = meta_sat1_q ? 6'h3f :
        {meta_high1_q, meta_base1_q + {1'b0, meta_delta1}};
    wire [5:0] meta_decode2 = meta_sat2_q ? 6'h3f :
        {meta_high2_q, meta_base2_q + {1'b0, meta_delta2}};
    wire [5:0] meta_decode3 = meta_sat3_q ? 6'h3f :
        {meta_high3_q, meta_base3_q + {1'b0, meta_delta3}};
    wire [5:0] meta_selected_decoded =
        (meta_channel == 2'd0) ? meta_decoded0_q :
        (meta_channel == 2'd1) ? meta_decoded1_q :
        (meta_channel == 2'd2) ? meta_decoded2_q :
                                 meta_decoded3_q;
    wire [6:0] meta_selected_run_count =
        {1'b0, meta_selected_decoded} + 7'd1;
    wire meta_selected_use_rle =
        (meta_selected_decoded != 6'h3f) &&
        (meta_selected_run_count <= RLE_MAX_RUNS);
    wire [7:0] meta_selected_size =
        !meta_selected_use_rle ? 8'd128 :
        (({2'd0, meta_selected_decoded} + 8'd1) << 1);
    wire [5:0] meta_selected_words =
        !meta_selected_use_rle ? 6'd32 :
        ({1'b0, meta_selected_decoded[5:1]} + 6'd1);

    wire [7:0] capture_b0 = ring_response_data_q[7:0];
    wire [7:0] capture_b1 = ring_response_data_q[15:8];
    wire [7:0] capture_b2 = ring_response_data_q[23:16];
    wire [7:0] capture_b3 = ring_response_data_q[31:24];
    wire capture_d0 = rle_started && (capture_b0 != rle_value);
    wire capture_d1 = capture_b1 != capture_b0;
    wire capture_d2 = capture_b2 != capture_b1;
    wire capture_d3 = capture_b3 != capture_b2;
    wire capture_dense =
        (capture_d0 && capture_d1 && (capture_d2 || capture_d3)) ||
        (capture_d0 && capture_d2 && capture_d3) ||
        (capture_d1 && capture_d2 && capture_d3);

    wire [7:0] scan_b0 = scan_word_data_q[7:0];
    wire [7:0] scan_b1 = scan_word_data_q[15:8];
    wire [7:0] scan_b2 = scan_word_data_q[23:16];
    wire [7:0] scan_b3 = scan_word_data_q[31:24];
    wire scan_d0 = scan_d0_q;
    wire scan_d1 = scan_d1_q;
    wire scan_d2 = scan_d2_q;
    wire scan_d3 = scan_d3_q;
    wire scan_d4 = scan_final_q;
    wire [4:0] scan_mask = {scan_d4, scan_d3, scan_d2,
                            scan_d1, scan_d0};
    wire [7:0] scan_len0 = rle_length - 8'd1;
    wire [7:0] scan_len1 = (scan_started_q && !scan_d0) ?
                            rle_length : 8'd0;
    wire [7:0] scan_len2 = scan_d1 ? 8'd0 :
        ((scan_started_q && !scan_d0) ?
            (rle_length + 8'd1) : 8'd1);
    wire [7:0] scan_len3 = scan_d2 ? 8'd0 :
        (scan_d1 ? 8'd1 :
            ((scan_started_q && !scan_d0) ?
                (rle_length + 8'd2) : 8'd2));
    wire [7:0] scan_len4 = scan_d3 ? 8'd0 :
        (scan_d2 ? 8'd1 :
            (scan_d1 ? 8'd2 :
                ((scan_started_q && !scan_d0) ?
                    (rle_length + 8'd3) : 8'd3)));
    wire [7:0] scan_length_next = scan_d3 ? 8'd1 :
        (scan_d2 ? 8'd2 :
            (scan_d1 ? 8'd3 :
                ((scan_d0 || !scan_started_q) ? 8'd4 :
                    (rle_length + 8'd4))));
    wire [79:0] scan_tokens = {
        {scan_b3, scan_len4}, {scan_b2, scan_len3},
        {scan_b1, scan_len2}, {scan_b0, scan_len1},
        {scan_prev_value_q, scan_len0}};
    wire [2:0] scan_count = popcount5(scan_mask);
    wire [79:0] scan_registered_compact_tokens =
        compact_bundle_tokens(scan_compact_mask_q,
                              scan_compact_tokens_q);

    wire [15:0] bundle_token0 = rle_bundle_tokens[15:0];
    wire [15:0] bundle_token1 = rle_bundle_tokens[31:16];
    wire bundle_take_two =
        (rle_bundle_count_oh[2] || rle_bundle_count_oh[3]) &&
        emit_can_load;
    wire bundle_take_one = rle_bundle_count_oh[1] &&
                           (!rle_half_valid || emit_can_load);
    wire bundle_empty_after_take =
        rle_bundle_count_oh[0] ||
        (bundle_take_two && rle_bundle_count_oh[2]) ||
        bundle_take_one;

    wire [7:0] rle_pair_b0 = rle_word_data_q[7:0];
    wire [7:0] rle_pair_b1 = rle_word_data_q[15:8];
    wire rle_pair_d0 = rle_word_change_q[0];
    wire rle_pair_d1 = rle_word_change_q[1];
    wire [7:0] rle_pair_length_after1 =
        rle_pair_d1 ? 8'd1 :
        ((!rle_started || rle_pair_d0) ?
            8'd2 : (rle_length + 8'd2));
    wire rle_pair_final =
        rle_pair_high_q && (rle_processed_word_count_q == 6'd31);
    wire [15:0] rle_pair_token_prev =
        {rle_value, rle_length - 8'd1};
    wire [15:0] rle_pair_token_mid =
        {rle_pair_b0,
         (rle_started && !rle_pair_d0) ? rle_length : 8'd0};
    wire [15:0] rle_pair_token_final =
        {rle_pair_b1,
         rle_pair_d1 ? 8'd0 :
         ((!rle_started || rle_pair_d0) ?
            8'd1 : (rle_length + 8'd1))};
    wire [2:0] rle_pair_mask = {
        rle_pair_final, rle_pair_d1, rle_pair_d0};
    wire [1:0] rle_pair_token_count =
        {1'b0, rle_pair_d0} + {1'b0, rle_pair_d1} +
        {1'b0, rle_pair_final};
    reg [1:0] rle_pair_result_count;
    reg [47:0] rle_pair_result_compact;
    always @* begin
        rle_pair_result_count = 2'd0;
        rle_pair_result_compact = 48'd0;
        case (rle_pair_result_mask_q)
            3'b001: begin
                rle_pair_result_count = 2'd1;
                rle_pair_result_compact[15:0] =
                    rle_pair_result_tokens_q[15:0];
            end
            3'b010: begin
                rle_pair_result_count = 2'd1;
                rle_pair_result_compact[15:0] =
                    rle_pair_result_tokens_q[31:16];
            end
            3'b011: begin
                rle_pair_result_count = 2'd2;
                rle_pair_result_compact[31:0] =
                    rle_pair_result_tokens_q[31:0];
            end
            3'b100: begin
                rle_pair_result_count = 2'd1;
                rle_pair_result_compact[15:0] =
                    rle_pair_result_tokens_q[47:32];
            end
            3'b101: begin
                rle_pair_result_count = 2'd2;
                rle_pair_result_compact[31:0] = {
                    rle_pair_result_tokens_q[47:32],
                    rle_pair_result_tokens_q[15:0]};
            end
            3'b110: begin
                rle_pair_result_count = 2'd2;
                rle_pair_result_compact[31:0] =
                    rle_pair_result_tokens_q[47:16];
            end
            3'b111: begin
                rle_pair_result_count = 2'd3;
                rle_pair_result_compact =
                    rle_pair_result_tokens_q;
            end
            default: begin end
        endcase
    end
    wire rle_pair_result_load =
        rle_pair_result_valid_q && bundle_empty_after_take;
    wire rle_pair_process = rle_mode_q &&
        rle_word_valid_q &&
        !rle_pair_result2_valid_q;
    wire rle_word_consume = rle_pair_process && rle_pair_high_q;
    wire rle_response_event = rle_mode_q && ring_response_valid_q;
    wire rle_response_word_change =
        rle_rx_started_q &&
        (ring_response_data_q[7:0] != rle_rx_last_byte_q);
    wire [3:0] rle_response_changes = {
        ring_response_changes_q[3:1],
        rle_response_word_change
    };
    wire [2:0] rle_word_reservations =
        {1'b0, rle_word_buffer_count_q} +
        {1'b0, rle_outstanding_count};
    wire rle_issue_event = (state == ST_RLE_SCAN) &&
        (read_issue_count < 6'd32) && frame_ready &&
        ((rle_word_reservations < 3'd3) || rle_word_consume);
    wire raw_emit_event = (state == ST_RAW_RUN) &&
                          raw_word_valid && emit_can_load;

    // The backend computes the three within-word byte boundaries before its
    // group mux. The low-pair word boundary is evaluated locally from the RLE
    // carry state; the high-pair boundary is carried in this registered mask.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_rx_last_byte_q <= 8'd0;
            rle_rx_started_q <= 1'b0;
            ring_response_changes_q <= 4'd0;
        end else if (clear) begin
            rle_rx_last_byte_q <= 8'd0;
            rle_rx_started_q <= 1'b0;
            ring_response_changes_q <= 4'd0;
        end else begin
            if (!rle_mode_q)
                rle_rx_started_q <= 1'b0;
            else if (rle_response_event) begin
                rle_rx_last_byte_q <=
                    ring_response_data_q[31:24];
                rle_rx_started_q <= 1'b1;
            end
            if (ring_rd_valid)
            ring_response_changes_q <=
                {ring_rd_within_changes, 1'b0};
        end
    end

    // The two-word prefetch queue has a single, local write owner. Keeping it
    // out of the main encoder state mux materially shortens its feedback path.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_word_valid_q <= 1'b0;
            rle_word_data_q <= 32'd0;
            rle_word_change_q <= 4'd0;
            rle_word_pending_valid_q <= 1'b0;
            rle_word_pending_data_q <= 32'd0;
            rle_word_pending_change_q <= 4'd0;
            rle_word_buffer_count_q <= 2'd0;
        end else if (clear) begin
            rle_word_valid_q <= 1'b0;
            rle_word_data_q <= 32'd0;
            rle_word_change_q <= 4'd0;
            rle_word_pending_valid_q <= 1'b0;
            rle_word_pending_data_q <= 32'd0;
            rle_word_pending_change_q <= 4'd0;
            rle_word_buffer_count_q <= 2'd0;
        end else begin
            if (rle_pair_process && !rle_pair_high_q) begin
                rle_word_data_q <= {
                    16'd0, rle_word_data_q[31:16]};
                rle_word_change_q <= {
                    2'd0, rle_word_change_q[3:2]};
            end

            case ({rle_response_event, rle_word_consume})
                2'b10: begin
                    rle_word_buffer_count_q <=
                        rle_word_buffer_count_q + 2'd1;
                    if (!rle_word_valid_q) begin
                        rle_word_valid_q <= 1'b1;
                        rle_word_data_q <=
                            ring_response_data_q[31:0];
                        rle_word_change_q <=
                            rle_response_changes;
                    end else if (!rle_word_pending_valid_q) begin
                        rle_word_pending_valid_q <= 1'b1;
                        rle_word_pending_data_q <=
                            ring_response_data_q[31:0];
                        rle_word_pending_change_q <=
                            rle_response_changes;
                    end
                end
                2'b01: begin
                    rle_word_buffer_count_q <=
                        rle_word_buffer_count_q - 2'd1;
                    if (rle_word_pending_valid_q) begin
                        rle_word_valid_q <= 1'b1;
                        rle_word_data_q <=
                            rle_word_pending_data_q;
                        rle_word_change_q <=
                            rle_word_pending_change_q;
                        rle_word_pending_valid_q <= 1'b0;
                    end else begin
                        rle_word_valid_q <= 1'b0;
                    end
                end
                2'b11: begin
                    if (rle_word_pending_valid_q) begin
                        rle_word_valid_q <= 1'b1;
                        rle_word_data_q <=
                            rle_word_pending_data_q;
                        rle_word_change_q <=
                            rle_word_pending_change_q;
                        rle_word_pending_valid_q <= 1'b1;
                        rle_word_pending_data_q <=
                            ring_response_data_q[31:0];
                        rle_word_pending_change_q <=
                            rle_response_changes;
                    end else begin
                        rle_word_valid_q <= 1'b1;
                        rle_word_data_q <=
                            ring_response_data_q[31:0];
                        rle_word_change_q <=
                            rle_response_changes;
                        rle_word_pending_valid_q <= 1'b0;
                    end
                end
                default: begin end
            endcase
        end
    end

    // Two entries decouple pair analysis from the token bundle drain. Under
    // continuous output the head is replaced every cycle; the second entry
    // absorbs a transient frame stall without feeding bundle state back into
    // the word-prefetch register controls.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rle_pair_result_valid_q <= 1'b0;
            rle_pair_result_mask_q <= 3'd0;
            rle_pair_result_tokens_q <= 48'd0;
            rle_pair_result2_valid_q <= 1'b0;
            rle_pair_result2_mask_q <= 3'd0;
            rle_pair_result2_tokens_q <= 48'd0;
        end else if (clear) begin
            rle_pair_result_valid_q <= 1'b0;
            rle_pair_result_mask_q <= 3'd0;
            rle_pair_result_tokens_q <= 48'd0;
            rle_pair_result2_valid_q <= 1'b0;
            rle_pair_result2_mask_q <= 3'd0;
            rle_pair_result2_tokens_q <= 48'd0;
        end else begin
            case ({rle_pair_result_load, rle_pair_process})
                2'b01: begin
                    if (!rle_pair_result_valid_q) begin
                        rle_pair_result_valid_q <= 1'b1;
                        rle_pair_result_mask_q <= rle_pair_mask;
                        rle_pair_result_tokens_q <= {
                            rle_pair_token_final,
                            rle_pair_token_mid,
                            rle_pair_token_prev};
                    end else begin
                        rle_pair_result2_valid_q <= 1'b1;
                        rle_pair_result2_mask_q <= rle_pair_mask;
                        rle_pair_result2_tokens_q <= {
                            rle_pair_token_final,
                            rle_pair_token_mid,
                            rle_pair_token_prev};
                    end
                end
                2'b10: begin
                    if (rle_pair_result2_valid_q) begin
                        rle_pair_result_valid_q <= 1'b1;
                        rle_pair_result_mask_q <=
                            rle_pair_result2_mask_q;
                        rle_pair_result_tokens_q <=
                            rle_pair_result2_tokens_q;
                        rle_pair_result2_valid_q <= 1'b0;
                    end else begin
                        rle_pair_result_valid_q <= 1'b0;
                    end
                end
                2'b11: begin
                    if (rle_pair_result2_valid_q) begin
                        rle_pair_result_valid_q <= 1'b1;
                        rle_pair_result_mask_q <=
                            rle_pair_result2_mask_q;
                        rle_pair_result_tokens_q <=
                            rle_pair_result2_tokens_q;
                        rle_pair_result2_valid_q <= 1'b1;
                        rle_pair_result2_mask_q <= rle_pair_mask;
                        rle_pair_result2_tokens_q <= {
                            rle_pair_token_final,
                            rle_pair_token_mid,
                            rle_pair_token_prev};
                    end else begin
                        rle_pair_result_valid_q <= 1'b1;
                        rle_pair_result_mask_q <= rle_pair_mask;
                        rle_pair_result_tokens_q <= {
                            rle_pair_token_final,
                            rle_pair_token_mid,
                            rle_pair_token_prev};
                    end
                end
                default: begin end
            endcase
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_slot_q <= 3'd0;
            active_group_q <= 2'd0;
            active_block_id_q <= 16'd0;
            active_slot_trigger <= 1'b0;
            active_source_synthetic_q <= 1'b0;
            active_ch_mask_q <= 4'd0;
            job_done <= 1'b0;
            job_done_slot <= 3'd0;
            job_done_group <= 2'd0;
            job_done_block_id <= 16'd0;
            payload_channel <= 2'd0;
            meta_channel <= 2'd0;
            meta_word31 <= 1'b0;
            meta_word30_q <= 36'd0;
            meta_word31_q <= 36'd0;
            meta_tail_change_q <= 4'd0;
            meta_issue_index_q <= 4'd0;
            meta_response_index_q <= 4'd0;
            meta_base0_q <= 4'd0;
            meta_base1_q <= 4'd0;
            meta_base2_q <= 4'd0;
            meta_base3_q <= 4'd0;
            meta_prev0_q <= 8'd0;
            meta_prev1_q <= 8'd0;
            meta_prev2_q <= 8'd0;
            meta_prev3_q <= 8'd0;
            meta_change0_q <= 4'd0;
            meta_change1_q <= 4'd0;
            meta_change2_q <= 4'd0;
            meta_change3_q <= 4'd0;
            meta_high0_q <= 2'd0;
            meta_high1_q <= 2'd0;
            meta_high2_q <= 2'd0;
            meta_high3_q <= 2'd0;
            meta_sat0_q <= 1'b0;
            meta_sat1_q <= 1'b0;
            meta_sat2_q <= 1'b0;
            meta_sat3_q <= 1'b0;
            meta_decoded0_q <= 6'h3f;
            meta_decoded1_q <= 6'h3f;
            meta_decoded2_q <= 6'h3f;
            meta_decoded3_q <= 6'h3f;
            meta_apply_channel <= 2'd0;
            meta_decoded_q <= 6'h3f;
            meta_prefetch_pending <= 1'b0;
            meta_apply_done <= 1'b0;
            meta_apply_enabled_q <= 1'b0;
            meta_use_rle_q <= 1'b0;
            meta_size_q <= 8'd128;
            meta_words_q <= 6'd32;
            meta0 <= 6'h3f;
            meta1 <= 6'h3f;
            meta2 <= 6'h3f;
            meta3 <= 6'h3f;
            size0 <= 8'd0;
            size1 <= 8'd0;
            size2 <= 8'd0;
            size3 <= 8'd0;
            rle_mask <= 4'd0;
            payload_bytes <= 10'd0;
            frame_words <= 8'd0;
            frame_words_issued <= 8'd0;
            frame_free_words_q <= 12'd0;
            admission_ok_q <= 1'b0;
            read_issue_count <= 6'd0;
            read_response_count <= 6'd0;
            ring_response_valid_q <= 1'b0;
            ring_response_data_q <= 36'd0;
            raw_word_valid <= 1'b0;
            raw_word_data <= 32'd0;
            rle_started <= 1'b0;
            rle_value <= 8'd0;
            rle_length <= 8'd0;
            rle_token_count <= 6'd0;
            rle_scan_count_q <= 3'd0;
            rle_scan_count_valid <= 1'b0;
            rle_half_valid <= 1'b0;
            rle_scan_count_valid <= 1'b0;
            rle_half_token <= 16'd0;
            rle_bundle_count_oh <= 4'b0001;
            rle_bundle_tokens <= 80'd0;
            rle_pending_count <= 3'd0;
            rle_pending_tokens <= 80'd0;
            rle_outstanding_count <= 2'd0;
            rle_scan_done <= 1'b0;
            rle_mode_q <= 1'b0;
            rle_pair_high_q <= 1'b0;
            rle_processed_word_count_q <= 6'd0;
            scan_compact_valid_q <= 1'b0;
            scan_compact_count_q <= 3'd0;
            scan_compact_mask_q <= 5'd0;
            scan_compact_tokens_q <= 80'd0;
            scan_word_valid_q <= 1'b0;
            scan_word_data_q <= 32'd0;
            scan_started_q <= 1'b0;
            scan_prev_value_q <= 8'd0;
            scan_d0_q <= 1'b0;
            scan_d1_q <= 1'b0;
            scan_d2_q <= 1'b0;
            scan_d3_q <= 1'b0;
            scan_final_q <= 1'b0;
            ring_rd_en <= 1'b0;
            ring_rd_channel_q <= 2'd0;
            ring_rd_word_q <= 5'd0;
            frame_valid <= 1'b0;
            frame_free_words_q <= 12'd0;
            admission_ok_q <= 1'b0;
            frame_data <= 32'd0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
        end else if (clear) begin
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_slot_q <= 3'd0;
            active_group_q <= 2'd0;
            active_block_id_q <= 16'd0;
            active_slot_trigger <= 1'b0;
            active_source_synthetic_q <= 1'b0;
            active_ch_mask_q <= 4'd0;
            job_done <= 1'b0;
            job_done_slot <= 3'd0;
            job_done_group <= 2'd0;
            job_done_block_id <= 16'd0;
            meta_channel <= 2'd0;
            meta_word31 <= 1'b0;
            meta_word31_q <= 36'd0;
            meta_tail_change_q <= 4'd0;
            meta_issue_index_q <= 4'd0;
            meta_response_index_q <= 4'd0;
            meta_base0_q <= 4'd0;
            meta_base1_q <= 4'd0;
            meta_base2_q <= 4'd0;
            meta_base3_q <= 4'd0;
            meta_prev0_q <= 8'd0;
            meta_prev1_q <= 8'd0;
            meta_prev2_q <= 8'd0;
            meta_prev3_q <= 8'd0;
            meta_change0_q <= 4'd0;
            meta_change1_q <= 4'd0;
            meta_change2_q <= 4'd0;
            meta_change3_q <= 4'd0;
            meta_high0_q <= 2'd0;
            meta_high1_q <= 2'd0;
            meta_high2_q <= 2'd0;
            meta_high3_q <= 2'd0;
            meta_sat0_q <= 1'b0;
            meta_sat1_q <= 1'b0;
            meta_sat2_q <= 1'b0;
            meta_sat3_q <= 1'b0;
            meta_decoded0_q <= 6'h3f;
            meta_decoded1_q <= 6'h3f;
            meta_decoded2_q <= 6'h3f;
            meta_decoded3_q <= 6'h3f;
            meta_apply_channel <= 2'd0;
            meta_decoded_q <= 6'h3f;
            meta_prefetch_pending <= 1'b0;
            meta_apply_done <= 1'b0;
            meta_apply_enabled_q <= 1'b0;
            meta_use_rle_q <= 1'b0;
            meta_size_q <= 8'd128;
            meta_words_q <= 6'd32;
            frame_valid <= 1'b0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
            raw_word_valid <= 1'b0;
            rle_half_valid <= 1'b0;
            rle_bundle_count_oh <= 4'b0001;
            rle_pending_count <= 3'd0;
            rle_outstanding_count <= 2'd0;
            rle_scan_done <= 1'b0;
            rle_mode_q <= 1'b0;
            rle_pair_high_q <= 1'b0;
            rle_processed_word_count_q <= 6'd0;
            scan_compact_valid_q <= 1'b0;
            scan_word_valid_q <= 1'b0;
            ring_response_valid_q <= 1'b0;
            ring_rd_en <= 1'b0;
        end else begin
            frame_free_words_q <= frame_free_words;
            job_done <= 1'b0;
            ring_response_valid_q <= ring_rd_valid;
            if (ring_rd_valid)
                ring_response_data_q <= ring_rd_data;
            ring_rd_en <= 1'b0;

            if (frame_valid && frame_ready) begin
                frame_valid <= 1'b0;
                frame_words_issued <= frame_words_issued + 8'd1;
            end

            case (state)
                ST_IDLE: begin
                    if (job_valid) begin
                        rle_mode_q <= 1'b0;
                        active_slot_q <= job_slot;
                        active_group_q <= job_group;
                        active_block_id_q <= job_block_id;
                        active_slot_trigger <= TRIGGER_TAG_ENABLE ?
                            job_trigger : 1'b0;
                        active_source_synthetic_q <=
                            job_source_synthetic;
                        active_ch_mask_q <= job_channel_mask;
                        state <= ST_GROUP;
                    end
                end

                ST_GROUP: begin
                    if (!(|active_ch_mask_q)) begin
                        job_done <= 1'b1;
                        job_done_slot <= active_slot_q;
                        job_done_group <= active_group_q;
                        job_done_block_id <= active_block_id_q;
                        state <= ST_IDLE;
                    end else begin
                        meta0 <= 6'h3f;
                        meta1 <= 6'h3f;
                        meta2 <= 6'h3f;
                        meta3 <= 6'h3f;
                        size0 <= 8'd0;
                        size1 <= 8'd0;
                        size2 <= 8'd0;
                        size3 <= 8'd0;
                        rle_mask <= 4'd0;
                        payload_bytes <= 10'd0;
                        frame_words <= 8'd3;
                        frame_words_issued <= 8'd0;
                        meta_channel <= 2'd0;
                        meta_word31 <= 1'b0;
                        meta_prefetch_pending <= 1'b0;
                        meta_apply_done <= 1'b0;
                        meta_issue_index_q <= 4'd1;
                        meta_response_index_q <= 4'd0;
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= 2'd0;
                        ring_rd_word_q <= 5'd30;
                        state <= ST_META_WAIT;
                    end
                end

                ST_META_REQ: begin
                    // Reserved recovery state; normal jobs burst all eight
                    // metadata words directly from ST_GROUP.
                    meta_issue_index_q <= 4'd1;
                    meta_response_index_q <= 4'd0;
                    ring_rd_channel_q <= 2'd0;
                    ring_rd_word_q <= 5'd30;
                    if (|active_ch_mask_q) begin
                        ring_rd_en <= 1'b1;
                        state <= ST_META_WAIT;
                    end else begin
                        state <= ST_CALC;
                    end
                end

                ST_META_WAIT: begin
                    if (meta_issue_index_q < 4'd8) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <=
                            meta_issue_index_q[2:1];
                        ring_rd_word_q <=
                            meta_issue_index_q[0] ? 5'd31 : 5'd30;
                        meta_issue_index_q <=
                            meta_issue_index_q + 4'd1;
                    end

                    if (ring_response_valid_q) begin
                        case (meta_response_index_q)
                            4'd0: begin
                                meta_base0_q <=
                                    ring_response_data_q[35:32];
                                meta_prev0_q <=
                                    ring_response_data_q[31:24];
                            end
                            4'd1: begin
                                meta_high0_q <=
                                    ring_response_data_q[33:32];
                                meta_sat0_q <= ring_response_data_q[34];
                                meta_change0_q <= {
                                    (ring_response_data_q[23:16] !=
                                     ring_response_data_q[31:24]),
                                    (ring_response_data_q[15:8] !=
                                     ring_response_data_q[23:16]),
                                    (ring_response_data_q[7:0] !=
                                     ring_response_data_q[15:8]),
                                    (meta_prev0_q !=
                                     ring_response_data_q[7:0])};
                            end
                            4'd2: begin
                                meta_decoded0_q <= meta_decode0;
                                meta_base1_q <=
                                    ring_response_data_q[35:32];
                                meta_prev1_q <=
                                    ring_response_data_q[31:24];
                            end
                            4'd3: begin
                                meta_high1_q <=
                                    ring_response_data_q[33:32];
                                meta_sat1_q <= ring_response_data_q[34];
                                meta_change1_q <= {
                                    (ring_response_data_q[23:16] !=
                                     ring_response_data_q[31:24]),
                                    (ring_response_data_q[15:8] !=
                                     ring_response_data_q[23:16]),
                                    (ring_response_data_q[7:0] !=
                                     ring_response_data_q[15:8]),
                                    (meta_prev1_q !=
                                     ring_response_data_q[7:0])};
                            end
                            4'd4: begin
                                meta_decoded1_q <= meta_decode1;
                                meta_base2_q <=
                                    ring_response_data_q[35:32];
                                meta_prev2_q <=
                                    ring_response_data_q[31:24];
                            end
                            4'd5: begin
                                meta_high2_q <=
                                    ring_response_data_q[33:32];
                                meta_sat2_q <= ring_response_data_q[34];
                                meta_change2_q <= {
                                    (ring_response_data_q[23:16] !=
                                     ring_response_data_q[31:24]),
                                    (ring_response_data_q[15:8] !=
                                     ring_response_data_q[23:16]),
                                    (ring_response_data_q[7:0] !=
                                     ring_response_data_q[15:8]),
                                    (meta_prev2_q !=
                                     ring_response_data_q[7:0])};
                            end
                            4'd6: begin
                                meta_decoded2_q <= meta_decode2;
                                meta_base3_q <=
                                    ring_response_data_q[35:32];
                                meta_prev3_q <=
                                    ring_response_data_q[31:24];
                            end
                            default: begin
                                meta_high3_q <=
                                    ring_response_data_q[33:32];
                                meta_sat3_q <= ring_response_data_q[34];
                                meta_change3_q <= {
                                    (ring_response_data_q[23:16] !=
                                     ring_response_data_q[31:24]),
                                    (ring_response_data_q[15:8] !=
                                     ring_response_data_q[23:16]),
                                    (ring_response_data_q[7:0] !=
                                     ring_response_data_q[15:8]),
                                    (meta_prev3_q !=
                                     ring_response_data_q[7:0])};
                            end
                        endcase
                        if (meta_response_index_q == 4'd7) begin
                            meta_channel <= 2'd0;
                            state <= ST_META_DECODE;
                        end
                        meta_response_index_q <=
                            meta_response_index_q + 4'd1;
                    end
                end

                ST_META_DECODE: begin
                    if (meta_channel == 2'd0)
                        meta_decoded3_q <= meta_decode3;
                    meta_use_rle_q <= meta_selected_use_rle;
                    meta_size_q <= meta_selected_size;
                    meta_words_q <= meta_selected_words;
                    case (meta_channel)
                        2'd0: begin
                            meta_decoded_q <= meta_decoded0_q;
                            meta_apply_enabled_q <=
                                active_ch_mask_q[0];
                        end
                        2'd1: begin
                            meta_decoded_q <= meta_decoded1_q;
                            meta_apply_enabled_q <=
                                active_ch_mask_q[1];
                        end
                        2'd2: begin
                            meta_decoded_q <= meta_decoded2_q;
                            meta_apply_enabled_q <=
                                active_ch_mask_q[2];
                        end
                        default: begin
                            meta_decoded_q <= meta_decoded3_q;
                            meta_apply_enabled_q <=
                                active_ch_mask_q[3];
                        end
                    endcase
                    meta_apply_channel <= meta_channel;
                    state <= ST_META_APPLY;
                end

                ST_META_APPLY: begin
                    if (meta_apply_enabled_q) begin
                        payload_bytes <= payload_bytes +
                                         {2'd0, meta_size_q};
                        frame_words <= frame_words +
                                       {2'd0, meta_words_q};
                        case (meta_apply_channel)
                                2'd0: begin
                                    meta0 <= meta_use_rle_q ?
                                             meta_decoded_q : 6'h3f;
                                    size0 <= meta_size_q;
                                    if (meta_use_rle_q)
                                        rle_mask[0] <= 1'b1;
                                end
                                2'd1: begin
                                    meta1 <= meta_use_rle_q ?
                                             meta_decoded_q : 6'h3f;
                                    size1 <= meta_size_q;
                                    if (meta_use_rle_q)
                                        rle_mask[1] <= 1'b1;
                                end
                                2'd2: begin
                                    meta2 <= meta_use_rle_q ?
                                             meta_decoded_q : 6'h3f;
                                    size2 <= meta_size_q;
                                    if (meta_use_rle_q)
                                        rle_mask[2] <= 1'b1;
                                end
                                default: begin
                                    meta3 <= meta_use_rle_q ?
                                             meta_decoded_q : 6'h3f;
                                    size3 <= meta_size_q;
                                    if (meta_use_rle_q)
                                        rle_mask[3] <= 1'b1;
                                end
                        endcase
                    end

                    if (meta_apply_channel == 2'd3) begin
                        state <= ST_CALC;
                    end else begin
                        meta_channel <= meta_apply_channel + 2'd1;
                        state <= ST_META_DECODE;
                    end
                end

                ST_CALC: begin
                    admission_ok_q <=
                        frame_free_words_q >= {4'd0, frame_words};
                    state <= ST_ADMIT;
                end

                ST_ADMIT: begin
                    if (!admission_ok_q) begin
                        capacity_stop <= 1'b1;
                    end else if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'hf7, active_slot_trigger,
                            active_source_synthetic_q, active_group_q,
                            active_ch_mask_q, active_block_id_q};
                        frame_word_count <= frame_word_count + 32'd1;
                        state <= ST_HDR1;
                    end
                end

                ST_HDR0: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'hf7, active_slot_trigger,
                            active_source_synthetic_q, active_group_q,
                            active_ch_mask_q, active_block_id_q};
                        frame_word_count <= frame_word_count + 32'd1;
                        state <= ST_HDR1;
                    end
                end

                ST_HDR1: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'he3, rle_mask,
                            active_slot_q[1:0], frame_words,
                            payload_bytes};
                        frame_word_count <= frame_word_count + 32'd1;
                        state <= ST_HDR2;
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {size3, size2, size1, size0};
                        frame_word_count <= frame_word_count + 32'd1;
                        payload_channel <= 2'd0;
                        read_issue_count <= 6'd0;
                        read_response_count <= 6'd0;
                        raw_word_valid <= 1'b0;
                        rle_started <= 1'b0;
                        rle_value <= 8'd0;
                        rle_length <= 8'd0;
                        rle_token_count <= 6'd0;
                        rle_scan_count_q <= 3'd0;
                        rle_scan_count_valid <= 1'b0;
                        rle_half_valid <= 1'b0;
                        rle_bundle_count_oh <= 4'b0001;
                        rle_pending_count <= 3'd0;
                        rle_outstanding_count <= 2'd0;
                        rle_scan_done <= 1'b0;
                        rle_pair_high_q <= 1'b0;
                        rle_processed_word_count_q <= 6'd0;
                        active_ch_mask_q <=
                            {1'b0, active_ch_mask_q[3:1]};
                        rle_mask <= {1'b0, rle_mask[3:1]};
                        if (!active_ch_mask_q[0]) begin
                            rle_mode_q <= 1'b0;
                            payload_channel <= 2'd1;
                            state <= ST_CH_SELECT;
                        end else if (rle_mask[0]) begin
                            rle_mode_q <= 1'b1;
                            read_issue_count <= 6'd1;
                            rle_outstanding_count <= 2'd1;
                            rle_channel_count <=
                                rle_channel_count + 16'd1;
                            ring_rd_en <= 1'b1;
                            ring_rd_channel_q <= 2'd0;
                            ring_rd_word_q <= 5'd0;
                            state <= ST_RLE_SCAN;
                        end else begin
                            rle_mode_q <= 1'b0;
                            read_issue_count <= 6'd1;
                            raw_channel_count <=
                                raw_channel_count + 16'd1;
                            ring_rd_en <= 1'b1;
                            ring_rd_channel_q <= 2'd0;
                            ring_rd_word_q <= 5'd0;
                            state <= ST_RAW_RUN;
                        end
                    end
                end

                ST_CH_SELECT: begin
                    read_issue_count <= 6'd0;
                    read_response_count <= 6'd0;
                    raw_word_valid <= 1'b0;
                    rle_started <= 1'b0;
                    rle_value <= 8'd0;
                    rle_length <= 8'd0;
                    rle_token_count <= 6'd0;
                    rle_scan_count_q <= 3'd0;
                    rle_scan_count_valid <= 1'b0;
                    rle_half_valid <= 1'b0;
                    rle_bundle_count_oh <= 4'b0001;
                    rle_pending_count <= 3'd0;
                    rle_outstanding_count <= 2'd0;
                    rle_scan_done <= 1'b0;
                    rle_pair_high_q <= 1'b0;
                    rle_processed_word_count_q <= 6'd0;
                    scan_compact_valid_q <= 1'b0;
                    scan_word_valid_q <= 1'b0;
                    active_ch_mask_q <=
                        {1'b0, active_ch_mask_q[3:1]};
                    rle_mask <= {1'b0, rle_mask[3:1]};
                    if (!active_ch_mask_q[0]) begin
                        rle_mode_q <= 1'b0;
                        if (payload_channel == 2'd3)
                            state <= ST_FRAME_DRAIN;
                        else
                            payload_channel <= payload_channel + 2'd1;
                    end else if (rle_mask[0]) begin
                        rle_mode_q <= 1'b1;
                        read_issue_count <= 6'd1;
                        rle_outstanding_count <= 2'd1;
                        rle_channel_count <= rle_channel_count + 16'd1;
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel;
                        ring_rd_word_q <= 5'd0;
                        state <= ST_RLE_SCAN;
                    end else begin
                        rle_mode_q <= 1'b0;
                        read_issue_count <= 6'd1;
                        raw_channel_count <= raw_channel_count + 16'd1;
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel;
                        ring_rd_word_q <= 5'd0;
                        state <= ST_RAW_RUN;
                    end
                end

                ST_RAW_RUN: begin
                    if ((read_issue_count < 6'd32) && frame_ready) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel;
                        ring_rd_word_q <= read_issue_count[4:0];
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    if (raw_emit_event) begin
                        frame_valid <= 1'b1;
                        frame_data <= raw_word_data;
                        frame_word_count <= frame_word_count + 32'd1;
                        raw_word_valid <= 1'b0;
                        read_response_count <= read_response_count + 6'd1;
                        if (read_response_count == 6'd31) begin
                            if (payload_channel == 2'd3)
                                state <= ST_FRAME_DRAIN;
                            else begin
                                payload_channel <= payload_channel + 2'd1;
                                state <= ST_CH_SELECT;
                            end
                        end
                    end

                    if (ring_response_valid_q) begin
                        if (raw_word_valid && !emit_can_load) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR LV9 C4 encoder: RAW response overrun");
                            $stop;
`endif
                        end else begin
                            raw_word_valid <= 1'b1;
                            raw_word_data <= ring_response_data_q[31:0];
                        end
                    end
                end

                ST_RLE_SCAN: begin
                    if (rle_issue_event) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_channel_q <= payload_channel;
                        ring_rd_word_q <= read_issue_count[4:0];
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    case ({rle_issue_event, ring_response_valid_q})
                        2'b10: rle_outstanding_count <=
                            rle_outstanding_count + 2'd1;
                        2'b01: rle_outstanding_count <=
                            rle_outstanding_count - 2'd1;
                        default: begin end
                    endcase

                    // A pair produces at most two completed runs, except for
                    // the final pair which may also close the last run. Drain
                    // the previous pair while the next pair is evaluated.
                    if (bundle_take_two) begin
                        frame_valid <= 1'b1;
                        frame_word_count <= frame_word_count + 32'd1;
                        if (rle_half_valid) begin
                            frame_data <= {bundle_token0,
                                           rle_half_token};
                            rle_half_token <= bundle_token1;
                            rle_half_valid <= 1'b1;
                        end else begin
                            frame_data <= {bundle_token1,
                                           bundle_token0};
                            rle_half_valid <= 1'b0;
                        end
                        rle_bundle_count_oh <=
                            rle_bundle_count_oh[3] ?
                                4'b0010 : 4'b0001;
                        rle_bundle_tokens <=
                            rle_bundle_tokens >> 32;
                    end else if (bundle_take_one) begin
                        rle_bundle_count_oh <= 4'b0001;
                        rle_bundle_tokens <=
                            rle_bundle_tokens >> 16;
                        if (rle_half_valid) begin
                            frame_valid <= 1'b1;
                            frame_data <= {bundle_token0,
                                           rle_half_token};
                            frame_word_count <= frame_word_count + 32'd1;
                            rle_half_valid <= 1'b0;
                        end else begin
                            rle_half_token <= bundle_token0;
                            rle_half_valid <= 1'b1;
                        end
                    end

                    if (rle_pair_result_load) begin
                        rle_bundle_count_oh <=
                            count_to_onehot(rle_pair_result_count);
                        rle_bundle_tokens <=
                            {32'd0, rle_pair_result_compact};
                    end

                    if (rle_pair_process) begin
                        rle_started <= 1'b1;
                        rle_value <= rle_pair_b1;
                        rle_length <= rle_pair_length_after1;
                        rle_token_count <= rle_token_count +
                                           {4'd0, rle_pair_token_count};
                        if (rle_pair_final)
                            rle_scan_done <= 1'b1;
                        if (rle_pair_high_q) begin
                            rle_pair_high_q <= 1'b0;
                            rle_processed_word_count_q <=
                                rle_processed_word_count_q + 6'd1;
                        end else begin
                            rle_pair_high_q <= 1'b1;
                        end
                    end

                    // Keep three read reservations to cover the three-cycle
                    // ring-model response latency.
                    // The explicit four-way update permits a response to
                    // replace a consumed word without an empty bubble.
                    if (ring_response_valid_q) begin
                        read_response_count <= read_response_count + 6'd1;
                    end

                    if (KEEP_RUNTIME_CHECKS &&
                        ring_response_valid_q &&
                        !rle_word_consume &&
                        rle_word_valid_q &&
                        rle_word_pending_valid_q) begin
                        encoder_error <= 1'b1;
`ifdef SIM
                        $display("ERROR LV9 C4 encoder: RLE word queue overflow");
                        $stop;
`endif
                    end

                    if (KEEP_RUNTIME_CHECKS && rle_word_consume &&
                        !rle_word_valid_q) begin
                        encoder_error <= 1'b1;
`ifdef SIM
                        $display("ERROR LV9 C4 encoder: RLE word queue underflow");
                        $stop;
`endif
                    end

                    if (rle_scan_done &&
                        (rle_outstanding_count == 2'd0) &&
                        (rle_word_buffer_count_q == 2'd0) &&
                        rle_bundle_count_oh[0] &&
                        !rle_pair_result_valid_q &&
                        !rle_pair_result2_valid_q &&
                        !ring_response_valid_q &&
                        !rle_word_valid_q &&
                        !rle_word_pending_valid_q) begin
                        if (rle_token_count != current_meta + 6'd1) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR LV9 C4 encoder: RLE token/meta mismatch expected=%0d got=%0d",
                                     current_meta + 6'd1,
                                     rle_token_count);
                            $stop;
`endif
                        end
                        if (!rle_half_valid || emit_can_load) begin
                            if (rle_half_valid) begin
                                frame_valid <= 1'b1;
                                frame_data <= {16'd0, rle_half_token};
                                frame_word_count <=
                                    frame_word_count + 32'd1;
                                rle_half_valid <= 1'b0;
                            end
                            if (payload_channel == 2'd3)
                                state <= ST_FRAME_DRAIN;
                            else begin
                                payload_channel <=
                                    payload_channel + 2'd1;
                                state <= ST_CH_SELECT;
                            end
                            rle_mode_q <= 1'b0;
                        end
                    end
                end

                ST_FRAME_DRAIN: begin
                    if (!frame_valid || frame_ready) begin
                        if ((frame_words_issued +
                             {7'd0, frame_valid && frame_ready}) !=
                            frame_words) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR LV9 C4 encoder: frame words expected=%0d got=%0d",
                                     frame_words, frame_words_issued);
                            $stop;
`endif
                        end
                        frame_count <= frame_count + 16'd1;
                        job_done <= 1'b1;
                        job_done_slot <= active_slot_q;
                        job_done_group <= active_group_q;
                        job_done_block_id <= active_block_id_q;
                        state <= ST_IDLE;
                    end
                end

                default: begin
                    encoder_error <= 1'b1;
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

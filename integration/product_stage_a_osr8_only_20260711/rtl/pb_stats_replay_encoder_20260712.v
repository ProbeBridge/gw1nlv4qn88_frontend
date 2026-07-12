`timescale 1ns / 1ps

// Global four-slot ownership and a single 32-bit replay encoder.
//
// E3 variable frame (all fields are 32-bit FIFO words):
//   W0 = {8'hf7, 1'b0, synthetic, group[1:0], ch_mask[3:0],
//         block_id[15:0]}
//   W1 = {8'he3, rle_mask[3:0], slot[1:0], frame_words[7:0],
//         payload_bytes[9:0]}
//   W2 = {size_ch3, size_ch2, size_ch1, size_ch0}
// Payload channels are ascending and individually 32-bit aligned.  RAW is
// 32 CM words.  RLE tokens are {value[7:0], len_minus1[7:0]}, first token in
// the low half-word.  A high half-word after an odd token count is padding.
module pb_stats_replay_encoder_20260712 (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable_cap,
    input  wire [3:0]   active_group_mask_cap,
    input  wire [3:0]   group_input_block_done,
    input  wire [3:0]   group_block_commit,
    output wire         slot_available_cap,
    output wire         next_block_permit_cap,
    output reg          producer_capacity_stop,
    output reg  [2:0]   producer_gray_cap,
    output wire [2:0]   producer_level_cap,

    input  wire [15:0]  channel_enable_fast,
    input  wire         source_synthetic_fast,
    input  wire [143:0] ring_rd_data,
    input  wire [3:0]   ring_rd_valid,
    output reg  [3:0]   ring_rd_en,
    output reg  [8:0]   ring_rd_addr,

    input  wire [11:0]  frame_free_words,
    input  wire         frame_ready,
    output reg          frame_valid,
    output reg  [31:0]  frame_data,

    output reg          capacity_stop,
    output wire         error,
    output reg  [2:0]   consumer_gray_fast,
    output wire [2:0]   consumer_level_fast,
    output reg  [31:0]  frame_word_count,
    output reg  [15:0]  frame_count,
    output reg  [15:0]  release_count,
    output reg  [15:0]  raw_channel_count,
    output reg  [15:0]  rle_channel_count
);
    localparam [4:0] ST_IDLE        = 5'd0;
    localparam [4:0] ST_GROUP       = 5'd1;
    localparam [4:0] ST_META_REQ    = 5'd2;
    localparam [4:0] ST_META_WAIT   = 5'd3;
    localparam [4:0] ST_CALC        = 5'd4;
    localparam [4:0] ST_WAIT_SPACE  = 5'd5;
    localparam [4:0] ST_HDR0        = 5'd6;
    localparam [4:0] ST_HDR1        = 5'd7;
    localparam [4:0] ST_HDR2        = 5'd8;
    localparam [4:0] ST_CH_SELECT   = 5'd9;
    localparam [4:0] ST_RAW_INIT    = 5'd10;
    localparam [4:0] ST_RAW_RUN     = 5'd11;
    localparam [4:0] ST_RLE_INIT    = 5'd12;
    localparam [4:0] ST_RLE_SCAN    = 5'd13;
    localparam [4:0] ST_RLE_EMIT    = 5'd14;
    localparam [4:0] ST_CH_DONE     = 5'd15;
    localparam [4:0] ST_FRAME_DRAIN = 5'd16;
    localparam [4:0] ST_GROUP_DONE  = 5'd17;
    localparam [4:0] ST_SLOT_DONE   = 5'd18;

    function [2:0] bin_to_gray3;
        input [2:0] value;
        begin
            bin_to_gray3 = (value >> 1) ^ value;
        end
    endfunction

    function [2:0] gray_to_bin3;
        input [2:0] value;
        begin
            gray_to_bin3[2] = value[2];
            gray_to_bin3[1] = value[2] ^ value[1];
            gray_to_bin3[0] = value[2] ^ value[1] ^ value[0];
        end
    endfunction

    function [3:0] mask_for_group;
        input [15:0] mask;
        input [1:0]  group_index;
        begin
            case (group_index)
                2'd0: mask_for_group = mask[3:0];
                2'd1: mask_for_group = mask[7:4];
                2'd2: mask_for_group = mask[11:8];
                default: mask_for_group = mask[15:12];
            endcase
        end
    endfunction

    function [7:0] size_from_meta;
        input [3:0] meta;
        begin
            if (meta == 4'hf) begin
                size_from_meta = 8'd128;
            end else begin
                size_from_meta = ({4'd0, meta} + 8'd1) << 1;
            end
        end
    endfunction

    function [7:0] words_for_size;
        input [7:0] size_bytes;
        begin
            words_for_size = (size_bytes + 8'd3) >> 2;
        end
    endfunction

    // Result = {started, value, length, token_count, token4..token0}.
    // token0 occupies result[15:0].
    function [99:0] scan_rle_word;
        input        started_in;
        input [7:0]  value_in;
        input [7:0]  length_in;
        input [31:0] word_in;
        input        final_word;
        integer k;
        reg started_v;
        reg [7:0] value_v;
        reg [7:0] length_v;
        reg [7:0] byte_v;
        reg [2:0] count_v;
        reg [79:0] tokens_v;
        begin
            started_v = started_in;
            value_v = value_in;
            length_v = length_in;
            count_v = 3'd0;
            tokens_v = 80'd0;
            for (k = 0; k < 4; k = k + 1) begin
                case (k)
                    0: byte_v = word_in[7:0];
                    1: byte_v = word_in[15:8];
                    2: byte_v = word_in[23:16];
                    default: byte_v = word_in[31:24];
                endcase
                if (!started_v) begin
                    started_v = 1'b1;
                    value_v = byte_v;
                    length_v = 8'd1;
                end else if (byte_v == value_v) begin
                    length_v = length_v + 8'd1;
                end else begin
                    case (count_v)
                        3'd0: tokens_v[15:0] = {value_v, length_v - 8'd1};
                        3'd1: tokens_v[31:16] = {value_v, length_v - 8'd1};
                        3'd2: tokens_v[47:32] = {value_v, length_v - 8'd1};
                        3'd3: tokens_v[63:48] = {value_v, length_v - 8'd1};
                        default: tokens_v[79:64] = {value_v, length_v - 8'd1};
                    endcase
                    count_v = count_v + 3'd1;
                    value_v = byte_v;
                    length_v = 8'd1;
                end
            end
            if (final_word && started_v) begin
                case (count_v)
                    3'd0: tokens_v[15:0] = {value_v, length_v - 8'd1};
                    3'd1: tokens_v[31:16] = {value_v, length_v - 8'd1};
                    3'd2: tokens_v[47:32] = {value_v, length_v - 8'd1};
                    3'd3: tokens_v[63:48] = {value_v, length_v - 8'd1};
                    default: tokens_v[79:64] = {value_v, length_v - 8'd1};
                endcase
                count_v = count_v + 3'd1;
                started_v = 1'b0;
            end
            scan_rle_word = {started_v, value_v, length_v,
                             count_v, tokens_v};
        end
    endfunction

    reg [2:0] producer_bin_cap;
    reg [2:0] consumer_gray_cap_meta;
    reg [2:0] consumer_gray_cap_sync;
    reg [3:0] commit_seen_cap;
    reg [3:0] input_done_seen_cap;
    reg       producer_error_cap;
    reg [15:0] producer_block_count_cap;

    wire [2:0] consumer_bin_cap_sync =
        gray_to_bin3(consumer_gray_cap_sync);
    assign producer_level_cap = producer_bin_cap - consumer_bin_cap_sync;
    assign slot_available_cap = (producer_level_cap < 3'd4);
    assign next_block_permit_cap = (producer_level_cap < 3'd3);
    wire [3:0] commit_seen_next = commit_seen_cap |
                                  (group_block_commit & active_group_mask_cap);
    wire [3:0] input_done_seen_next = input_done_seen_cap |
        (group_input_block_done & active_group_mask_cap);
    wire all_committed_now = (active_group_mask_cap != 4'd0) &&
        ((commit_seen_next & active_group_mask_cap) == active_group_mask_cap);
    wire all_input_done_now = (active_group_mask_cap != 4'd0) &&
        ((input_done_seen_next & active_group_mask_cap) ==
         active_group_mask_cap);

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            producer_bin_cap <= 3'd0;
            producer_gray_cap <= 3'd0;
            consumer_gray_cap_meta <= 3'd0;
            consumer_gray_cap_sync <= 3'd0;
            commit_seen_cap <= 4'd0;
            input_done_seen_cap <= 4'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
            producer_block_count_cap <= 16'd0;
        end else if (cap_clear) begin
            producer_bin_cap <= 3'd0;
            producer_gray_cap <= 3'd0;
            consumer_gray_cap_meta <= 3'd0;
            consumer_gray_cap_sync <= 3'd0;
            commit_seen_cap <= 4'd0;
            input_done_seen_cap <= 4'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
            producer_block_count_cap <= 16'd0;
        end else begin
            consumer_gray_cap_meta <= consumer_gray_fast;
            consumer_gray_cap_sync <= consumer_gray_cap_meta;

            // A force-stop may clear capture_enable before the four ring
            // serializers publish their final commit.  Always drain those
            // pulses; capture_enable only qualifies the early capacity stop.
            commit_seen_cap <= commit_seen_next;
            input_done_seen_cap <= input_done_seen_next;

            if (all_input_done_now) begin
                input_done_seen_cap <= 4'd0;
                if (capture_enable_cap && !next_block_permit_cap) begin
                    producer_capacity_stop <= 1'b1;
                end
            end

            if (all_committed_now) begin
                commit_seen_cap <= 4'd0;
                if (slot_available_cap) begin
                    producer_bin_cap <= producer_bin_cap + 3'd1;
                    producer_gray_cap <=
                        bin_to_gray3(producer_bin_cap + 3'd1);
                    producer_block_count_cap <=
                        producer_block_count_cap + 16'd1;
                end else begin
                    producer_error_cap <= 1'b1;
`ifdef SIM
                    $display("ERROR pb_stats_replay: producer overwrite");
                    $stop;
`endif
                end
            end
        end
    end

    reg [2:0] producer_gray_fast_meta;
    reg [2:0] producer_gray_fast_sync;
    reg       producer_error_fast_meta;
    reg       producer_error_fast_sync;
    reg [2:0] consumer_bin_fast;
    reg       encoder_error;
    reg [4:0] state;
    reg [1:0] active_group;
    reg [1:0] meta_channel;
    reg [1:0] payload_channel;
    reg [15:0] block_id;

    reg [3:0] meta0;
    reg [3:0] meta1;
    reg [3:0] meta2;
    reg [3:0] meta3;
    reg [7:0] size0;
    reg [7:0] size1;
    reg [7:0] size2;
    reg [7:0] size3;
    reg [3:0] rle_mask;
    reg [9:0] payload_bytes;
    reg [7:0] frame_words;
    reg [7:0] frame_words_issued;

    reg [5:0] read_issue_count;
    reg [5:0] read_response_count;
    reg       rle_started;
    reg [7:0] rle_value;
    reg [7:0] rle_length;
    reg [4:0] token_write_count;
    reg [4:0] token_total_count;
    reg [4:0] token_emit_index;
    reg [15:0] token_mem [0:14];

    wire [2:0] producer_bin_fast_sync =
        gray_to_bin3(producer_gray_fast_sync);
    assign consumer_level_fast = producer_bin_fast_sync - consumer_bin_fast;
    wire consumer_empty = (consumer_gray_fast == producer_gray_fast_sync);
    assign error = encoder_error | producer_error_fast_sync;

    wire [3:0] active_ch_mask =
        mask_for_group(channel_enable_fast, active_group);
    wire active_group_enabled = |active_ch_mask;
    wire [35:0] selected_ring_data =
        (active_group == 2'd0) ? ring_rd_data[35:0] :
        (active_group == 2'd1) ? ring_rd_data[71:36] :
        (active_group == 2'd2) ? ring_rd_data[107:72] :
                                 ring_rd_data[143:108];
    wire selected_ring_valid = ring_rd_valid[active_group];
    wire emit_can_load = !frame_valid || frame_ready;
    wire [99:0] rle_scan_result = scan_rle_word(
        rle_started, rle_value, rle_length,
        selected_ring_data[31:0], (read_response_count == 6'd31));
    wire [2:0] rle_bundle_count = rle_scan_result[82:80];
    wire [79:0] rle_bundle_tokens = rle_scan_result[79:0];
    wire [7:0] current_channel_size =
        (payload_channel == 2'd0) ? size0 :
        (payload_channel == 2'd1) ? size1 :
        (payload_channel == 2'd2) ? size2 : size3;
    wire [3:0] current_channel_meta =
        (payload_channel == 2'd0) ? meta0 :
        (payload_channel == 2'd1) ? meta1 :
        (payload_channel == 2'd2) ? meta2 : meta3;

    integer ti;
    always @(posedge fast_clk or posedge reset) begin
        if (reset) begin
            producer_gray_fast_meta <= 3'd0;
            producer_gray_fast_sync <= 3'd0;
            producer_error_fast_meta <= 1'b0;
            producer_error_fast_sync <= 1'b0;
            consumer_bin_fast <= 3'd0;
            consumer_gray_fast <= 3'd0;
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_group <= 2'd0;
            meta_channel <= 2'd0;
            payload_channel <= 2'd0;
            block_id <= 16'd0;
            meta0 <= 4'hf;
            meta1 <= 4'hf;
            meta2 <= 4'hf;
            meta3 <= 4'hf;
            size0 <= 8'd0;
            size1 <= 8'd0;
            size2 <= 8'd0;
            size3 <= 8'd0;
            rle_mask <= 4'd0;
            payload_bytes <= 10'd0;
            frame_words <= 8'd0;
            frame_words_issued <= 8'd0;
            read_issue_count <= 6'd0;
            read_response_count <= 6'd0;
            rle_started <= 1'b0;
            rle_value <= 8'd0;
            rle_length <= 8'd0;
            token_write_count <= 5'd0;
            token_total_count <= 5'd0;
            token_emit_index <= 5'd0;
            ring_rd_en <= 4'd0;
            ring_rd_addr <= 9'd0;
            frame_valid <= 1'b0;
            frame_data <= 32'd0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
            for (ti = 0; ti < 15; ti = ti + 1) begin
                token_mem[ti] <= 16'd0;
            end
        end else if (fast_clear) begin
            producer_gray_fast_meta <= 3'd0;
            producer_gray_fast_sync <= 3'd0;
            producer_error_fast_meta <= 1'b0;
            producer_error_fast_sync <= 1'b0;
            consumer_bin_fast <= 3'd0;
            consumer_gray_fast <= 3'd0;
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_group <= 2'd0;
            block_id <= 16'd0;
            ring_rd_en <= 4'd0;
            frame_valid <= 1'b0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
        end else begin
            producer_gray_fast_meta <= producer_gray_cap;
            producer_gray_fast_sync <= producer_gray_fast_meta;
            producer_error_fast_meta <= producer_error_cap;
            producer_error_fast_sync <= producer_error_fast_meta;
            ring_rd_en <= 4'd0;

            if (frame_valid && frame_ready) begin
                frame_valid <= 1'b0;
            end

            case (state)
                ST_IDLE: begin
                    if (!consumer_empty) begin
                        active_group <= 2'd0;
                        block_id <= release_count;
                        state <= ST_GROUP;
                    end
                end

                ST_GROUP: begin
                    if (!active_group_enabled) begin
                        if (active_group == 2'd3) begin
                            state <= ST_SLOT_DONE;
                        end else begin
                            active_group <= active_group + 2'd1;
                        end
                    end else begin
                        meta0 <= 4'hf;
                        meta1 <= 4'hf;
                        meta2 <= 4'hf;
                        meta3 <= 4'hf;
                        size0 <= 8'd0;
                        size1 <= 8'd0;
                        size2 <= 8'd0;
                        size3 <= 8'd0;
                        rle_mask <= 4'd0;
                        meta_channel <= 2'd0;
                        state <= ST_META_REQ;
                    end
                end

                ST_META_REQ: begin
                    // Disabled channels have no frame payload, so avoid the
                    // otherwise costly word31 round trip at sparse 800M
                    // profiles.
                    if (!active_ch_mask[meta_channel]) begin
                        if (meta_channel == 2'd3) begin
                            state <= ST_CALC;
                        end else begin
                            meta_channel <= meta_channel + 2'd1;
                        end
                    end else begin
                        ring_rd_en[active_group] <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         meta_channel, 5'd31};
                        state <= ST_META_WAIT;
                    end
                end

                ST_META_WAIT: begin
                    if (selected_ring_valid) begin
                        case (meta_channel)
                            2'd0: begin
                                meta0 <= selected_ring_data[35:32];
                                size0 <= active_ch_mask[0] ?
                                    size_from_meta(selected_ring_data[35:32]) :
                                    8'd0;
                                if (active_ch_mask[0] &&
                                    selected_ring_data[35:32] != 4'hf)
                                    rle_mask[0] <= 1'b1;
                            end
                            2'd1: begin
                                meta1 <= selected_ring_data[35:32];
                                size1 <= active_ch_mask[1] ?
                                    size_from_meta(selected_ring_data[35:32]) :
                                    8'd0;
                                if (active_ch_mask[1] &&
                                    selected_ring_data[35:32] != 4'hf)
                                    rle_mask[1] <= 1'b1;
                            end
                            2'd2: begin
                                meta2 <= selected_ring_data[35:32];
                                size2 <= active_ch_mask[2] ?
                                    size_from_meta(selected_ring_data[35:32]) :
                                    8'd0;
                                if (active_ch_mask[2] &&
                                    selected_ring_data[35:32] != 4'hf)
                                    rle_mask[2] <= 1'b1;
                            end
                            default: begin
                                meta3 <= selected_ring_data[35:32];
                                size3 <= active_ch_mask[3] ?
                                    size_from_meta(selected_ring_data[35:32]) :
                                    8'd0;
                                if (active_ch_mask[3] &&
                                    selected_ring_data[35:32] != 4'hf)
                                    rle_mask[3] <= 1'b1;
                            end
                        endcase
                        if (meta_channel == 2'd3) begin
                            state <= ST_CALC;
                        end else begin
                            meta_channel <= meta_channel + 2'd1;
                            state <= ST_META_REQ;
                        end
                    end
                end

                ST_CALC: begin
                    payload_bytes <= {2'd0, size0} + {2'd0, size1} +
                                     {2'd0, size2} + {2'd0, size3};
                    frame_words <= 8'd3 + words_for_size(size0) +
                                   words_for_size(size1) +
                                   words_for_size(size2) +
                                   words_for_size(size3);
                    state <= ST_WAIT_SPACE;
                end

                ST_WAIT_SPACE: begin
                    if (frame_free_words >= {4'd0, frame_words}) begin
                        frame_words_issued <= 8'd0;
                        state <= ST_HDR0;
                    end else begin
                        capacity_stop <= 1'b1;
                    end
                end

                ST_HDR0: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'hf7, 1'b0,
                            source_synthetic_fast, active_group,
                            active_ch_mask, block_id};
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        state <= ST_HDR1;
                    end
                end

                ST_HDR1: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'he3, rle_mask,
                                       consumer_bin_fast[1:0], frame_words,
                                       payload_bytes};
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        state <= ST_HDR2;
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {size3, size2, size1, size0};
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        payload_channel <= 2'd0;
                        state <= ST_CH_SELECT;
                    end
                end

                ST_CH_SELECT: begin
                    if (!active_ch_mask[payload_channel]) begin
                        state <= ST_CH_DONE;
                    end else if (rle_mask[payload_channel]) begin
                        state <= ST_RLE_INIT;
                    end else begin
                        state <= ST_RAW_INIT;
                    end
                end

                ST_RAW_INIT: begin
                    read_issue_count <= 6'd0;
                    read_response_count <= 6'd0;
                    raw_channel_count <= raw_channel_count + 16'd1;
                    state <= ST_RAW_RUN;
                end

                ST_RAW_RUN: begin
                    if ((read_issue_count < 6'd32) && frame_ready) begin
                        ring_rd_en[active_group] <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end
                    if (selected_ring_valid) begin
                        if (emit_can_load) begin
                            frame_valid <= 1'b1;
                            frame_data <= selected_ring_data[31:0];
                            frame_word_count <= frame_word_count + 32'd1;
                            frame_words_issued <= frame_words_issued + 8'd1;
                            read_response_count <= read_response_count + 6'd1;
                            if (read_response_count == 6'd31) begin
                                state <= ST_CH_DONE;
                            end
                        end else begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay: RAW response overrun");
                            $stop;
`endif
                        end
                    end
                end

                ST_RLE_INIT: begin
                    read_issue_count <= 6'd0;
                    read_response_count <= 6'd0;
                    rle_started <= 1'b0;
                    rle_value <= 8'd0;
                    rle_length <= 8'd0;
                    token_write_count <= 5'd0;
                    token_total_count <= 5'd0;
                    token_emit_index <= 5'd0;
                    rle_channel_count <= rle_channel_count + 16'd1;
                    state <= ST_RLE_SCAN;
                end

                ST_RLE_SCAN: begin
                    if (read_issue_count < 6'd32) begin
                        ring_rd_en[active_group] <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end
                    // Drain complete token pairs while later ring words are
                    // still being scanned.  The token array is bounded by the
                    // <16-run policy, so the read side never backpressures the
                    // BSRAM response pipeline.
                    if (emit_can_load &&
                        ((token_emit_index + 5'd1) < token_write_count)) begin
                        frame_valid <= 1'b1;
                        frame_data <= {
                            token_mem[token_emit_index + 5'd1],
                            token_mem[token_emit_index]
                        };
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        token_emit_index <= token_emit_index + 5'd2;
                    end
                    if (selected_ring_valid) begin
                        rle_started <= rle_scan_result[99];
                        rle_value <= rle_scan_result[98:91];
                        rle_length <= rle_scan_result[90:83];
                        read_response_count <= read_response_count + 6'd1;
                        if ((token_write_count + rle_bundle_count) <= 5'd15) begin
                            case (rle_bundle_count)
                                3'd5: token_mem[token_write_count + 5'd4] <=
                                    rle_bundle_tokens[79:64];
                                default: begin end
                            endcase
                            if (rle_bundle_count >= 3'd4)
                                token_mem[token_write_count + 5'd3] <=
                                    rle_bundle_tokens[63:48];
                            if (rle_bundle_count >= 3'd3)
                                token_mem[token_write_count + 5'd2] <=
                                    rle_bundle_tokens[47:32];
                            if (rle_bundle_count >= 3'd2)
                                token_mem[token_write_count + 5'd1] <=
                                    rle_bundle_tokens[31:16];
                            if (rle_bundle_count >= 3'd1)
                                token_mem[token_write_count] <=
                                    rle_bundle_tokens[15:0];
                            token_write_count <= token_write_count +
                                                 rle_bundle_count;
                        end else begin
                            encoder_error <= 1'b1;
                        end

                        if (read_response_count == 6'd31) begin
                            token_total_count <= token_write_count +
                                                 rle_bundle_count;
                            if ((token_write_count + rle_bundle_count) !=
                                ({1'b0, current_channel_meta} + 5'd1)) begin
                                encoder_error <= 1'b1;
`ifdef SIM
                                $display("ERROR pb_stats_replay: RLE token/meta mismatch");
                                $stop;
`endif
                            end
                            state <= ST_RLE_EMIT;
                        end
                    end
                end

                ST_RLE_EMIT: begin
                    if (emit_can_load &&
                        (token_emit_index < token_total_count)) begin
                        frame_valid <= 1'b1;
                        frame_data[15:0] <= token_mem[token_emit_index];
                        if ((token_emit_index + 5'd1) < token_total_count)
                            frame_data[31:16] <=
                                token_mem[token_emit_index + 5'd1];
                        else
                            frame_data[31:16] <= 16'd0;
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        token_emit_index <= token_emit_index + 5'd2;
                        if ((token_emit_index + 5'd2) >= token_total_count)
                            state <= ST_CH_DONE;
                    end
                end

                ST_CH_DONE: begin
                    if (payload_channel == 2'd3) begin
                        state <= ST_FRAME_DRAIN;
                    end else begin
                        payload_channel <= payload_channel + 2'd1;
                        state <= ST_CH_SELECT;
                    end
                end

                ST_FRAME_DRAIN: begin
                    if (!frame_valid) begin
                        if (frame_words_issued != frame_words) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay: frame word mismatch expected=%0d got=%0d",
                                     frame_words, frame_words_issued);
                            $stop;
`endif
                        end
                        frame_count <= frame_count + 16'd1;
                        state <= ST_GROUP_DONE;
                    end
                end

                ST_GROUP_DONE: begin
                    if (active_group == 2'd3) begin
                        state <= ST_SLOT_DONE;
                    end else begin
                        active_group <= active_group + 2'd1;
                        state <= ST_GROUP;
                    end
                end

                ST_SLOT_DONE: begin
                    consumer_bin_fast <= consumer_bin_fast + 3'd1;
                    consumer_gray_fast <=
                        bin_to_gray3(consumer_bin_fast + 3'd1);
                    release_count <= release_count + 16'd1;
                    state <= ST_IDLE;
                end

                default: begin
                    encoder_error <= 1'b1;
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

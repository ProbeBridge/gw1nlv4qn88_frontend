`timescale 1ns / 1ps

// Registered-response four-byte scanner with one five-token mini-bundle.
// The ring port can still return one word per clock; token construction starts
// from the registered response boundary to shorten the encoder output path.
module pb_stats_replay_encoder_c4_20260720 #(
    parameter integer TRIGGER_TAG_ENABLE = 1
) (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         cap_reset,
    input  wire         fast_reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable_cap,
    input  wire         trigger_enable_fast,
    input  wire         trigger_fired_fast,
    input  wire [1:0]   pretrigger_keep_fast,
    input  wire         input_block_done,
    input  wire         block_commit,
    output wire         slot_available_cap,
    output wire         next_block_permit_cap,
    output reg          producer_capacity_stop,
    output reg  [3:0]   producer_gray_cap,
    output wire [3:0]   producer_level_cap,

    input  wire [3:0]   channel_enable_fast,
    input  wire         source_synthetic_fast,
    input  wire [35:0]  ring_rd_data,
    input  wire         ring_rd_valid,
    output reg          ring_rd_en,
    output reg  [9:0]   ring_rd_addr,

    input  wire [11:0]  frame_free_words,
    input  wire         frame_ready,
    output reg          frame_valid,
    output reg  [31:0]  frame_data,

    output reg          capacity_stop,
    output wire         error,
    output reg  [3:0]   consumer_gray_fast,
    output wire [3:0]   consumer_level_fast,
    output reg  [31:0]  frame_word_count,
    output reg  [15:0]  frame_count,
    output reg  [15:0]  release_count,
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

    function [3:0] bin_to_gray_ptr;
        input [3:0] value;
        begin
            bin_to_gray_ptr = (value >> 1) ^ value;
        end
    endfunction

    function [3:0] gray_to_bin_ptr;
        input [3:0] value;
        integer bit_index;
        begin
            gray_to_bin_ptr[3] = value[3];
            for (bit_index = 2; bit_index >= 0; bit_index = bit_index - 1)
                gray_to_bin_ptr[bit_index] =
                    gray_to_bin_ptr[bit_index + 1] ^ value[bit_index];
        end
    endfunction

    function [15:0] first_bundle_token;
        input [4:0] mask;
        input [79:0] tokens;
        begin
            if (mask[0])
                first_bundle_token = tokens[15:0];
            else if (mask[1])
                first_bundle_token = tokens[31:16];
            else if (mask[2])
                first_bundle_token = tokens[47:32];
            else if (mask[3])
                first_bundle_token = tokens[63:48];
            else
                first_bundle_token = tokens[79:64];
        end
    endfunction

    function [4:0] drop_first_mask;
        input [4:0] mask;
        begin
            drop_first_mask = mask;
            if (mask[0])
                drop_first_mask[0] = 1'b0;
            else if (mask[1])
                drop_first_mask[1] = 1'b0;
            else if (mask[2])
                drop_first_mask[2] = 1'b0;
            else if (mask[3])
                drop_first_mask[3] = 1'b0;
            else
                drop_first_mask[4] = 1'b0;
        end
    endfunction

    function [2:0] popcount5;
        input [4:0] value;
        begin
            popcount5 = {2'd0, value[0]} + {2'd0, value[1]} +
                        {2'd0, value[2]} + {2'd0, value[3]} +
                        {2'd0, value[4]};
        end
    endfunction

    reg [3:0] producer_bin_cap;
    reg [3:0] consumer_gray_cap_meta;
    reg [3:0] consumer_gray_cap_sync;
    reg [3:0] consumer_bin_cap_q;
    reg       producer_error_cap;

    assign producer_level_cap = producer_bin_cap - consumer_bin_cap_q;
    assign slot_available_cap = producer_level_cap < 4'd8;
    assign next_block_permit_cap = producer_level_cap < 4'd7;

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            producer_bin_cap <= 4'd0;
            producer_gray_cap <= 4'd0;
            consumer_gray_cap_meta <= 4'd0;
            consumer_gray_cap_sync <= 4'd0;
            consumer_bin_cap_q <= 4'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
        end else if (cap_clear) begin
            producer_bin_cap <= 4'd0;
            producer_gray_cap <= 4'd0;
            consumer_gray_cap_meta <= 4'd0;
            consumer_gray_cap_sync <= 4'd0;
            consumer_bin_cap_q <= 4'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
        end else begin
            consumer_gray_cap_meta <= consumer_gray_fast;
            consumer_gray_cap_sync <= consumer_gray_cap_meta;
            consumer_bin_cap_q <= gray_to_bin_ptr(consumer_gray_cap_sync);

            if (input_block_done && capture_enable_cap &&
                !next_block_permit_cap)
                producer_capacity_stop <= 1'b1;

            if (block_commit) begin
                if (slot_available_cap) begin
                    producer_bin_cap <= producer_bin_cap + 4'd1;
                    producer_gray_cap <=
                        bin_to_gray_ptr(producer_bin_cap + 4'd1);
                end else begin
                    producer_error_cap <= 1'b1;
`ifdef SIM
                    $display("ERROR C4 lean encoder: producer overwrite");
                    $stop;
`endif
                end
            end
        end
    end

    reg [3:0] producer_gray_fast_meta;
    reg [3:0] producer_gray_fast_sync;
    reg [3:0] producer_bin_fast_q;
    reg       producer_error_fast_meta;
    reg       producer_error_fast_sync;
    reg [3:0] consumer_bin_fast;
    reg       encoder_error;
    reg [3:0] state;

    reg       active_slot_trigger;
    reg [3:0] active_ch_mask_q;
    reg [1:0] payload_channel;

    reg [1:0] meta_channel;
    reg       meta_word31;
    reg [35:0] meta_word30_q;
    reg [35:0] meta_word31_q;
    reg [1:0] meta_apply_channel;
    reg [5:0] meta_decoded_q;
    reg       meta_prefetch_pending;
    reg       meta_apply_done;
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

    reg [5:0] read_issue_count;
    reg [5:0] read_response_count;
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
    reg [4:0]  rle_bundle_mask;
    reg [79:0] rle_bundle_tokens;
    reg [1:0]  rle_outstanding_count;
    reg        rle_scan_done;
    reg        scan_word_valid_q;
    reg [31:0] scan_word_data_q;
    reg        scan_started_q;
    reg [7:0]  scan_prev_value_q;
    reg        scan_d0_q;
    reg        scan_d1_q;
    reg        scan_d2_q;
    reg        scan_d3_q;
    reg        scan_final_q;

    assign consumer_level_fast = producer_bin_fast_q - consumer_bin_fast;
    wire consumer_empty = consumer_gray_fast == producer_gray_fast_sync;
    assign error = encoder_error | producer_error_fast_sync;
    wire emit_can_load = !frame_valid || frame_ready;

    wire [5:0] current_meta =
        (payload_channel == 2'd0) ? meta0 :
        (payload_channel == 2'd1) ? meta1 :
        (payload_channel == 2'd2) ? meta2 : meta3;

    wire [2:0] meta_last_delta =
        {2'd0, (meta_word30_q[31:24] != meta_word31_q[7:0])} +
        {2'd0, (meta_word31_q[7:0] != meta_word31_q[15:8])} +
        {2'd0, (meta_word31_q[15:8] != meta_word31_q[23:16])} +
        {2'd0, (meta_word31_q[23:16] != meta_word31_q[31:24])};
    wire [3:0] meta_final_low =
        meta_word30_q[35:32] + {1'b0, meta_last_delta};
    wire [5:0] meta_decoded = meta_word31_q[34] ?
        6'h3f : {meta_word31_q[33:32], meta_final_low};
    wire [7:0] meta_size = (meta_decoded_q == 6'h3f) ?
        8'd128 : (({2'd0, meta_decoded_q} + 8'd1) << 1);
    wire [5:0] meta_words = (meta_decoded_q == 6'h3f) ?
        6'd32 : ({1'b0, meta_decoded_q[5:1]} + 6'd1);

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

    wire [2:0] bundle_count = popcount5(rle_bundle_mask);
    wire [15:0] bundle_token0 = first_bundle_token(
        rle_bundle_mask, rle_bundle_tokens);
    wire [4:0] bundle_mask_after1 = drop_first_mask(rle_bundle_mask);
    wire [15:0] bundle_token1 = first_bundle_token(
        bundle_mask_after1, rle_bundle_tokens);
    wire [4:0] bundle_mask_after2 = drop_first_mask(bundle_mask_after1);
    wire bundle_take_two = (bundle_count >= 3'd2) && emit_can_load;
    wire bundle_take_one = (bundle_count == 3'd1) &&
                           (!rle_half_valid || emit_can_load);
    wire [4:0] bundle_mask_after_take = bundle_take_two ?
        bundle_mask_after2 : (bundle_take_one ? bundle_mask_after1 :
                              rle_bundle_mask);
    wire bundle_dequeue = (rle_bundle_mask != 5'd0) &&
                          (bundle_mask_after_take == 5'd0);

    wire [15:0] scan_token0 = first_bundle_token(scan_mask, scan_tokens);
    wire [4:0] scan_mask_after1 = drop_first_mask(scan_mask);
    wire [15:0] scan_token1 = first_bundle_token(
        scan_mask_after1, scan_tokens);
    wire [4:0] scan_mask_after2 = drop_first_mask(scan_mask_after1);
    wire scan_take_two = (rle_bundle_mask == 5'd0) &&
                         scan_word_valid_q &&
                         (scan_count >= 3'd2) && emit_can_load;
    wire scan_take_one = (rle_bundle_mask == 5'd0) &&
                         scan_word_valid_q &&
                         (scan_count == 3'd1) &&
                         (!rle_half_valid || emit_can_load);
    wire [4:0] scan_mask_after_take = scan_take_two ? scan_mask_after2 :
        (scan_take_one ? scan_mask_after1 : scan_mask);

    wire rle_issue_event = (state == ST_RLE_SCAN) &&
        (read_issue_count < 6'd32) && frame_ready &&
        ((rle_outstanding_count < 2'd2) || ring_response_valid_q) &&
        (ring_response_valid_q ? !capture_dense :
         (popcount5(bundle_mask_after_take) <= 3'd2));

    always @(posedge fast_clk or posedge fast_reset) begin
        if (fast_reset) begin
            producer_gray_fast_meta <= 4'd0;
            producer_gray_fast_sync <= 4'd0;
            producer_bin_fast_q <= 4'd0;
            producer_error_fast_meta <= 1'b0;
            producer_error_fast_sync <= 1'b0;
            consumer_bin_fast <= 4'd0;
            consumer_gray_fast <= 4'd0;
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_slot_trigger <= 1'b0;
            active_ch_mask_q <= 4'd0;
            payload_channel <= 2'd0;
            meta_channel <= 2'd0;
            meta_word31 <= 1'b0;
            meta_word30_q <= 36'd0;
            meta_word31_q <= 36'd0;
            meta_apply_channel <= 2'd0;
            meta_decoded_q <= 6'h3f;
            meta_prefetch_pending <= 1'b0;
            meta_apply_done <= 1'b0;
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
            rle_bundle_mask <= 5'd0;
            rle_bundle_tokens <= 80'd0;
            rle_outstanding_count <= 2'd0;
            rle_scan_done <= 1'b0;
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
            ring_rd_addr <= 10'd0;
            frame_valid <= 1'b0;
            frame_data <= 32'd0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
        end else if (fast_clear) begin
            producer_gray_fast_meta <= 4'd0;
            producer_gray_fast_sync <= 4'd0;
            producer_bin_fast_q <= 4'd0;
            producer_error_fast_meta <= 1'b0;
            producer_error_fast_sync <= 1'b0;
            consumer_bin_fast <= 4'd0;
            consumer_gray_fast <= 4'd0;
            encoder_error <= 1'b0;
            capacity_stop <= 1'b0;
            state <= ST_IDLE;
            active_slot_trigger <= 1'b0;
            active_ch_mask_q <= 4'd0;
            meta_channel <= 2'd0;
            meta_word31 <= 1'b0;
            meta_word31_q <= 36'd0;
            meta_apply_channel <= 2'd0;
            meta_decoded_q <= 6'h3f;
            meta_prefetch_pending <= 1'b0;
            meta_apply_done <= 1'b0;
            frame_valid <= 1'b0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
            raw_word_valid <= 1'b0;
            rle_half_valid <= 1'b0;
            rle_bundle_mask <= 5'd0;
            rle_outstanding_count <= 2'd0;
            rle_scan_done <= 1'b0;
            scan_word_valid_q <= 1'b0;
            ring_response_valid_q <= 1'b0;
            ring_rd_en <= 1'b0;
        end else begin
            producer_gray_fast_meta <= producer_gray_cap;
            producer_gray_fast_sync <= producer_gray_fast_meta;
            producer_bin_fast_q <= gray_to_bin_ptr(producer_gray_fast_sync);
            producer_error_fast_meta <= producer_error_cap;
            producer_error_fast_sync <= producer_error_fast_meta;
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
                    if (!consumer_empty) begin
                        if (trigger_enable_fast && !trigger_fired_fast) begin
                            if (consumer_level_fast >
                                {2'd0, pretrigger_keep_fast}) begin
                                consumer_bin_fast <=
                                    consumer_bin_fast + 4'd1;
                                consumer_gray_fast <= bin_to_gray_ptr(
                                    consumer_bin_fast + 4'd1);
                                release_count <= release_count + 16'd1;
                            end
                        end else begin
                            active_slot_trigger <= TRIGGER_TAG_ENABLE ?
                                trigger_fired_fast : 1'b0;
                            active_ch_mask_q <= channel_enable_fast;
                            state <= ST_GROUP;
                        end
                    end
                end

                ST_GROUP: begin
                    if (!(|active_ch_mask_q)) begin
                        consumer_bin_fast <= consumer_bin_fast + 4'd1;
                        consumer_gray_fast <= bin_to_gray_ptr(
                            consumer_bin_fast + 4'd1);
                        release_count <= release_count + 16'd1;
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
                        state <= ST_META_REQ;
                    end
                end

                ST_META_REQ: begin
                    if (!active_ch_mask_q[meta_channel]) begin
                        if (meta_channel == 2'd3)
                            state <= ST_CALC;
                        else begin
                            meta_channel <= meta_channel + 2'd1;
                            meta_word31 <= 1'b0;
                        end
                    end else begin
                        ring_rd_en <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[2:0],
                                         meta_channel, 5'd30};
                        meta_word31 <= 1'b0;
                        state <= ST_META_WAIT;
                    end
                end

                ST_META_WAIT: begin
                    if (ring_response_valid_q) begin
                        if (!meta_word31) begin
                            meta_word30_q <= ring_response_data_q;
                            meta_word31 <= 1'b1;
                            ring_rd_en <= 1'b1;
                            ring_rd_addr <= {consumer_bin_fast[2:0],
                                             meta_channel, 5'd31};
                        end else begin
                            meta_word31_q <= ring_response_data_q;
                            meta_apply_channel <= meta_channel;
                            meta_apply_done <= 1'b0;
                            if (meta_channel != 2'd3) begin
                                meta_channel <= meta_channel + 2'd1;
                                if (active_ch_mask_q[
                                    meta_channel + 2'd1]) begin
                                    ring_rd_en <= 1'b1;
                                    ring_rd_addr <= {
                                        consumer_bin_fast[2:0],
                                        meta_channel + 2'd1, 5'd30};
                                    meta_prefetch_pending <= 1'b1;
                                end else begin
                                    meta_prefetch_pending <= 1'b0;
                                end
                            end else begin
                                meta_prefetch_pending <= 1'b0;
                            end
                            state <= ST_META_DECODE;
                        end
                    end
                end

                ST_META_DECODE: begin
                    meta_decoded_q <= meta_decoded;
                    state <= ST_META_APPLY;
                end

                ST_META_APPLY: begin
                    if (!meta_apply_done) begin
                        payload_bytes <= payload_bytes +
                                         {2'd0, meta_size};
                        frame_words <= frame_words +
                                       {2'd0, meta_words};
                        case (meta_apply_channel)
                                2'd0: begin
                                    meta0 <= meta_decoded_q;
                                    size0 <= meta_size;
                                    if (meta_decoded_q != 6'h3f)
                                        rle_mask[0] <= 1'b1;
                                end
                                2'd1: begin
                                    meta1 <= meta_decoded_q;
                                    size1 <= meta_size;
                                    if (meta_decoded_q != 6'h3f)
                                        rle_mask[1] <= 1'b1;
                                end
                                2'd2: begin
                                    meta2 <= meta_decoded_q;
                                    size2 <= meta_size;
                                    if (meta_decoded_q != 6'h3f)
                                        rle_mask[2] <= 1'b1;
                                end
                                default: begin
                                    meta3 <= meta_decoded_q;
                                    size3 <= meta_size;
                                    if (meta_decoded_q != 6'h3f)
                                        rle_mask[3] <= 1'b1;
                                end
                        endcase
                        meta_apply_done <= 1'b1;
                    end

                    if (meta_apply_channel == 2'd3) begin
                        state <= ST_CALC;
                    end else if (meta_prefetch_pending) begin
                        if (ring_response_valid_q) begin
                            meta_word30_q <= ring_response_data_q;
                            ring_rd_en <= 1'b1;
                            ring_rd_addr <= {consumer_bin_fast[2:0],
                                             meta_channel, 5'd31};
                            meta_word31 <= 1'b1;
                            meta_prefetch_pending <= 1'b0;
                            meta_apply_done <= 1'b0;
                            state <= ST_META_WAIT;
                        end
                    end else begin
                        meta_word31 <= 1'b0;
                        meta_apply_done <= 1'b0;
                        state <= ST_META_REQ;
                    end
                end

                ST_CALC: begin
                    if (frame_free_words >= {4'd0, frame_words})
                        state <= ST_HDR0;
                    else
                        capacity_stop <= 1'b1;
                end

                ST_HDR0: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {8'hf7, active_slot_trigger,
                            source_synthetic_fast, 2'b00,
                            active_ch_mask_q, release_count};
                        frame_word_count <= frame_word_count + 32'd1;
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
                        state <= ST_HDR2;
                    end
                end

                ST_HDR2: begin
                    if (emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {size3, size2, size1, size0};
                        frame_word_count <= frame_word_count + 32'd1;
                        payload_channel <= 2'd0;
                        state <= ST_CH_SELECT;
                    end
                end

                ST_CH_SELECT: begin
                    if (!active_ch_mask_q[payload_channel]) begin
                        if (payload_channel == 2'd3)
                            state <= ST_FRAME_DRAIN;
                        else
                            payload_channel <= payload_channel + 2'd1;
                    end else if (rle_mask[payload_channel]) begin
                        read_issue_count <= 6'd1;
                        read_response_count <= 6'd0;
                        rle_started <= 1'b0;
                        rle_value <= 8'd0;
                        rle_length <= 8'd0;
                        rle_token_count <= 6'd0;
                        rle_scan_count_q <= 3'd0;
                        rle_scan_count_valid <= 1'b0;
                        rle_half_valid <= 1'b0;
                        rle_bundle_mask <= 5'd0;
                        rle_outstanding_count <= 2'd1;
                        rle_scan_done <= 1'b0;
                        scan_word_valid_q <= 1'b0;
                        rle_channel_count <= rle_channel_count + 16'd1;
                        ring_rd_en <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[2:0],
                                         payload_channel, 5'd0};
                        state <= ST_RLE_SCAN;
                    end else begin
                        read_issue_count <= 6'd1;
                        read_response_count <= 6'd0;
                        raw_word_valid <= 1'b0;
                        raw_channel_count <= raw_channel_count + 16'd1;
                        ring_rd_en <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[2:0],
                                         payload_channel, 5'd0};
                        state <= ST_RAW_RUN;
                    end
                end

                ST_RAW_RUN: begin
                    if ((read_issue_count < 6'd32) && frame_ready) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[2:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    if (raw_word_valid && emit_can_load) begin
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
                            $display("ERROR C4 lean encoder: RAW response overrun");
                            $stop;
`endif
                        end else begin
                            raw_word_valid <= 1'b1;
                            raw_word_data <= ring_response_data_q[31:0];
                        end
                    end
                end

                ST_RLE_SCAN: begin
                    if (scan_word_valid_q)
                        scan_word_valid_q <= 1'b0;

                    if (rle_scan_count_valid) begin
                        rle_token_count <= rle_token_count +
                                           {3'd0, rle_scan_count_q};
                        rle_scan_count_valid <= 1'b0;
                    end

                    if (rle_issue_event) begin
                        ring_rd_en <= 1'b1;
                        ring_rd_addr <= {consumer_bin_fast[2:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    case ({rle_issue_event, ring_response_valid_q})
                        2'b10: rle_outstanding_count <=
                            rle_outstanding_count + 2'd1;
                        2'b01: rle_outstanding_count <=
                            rle_outstanding_count - 2'd1;
                        default: begin end
                    endcase

                    // Drain the current bundle first. A registered scan result
                    // may replace it only when this edge removes its tail.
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
                        rle_bundle_mask <= bundle_mask_after2;
                    end else if (bundle_take_one) begin
                        rle_bundle_mask <= bundle_mask_after1;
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

                    if (scan_word_valid_q) begin
                        rle_length <= scan_length_next;
                        rle_scan_count_q <= scan_count;
                        rle_scan_count_valid <= 1'b1;
                        if (scan_final_q)
                            rle_scan_done <= 1'b1;

                        if (rle_bundle_mask == 5'd0) begin
                            rle_bundle_mask <= scan_mask_after_take;
                            rle_bundle_tokens <= scan_tokens;
                            if (scan_take_two) begin
                                frame_valid <= 1'b1;
                                frame_word_count <=
                                    frame_word_count + 32'd1;
                                if (rle_half_valid) begin
                                    frame_data <= {scan_token0,
                                                   rle_half_token};
                                    rle_half_token <= scan_token1;
                                    rle_half_valid <= 1'b1;
                                end else begin
                                    frame_data <= {scan_token1,
                                                   scan_token0};
                                    rle_half_valid <= 1'b0;
                                end
                            end else if (scan_take_one) begin
                                if (rle_half_valid) begin
                                    frame_valid <= 1'b1;
                                    frame_data <= {scan_token0,
                                                   rle_half_token};
                                    frame_word_count <=
                                        frame_word_count + 32'd1;
                                    rle_half_valid <= 1'b0;
                                end else begin
                                    rle_half_token <= scan_token0;
                                    rle_half_valid <= 1'b1;
                                end
                            end
                        end else if (bundle_dequeue) begin
                            rle_bundle_mask <= scan_mask;
                            rle_bundle_tokens <= scan_tokens;
                        end else if (scan_mask != 5'd0) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR C4 mini-bundle pipe encoder: scan overlap old=%b new=%b",
                                     rle_bundle_mask, scan_mask);
                            $stop;
`endif
                        end
                    end

                    if (ring_response_valid_q) begin
                        read_response_count <= read_response_count + 6'd1;
                        rle_started <= 1'b1;
                        rle_value <= capture_b3;
                        scan_word_valid_q <= 1'b1;
                        scan_word_data_q <= ring_response_data_q[31:0];
                        scan_started_q <= rle_started;
                        scan_prev_value_q <= rle_value;
                        scan_d0_q <= capture_d0;
                        scan_d1_q <= capture_d1;
                        scan_d2_q <= capture_d2;
                        scan_d3_q <= capture_d3;
                        scan_final_q <=
                            (read_response_count == 6'd31);
                    end

                    if (rle_scan_done &&
                        (rle_outstanding_count == 2'd0) &&
                        (rle_bundle_mask == 5'd0) &&
                        !ring_response_valid_q &&
                        !scan_word_valid_q &&
                        !rle_scan_count_valid) begin
                        if (rle_token_count != current_meta + 6'd1) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR C4 mini-bundle pipe encoder: RLE token/meta mismatch expected=%0d got=%0d",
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
                        end
                    end
                end

                ST_FRAME_DRAIN: begin
                    if (!frame_valid) begin
                        if (frame_words_issued != frame_words) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR C4 lean encoder: frame words expected=%0d got=%0d",
                                     frame_words, frame_words_issued);
                            $stop;
`endif
                        end
                        frame_count <= frame_count + 16'd1;
                        consumer_bin_fast <= consumer_bin_fast + 4'd1;
                        consumer_gray_fast <= bin_to_gray_ptr(
                            consumer_bin_fast + 4'd1);
                        release_count <= release_count + 16'd1;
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

`timescale 1ns / 1ps

// Global four-slot ownership and a single 32-bit replay encoder.
//
// RAW retains the one-word-per-clock response path.  The RLE scanner accepts
// registered 32-bit CM words and finds all byte boundaries in parallel.  Each
// response creates at most one five-token bundle.  A four-entry bundle FIFO
// absorbs boundary bursts, while a one-token-per-clock head walker pairs
// tokens directly into frame words.  Flat words therefore scan continuously;
// only a genuinely boundary-dense burst can pause ring requests.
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
module pb_stats_replay_encoder_word_pipeline_20260712 (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable_cap,
    input  wire         trigger_enable_fast,
    input  wire         trigger_fired_fast,
    input  wire [1:0]   pretrigger_keep_fast,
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
    localparam [4:0] ST_RLE_RUN     = 5'd13;
    localparam [4:0] ST_RLE_DRAIN   = 5'd14;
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

    function [15:0] first_bundle_token;
        input [4:0]  mask;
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

    function [1:0] next_enabled_group;
        input [3:0] group_mask;
        input [1:0] current_group;
        begin
            case (current_group)
                2'd0: begin
                    if (group_mask[1])
                        next_enabled_group = 2'd1;
                    else if (group_mask[2])
                        next_enabled_group = 2'd2;
                    else
                        next_enabled_group = 2'd3;
                end
                2'd1: next_enabled_group = group_mask[2] ? 2'd2 : 2'd3;
                default: next_enabled_group = 2'd3;
            endcase
        end
    endfunction

    reg [2:0] producer_bin_cap;
    reg [2:0] consumer_gray_cap_meta;
    reg [2:0] consumer_gray_cap_sync;
    reg [2:0] consumer_bin_cap_q;
    reg       producer_error_cap;
    reg [15:0] producer_block_count_cap;

    assign producer_level_cap = producer_bin_cap - consumer_bin_cap_q;
    assign slot_available_cap = (producer_level_cap < 3'd4);
    assign next_block_permit_cap = (producer_level_cap < 3'd3);
    // The shared 16-channel ring emits one global done/commit pulse only
    // after all four physical banks have completed the same slot.
    wire shared_input_done_now = |group_input_block_done;
    wire shared_commit_now = |group_block_commit;

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            producer_bin_cap <= 3'd0;
            producer_gray_cap <= 3'd0;
            consumer_gray_cap_meta <= 3'd0;
            consumer_gray_cap_sync <= 3'd0;
            consumer_bin_cap_q <= 3'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
            producer_block_count_cap <= 16'd0;
        end else if (cap_clear) begin
            producer_bin_cap <= 3'd0;
            producer_gray_cap <= 3'd0;
            consumer_gray_cap_meta <= 3'd0;
            consumer_gray_cap_sync <= 3'd0;
            consumer_bin_cap_q <= 3'd0;
            producer_capacity_stop <= 1'b0;
            producer_error_cap <= 1'b0;
            producer_block_count_cap <= 16'd0;
        end else begin
            consumer_gray_cap_meta <= consumer_gray_fast;
            consumer_gray_cap_sync <= consumer_gray_cap_meta;
            consumer_bin_cap_q <= gray_to_bin3(consumer_gray_cap_sync);
            if (shared_input_done_now) begin
                if (capture_enable_cap && !next_block_permit_cap)
                    producer_capacity_stop <= 1'b1;
            end

            if (shared_commit_now) begin
                if (slot_available_cap) begin
                    producer_bin_cap <= producer_bin_cap + 3'd1;
                    producer_gray_cap <=
                        bin_to_gray3(producer_bin_cap + 3'd1);
                    producer_block_count_cap <=
                        producer_block_count_cap + 16'd1;
                end else begin
                    producer_error_cap <= 1'b1;
`ifdef SIM
                    $display("ERROR pb_stats_replay_word_pipeline: producer overwrite");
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
    reg [3:0] active_ch_mask_q;
    reg [1:0] payload_channel;
    reg [15:0] block_id;

    reg [5:0] meta0;
    reg [5:0] meta1;
    reg [5:0] meta2;
    reg [5:0] meta3;
    reg       meta_collecting_q;
    reg [1:0] meta_issue_channel;
    reg       meta_issue_word31;
    reg       meta_issue_done;
    reg       meta_tag0_valid;
    reg [2:0] meta_tag0;
    reg       meta_tag0_enabled;
    reg       meta_tag1_valid;
    reg [2:0] meta_tag1;
    reg       meta_tag1_enabled;
    reg       meta_response_valid_q;
    reg [2:0] meta_response_tag_q;
    reg       meta_response_enabled_q;
    reg [35:0] meta_response_data_q;
    reg [35:0] meta_word30_q;
    reg       meta_decoded_valid_q;
    reg [1:0] meta_decoded_tag_q;
    reg       meta_decoded_enabled_q;
    reg [5:0] meta_decoded_q;
    reg [3:0] meta_response_seen;
    reg       payload_enabled_q;
    reg       payload_rle_q;
    reg [5:0] payload_meta_q;
    reg [7:0] size0;
    reg [7:0] size1;
    reg [7:0] size2;
    reg [7:0] size3;
    reg [3:0] rle_mask;
    reg [9:0] payload_bytes;
    reg [7:0] frame_words;
    reg [7:0] frame_words_issued;
    reg       frame_length_match_q;
    reg [11:0] frame_free_words_q;

    reg [5:0] read_issue_count;
    reg [5:0] read_response_count;

    // Registered response stage.  Boundary arithmetic is isolated from the
    // ring/BSRAM output and can still accept a new response every clock.
    reg        scan_word_valid;
    reg [31:0] scan_word_data;
    reg [4:0]  scan_word_index;
    reg        scan_started;
    reg [7:0]  scan_prev_byte;
    reg [7:0]  scan_run_length;
    reg [5:0]  scan_token_count;
    reg        scan_done;
    reg        scan_bundle_valid_q;
    reg        scan_release_q;
    reg [4:0]  scan_bundle_mask_q;
    reg [79:0] scan_bundle_tokens_q;

    // Fixed head plus three tails retain four-bundle capacity. The mask is
    // also the remaining-token state, so no separate popcount is stored.
    // Each tail is {last, mask[4:0], tokens[79:0], first_token[15:0]}.
    reg [101:0] bundle_tail0_q;
    reg [101:0] bundle_tail1_q;
    reg [101:0] bundle_tail2_q;
    reg [4:0]  bundle_level_oh_q;
    // Simulation-visible occupancy mirror. Datapath control uses the one-hot
    // level so a binary comparator does not fan out across the wide FIFO.
    reg [2:0]  bundle_count_q;
    reg [4:0]  head_mask_q;
    reg [79:0] head_tokens_q;
    reg [15:0] head_token_q;
    reg        head_last_q;
    (* syn_keep = "true" *) reg rle_running_q;
    reg [2:0]  rle_reservation_count;
    reg        rle_half_valid;
    reg [15:0] rle_half_token;

    wire bundle_empty = bundle_level_oh_q[0];
    wire bundle_one = bundle_level_oh_q[1];
    wire bundle_more_than_one = |bundle_level_oh_q[4:2];
    wire bundle_full = bundle_level_oh_q[4];

    wire [2:0] producer_bin_fast_sync =
        gray_to_bin3(producer_gray_fast_sync);
    assign consumer_level_fast = producer_bin_fast_sync - consumer_bin_fast;
    wire consumer_empty = (consumer_gray_fast == producer_gray_fast_sync);
    assign error = encoder_error | producer_error_fast_sync;

    wire [3:0] active_ch_mask = active_ch_mask_q;
    wire [3:0] enabled_group_mask_fast = {
        |channel_enable_fast[15:12], |channel_enable_fast[11:8],
        |channel_enable_fast[7:4], |channel_enable_fast[3:0]};
    wire later_group_enabled =
        ((active_group < 2'd1) && enabled_group_mask_fast[1]) ||
        ((active_group < 2'd2) && enabled_group_mask_fast[2]) ||
        ((active_group < 2'd3) && enabled_group_mask_fast[3]);
    wire active_group_enabled = |active_ch_mask;
    wire [3:0] active_group_onehot =
        (active_group == 2'd0) ? 4'b0001 :
        (active_group == 2'd1) ? 4'b0010 :
        (active_group == 2'd2) ? 4'b0100 : 4'b1000;
    // Only one ring bank is requested at a time.  Select responses with the
    // returned one-hot valid instead of decoding active_group on the response
    // path; this removes active_group -> state from the fast critical path.
    wire [35:0] selected_ring_data =
        ({36{ring_rd_valid[0]}} & ring_rd_data[35:0]) |
        ({36{ring_rd_valid[1]}} & ring_rd_data[71:36]) |
        ({36{ring_rd_valid[2]}} & ring_rd_data[107:72]) |
        ({36{ring_rd_valid[3]}} & ring_rd_data[143:108]);
    wire selected_ring_valid = |ring_rd_valid;
    wire emit_can_load = !frame_valid || frame_ready;
    wire [5:0] current_channel_meta = payload_meta_q;
    wire next_payload_enabled =
        (payload_channel == 2'd0) ? active_ch_mask[1] :
        (payload_channel == 2'd1) ? active_ch_mask[2] :
                                    active_ch_mask[3];
    wire next_payload_rle =
        (payload_channel == 2'd0) ? rle_mask[1] :
        (payload_channel == 2'd1) ? rle_mask[2] : rle_mask[3];
    wire [5:0] next_payload_meta =
        (payload_channel == 2'd0) ? meta1 :
        (payload_channel == 2'd1) ? meta2 : meta3;
    wire [2:0] meta_last_delta =
        {2'd0, (meta_word30_q[31:24] != meta_response_data_q[7:0])} +
        {2'd0, (meta_response_data_q[7:0] !=
                meta_response_data_q[15:8])} +
        {2'd0, (meta_response_data_q[15:8] !=
                meta_response_data_q[23:16])} +
        {2'd0, (meta_response_data_q[23:16] !=
                meta_response_data_q[31:24])};
    // word31 already carries the final run_m1 high bits. Only the low nibble
    // needs the four last-byte boundary corrections from word30's base.
    wire [3:0] meta_final_low =
        meta_word30_q[35:32] + {1'b0, meta_last_delta};
    wire [5:0] meta_response_decoded = meta_response_data_q[34] ?
        6'h3f : {meta_response_data_q[33:32], meta_final_low};
    wire [7:0] meta_decoded_size = !meta_decoded_enabled_q ? 8'd0 :
        ((meta_decoded_q == 6'h3f) ? 8'd128 :
         (({2'd0, meta_decoded_q} + 8'd1) << 1));
    wire [5:0] meta_decoded_words = !meta_decoded_enabled_q ? 6'd0 :
        ((meta_decoded_q == 6'h3f) ? 6'd32 :
         ({1'b0, meta_decoded_q[5:1]} + 6'd1));
    wire [3:0] meta_response_onehot =
        meta_decoded_valid_q ?
        (4'b0001 << meta_decoded_tag_q) : 4'd0;
    wire [3:0] meta_response_seen_next =
        meta_response_seen | meta_response_onehot;
    wire [9:0] meta_payload_bytes_next = payload_bytes +
        {2'd0, meta_decoded_size};
    wire [7:0] meta_frame_words_next = frame_words +
        {2'd0, meta_decoded_words};
    wire meta_worst_case_space = frame_free_words_q >= 12'd131;

    wire [7:0] scan_b0 = scan_word_data[7:0];
    wire [7:0] scan_b1 = scan_word_data[15:8];
    wire [7:0] scan_b2 = scan_word_data[23:16];
    wire [7:0] scan_b3 = scan_word_data[31:24];
    wire scan_d0 = scan_started && (scan_b0 != scan_prev_byte);
    wire scan_d1 = (scan_b1 != scan_b0);
    wire scan_d2 = (scan_b2 != scan_b1);
    wire scan_d3 = (scan_b3 != scan_b2);
    wire scan_d4 = (scan_word_index == 5'd31);
    wire [4:0] scan_bundle_mask =
        {scan_d4, scan_d3, scan_d2, scan_d1, scan_d0};

    // Parallel segment lengths avoid the compact encoder's four-byte
    // dependency chain. Values are already encoded as len_minus1.
    wire [7:0] scan_len0 = scan_run_length - 8'd1;
    wire [7:0] scan_len1 = (scan_started && !scan_d0) ?
                            scan_run_length : 8'd0;
    wire [7:0] scan_len2 = scan_d1 ? 8'd0 :
        ((scan_started && !scan_d0) ?
            (scan_run_length + 8'd1) : 8'd1);
    wire [7:0] scan_len3 = scan_d2 ? 8'd0 :
        (scan_d1 ? 8'd1 :
            ((scan_started && !scan_d0) ?
                (scan_run_length + 8'd2) : 8'd2));
    wire [7:0] scan_len4 = scan_d3 ? 8'd0 :
        (scan_d2 ? 8'd1 :
            (scan_d1 ? 8'd2 :
                ((scan_started && !scan_d0) ?
                    (scan_run_length + 8'd3) : 8'd3)));
    wire [7:0] scan_run_length_next = scan_d3 ? 8'd1 :
        (scan_d2 ? 8'd2 :
            (scan_d1 ? 8'd3 :
                ((scan_d0 || !scan_started) ? 8'd4 :
                    (scan_run_length + 8'd4))));

    wire [15:0] scan_token0 = {scan_prev_byte, scan_len0};
    wire [15:0] scan_token1 = {scan_b0, scan_len1};
    wire [15:0] scan_token2 = {scan_b1, scan_len2};
    wire [15:0] scan_token3 = {scan_b2, scan_len3};
    wire [15:0] scan_token4 = {scan_b3, scan_len4};
    wire [79:0] scan_bundle_tokens = {
        scan_token4, scan_token3, scan_token2, scan_token1, scan_token0};

    wire [4:0] head_mask = head_mask_q;
    wire [79:0] head_tokens = head_tokens_q;
    reg [2:0] head_select;
    reg [4:0] head_mask_after;
    always @* begin
        head_select = 3'd0;
        if (head_mask[0]) begin
            head_select = 3'd0;
        end else if (head_mask[1]) begin
            head_select = 3'd1;
        end else if (head_mask[2]) begin
            head_select = 3'd2;
        end else if (head_mask[3]) begin
            head_select = 3'd3;
        end else if (head_mask[4]) begin
            head_select = 3'd4;
        end

        head_mask_after = head_mask;
        case (head_select)
            3'd0: head_mask_after[0] = 1'b0;
            3'd1: head_mask_after[1] = 1'b0;
            3'd2: head_mask_after[2] = 1'b0;
            3'd3: head_mask_after[3] = 1'b0;
            default: head_mask_after[4] = 1'b0;
        endcase
    end

    wire head_mask_after_last =
        (head_mask_after == 5'b00001) ||
        (head_mask_after == 5'b00010) ||
        (head_mask_after == 5'b00100) ||
        (head_mask_after == 5'b01000) ||
        (head_mask_after == 5'b10000);
    wire scan_bundle_last =
        (scan_bundle_mask_q == 5'b00001) ||
        (scan_bundle_mask_q == 5'b00010) ||
        (scan_bundle_mask_q == 5'b00100) ||
        (scan_bundle_mask_q == 5'b01000) ||
        (scan_bundle_mask_q == 5'b10000);

    wire rle_bundle_enqueue = scan_bundle_valid_q;
    wire rle_token_take = !bundle_empty &&
                           (!rle_half_valid || emit_can_load);
    wire rle_bundle_dequeue = rle_token_take &&
                              head_last_q;
    wire rle_bundle_accept = rle_bundle_enqueue &&
                             (!bundle_full || rle_bundle_dequeue);
    wire [101:0] scan_bundle_entry = {
        scan_bundle_last, scan_bundle_mask_q, scan_bundle_tokens_q,
        first_bundle_token(scan_bundle_mask_q, scan_bundle_tokens_q)};
    wire rle_can_issue = (read_issue_count < 6'd32) &&
                         (rle_reservation_count < 3'd6);
    wire rle_issue_event = rle_running_q && rle_can_issue;
    wire rle_scan_reservation_release = scan_release_q;
    wire rle_final_token_take = rle_bundle_dequeue && scan_done &&
        !scan_word_valid && bundle_one &&
        !rle_bundle_enqueue;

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
            active_ch_mask_q <= 4'd0;
            payload_channel <= 2'd0;
            block_id <= 16'd0;
            meta0 <= 6'h3f;
            meta1 <= 6'h3f;
            meta2 <= 6'h3f;
            meta3 <= 6'h3f;
            meta_collecting_q <= 1'b0;
            meta_issue_channel <= 2'd0;
            meta_issue_word31 <= 1'b0;
            meta_issue_done <= 1'b0;
            meta_tag0_valid <= 1'b0;
            meta_tag0 <= 3'd0;
            meta_tag0_enabled <= 1'b0;
            meta_tag1_valid <= 1'b0;
            meta_tag1 <= 3'd0;
            meta_tag1_enabled <= 1'b0;
            meta_response_valid_q <= 1'b0;
            meta_response_tag_q <= 3'd0;
            meta_response_enabled_q <= 1'b0;
            meta_response_data_q <= 36'd0;
            meta_word30_q <= 36'd0;
            meta_decoded_valid_q <= 1'b0;
            meta_decoded_tag_q <= 2'd0;
            meta_decoded_enabled_q <= 1'b0;
            meta_decoded_q <= 6'h3f;
            meta_response_seen <= 4'd0;
            payload_enabled_q <= 1'b0;
            payload_rle_q <= 1'b0;
            payload_meta_q <= 6'h3f;
            size0 <= 8'd0;
            size1 <= 8'd0;
            size2 <= 8'd0;
            size3 <= 8'd0;
            rle_mask <= 4'd0;
            payload_bytes <= 10'd0;
            frame_words <= 8'd0;
            frame_words_issued <= 8'd0;
            frame_length_match_q <= 1'b1;
            frame_free_words_q <= 12'd0;
            read_issue_count <= 6'd0;
            read_response_count <= 6'd0;
            scan_word_valid <= 1'b0;
            scan_word_data <= 32'd0;
            scan_word_index <= 5'd0;
            scan_started <= 1'b0;
            scan_prev_byte <= 8'd0;
            scan_run_length <= 8'd0;
            scan_token_count <= 6'd0;
            scan_done <= 1'b0;
            scan_bundle_valid_q <= 1'b0;
            scan_release_q <= 1'b0;
            scan_bundle_mask_q <= 5'd0;
            scan_bundle_tokens_q <= 80'd0;
            bundle_level_oh_q <= 5'b00001;
            bundle_count_q <= 3'd0;
            head_mask_q <= 5'd0;
            head_tokens_q <= 80'd0;
            head_token_q <= 16'd0;
            head_last_q <= 1'b0;
            rle_running_q <= 1'b0;
            rle_reservation_count <= 3'd0;
            rle_half_valid <= 1'b0;
            rle_half_token <= 16'd0;
            ring_rd_en <= 4'd0;
            ring_rd_addr <= 9'd0;
            frame_valid <= 1'b0;
            frame_data <= 32'd0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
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
            active_ch_mask_q <= 4'd0;
            block_id <= 16'd0;
            meta_collecting_q <= 1'b0;
            meta_issue_channel <= 2'd0;
            meta_issue_word31 <= 1'b0;
            meta_issue_done <= 1'b0;
            meta_tag0_valid <= 1'b0;
            meta_tag0_enabled <= 1'b0;
            meta_tag1_valid <= 1'b0;
            meta_tag1_enabled <= 1'b0;
            meta_response_valid_q <= 1'b0;
            meta_response_tag_q <= 3'd0;
            meta_response_enabled_q <= 1'b0;
            meta_response_data_q <= 36'd0;
            meta_word30_q <= 36'd0;
            meta_decoded_valid_q <= 1'b0;
            meta_decoded_tag_q <= 2'd0;
            meta_decoded_enabled_q <= 1'b0;
            meta_decoded_q <= 6'h3f;
            meta_response_seen <= 4'd0;
            payload_enabled_q <= 1'b0;
            payload_rle_q <= 1'b0;
            payload_meta_q <= 6'h3f;
            read_issue_count <= 6'd0;
            read_response_count <= 6'd0;
            scan_word_valid <= 1'b0;
            scan_started <= 1'b0;
            scan_run_length <= 8'd0;
            scan_token_count <= 6'd0;
            scan_done <= 1'b0;
            scan_bundle_valid_q <= 1'b0;
            scan_release_q <= 1'b0;
            scan_bundle_mask_q <= 5'd0;
            scan_bundle_tokens_q <= 80'd0;
            bundle_level_oh_q <= 5'b00001;
            bundle_count_q <= 3'd0;
            head_mask_q <= 5'd0;
            head_tokens_q <= 80'd0;
            head_token_q <= 16'd0;
            head_last_q <= 1'b0;
            rle_running_q <= 1'b0;
            rle_reservation_count <= 3'd0;
            rle_half_valid <= 1'b0;
            frame_valid <= 1'b0;
            frame_word_count <= 32'd0;
            frame_count <= 16'd0;
            release_count <= 16'd0;
            raw_channel_count <= 16'd0;
            rle_channel_count <= 16'd0;
            frame_free_words_q <= 12'd0;
            frame_length_match_q <= 1'b1;
        end else begin
            producer_gray_fast_meta <= producer_gray_cap;
            producer_gray_fast_sync <= producer_gray_fast_meta;
            producer_error_fast_meta <= producer_error_cap;
            producer_error_fast_sync <= producer_error_fast_meta;
            frame_free_words_q <= frame_free_words;
            frame_length_match_q <= (frame_words_issued == frame_words);
            ring_rd_en <= 4'd0;
            meta_response_valid_q <= 1'b0;
            meta_decoded_valid_q <= 1'b0;

            // Isolate the ring response from metadata reconstruction and
            // frame-length accumulation. The two tag stages align with the
            // registered BSRAM response.
            if (meta_collecting_q && selected_ring_valid) begin
                meta_response_valid_q <= meta_tag1_valid;
                meta_response_tag_q <= meta_tag1;
                meta_response_enabled_q <= meta_tag1_enabled;
                meta_response_data_q <= selected_ring_data;
                if (!meta_tag1_valid) begin
                    encoder_error <= 1'b1;
`ifdef SIM
                    $display("ERROR pb_stats_replay_word_pipeline: metadata response without tag");
                    $stop;
`endif
                end
            end

            // Metadata collection has its own one-bit phase flag so request,
            // tag, and response registers do not depend on the wide state
            // decoder. Channel0/word30 is issued by ST_GROUP.
            if (meta_collecting_q) begin
                meta_tag1_valid <= meta_tag0_valid;
                meta_tag1 <= meta_tag0;
                meta_tag1_enabled <= meta_tag0_enabled;
                meta_tag0_valid <= 1'b0;
                meta_tag0_enabled <= 1'b0;

                if (!meta_issue_done) begin
                    ring_rd_en <= active_group_onehot;
                    ring_rd_addr <= {consumer_bin_fast[1:0],
                                     meta_issue_channel,
                                     (meta_issue_word31 ?
                                      5'd31 : 5'd30)};
                    meta_tag0_valid <= 1'b1;
                    meta_tag0 <= {meta_issue_word31,
                                  meta_issue_channel};
                    meta_tag0_enabled <=
                        active_ch_mask[meta_issue_channel];
                    if (meta_issue_word31) begin
                        if (meta_issue_channel == 2'd3)
                            meta_issue_done <= 1'b1;
                        else begin
                            meta_issue_channel <=
                                meta_issue_channel + 2'd1;
                            meta_issue_word31 <= 1'b0;
                        end
                    end else begin
                        meta_issue_word31 <= 1'b1;
                    end
                end

                if (meta_response_valid_q) begin
                    if (!meta_response_tag_q[2]) begin
                        meta_word30_q <= meta_response_data_q;
                    end else begin
                        meta_decoded_valid_q <= 1'b1;
                        meta_decoded_tag_q <= meta_response_tag_q[1:0];
                        meta_decoded_enabled_q <=
                            meta_response_enabled_q;
                        meta_decoded_q <= meta_response_decoded;
                    end
                end

                // Decode/size/word-count are registered before accumulation.
                if (meta_decoded_valid_q) begin
                    meta_response_seen <= meta_response_seen_next;
                    payload_bytes <= meta_payload_bytes_next;
                    frame_words <= meta_frame_words_next;
                    if (meta_response_seen_next == 4'hf) begin
                        meta_collecting_q <= 1'b0;
                        if (meta_worst_case_space) begin
                            frame_words_issued <= 8'd0;
                            state <= ST_HDR0;
                        end else begin
                            // The registered exact total is visible in
                            // ST_CALC next cycle. This low-space path preserves
                            // atomic admission without slowing the empty-FIFO
                            // throughput path.
                            state <= ST_CALC;
                        end
                    end
                    case (meta_decoded_tag_q)
                        2'd0: begin
                            meta0 <= meta_decoded_q;
                            size0 <= meta_decoded_size;
                            if (meta_decoded_enabled_q &&
                                meta_decoded_q != 6'h3f)
                                rle_mask[0] <= 1'b1;
                        end
                        2'd1: begin
                            meta1 <= meta_decoded_q;
                            size1 <= meta_decoded_size;
                            if (meta_decoded_enabled_q &&
                                meta_decoded_q != 6'h3f)
                                rle_mask[1] <= 1'b1;
                        end
                        2'd2: begin
                            meta2 <= meta_decoded_q;
                            size2 <= meta_decoded_size;
                            if (meta_decoded_enabled_q &&
                                meta_decoded_q != 6'h3f)
                                rle_mask[2] <= 1'b1;
                        end
                        default: begin
                            meta3 <= meta_decoded_q;
                            size3 <= meta_decoded_size;
                            if (meta_decoded_enabled_q &&
                                meta_decoded_q != 6'h3f)
                                rle_mask[3] <= 1'b1;
                        end
                    endcase
                end
            end

            if (frame_valid && frame_ready)
                frame_valid <= 1'b0;
            // Response flags are one-cycle handoff registers.  Clear them
            // from their own valid state; the RLE-qualified action wires
            // below still decide whether they affect FIFO/credit state.
            if (scan_bundle_valid_q)
                scan_bundle_valid_q <= 1'b0;
            if (scan_release_q)
                scan_release_q <= 1'b0;

            // Bundle FIFO write and head walk are independent.  A token can
            // fill the low half even while frame_ready is low; consuming the
            // second token waits until the complete output word can advance.
            // A full FIFO may still accept when the current head drains on
            // the same edge because the new bundle fills the vacated tail2.
            if (rle_bundle_enqueue && !rle_bundle_accept) begin
                encoder_error <= 1'b1;
`ifdef SIM
                $display("ERROR pb_stats_replay_word_pipeline: bundle FIFO overflow");
                $stop;
`endif
            end

            if (rle_token_take) begin
                scan_token_count <= scan_token_count + 6'd1;
                if (!rle_half_valid) begin
                    if (rle_final_token_take && emit_can_load) begin
                        frame_valid <= 1'b1;
                        frame_data <= {16'd0, head_token_q};
                        frame_word_count <= frame_word_count + 32'd1;
                        frame_words_issued <= frame_words_issued + 8'd1;
                        rle_half_valid <= 1'b0;
                    end else begin
                        rle_half_token <= head_token_q;
                        rle_half_valid <= 1'b1;
                    end
                end else begin
                    frame_valid <= 1'b1;
                    frame_data <= {head_token_q, rle_half_token};
                    frame_word_count <= frame_word_count + 32'd1;
                    frame_words_issued <= frame_words_issued + 8'd1;
                    rle_half_valid <= 1'b0;
                end

                if (rle_bundle_dequeue) begin
                    if (bundle_more_than_one) begin
                        head_last_q <= bundle_tail0_q[101];
                        head_mask_q <= bundle_tail0_q[100:96];
                        head_tokens_q <= bundle_tail0_q[95:16];
                        head_token_q <= bundle_tail0_q[15:0];
                    end else begin
                        head_last_q <= 1'b0;
                        head_mask_q <= 5'd0;
                        head_tokens_q <= 80'd0;
                        head_token_q <= 16'd0;
                    end
                    // Entries beyond bundle_count are don't-care, so both
                    // shifts are unconditional and avoid count guards.
                    bundle_tail0_q <= bundle_tail1_q;
                    bundle_tail1_q <= bundle_tail2_q;
                end else begin
                    head_last_q <= head_mask_after_last;
                    head_mask_q <= head_mask_after;
                    head_token_q <= first_bundle_token(
                        head_mask_after, head_tokens_q);
                end
            end

            // Append after dequeue assignments so a full simultaneous D+E
            // shifts the old tails and fills the vacated tail2 on one edge.
            if (rle_bundle_accept) begin
                if ((!rle_bundle_dequeue && bundle_level_oh_q[0]) ||
                    (rle_bundle_dequeue && bundle_level_oh_q[1])) begin
                    head_last_q <= scan_bundle_last;
                    head_mask_q <= scan_bundle_mask_q;
                    head_tokens_q <= scan_bundle_tokens_q;
                    head_token_q <= scan_bundle_entry[15:0];
                end else if ((!rle_bundle_dequeue &&
                              bundle_level_oh_q[1]) ||
                             (rle_bundle_dequeue &&
                              bundle_level_oh_q[2])) begin
                    bundle_tail0_q <= scan_bundle_entry;
                end else if ((!rle_bundle_dequeue &&
                              bundle_level_oh_q[2]) ||
                             (rle_bundle_dequeue &&
                              bundle_level_oh_q[3])) begin
                    bundle_tail1_q <= scan_bundle_entry;
                end else if ((!rle_bundle_dequeue &&
                              bundle_level_oh_q[3]) ||
                             (rle_bundle_dequeue &&
                              bundle_level_oh_q[4])) begin
                    bundle_tail2_q <= scan_bundle_entry;
                end
            end

            case ({rle_bundle_accept,
                   rle_bundle_dequeue})
                2'b10: begin
                    bundle_level_oh_q <= bundle_level_oh_q << 1;
                    bundle_count_q <= bundle_count_q + 3'd1;
                end
                2'b01: begin
                    bundle_level_oh_q <= bundle_level_oh_q >> 1;
                    bundle_count_q <= bundle_count_q - 3'd1;
                end
                default: begin end
            endcase

            // One reservation follows a response from request, through the
            // response register, into a bundle.  It is released only when a
            // boundary-free word is discarded or a complete bundle drains.
            // This incremental credit avoids a counter-distance adder on the
            // ring request output path.
            case ({rle_issue_event, rle_scan_reservation_release,
                   rle_bundle_dequeue})
                3'b100: rle_reservation_count <=
                    rle_reservation_count + 3'd1;
                3'b010, 3'b001, 3'b111: rle_reservation_count <=
                    rle_reservation_count - 3'd1;
                3'b011: rle_reservation_count <=
                    rle_reservation_count - 3'd2;
                default: begin end
            endcase

            // scan_word_valid identifies the registered response consumed on
            // this edge.  Derive its complete scan result outside the state
            // case so state decoding is absent from these register inputs.
            // RAW responses may update this context, but cannot enqueue while
            // RAW is active; ST_CH_SELECT resets it before the next RLE scan.
            if (scan_word_valid && rle_running_q) begin
                scan_started <= 1'b1;
                scan_prev_byte <= scan_b3;
                scan_run_length <= scan_run_length_next;
                scan_bundle_valid_q <= (scan_bundle_mask != 5'd0);
                scan_release_q <= (scan_bundle_mask == 5'd0);
                scan_bundle_mask_q <= scan_bundle_mask;
                scan_bundle_tokens_q <= scan_bundle_tokens;
                if (scan_word_index == 5'd31)
                    scan_done <= 1'b1;
            end

            case (state)
                ST_IDLE: begin
                    if (!consumer_empty) begin
                        if (trigger_enable_fast && !trigger_fired_fast) begin
                            if (consumer_level_fast >
                                {1'b0, pretrigger_keep_fast}) begin
                                consumer_bin_fast <= consumer_bin_fast + 3'd1;
                                consumer_gray_fast <= bin_to_gray3(
                                    consumer_bin_fast + 3'd1);
                                release_count <= release_count + 16'd1;
                            end
                        end else begin
                            active_group <= 2'd0;
                            active_ch_mask_q <= channel_enable_fast[3:0];
                            block_id <= release_count;
                            state <= ST_GROUP;
                        end
                    end
                end

                ST_GROUP: begin
                    if (!active_group_enabled) begin
                        if (active_group == 2'd3)
                            state <= ST_SLOT_DONE;
                        else begin
                            active_group <= active_group + 2'd1;
                            case (active_group)
                                2'd0: active_ch_mask_q <=
                                    channel_enable_fast[7:4];
                                2'd1: active_ch_mask_q <=
                                    channel_enable_fast[11:8];
                                default: active_ch_mask_q <=
                                    channel_enable_fast[15:12];
                            endcase
                        end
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
                        meta_issue_channel <= 2'd0;
                        meta_issue_word31 <= 1'b1;
                        meta_issue_done <= 1'b0;
                        // Fold channel0/word30 into group setup. The seven
                        // remaining metadata requests start next cycle.
                        ring_rd_en <= active_group_onehot;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         2'd0, 5'd30};
                        meta_tag0_valid <= 1'b1;
                        meta_tag0 <= {1'b0, 2'd0};
                        meta_tag0_enabled <= active_ch_mask[0];
                        meta_tag1_valid <= 1'b0;
                        meta_tag1_enabled <= 1'b0;
                        meta_response_valid_q <= 1'b0;
                        meta_word30_q <= 36'd0;
                        meta_response_seen <= 4'd0;
                        meta_collecting_q <= 1'b1;
                        state <= ST_META_REQ;
                    end
                end

                ST_META_REQ: begin end

                ST_META_WAIT: state <= ST_META_REQ;

                ST_CALC: begin
                    if (frame_free_words_q >= {4'd0, frame_words}) begin
                        frame_words_issued <= 8'd0;
                        state <= ST_HDR0;
                    end else
                        capacity_stop <= 1'b1;
                end

                ST_WAIT_SPACE: state <= ST_CALC;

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
                        payload_enabled_q <= active_ch_mask[0];
                        payload_rle_q <= rle_mask[0];
                        payload_meta_q <= meta0;
                        state <= ST_CH_SELECT;
                    end
                end

                ST_CH_SELECT: begin
                    if (!payload_enabled_q) begin
                        state <= ST_CH_DONE;
                    end else if (payload_rle_q) begin
                        read_issue_count <= 6'd1;
                        read_response_count <= 6'd0;
                        scan_word_valid <= 1'b0;
                        scan_word_data <= 32'd0;
                        scan_word_index <= 5'd0;
                        scan_started <= 1'b0;
                        scan_prev_byte <= 8'd0;
                        scan_token_count <= 6'd0;
                        scan_done <= 1'b0;
                        scan_bundle_valid_q <= 1'b0;
                        scan_release_q <= 1'b0;
                        bundle_level_oh_q <= 5'b00001;
                        bundle_count_q <= 3'd0;
                        head_mask_q <= 5'd0;
                        head_tokens_q <= 80'd0;
                        head_token_q <= 16'd0;
                        head_last_q <= 1'b0;
                        rle_running_q <= 1'b1;
                        // The word0 request issued below owns one reservation.
                        rle_reservation_count <= 3'd1;
                        rle_half_valid <= 1'b0;
                        rle_channel_count <= rle_channel_count + 16'd1;
                        ring_rd_en <= active_group_onehot;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel, 5'd0};
                        state <= ST_RLE_RUN;
                    end else begin
                        rle_running_q <= 1'b0;
                        read_issue_count <= 6'd1;
                        read_response_count <= 6'd0;
                        scan_word_valid <= 1'b0;
                        scan_word_data <= 32'd0;
                        raw_channel_count <= raw_channel_count + 16'd1;
                        ring_rd_en <= active_group_onehot;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel, 5'd0};
                        state <= ST_RAW_RUN;
                    end
                end

                ST_RAW_INIT: begin
                    state <= ST_CH_SELECT;
                end

                ST_RAW_RUN: begin
                    if ((read_issue_count < 6'd32) && frame_ready) begin
                        ring_rd_en <= active_group_onehot;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    if (scan_word_valid) begin
                        if (emit_can_load) begin
                            frame_valid <= 1'b1;
                            frame_data <= scan_word_data;
                            frame_word_count <= frame_word_count + 32'd1;
                            frame_words_issued <= frame_words_issued + 8'd1;
                            read_response_count <=
                                read_response_count + 6'd1;
                            scan_word_valid <= 1'b0;
                            if (read_response_count == 6'd31) begin
                                // Fold ST_CH_DONE into the final registered
                                // RAW response so the response stage adds no
                                // channel-to-channel bubble.
                                if (payload_channel == 2'd3)
                                    state <= ST_FRAME_DRAIN;
                                else begin
                                    case (payload_channel)
                                        2'd0: begin
                                            payload_enabled_q <=
                                                active_ch_mask[1];
                                            payload_rle_q <= rle_mask[1];
                                            payload_meta_q <= meta1;
                                        end
                                        2'd1: begin
                                            payload_enabled_q <=
                                                active_ch_mask[2];
                                            payload_rle_q <= rle_mask[2];
                                            payload_meta_q <= meta2;
                                        end
                                        default: begin
                                            payload_enabled_q <=
                                                active_ch_mask[3];
                                            payload_rle_q <= rle_mask[3];
                                            payload_meta_q <= meta3;
                                        end
                                    endcase
                                    payload_channel <= payload_channel + 2'd1;
                                    state <= ST_CH_SELECT;
                                end
                            end
                        end
                    end

                    if (selected_ring_valid) begin
                        if (scan_word_valid && !emit_can_load) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay_word_pipeline: RAW response overrun");
                            $stop;
`endif
                        end else begin
                            scan_word_valid <= 1'b1;
                            scan_word_data <= selected_ring_data[31:0];
                        end
                    end
                end

                ST_RLE_INIT: begin
                    state <= ST_CH_SELECT;
                end

                ST_RLE_RUN: begin
                    if (rle_can_issue) begin
                        ring_rd_en <= active_group_onehot;
                        ring_rd_addr <= {consumer_bin_fast[1:0],
                                         payload_channel,
                                         read_issue_count[4:0]};
                        read_issue_count <= read_issue_count + 6'd1;
                    end

                    if (scan_word_valid)
                        scan_word_valid <= 1'b0;

                    if (selected_ring_valid) begin
                        scan_word_valid <= 1'b1;
                        scan_word_data <= selected_ring_data[31:0];
                        scan_word_index <= read_response_count[4:0];
                        read_response_count <= read_response_count + 6'd1;
                    end

                    if (rle_final_token_take) begin
                        rle_running_q <= 1'b0;
                        if (scan_token_count != current_channel_meta) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay_word_pipeline: final token/meta mismatch expected_before_final=%0d got=%0d",
                                     current_channel_meta,
                                     scan_token_count);
                            $stop;
`endif
                        end
                        if (payload_channel == 2'd3) begin
                            state <= ST_FRAME_DRAIN;
                        end else begin
                            payload_channel <= payload_channel + 2'd1;
                            payload_enabled_q <= next_payload_enabled;
                            payload_rle_q <= next_payload_rle;
                            payload_meta_q <= next_payload_meta;
                            state <= ST_CH_SELECT;
                        end
                    end else if (scan_done && !scan_word_valid &&
                        !scan_bundle_valid_q &&
                        bundle_empty) begin
                        rle_running_q <= 1'b0;
                        state <= ST_RLE_DRAIN;
                    end
                end

                ST_RLE_DRAIN: begin
                    if (emit_can_load) begin
                        if (scan_token_count !=
                            (current_channel_meta + 6'd1)) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay_word_pipeline: RLE token/meta mismatch expected=%0d got=%0d",
                                     (current_channel_meta + 6'd1),
                                     scan_token_count);
                            $stop;
`endif
                        end
                        if (rle_half_valid) begin
                            frame_valid <= 1'b1;
                            frame_data <= {16'd0, rle_half_token};
                            frame_word_count <= frame_word_count + 32'd1;
                            frame_words_issued <= frame_words_issued + 8'd1;
                            rle_half_valid <= 1'b0;
                        end
                        if (payload_channel == 2'd3) begin
                            state <= ST_FRAME_DRAIN;
                        end else begin
                            payload_channel <= payload_channel + 2'd1;
                            payload_enabled_q <= next_payload_enabled;
                            payload_rle_q <= next_payload_rle;
                            payload_meta_q <= next_payload_meta;
                            state <= ST_CH_SELECT;
                        end
                    end
                end

                ST_CH_DONE: begin
                    if (payload_channel == 2'd3)
                        state <= ST_FRAME_DRAIN;
                    else begin
                        case (payload_channel)
                            2'd0: begin
                                payload_enabled_q <= active_ch_mask[1];
                                payload_rle_q <= rle_mask[1];
                                payload_meta_q <= meta1;
                            end
                            2'd1: begin
                                payload_enabled_q <= active_ch_mask[2];
                                payload_rle_q <= rle_mask[2];
                                payload_meta_q <= meta2;
                            end
                            default: begin
                                payload_enabled_q <= active_ch_mask[3];
                                payload_rle_q <= rle_mask[3];
                                payload_meta_q <= meta3;
                            end
                        endcase
                        payload_channel <= payload_channel + 2'd1;
                        state <= ST_CH_SELECT;
                    end
                end

                ST_FRAME_DRAIN: begin
                    if (!frame_valid) begin
                        if (!frame_length_match_q) begin
                            encoder_error <= 1'b1;
`ifdef SIM
                            $display("ERROR pb_stats_replay_word_pipeline: frame word mismatch expected=%0d got=%0d",
                                     frame_words, frame_words_issued);
                            $stop;
`endif
                        end
                        frame_count <= frame_count + 16'd1;
                        if (later_group_enabled) begin
                            active_group <= next_enabled_group(
                                enabled_group_mask_fast, active_group);
                            case (next_enabled_group(
                                enabled_group_mask_fast, active_group))
                                2'd1: active_ch_mask_q <=
                                    channel_enable_fast[7:4];
                                2'd2: active_ch_mask_q <=
                                    channel_enable_fast[11:8];
                                default: active_ch_mask_q <=
                                    channel_enable_fast[15:12];
                            endcase
                            state <= ST_GROUP;
                        end else begin
                            consumer_bin_fast <= consumer_bin_fast + 3'd1;
                            consumer_gray_fast <=
                                bin_to_gray3(consumer_bin_fast + 3'd1);
                            release_count <= release_count + 16'd1;
                            state <= ST_IDLE;
                        end
                    end
                end

                ST_GROUP_DONE: begin
                    if (active_group == 2'd3)
                        state <= ST_SLOT_DONE;
                    else begin
                        active_group <= active_group + 2'd1;
                        case (active_group)
                            2'd0: active_ch_mask_q <=
                                channel_enable_fast[7:4];
                            2'd1: active_ch_mask_q <=
                                channel_enable_fast[11:8];
                            default: active_ch_mask_q <=
                                channel_enable_fast[15:12];
                        endcase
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

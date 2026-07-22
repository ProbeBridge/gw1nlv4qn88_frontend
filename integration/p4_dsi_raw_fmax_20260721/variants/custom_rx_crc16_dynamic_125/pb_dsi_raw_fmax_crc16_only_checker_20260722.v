`timescale 1ns / 1ps

module pb_dsi_crc16_segmented_counter_20260722 #(
    parameter integer WIDTH = 40,
    parameter integer HIGH_WIDTH = WIDTH - 16
) (
    input  wire             clk,
    input  wire             reset_n,
    input  wire             clear,
    input  wire             add_valid,
    input  wire [19:0]      add_value,
    output wire [WIDTH-1:0] value_now,
    output wire             settled
);
    reg [15:0] low_q;
    reg [HIGH_WIDTH-1:0] high_q;
    reg [4:0] pending_high_q;

    wire [16:0] low_sum_now =
        {1'b0, low_q} + {1'b0, add_value[15:0]};
    wire [4:0] next_high_delta =
        {1'b0, add_value[19:16]} + {4'd0, low_sum_now[16]};
    wire [HIGH_WIDTH-1:0] pending_high_extended =
        {{(HIGH_WIDTH - 5){1'b0}}, pending_high_q};

    assign value_now = {high_q, low_q};
    assign settled = pending_high_q == 5'd0;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            low_q <= 16'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_high_q <= 5'd0;
        end else if (clear) begin
            low_q <= 16'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_high_q <= 5'd0;
        end else begin
            if (pending_high_q != 5'd0) begin
                high_q <= high_q + pending_high_extended;
            end
            if (add_valid) begin
                low_q <= low_sum_now[15:0];
                pending_high_q <= next_high_delta;
            end else begin
                pending_high_q <= 5'd0;
            end
        end
    end
endmodule

module pb_dsi_crc16_unit_counter_20260722 #(
    parameter integer WIDTH = 32,
    parameter integer HIGH_WIDTH = WIDTH - 4
) (
    input  wire             clk,
    input  wire             reset_n,
    input  wire             clear,
    input  wire             increment,
    output wire [WIDTH-1:0] value_now,
    output wire             settled
);
    reg [3:0] low_q;
    reg [HIGH_WIDTH-1:0] high_q;
    reg [6:0] pending_carry_q;

    assign value_now = {high_q, low_q};
    assign settled = !(|pending_carry_q) && !(increment && (&low_q));

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            low_q <= 4'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_carry_q <= 7'd0;
        end else if (clear) begin
            low_q <= 4'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_carry_q <= 7'd0;
        end else begin
            pending_carry_q[0] <= increment && (&low_q);
            pending_carry_q[1] <= pending_carry_q[0] && (&high_q[3:0]);
            pending_carry_q[2] <= pending_carry_q[1] && (&high_q[7:4]);
            pending_carry_q[3] <= pending_carry_q[2] && (&high_q[11:8]);
            pending_carry_q[4] <= pending_carry_q[3] && (&high_q[15:12]);
            pending_carry_q[5] <= pending_carry_q[4] && (&high_q[19:16]);
            pending_carry_q[6] <= pending_carry_q[5] && (&high_q[23:20]);
            if (increment) low_q <= low_q + 4'd1;
            if (pending_carry_q[0]) high_q[3:0] <= high_q[3:0] + 4'd1;
            if (pending_carry_q[1]) high_q[7:4] <= high_q[7:4] + 4'd1;
            if (pending_carry_q[2]) high_q[11:8] <= high_q[11:8] + 4'd1;
            if (pending_carry_q[3]) high_q[15:12] <= high_q[15:12] + 4'd1;
            if (pending_carry_q[4]) high_q[19:16] <= high_q[19:16] + 4'd1;
            if (pending_carry_q[5]) high_q[23:20] <= high_q[23:20] + 4'd1;
            if (pending_carry_q[6]) high_q[27:24] <= high_q[27:24] + 4'd1;
        end
    end
endmodule

// CRC16-only Fmax profile. It verifies every payload word through the CSI-2
// line CRC while omitting the raw sequence popcount datapath.
module pb_dsi_raw_fmax_checker_20260721 (
    input  wire        byte_clk,
    input  wire        reset_n,
    input  wire [7:0]  data0,
    input  wire [7:0]  data1,
    input  wire [15:0] expected_wc_async,
    input  wire        link_clear_toggle_async,
    input  wire        stats_clear_toggle_async,
    input  wire        snapshot_req_toggle_async,
    output wire        parser_active,
    output reg         error_sticky,
    output reg  [23:0] byte_count_gray,
    output reg  [15:0] sot_count_gray,
    output reg         snapshot_ack_toggle,
    output reg  [63:0] snap_byteclk_edges,
    output reg  [63:0] snap_sot_count,
    output reg  [63:0] snap_target_packets,
    output reg  [63:0] snap_dsi_payload_bytes,
    output reg  [63:0] snap_good_user_bytes,
    output reg  [63:0] snap_crc16_fail,
    output reg  [63:0] snap_bit_errors,
    output reg  [63:0] snap_bits_checked,
    output reg  [63:0] snap_protocol_errors
);
    localparam [3:0] ST_SEARCH  = 4'b0001;
    localparam [3:0] ST_SCAN    = 4'b0010;
    localparam [3:0] ST_PAYLOAD = 4'b0100;
    localparam [3:0] ST_CRC     = 4'b1000;

    function [5:0] dsi_header_ecc;
        input [23:0] d;
        begin
            dsi_header_ecc[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^
                d[7] ^ d[10] ^ d[11] ^ d[13] ^ d[16] ^ d[20] ^ d[21] ^
                d[22] ^ d[23];
            dsi_header_ecc[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^
                d[8] ^ d[10] ^ d[12] ^ d[14] ^ d[17] ^ d[20] ^ d[21] ^
                d[22] ^ d[23];
            dsi_header_ecc[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^
                d[9] ^ d[11] ^ d[12] ^ d[15] ^ d[18] ^ d[20] ^ d[21] ^
                d[22];
            dsi_header_ecc[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^
                d[9] ^ d[13] ^ d[14] ^ d[15] ^ d[19] ^ d[20] ^ d[21] ^
                d[23];
            dsi_header_ecc[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^
                d[9] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[20] ^ d[22] ^
                d[23];
            dsi_header_ecc[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^
                d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[21] ^ d[22] ^
                d[23];
        end
    endfunction

    function [15:0] csi2_crc16_word_parallel;
        input [15:0] crc_in;
        input [15:0] word;
        begin
            csi2_crc16_word_parallel[0] = crc_in[4] ^ crc_in[5] ^ crc_in[8] ^ crc_in[12] ^ word[4] ^ word[5] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[1] = crc_in[5] ^ crc_in[6] ^ crc_in[9] ^ crc_in[13] ^ word[5] ^ word[6] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[2] = crc_in[6] ^ crc_in[7] ^ crc_in[10] ^ crc_in[14] ^ word[6] ^ word[7] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[3] = crc_in[0] ^ crc_in[7] ^ crc_in[8] ^ crc_in[11] ^ crc_in[15] ^ word[0] ^ word[7] ^ word[8] ^ word[11] ^ word[15];
            csi2_crc16_word_parallel[4] = crc_in[0] ^ crc_in[1] ^ crc_in[4] ^ crc_in[5] ^ crc_in[9] ^ word[0] ^ word[1] ^ word[4] ^ word[5] ^ word[9];
            csi2_crc16_word_parallel[5] = crc_in[1] ^ crc_in[2] ^ crc_in[5] ^ crc_in[6] ^ crc_in[10] ^ word[1] ^ word[2] ^ word[5] ^ word[6] ^ word[10];
            csi2_crc16_word_parallel[6] = crc_in[0] ^ crc_in[2] ^ crc_in[3] ^ crc_in[6] ^ crc_in[7] ^ crc_in[11] ^ word[0] ^ word[2] ^ word[3] ^ word[6] ^ word[7] ^ word[11];
            csi2_crc16_word_parallel[7] = crc_in[0] ^ crc_in[1] ^ crc_in[3] ^ crc_in[4] ^ crc_in[7] ^ crc_in[8] ^ crc_in[12] ^ word[0] ^ word[1] ^ word[3] ^ word[4] ^ word[7] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[8] = crc_in[0] ^ crc_in[1] ^ crc_in[2] ^ crc_in[4] ^ crc_in[5] ^ crc_in[8] ^ crc_in[9] ^ crc_in[13] ^ word[0] ^ word[1] ^ word[2] ^ word[4] ^ word[5] ^ word[8] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[9] = crc_in[1] ^ crc_in[2] ^ crc_in[3] ^ crc_in[5] ^ crc_in[6] ^ crc_in[9] ^ crc_in[10] ^ crc_in[14] ^ word[1] ^ word[2] ^ word[3] ^ word[5] ^ word[6] ^ word[9] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[10] = crc_in[2] ^ crc_in[3] ^ crc_in[4] ^ crc_in[6] ^ crc_in[7] ^ crc_in[10] ^ crc_in[11] ^ crc_in[15] ^ word[2] ^ word[3] ^ word[4] ^ word[6] ^ word[7] ^ word[10] ^ word[11] ^ word[15];
            csi2_crc16_word_parallel[11] = crc_in[0] ^ crc_in[3] ^ crc_in[7] ^ crc_in[11] ^ word[0] ^ word[3] ^ word[7] ^ word[11];
            csi2_crc16_word_parallel[12] = crc_in[0] ^ crc_in[1] ^ crc_in[4] ^ crc_in[8] ^ crc_in[12] ^ word[0] ^ word[1] ^ word[4] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[13] = crc_in[1] ^ crc_in[2] ^ crc_in[5] ^ crc_in[9] ^ crc_in[13] ^ word[1] ^ word[2] ^ word[5] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[14] = crc_in[2] ^ crc_in[3] ^ crc_in[6] ^ crc_in[10] ^ crc_in[14] ^ word[2] ^ word[3] ^ word[6] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[15] = crc_in[3] ^ crc_in[4] ^ crc_in[7] ^ crc_in[11] ^ crc_in[15] ^ word[3] ^ word[4] ^ word[7] ^ word[11] ^ word[15];
        end
    endfunction

    // The 16-bit CSI-2 update matrix applies the same linear transform to
    // crc_in and word. Precomputing the word term one parser stage earlier
    // removes an XOR level from the recurrence path.
    function [15:0] crc16_linear_transform;
        input [15:0] value;
        begin
            crc16_linear_transform[0] = value[4] ^ value[5] ^ value[8] ^ value[12];
            crc16_linear_transform[1] = value[5] ^ value[6] ^ value[9] ^ value[13];
            crc16_linear_transform[2] = value[6] ^ value[7] ^ value[10] ^ value[14];
            crc16_linear_transform[3] = value[0] ^ value[7] ^ value[8] ^ value[11] ^ value[15];
            crc16_linear_transform[4] = value[0] ^ value[1] ^ value[4] ^ value[5] ^ value[9];
            crc16_linear_transform[5] = value[1] ^ value[2] ^ value[5] ^ value[6] ^ value[10];
            crc16_linear_transform[6] = value[0] ^ value[2] ^ value[3] ^ value[6] ^ value[7] ^ value[11];
            crc16_linear_transform[7] = value[0] ^ value[1] ^ value[3] ^ value[4] ^ value[7] ^ value[8] ^ value[12];
            crc16_linear_transform[8] = value[0] ^ value[1] ^ value[2] ^ value[4] ^ value[5] ^ value[8] ^ value[9] ^ value[13];
            crc16_linear_transform[9] = value[1] ^ value[2] ^ value[3] ^ value[5] ^ value[6] ^ value[9] ^ value[10] ^ value[14];
            crc16_linear_transform[10] = value[2] ^ value[3] ^ value[4] ^ value[6] ^ value[7] ^ value[10] ^ value[11] ^ value[15];
            crc16_linear_transform[11] = value[0] ^ value[3] ^ value[7] ^ value[11];
            crc16_linear_transform[12] = value[0] ^ value[1] ^ value[4] ^ value[8] ^ value[12];
            crc16_linear_transform[13] = value[1] ^ value[2] ^ value[5] ^ value[9] ^ value[13];
            crc16_linear_transform[14] = value[2] ^ value[3] ^ value[6] ^ value[10] ^ value[14];
            crc16_linear_transform[15] = value[3] ^ value[4] ^ value[7] ^ value[11] ^ value[15];
        end
    endfunction

    (* syn_keep = "true" *) reg [15:0] expected_wc_meta;
    (* syn_keep = "true" *) reg [15:0] expected_wc_sync;
    reg [15:0] expected_wc_q;
    reg [15:0] expected_header_word0_q;
    reg [15:0] expected_header_word1_q;
    reg [14:0] expected_words_after_first_q;
    reg expected_wc_valid_q;
    reg expected_wc_eq4_q;
    (* syn_keep = "true" *) reg link_clear_meta;
    (* syn_keep = "true" *) reg link_clear_sync;
    (* syn_keep = "true" *) reg stats_clear_meta;
    (* syn_keep = "true" *) reg stats_clear_sync;
    (* syn_keep = "true" *) reg snapshot_req_meta;
    (* syn_keep = "true" *) reg snapshot_req_sync;
    reg link_clear_seen;
    reg stats_clear_seen;
    reg snapshot_req_seen;
    wire link_clear_event = link_clear_sync ^ link_clear_seen;
    wire stats_clear_event = stats_clear_sync ^ stats_clear_seen;
    wire snapshot_req_event = snapshot_req_sync ^ snapshot_req_seen;

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            expected_wc_meta <= 16'd2048;
            expected_wc_sync <= 16'd2048;
            expected_wc_q <= 16'd2048;
            expected_header_word0_q <= {8'h00, 8'h0e};
            expected_header_word1_q <=
                {2'b00, dsi_header_ecc({16'd2048, 8'h0e}), 8'h08};
            expected_words_after_first_q <= 15'd1023;
            expected_wc_valid_q <= 1'b1;
            expected_wc_eq4_q <= 1'b0;
            link_clear_meta <= 1'b0;
            link_clear_sync <= 1'b0;
            stats_clear_meta <= 1'b0;
            stats_clear_sync <= 1'b0;
            snapshot_req_meta <= 1'b0;
            snapshot_req_sync <= 1'b0;
            link_clear_seen <= 1'b0;
            stats_clear_seen <= 1'b0;
            snapshot_req_seen <= 1'b0;
        end else begin
            expected_wc_meta <= expected_wc_async;
            expected_wc_sync <= expected_wc_meta;
            expected_wc_q <= expected_wc_sync;
            expected_header_word0_q <= {expected_wc_sync[7:0], 8'h0e};
            expected_header_word1_q <= {
                2'b00,
                dsi_header_ecc({expected_wc_sync, 8'h0e}),
                expected_wc_sync[15:8]
            };
            expected_words_after_first_q <=
                expected_wc_sync[15:1] - 15'd1;
            expected_wc_valid_q <= !expected_wc_sync[0] &&
                (expected_wc_sync >= 16'd4);
            expected_wc_eq4_q <= expected_wc_sync == 16'd4;
            link_clear_meta <= link_clear_toggle_async;
            link_clear_sync <= link_clear_meta;
            stats_clear_meta <= stats_clear_toggle_async;
            stats_clear_sync <= stats_clear_meta;
            snapshot_req_meta <= snapshot_req_toggle_async;
            snapshot_req_sync <= snapshot_req_meta;
            link_clear_seen <= link_clear_sync;
            stats_clear_seen <= stats_clear_sync;
            snapshot_req_seen <= snapshot_req_sync;
        end
    end

    (* syn_keep = "true" *) reg [15:0] rx_word_q;
    (* syn_keep = "true" *) reg sot_pair_q;
    always @(posedge byte_clk) begin
        rx_word_q <= {data1, data0};
        sot_pair_q <= (data0 == 8'hb8) && (data1 == 8'hb8);
    end
    wire [7:0] rx0_q = rx_word_q[7:0];
    wire [7:0] rx1_q = rx_word_q[15:8];

    reg state_search_q;
    reg state_scan_q;
    reg state_payload_q;
    reg state_crc_q;
    wire [3:0] state = {
        state_crc_q, state_payload_q, state_scan_q, state_search_q
    };
    reg scan_valid_q;
    reg scan_word0_match_q;
    reg scan_word1_candidate_q;
    reg scan_word1_low_match_q;
    reg scan_word1_high_match_q;
    reg scan_word1_lane0_b8_q;
    reg scan_word1_lane1_b8_q;
    wire scan_word1_not_sot =
        !(scan_word1_lane0_b8_q && scan_word1_lane1_b8_q);
    wire header_hit = scan_word1_candidate_q &&
        scan_word1_low_match_q && scan_word1_high_match_q &&
        scan_word1_not_sot;
    wire bad_header_ecc = scan_word1_candidate_q &&
        scan_word1_low_match_q && !scan_word1_high_match_q &&
        scan_word1_not_sot;

    reg [7:0] payload_remaining_low;
    reg [6:0] payload_remaining_high;
    reg payload_remaining_is_two_q;
    reg payload_last_q;
    reg packet_countable;
    reg packet_start_token;
    reg [15:0] packet_wc;
    reg payload_token;
    reg [15:0] payload_word_token;
    reg [15:0] payload_crc_data_token;
    reg packet_end_token;
    reg [15:0] packet_end_crc;
    reg [15:0] packet_end_wc;
    reg packet_end_countable;
    reg protocol_event;
    reg sot_event;

    assign parser_active = state != ST_SEARCH;

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            state_search_q <= 1'b1;
            state_scan_q <= 1'b0;
            state_payload_q <= 1'b0;
            state_crc_q <= 1'b0;
        end else if (link_clear_event) begin
            state_search_q <= 1'b1;
            state_scan_q <= 1'b0;
            state_payload_q <= 1'b0;
            state_crc_q <= 1'b0;
        end else begin
            state_search_q <=
                (state_search_q && !sot_pair_q) || !(|state);
            state_scan_q <=
                (state_search_q && sot_pair_q) ||
                (state_scan_q && !header_hit) || state_crc_q;
            state_payload_q <=
                header_hit || (state_payload_q && !payload_last_q);
            state_crc_q <= state_payload_q && payload_last_q;
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            scan_valid_q <= 1'b0;
            scan_word0_match_q <= 1'b0;
            scan_word1_candidate_q <= 1'b0;
            scan_word1_low_match_q <= 1'b0;
            scan_word1_high_match_q <= 1'b0;
            scan_word1_lane0_b8_q <= 1'b0;
            scan_word1_lane1_b8_q <= 1'b0;
        end else if (link_clear_event) begin
            scan_valid_q <= 1'b0;
            scan_word0_match_q <= 1'b0;
            scan_word1_candidate_q <= 1'b0;
            scan_word1_low_match_q <= 1'b0;
            scan_word1_high_match_q <= 1'b0;
            scan_word1_lane0_b8_q <= 1'b0;
            scan_word1_lane1_b8_q <= 1'b0;
        end else begin
            scan_valid_q <= state_scan_q && !header_hit;
            scan_word0_match_q <= rx_word_q == expected_header_word0_q;
            scan_word1_candidate_q <= state_scan_q && scan_valid_q &&
                scan_word0_match_q && expected_wc_valid_q;
            scan_word1_low_match_q <=
                rx0_q == expected_header_word1_q[7:0];
            scan_word1_high_match_q <=
                rx1_q == expected_header_word1_q[15:8];
            scan_word1_lane0_b8_q <= rx0_q == 8'hb8;
            scan_word1_lane1_b8_q <= rx1_q == 8'hb8;
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            protocol_event <= 1'b0;
            sot_event <= 1'b0;
        end else if (link_clear_event) begin
            protocol_event <= 1'b0;
            sot_event <= 1'b0;
        end else begin
            protocol_event <= bad_header_ecc && !stats_clear_event;
            sot_event <= (state_search_q || state_scan_q) && sot_pair_q;
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            packet_countable <= 1'b0;
            packet_start_token <= 1'b0;
            packet_wc <= 16'd0;
            payload_token <= 1'b0;
            payload_word_token <= 16'd0;
            payload_crc_data_token <= 16'd0;
        end else begin
            packet_start_token <= 1'b0;
            payload_token <= 1'b0;
            if (link_clear_event) begin
                packet_countable <= 1'b0;
            end else begin
                if (stats_clear_event) packet_countable <= 1'b0;
                if (header_hit) begin
                    packet_start_token <= 1'b1;
                    packet_wc <= expected_wc_q;
                    payload_token <= 1'b1;
                    payload_word_token <= rx_word_q;
                    payload_crc_data_token <=
                        crc16_linear_transform(rx_word_q);
                    packet_countable <= !stats_clear_event;
                end else if (state_payload_q) begin
                    payload_token <= 1'b1;
                    payload_word_token <= rx_word_q;
                    payload_crc_data_token <=
                        crc16_linear_transform(rx_word_q);
                end else if (state_crc_q) begin
                    packet_countable <= 1'b0;
                end
            end
        end
    end

    // Link/statistics clear only invalidate packet tokens. The payload
    // counter is overwritten at the next accepted header, so keeping clear
    // out of this block prevents a wide remote CE on the streaming counter.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            payload_remaining_low <= 8'd0;
            payload_remaining_high <= 7'd0;
            payload_remaining_is_two_q <= 1'b0;
            payload_last_q <= 1'b0;
        end else if (header_hit) begin
            payload_remaining_low <= expected_words_after_first_q[7:0];
            payload_remaining_high <= expected_words_after_first_q[14:8];
            payload_remaining_is_two_q <=
                expected_words_after_first_q == 15'd2;
            payload_last_q <= expected_wc_eq4_q;
        end else if (state_payload_q) begin
            if (payload_last_q) begin
                payload_last_q <= 1'b0;
                payload_remaining_is_two_q <= 1'b0;
            end else begin
                payload_remaining_low <= payload_remaining_low - 8'd1;
                if (payload_remaining_low == 8'd0) begin
                    payload_remaining_high <= payload_remaining_high - 7'd1;
                end
                payload_last_q <= payload_remaining_is_two_q;
                payload_remaining_is_two_q <=
                    (payload_remaining_high == 7'd0) &&
                    (payload_remaining_low == 8'd3);
            end
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            packet_end_token <= 1'b0;
            packet_end_crc <= 16'd0;
            packet_end_wc <= 16'd0;
            packet_end_countable <= 1'b0;
        end else begin
            packet_end_token <= 1'b0;
            if (link_clear_event || stats_clear_event) begin
                packet_end_countable <= 1'b0;
            end else if (state_crc_q) begin
                packet_end_token <= 1'b1;
                packet_end_crc <= rx_word_q;
                packet_end_wc <= packet_wc;
                packet_end_countable <= packet_countable;
            end
        end
    end

    reg [15:0] crc16_state;
    wire [15:0] crc_seed_linear = crc16_linear_transform(16'hffff);
    wire [15:0] crc_state_linear = crc16_linear_transform(crc16_state);
    wire [15:0] crc_from_seed = crc_seed_linear ^ payload_crc_data_token;
    wire [15:0] crc_from_state = crc_state_linear ^ payload_crc_data_token;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            crc16_state <= 16'hffff;
        end else if (payload_token) begin
            crc16_state <= packet_start_token ? crc_from_seed : crc_from_state;
        end
    end

    reg packet_end_valid_q;
    reg packet_end_crc_ok_q;
    reg packet_end_countable_q;
    reg [15:0] packet_end_wc_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            packet_end_valid_q <= 1'b0;
            packet_end_crc_ok_q <= 1'b0;
            packet_end_countable_q <= 1'b0;
            packet_end_wc_q <= 16'd0;
        end else begin
            packet_end_valid_q <= packet_end_token;
            if (packet_end_token) begin
                packet_end_crc_ok_q <= packet_end_crc == crc16_state;
                packet_end_countable_q <= packet_end_countable;
                packet_end_wc_q <= packet_end_wc;
            end
        end
    end
    wire complete_event = packet_end_valid_q && packet_end_countable_q;
    wire complete_good = packet_end_crc_ok_q;
    wire complete_crc_fail = !packet_end_crc_ok_q;

    reg [23:0] byte_count_bin;
    reg [7:0] sot_count_bin;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            byte_count_bin <= 24'd0;
            byte_count_gray <= 24'd0;
            sot_count_bin <= 8'd0;
            sot_count_gray <= 16'd0;
        end else begin
            byte_count_bin <= byte_count_bin + 24'd1;
            byte_count_gray <= (byte_count_bin >> 1) ^ byte_count_bin;
            sot_count_gray <= {8'd0, ((sot_count_bin >> 1) ^ sot_count_bin)};
            if (link_clear_event) begin
                sot_count_bin <= 8'd0;
                sot_count_gray <= 16'd0;
            end else if (sot_event) begin
                sot_count_bin <= sot_count_bin + 8'd1;
            end
        end
    end

    (* syn_keep = "true", syn_preserve = "true" *) reg [7:0] counter_clear_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) counter_clear_q <= 8'd0;
        else counter_clear_q <= {8{stats_clear_event}};
    end

    wire [31:0] stat_edges;
    wire [31:0] stat_sot;
    wire [31:0] stat_target;
    wire [39:0] stat_payload_bytes;
    wire [39:0] stat_good_bytes;
    wire [31:0] stat_crc_fail;
    wire [42:0] stat_bits_checked;
    wire [31:0] stat_protocol;
    wire settled_edges;
    wire settled_sot;
    wire settled_target;
    wire settled_payload;
    wire settled_good;
    wire settled_crc;
    wire settled_bits;
    wire settled_protocol;

    pb_dsi_crc16_unit_counter_20260722 u_stat_edges (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[0]),
        .increment(1'b1), .value_now(stat_edges), .settled(settled_edges)
    );
    pb_dsi_crc16_unit_counter_20260722 u_stat_sot (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[1]),
        .increment(sot_event), .value_now(stat_sot), .settled(settled_sot)
    );
    pb_dsi_crc16_unit_counter_20260722 u_stat_target (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[2]),
        .increment(complete_event), .value_now(stat_target),
        .settled(settled_target)
    );
    pb_dsi_crc16_segmented_counter_20260722 #(.WIDTH(40)) u_stat_payload (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[3]),
        .add_valid(complete_event), .add_value({4'd0, packet_end_wc_q}),
        .value_now(stat_payload_bytes), .settled(settled_payload)
    );
    pb_dsi_crc16_segmented_counter_20260722 #(.WIDTH(40)) u_stat_good (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[4]),
        .add_valid(complete_event && complete_good),
        .add_value({4'd0, packet_end_wc_q}), .value_now(stat_good_bytes),
        .settled(settled_good)
    );
    pb_dsi_crc16_unit_counter_20260722 u_stat_crc_fail (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[5]),
        .increment(complete_event && complete_crc_fail),
        .value_now(stat_crc_fail), .settled(settled_crc)
    );
    pb_dsi_crc16_segmented_counter_20260722 #(.WIDTH(43)) u_stat_bits (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[6]),
        .add_valid(complete_event),
        .add_value({1'b0, packet_end_wc_q, 3'b000}),
        .value_now(stat_bits_checked), .settled(settled_bits)
    );
    pb_dsi_crc16_unit_counter_20260722 u_stat_protocol (
        .clk(byte_clk), .reset_n(reset_n), .clear(counter_clear_q[7]),
        .increment(protocol_event), .value_now(stat_protocol),
        .settled(settled_protocol)
    );

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            error_sticky <= 1'b0;
        end else if (stats_clear_event) begin
            error_sticky <= 1'b0;
        end else if (protocol_event ||
                     (complete_event && complete_crc_fail)) begin
            error_sticky <= 1'b1;
        end
    end

    (* syn_keep = "true" *) reg [7:0] counters_settled_q;
    reg snapshot_wait_q;
    reg snapshot_fire_q;
    (* syn_keep = "true", syn_preserve = "true" *) reg [7:0] snapshot_capture_q;
    wire all_counters_settled = &counters_settled_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            counters_settled_q <= 8'd0;
            snapshot_wait_q <= 1'b0;
            snapshot_fire_q <= 1'b0;
            snapshot_capture_q <= 8'd0;
        end else begin
            counters_settled_q <= {
                settled_protocol, settled_bits, settled_crc, settled_good,
                settled_payload, settled_target, settled_sot, settled_edges
            };
            snapshot_fire_q <= 1'b0;
            snapshot_capture_q <= {8{snapshot_fire_q}};
            if (snapshot_req_event) snapshot_wait_q <= 1'b1;
            if (snapshot_wait_q && all_counters_settled) begin
                snapshot_fire_q <= 1'b1;
                snapshot_wait_q <= 1'b0;
            end
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            snapshot_ack_toggle <= 1'b0;
            snap_byteclk_edges <= 64'd0;
        end else if (snapshot_capture_q[0]) begin
            snapshot_ack_toggle <= snapshot_req_sync;
            snap_byteclk_edges <= {32'd0, stat_edges};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_sot_count <= 64'd0;
        else if (snapshot_capture_q[1]) snap_sot_count <= {32'd0, stat_sot};
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_target_packets <= 64'd0;
        else if (snapshot_capture_q[2]) begin
            snap_target_packets <= {32'd0, stat_target};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_dsi_payload_bytes <= 64'd0;
        else if (snapshot_capture_q[3]) begin
            snap_dsi_payload_bytes <= {24'd0, stat_payload_bytes};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_good_user_bytes <= 64'd0;
        else if (snapshot_capture_q[4]) begin
            snap_good_user_bytes <= {24'd0, stat_good_bytes};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_crc16_fail <= 64'd0;
        else if (snapshot_capture_q[5]) begin
            snap_crc16_fail <= {32'd0, stat_crc_fail};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_bits_checked <= 64'd0;
        else if (snapshot_capture_q[6]) begin
            snap_bits_checked <= {21'd0, stat_bits_checked};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_protocol_errors <= 64'd0;
        else if (snapshot_capture_q[7]) begin
            snap_protocol_errors <= {32'd0, stat_protocol};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_bit_errors <= 64'd0;
        else if (snapshot_capture_q[6]) snap_bit_errors <= 64'd0;
    end
endmodule

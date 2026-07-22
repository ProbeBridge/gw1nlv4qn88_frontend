`timescale 1ns / 1ps

module pb_dsi_segmented_counter_20260721 #(
    parameter integer WIDTH = 32,
    parameter integer HIGH_WIDTH = WIDTH - 16
) (
    input  wire             clk,
    input  wire             reset_n,
    input  wire             clear,
    input  wire             add_valid,
    input  wire [19:0]      add_value,
    output wire [WIDTH-1:0] value_now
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
    wire [HIGH_WIDTH-1:0] high_effective =
        high_q + pending_high_extended;

    assign value_now = {high_effective, low_q};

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
            high_q <= high_effective;
            if (add_valid) begin
                low_q <= low_sum_now[15:0];
                pending_high_q <= next_high_delta;
            end else begin
                pending_high_q <= 5'd0;
            end
        end
    end
endmodule

module pb_dsi_unit_counter_20260721 #(
    parameter integer WIDTH = 32,
    parameter integer HIGH_WIDTH = WIDTH - 8
) (
    input  wire             clk,
    input  wire             reset_n,
    input  wire             clear,
    input  wire             increment,
    output wire [WIDTH-1:0] value_now,
    output wire             settled
);
    reg [7:0] low_q;
    reg [HIGH_WIDTH-1:0] high_q;
    reg pending_high_q;
    reg pending_high2_q;
    reg pending_high3_q;

    assign value_now = {high_q, low_q};
    assign settled = !pending_high_q && !pending_high2_q &&
                     !pending_high3_q && !(increment && (&low_q));

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            low_q <= 8'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_high_q <= 1'b0;
            pending_high2_q <= 1'b0;
            pending_high3_q <= 1'b0;
        end else if (clear) begin
            low_q <= 8'd0;
            high_q <= {HIGH_WIDTH{1'b0}};
            pending_high_q <= 1'b0;
            pending_high2_q <= 1'b0;
            pending_high3_q <= 1'b0;
        end else begin
            pending_high_q <= increment && (&low_q);
            pending_high2_q <= pending_high_q && (&high_q[7:0]);
            pending_high3_q <= pending_high2_q && (&high_q[15:8]);
            if (increment) low_q <= low_q + 8'd1;
            if (pending_high_q) high_q[7:0] <= high_q[7:0] + 8'd1;
            if (pending_high2_q) high_q[15:8] <= high_q[15:8] + 8'd1;
            if (pending_high3_q) begin
                high_q[HIGH_WIDTH-1:16] <=
                    high_q[HIGH_WIDTH-1:16] + 8'd1;
            end
        end
    end
endmodule

// Timing-focused two-lane DSI raw checker. The byte-clock datapath is split
// into registered input, header decision, payload token, and check/commit
// stages so no aligner data bit can feed a wide register CE directly.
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
    localparam [5:0] TARGET_DT  = 6'h0e;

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

    // Explicit reflected CSI-2 CRC matrix. word[7:0] is the first byte.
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

    (* syn_keep = "true" *) reg [15:0] expected_wc_meta;
    (* syn_keep = "true" *) reg [15:0] expected_wc_sync;
    reg [15:0] expected_wc_q;
    reg [15:0] expected_header_word0_q;
    reg [15:0] expected_header_word1_q;
    reg [14:0] expected_payload_words_q;
    reg expected_wc_valid_q;
    reg expected_wc_eq2_q;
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
            expected_payload_words_q <= 15'd1023;
            expected_wc_valid_q <= 1'b1;
            expected_wc_eq2_q <= 1'b0;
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
            expected_header_word0_q <=
                {expected_wc_sync[7:0], 8'h0e};
            expected_header_word1_q <= {
                2'b00,
                dsi_header_ecc({expected_wc_sync, 8'h0e}),
                expected_wc_sync[15:8]
            };
            expected_payload_words_q <=
                expected_wc_sync[15:1] - 15'd1;
            expected_wc_valid_q <=
                (expected_wc_sync != 16'd0) && !expected_wc_sync[0];
            expected_wc_eq2_q <= expected_wc_sync == 16'd2;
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

    // First timing boundary directly after the protected MIPI aligner.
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
        state_crc_q,
        state_payload_q,
        state_scan_q,
        state_search_q
    };

    reg scan_valid_q;
    reg scan_word0_match_q;
    reg header_hit_q;
    reg protocol_pending_q;
    reg [14:0] payload_words_remaining;
    reg payload_last_q;
    reg packet_countable;

    reg packet_start_token;
    reg [15:0] packet_start_wc;
    reg payload_token;
    reg [15:0] payload_word_token;
    reg [7:0] payload_expected_low_token;
    reg [7:0] payload_expected_high_token;
    reg packet_end_token;
    reg [15:0] packet_end_crc;
    reg packet_end_countable;
    reg protocol_event;
    reg sot_event;

    // A candidate first word is reduced to one registered match bit. The next
    // word needs only two 8-bit compares, and the result drives header_hit_q,
    // never a state or wide-register CE directly.
    wire scan_candidate_q = state_scan_q && scan_valid_q && !sot_pair_q;
    wire scan_expected_wc_prefix = scan_candidate_q &&
        scan_word0_match_q &&
        (rx0_q == expected_header_word1_q[7:0]);
    wire scan_target_header_match = scan_expected_wc_prefix &&
        expected_wc_valid_q &&
        (rx1_q == expected_header_word1_q[15:8]);
    wire scan_bad_expected_ecc = scan_expected_wc_prefix &&
        expected_wc_valid_q &&
        (rx1_q != expected_header_word1_q[15:8]);
    wire decide_target_good = header_hit_q;

    assign parser_active = state != ST_SEARCH;

    // header_hit_q remains in SCAN for one transition cycle. During that cycle
    // rx_word_q is payload word zero; the registered token starts the packet
    // and moves the parser directly to PAYLOAD (or CRC for a two-byte WC).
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
                (state_scan_q && !header_hit_q) ||
                state_crc_q;
            state_payload_q <=
                (header_hit_q && !expected_wc_eq2_q) ||
                (state_payload_q && !payload_last_q);
            state_crc_q <=
                (header_hit_q && expected_wc_eq2_q) ||
                (state_payload_q && payload_last_q);
        end
    end

    // Exact-match detection may update the speculative window on the same
    // cycle. The registered hit takes priority on the following edge and
    // invalidates it before payload data can form another candidate.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            scan_valid_q <= 1'b0;
            scan_word0_match_q <= 1'b0;
        end else if (link_clear_event) begin
            scan_valid_q <= 1'b0;
            scan_word0_match_q <= 1'b0;
        end else if (header_hit_q || state_crc_q ||
                     ((state_search_q || state_scan_q) && sot_pair_q)) begin
            scan_valid_q <= 1'b0;
            scan_word0_match_q <= 1'b0;
        end else if (state_scan_q) begin
            scan_valid_q <= 1'b1;
            scan_word0_match_q <=
                rx_word_q == expected_header_word0_q;
        end
    end

    // Protocol telemetry is intentionally limited to a matching target DT/WC
    // prefix with a wrong ECC byte. It is registered and absent from all state
    // and payload control cones.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            header_hit_q <= 1'b0;
            protocol_pending_q <= 1'b0;
            protocol_event <= 1'b0;
            sot_event <= 1'b0;
        end else if (link_clear_event) begin
            header_hit_q <= 1'b0;
            protocol_pending_q <= 1'b0;
            protocol_event <= 1'b0;
            sot_event <= 1'b0;
        end else begin
            header_hit_q <= scan_target_header_match;
            protocol_pending_q <= scan_bad_expected_ecc;
            protocol_event <= protocol_pending_q;
            sot_event <=
                (state_search_q || state_scan_q) && sot_pair_q;
            if (stats_clear_event) begin
                protocol_pending_q <= 1'b0;
                protocol_event <= 1'b0;
            end
        end
    end

    // Target payload bookkeeping only selects between the registered header
    // hit and steady PAYLOAD; SEARCH/SoT recovery is absent from this cone.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            payload_words_remaining <= 15'd0;
            payload_last_q <= 1'b0;
            packet_countable <= 1'b0;
            packet_start_token <= 1'b0;
            packet_start_wc <= 16'd0;
            payload_token <= 1'b0;
            payload_word_token <= 16'd0;
            payload_expected_low_token <= 8'd0;
            payload_expected_high_token <= 8'd1;
        end else begin
            packet_start_token <= 1'b0;
            payload_token <= 1'b0;
            if (link_clear_event) begin
                payload_words_remaining <= 15'd0;
                payload_last_q <= 1'b0;
                packet_countable <= 1'b0;
            end else begin
                if (stats_clear_event) begin
                    packet_countable <= 1'b0;
                end
                if (decide_target_good) begin
                    packet_start_token <= 1'b1;
                    packet_start_wc <= expected_wc_q;
                    payload_token <= 1'b1;
                    payload_word_token <= rx_word_q;
                    payload_expected_low_token <= rx0_q;
                    payload_expected_high_token <= rx0_q + 8'd1;
                    payload_words_remaining <= expected_payload_words_q;
                    payload_last_q <= expected_wc_eq4_q;
                    packet_countable <= !stats_clear_event;
                end else if (state_payload_q) begin
                    payload_token <= 1'b1;
                    payload_word_token <= rx_word_q;
                    payload_expected_low_token <=
                        payload_expected_low_token + 8'd2;
                    payload_expected_high_token <=
                        payload_expected_high_token + 8'd2;
                    if (payload_last_q) begin
                        payload_words_remaining <= 15'd0;
                        payload_last_q <= 1'b0;
                    end else begin
                        payload_words_remaining <=
                            payload_words_remaining - 15'd1;
                        payload_last_q <=
                            payload_words_remaining == 15'd2;
                    end
                end else if (state_crc_q) begin
                    packet_countable <= 1'b0;
                end
            end
        end
    end

    // CRC-word capture is a separate terminal stage.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            packet_end_token <= 1'b0;
            packet_end_crc <= 16'd0;
            packet_end_countable <= 1'b0;
        end else begin
            packet_end_token <= 1'b0;
            if (link_clear_event || stats_clear_event) begin
                packet_end_countable <= 1'b0;
            end else if (state_crc_q) begin
                packet_end_token <= 1'b1;
                packet_end_crc <= rx_word_q;
                packet_end_countable <= packet_countable;
            end
        end
    end

    // Registered payload token isolates CRC and popcount from the parser CE
    // network. Popcount is registered once more before the line accumulator.
    wire [7:0] payload_low_xor = payload_word_token[7:0] ^
                                 payload_expected_low_token;
    wire [7:0] mismatch0 = payload_low_xor;
    wire [7:0] mismatch1 = payload_word_token[15:8] ^
                           payload_expected_high_token;
    wire [1:0] pc0_0 = mismatch0[0] + mismatch0[1];
    wire [1:0] pc0_1 = mismatch0[2] + mismatch0[3];
    wire [1:0] pc0_2 = mismatch0[4] + mismatch0[5];
    wire [1:0] pc0_3 = mismatch0[6] + mismatch0[7];
    wire [1:0] pc1_0 = mismatch1[0] + mismatch1[1];
    wire [1:0] pc1_1 = mismatch1[2] + mismatch1[3];
    wire [1:0] pc1_2 = mismatch1[4] + mismatch1[5];
    wire [1:0] pc1_3 = mismatch1[6] + mismatch1[7];
    wire [2:0] pc0_lo = pc0_0 + pc0_1;
    wire [2:0] pc0_hi = pc0_2 + pc0_3;
    wire [2:0] pc1_lo = pc1_0 + pc1_1;
    wire [2:0] pc1_hi = pc1_2 + pc1_3;
    wire [3:0] byte_errors0 = pc0_lo + pc0_hi;
    wire [3:0] byte_errors1 = pc1_lo + pc1_hi;

    reg [15:0] crc16_state;
    reg [19:0] line_bit_errors;
    reg [3:0] byte_errors0_q;
    reg [3:0] byte_errors1_q;
    reg byte_errors_valid_q;
    reg [4:0] error_bits_q;
    reg error_valid_q;
    reg packet_end_valid_q;
    reg packet_end_crc_ok_q;
    reg packet_end_countable_q;
    reg complete_pending_q;
    reg complete_pending_countable_q;
    reg [15:0] complete_pending_wc;
    reg [15:0] complete_pending_checked_bytes;
    reg [19:0] complete_pending_line_errors;
    reg complete_pending_crc_ok;
    reg complete_pending_line_good;
    reg [15:0] engine_wc;
    reg [15:0] engine_checked_bytes;
    reg complete_event;
    reg [15:0] complete_wc;
    reg [15:0] complete_checked_bytes;
    reg [19:0] complete_line_errors;
    reg complete_crc_fail;
    reg complete_good;
    wire [15:0] crc_from_seed =
        csi2_crc16_word_parallel(16'hffff, payload_word_token);
    wire [15:0] crc_from_state =
        csi2_crc16_word_parallel(crc16_state, payload_word_token);
    wire [4:0] payload_word_errors_q =
        {1'b0, byte_errors0_q} + {1'b0, byte_errors1_q};
    wire [19:0] final_line_errors = line_bit_errors +
        (error_valid_q ? {15'd0, error_bits_q} : 20'd0);
    wire final_line_clean = (line_bit_errors == 20'd0) &&
        (!error_valid_q || (error_bits_q == 5'd0));

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            crc16_state <= 16'hffff;
            line_bit_errors <= 20'd0;
            byte_errors0_q <= 4'd0;
            byte_errors1_q <= 4'd0;
            byte_errors_valid_q <= 1'b0;
            error_bits_q <= 5'd0;
            error_valid_q <= 1'b0;
            packet_end_valid_q <= 1'b0;
            packet_end_crc_ok_q <= 1'b0;
            packet_end_countable_q <= 1'b0;
            complete_pending_q <= 1'b0;
            complete_pending_countable_q <= 1'b0;
            complete_pending_wc <= 16'd0;
            complete_pending_checked_bytes <= 16'd0;
            complete_pending_line_errors <= 20'd0;
            complete_pending_crc_ok <= 1'b0;
            complete_pending_line_good <= 1'b0;
            engine_wc <= 16'd0;
            engine_checked_bytes <= 16'd0;
            complete_event <= 1'b0;
            complete_wc <= 16'd0;
            complete_checked_bytes <= 16'd0;
            complete_line_errors <= 20'd0;
            complete_crc_fail <= 1'b0;
            complete_good <= 1'b0;
        end else if (link_clear_event || stats_clear_event) begin
            crc16_state <= 16'hffff;
            line_bit_errors <= 20'd0;
            byte_errors0_q <= 4'd0;
            byte_errors1_q <= 4'd0;
            byte_errors_valid_q <= 1'b0;
            error_bits_q <= 5'd0;
            error_valid_q <= 1'b0;
            packet_end_valid_q <= 1'b0;
            packet_end_crc_ok_q <= 1'b0;
            packet_end_countable_q <= 1'b0;
            complete_pending_q <= 1'b0;
            complete_pending_countable_q <= 1'b0;
            complete_pending_wc <= 16'd0;
            complete_pending_checked_bytes <= 16'd0;
            complete_pending_line_errors <= 20'd0;
            complete_pending_crc_ok <= 1'b0;
            complete_pending_line_good <= 1'b0;
            engine_wc <= 16'd0;
            engine_checked_bytes <= 16'd0;
            complete_event <= 1'b0;
            complete_wc <= 16'd0;
            complete_checked_bytes <= 16'd0;
            complete_line_errors <= 20'd0;
            complete_crc_fail <= 1'b0;
            complete_good <= 1'b0;
        end else begin
            complete_event <=
                complete_pending_q && complete_pending_countable_q;
            complete_pending_q <= packet_end_valid_q;
            byte_errors0_q <= byte_errors0;
            byte_errors1_q <= byte_errors1;
            byte_errors_valid_q <= payload_token;
            error_bits_q <= payload_word_errors_q;
            error_valid_q <= byte_errors_valid_q;
            packet_end_valid_q <= packet_end_token;
            if (packet_end_token) begin
                packet_end_crc_ok_q <= packet_end_crc == crc16_state;
                packet_end_countable_q <= packet_end_countable;
            end

            if (packet_start_token) begin
                engine_wc <= packet_start_wc;
                engine_checked_bytes <= packet_start_wc - 16'd1;
                line_bit_errors <= 20'd0;
                if (payload_token) begin
                    crc16_state <= crc_from_seed;
                end else begin
                    crc16_state <= 16'hffff;
                end
            end else begin
                if (payload_token) crc16_state <= crc_from_state;
                if (error_valid_q) begin
                    line_bit_errors <= line_bit_errors +
                        {15'd0, error_bits_q};
                end
            end

            if (packet_end_valid_q) begin
                complete_pending_countable_q <= packet_end_countable_q;
                complete_pending_wc <= engine_wc;
                complete_pending_checked_bytes <= engine_checked_bytes;
                complete_pending_line_errors <= final_line_errors;
                complete_pending_crc_ok <= packet_end_crc_ok_q;
                complete_pending_line_good <= final_line_clean;
            end
            if (complete_pending_q) begin
                complete_wc <= complete_pending_wc;
                complete_checked_bytes <= complete_pending_checked_bytes;
                complete_line_errors <= complete_pending_line_errors;
                complete_crc_fail <= !complete_pending_crc_ok;
                complete_good <= complete_pending_crc_ok &&
                                 complete_pending_line_good;
            end
        end
    end

    // Registered Gray counters are the only continuously changing CDC buses.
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
            sot_count_gray <=
                {8'd0, ((sot_count_bin >> 1) ^ sot_count_bin)};
            if (link_clear_event) begin
                sot_count_bin <= 8'd0;
                sot_count_gray <= 16'd0;
            end else if (sot_event) begin
                sot_count_bin <= sot_count_bin + 8'd1;
            end
        end
    end

    // Compact counters retain at least 34 seconds of full-rate byte edges and
    // much longer packet/error windows. The SPI ABI remains 64-bit zero-filled.
    wire [31:0] stat_edges;
    wire [31:0] stat_sot;
    wire [31:0] stat_target;
    wire [39:0] stat_dsi_bytes;
    wire [39:0] stat_good_bytes;
    wire [31:0] stat_crc_fail;
    wire [39:0] stat_bit_errors;
    wire [42:0] stat_bits_checked;
    wire [31:0] stat_protocol;
    wire stat_edges_settled;
    wire stat_sot_settled;
    wire stat_target_settled;
    wire stat_crc_fail_settled;
    wire stat_protocol_settled;
    wire unit_counters_settled = stat_edges_settled && stat_sot_settled &&
        stat_target_settled && stat_crc_fail_settled &&
        stat_protocol_settled;

    // Replicate the clear pulse at a register boundary so the CDC event XOR
    // does not directly drive every bit of all nine counters.
    (* syn_keep = "true" *) reg [8:0] counter_clear_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) counter_clear_q <= 9'd0;
        else counter_clear_q <= {9{stats_clear_event}};
    end

    pb_dsi_unit_counter_20260721 #(.WIDTH(32)) u_stat_edges (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[0]),
        .increment(1'b1),
        .value_now(stat_edges),
        .settled(stat_edges_settled)
    );
    pb_dsi_unit_counter_20260721 #(.WIDTH(32)) u_stat_sot (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[1]),
        .increment(sot_event),
        .value_now(stat_sot),
        .settled(stat_sot_settled)
    );
    pb_dsi_unit_counter_20260721 #(.WIDTH(32)) u_stat_target (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[2]),
        .increment(complete_event),
        .value_now(stat_target),
        .settled(stat_target_settled)
    );
    pb_dsi_segmented_counter_20260721 #(.WIDTH(40)) u_stat_dsi_bytes (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[3]),
        .add_valid(complete_event),
        .add_value({4'd0, complete_wc}),
        .value_now(stat_dsi_bytes)
    );
    pb_dsi_segmented_counter_20260721 #(.WIDTH(40)) u_stat_good_bytes (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[4]),
        .add_valid(complete_event && complete_good),
        .add_value({4'd0, complete_wc}),
        .value_now(stat_good_bytes)
    );
    pb_dsi_unit_counter_20260721 #(.WIDTH(32)) u_stat_crc_fail (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[5]),
        .increment(complete_event && complete_crc_fail),
        .value_now(stat_crc_fail),
        .settled(stat_crc_fail_settled)
    );
    pb_dsi_segmented_counter_20260721 #(.WIDTH(40)) u_stat_bit_errors (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[6]),
        .add_valid(complete_event),
        .add_value(complete_line_errors),
        .value_now(stat_bit_errors)
    );
    pb_dsi_segmented_counter_20260721 #(.WIDTH(43)) u_stat_bits_checked (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[7]),
        .add_valid(complete_event),
        .add_value({1'b0, complete_checked_bytes, 3'b000}),
        .value_now(stat_bits_checked)
    );
    pb_dsi_unit_counter_20260721 #(.WIDTH(32)) u_stat_protocol (
        .clk(byte_clk),
        .reset_n(reset_n),
        .clear(counter_clear_q[8]),
        .increment(protocol_event),
        .value_now(stat_protocol),
        .settled(stat_protocol_settled)
    );

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            error_sticky <= 1'b0;
        end else if (stats_clear_event) begin
            error_sticky <= 1'b0;
        end else begin
            if (protocol_event) begin
                error_sticky <= 1'b1;
            end
            if (complete_event) begin
                if (complete_crc_fail ||
                    (complete_line_errors != 20'd0)) begin
                    error_sticky <= 1'b1;
                end
            end
        end
    end

    // Replicated registered request bits keep snapshot CE fanout local. All
    // groups capture on the same edge; ack crosses only after data is stable.
    // A request waits out any deferred unit-counter carry before capture.
    (* syn_keep = "true" *) reg [8:0] snapshot_capture;
    reg snapshot_wait_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            snapshot_capture <= 9'd0;
            snapshot_wait_q <= 1'b0;
        end else begin
            snapshot_capture <= 9'd0;
            if (snapshot_wait_q && unit_counters_settled) begin
                snapshot_capture <= 9'h1ff;
                snapshot_wait_q <= 1'b0;
            end else if (snapshot_req_event) begin
                snapshot_wait_q <= 1'b1;
            end
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            snapshot_ack_toggle <= 1'b0;
            snap_byteclk_edges <= 64'd0;
        end else if (snapshot_capture[0]) begin
            snapshot_ack_toggle <= snapshot_req_sync;
            snap_byteclk_edges <= {32'd0, stat_edges};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_sot_count <= 64'd0;
        else if (snapshot_capture[1]) snap_sot_count <= {32'd0, stat_sot};
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_target_packets <= 64'd0;
        else if (snapshot_capture[2]) begin
            snap_target_packets <= {32'd0, stat_target};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_dsi_payload_bytes <= 64'd0;
        else if (snapshot_capture[3]) begin
            snap_dsi_payload_bytes <= {24'd0, stat_dsi_bytes};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_good_user_bytes <= 64'd0;
        else if (snapshot_capture[4]) begin
            snap_good_user_bytes <= {24'd0, stat_good_bytes};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_crc16_fail <= 64'd0;
        else if (snapshot_capture[5]) begin
            snap_crc16_fail <= {32'd0, stat_crc_fail};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_bit_errors <= 64'd0;
        else if (snapshot_capture[6]) begin
            snap_bit_errors <= {24'd0, stat_bit_errors};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_bits_checked <= 64'd0;
        else if (snapshot_capture[7]) begin
            snap_bits_checked <= {21'd0, stat_bits_checked};
        end
    end
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) snap_protocol_errors <= 64'd0;
        else if (snapshot_capture[8]) begin
            snap_protocol_errors <= {32'd0, stat_protocol};
        end
    end
endmodule

`timescale 1ns / 1ps

// Two-lane 1:16 receiver checker. Each recovered clock carries two
// chronological two-byte DSI words:
//   pair0 = {lane1[7:0],  lane0[7:0]}
//   pair1 = {lane1[15:8], lane0[15:8]}
// The parser is unrolled across both pairs so the recovered domain remains at
// 75 MHz for a 1.2 Gbps/lane D-PHY stream.
module pb_dsi_raw_fmax_checker_1to16_20260730 (
    input  wire        byte_clk,
    input  wire        reset_n,
    input  wire [15:0] data0,
    input  wire [15:0] data1,
    input  wire [15:0] expected_wc_async,
    input  wire        link_clear_toggle_async,
    input  wire        stats_clear_toggle_async,
    input  wire        snapshot_req_toggle_async,
    output wire        parser_active,
    output reg         error_sticky,
    output reg  [23:0] byte_count_gray,
    output reg  [15:0] sot_count_gray,
    output reg  [15:0] b8_lane0_count_gray,
    output reg  [15:0] b8_lane1_count_gray,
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
    localparam [2:0] ST_SEARCH  = 3'd0;
    localparam [2:0] ST_SCAN    = 3'd1;
    localparam [2:0] ST_HEADER1 = 3'd2;
    localparam [2:0] ST_PAYLOAD = 3'd3;
    localparam [2:0] ST_CRC     = 3'd4;
`ifdef PB_DSI_EVEN_WIDTH_FASTPATH
    localparam [2:0] ST_PAYLOAD_ODD  = 3'd5;
    localparam [2:0] ST_PAYLOAD_LAST = 3'd6;
`endif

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

    // Direct four-byte transform. It is algebraically identical to two
    // csi2_crc16_word_parallel calls but maps as one balanced XOR network.
    function [15:0] csi2_crc16_dword_parallel;
        input [15:0] crc_in;
        input [31:0] word;
        begin
            csi2_crc16_dword_parallel[0] =
                crc_in[0] ^ crc_in[4] ^ crc_in[5] ^ crc_in[6] ^
                crc_in[10] ^ crc_in[12] ^ crc_in[13] ^
                word[0] ^ word[4] ^ word[5] ^ word[6] ^ word[10] ^
                word[12] ^ word[13] ^ word[20] ^ word[21] ^ word[24] ^
                word[28];
            csi2_crc16_dword_parallel[1] =
                crc_in[0] ^ crc_in[1] ^ crc_in[5] ^ crc_in[6] ^
                crc_in[7] ^ crc_in[11] ^ crc_in[13] ^ crc_in[14] ^
                word[0] ^ word[1] ^ word[5] ^ word[6] ^ word[7] ^
                word[11] ^ word[13] ^ word[14] ^ word[21] ^ word[22] ^
                word[25] ^ word[29];
            csi2_crc16_dword_parallel[2] =
                crc_in[1] ^ crc_in[2] ^ crc_in[6] ^ crc_in[7] ^
                crc_in[8] ^ crc_in[12] ^ crc_in[14] ^ crc_in[15] ^
                word[1] ^ word[2] ^ word[6] ^ word[7] ^ word[8] ^
                word[12] ^ word[14] ^ word[15] ^ word[22] ^ word[23] ^
                word[26] ^ word[30];
            csi2_crc16_dword_parallel[3] =
                crc_in[0] ^ crc_in[2] ^ crc_in[3] ^ crc_in[7] ^
                crc_in[8] ^ crc_in[9] ^ crc_in[13] ^ crc_in[15] ^
                word[0] ^ word[2] ^ word[3] ^ word[7] ^ word[8] ^
                word[9] ^ word[13] ^ word[15] ^ word[16] ^ word[23] ^
                word[24] ^ word[27] ^ word[31];
            csi2_crc16_dword_parallel[4] =
                crc_in[0] ^ crc_in[1] ^ crc_in[3] ^ crc_in[5] ^
                crc_in[6] ^ crc_in[8] ^ crc_in[9] ^ crc_in[12] ^
                crc_in[13] ^ crc_in[14] ^ word[0] ^ word[1] ^ word[3] ^
                word[5] ^ word[6] ^ word[8] ^ word[9] ^ word[12] ^
                word[13] ^ word[14] ^ word[16] ^ word[17] ^ word[20] ^
                word[21] ^ word[25];
            csi2_crc16_dword_parallel[5] =
                crc_in[0] ^ crc_in[1] ^ crc_in[2] ^ crc_in[4] ^
                crc_in[6] ^ crc_in[7] ^ crc_in[9] ^ crc_in[10] ^
                crc_in[13] ^ crc_in[14] ^ crc_in[15] ^ word[0] ^
                word[1] ^ word[2] ^ word[4] ^ word[6] ^ word[7] ^
                word[9] ^ word[10] ^ word[13] ^ word[14] ^ word[15] ^
                word[17] ^ word[18] ^ word[21] ^ word[22] ^ word[26];
            csi2_crc16_dword_parallel[6] =
                crc_in[1] ^ crc_in[2] ^ crc_in[3] ^ crc_in[5] ^
                crc_in[7] ^ crc_in[8] ^ crc_in[10] ^ crc_in[11] ^
                crc_in[14] ^ crc_in[15] ^ word[1] ^ word[2] ^ word[3] ^
                word[5] ^ word[7] ^ word[8] ^ word[10] ^ word[11] ^
                word[14] ^ word[15] ^ word[16] ^ word[18] ^ word[19] ^
                word[22] ^ word[23] ^ word[27];
            csi2_crc16_dword_parallel[7] =
                crc_in[0] ^ crc_in[2] ^ crc_in[3] ^ crc_in[4] ^
                crc_in[6] ^ crc_in[8] ^ crc_in[9] ^ crc_in[11] ^
                crc_in[12] ^ crc_in[15] ^ word[0] ^ word[2] ^ word[3] ^
                word[4] ^ word[6] ^ word[8] ^ word[9] ^ word[11] ^
                word[12] ^ word[15] ^ word[16] ^ word[17] ^ word[19] ^
                word[20] ^ word[23] ^ word[24] ^ word[28];
            csi2_crc16_dword_parallel[8] =
                crc_in[1] ^ crc_in[3] ^ crc_in[4] ^ crc_in[5] ^
                crc_in[7] ^ crc_in[9] ^ crc_in[10] ^ crc_in[12] ^
                crc_in[13] ^ word[1] ^ word[3] ^ word[4] ^ word[5] ^
                word[7] ^ word[9] ^ word[10] ^ word[12] ^ word[13] ^
                word[16] ^ word[17] ^ word[18] ^ word[20] ^ word[21] ^
                word[24] ^ word[25] ^ word[29];
            csi2_crc16_dword_parallel[9] =
                crc_in[2] ^ crc_in[4] ^ crc_in[5] ^ crc_in[6] ^
                crc_in[8] ^ crc_in[10] ^ crc_in[11] ^ crc_in[13] ^
                crc_in[14] ^ word[2] ^ word[4] ^ word[5] ^ word[6] ^
                word[8] ^ word[10] ^ word[11] ^ word[13] ^ word[14] ^
                word[17] ^ word[18] ^ word[19] ^ word[21] ^ word[22] ^
                word[25] ^ word[26] ^ word[30];
            csi2_crc16_dword_parallel[10] =
                crc_in[0] ^ crc_in[3] ^ crc_in[5] ^ crc_in[6] ^
                crc_in[7] ^ crc_in[9] ^ crc_in[11] ^ crc_in[12] ^
                crc_in[14] ^ crc_in[15] ^ word[0] ^ word[3] ^ word[5] ^
                word[6] ^ word[7] ^ word[9] ^ word[11] ^ word[12] ^
                word[14] ^ word[15] ^ word[18] ^ word[19] ^ word[20] ^
                word[22] ^ word[23] ^ word[26] ^ word[27] ^ word[31];
            csi2_crc16_dword_parallel[11] =
                crc_in[0] ^ crc_in[1] ^ crc_in[5] ^ crc_in[7] ^
                crc_in[8] ^ crc_in[15] ^ word[0] ^ word[1] ^ word[5] ^
                word[7] ^ word[8] ^ word[15] ^ word[16] ^ word[19] ^
                word[23] ^ word[27];
            csi2_crc16_dword_parallel[12] =
                crc_in[0] ^ crc_in[1] ^ crc_in[2] ^ crc_in[6] ^
                crc_in[8] ^ crc_in[9] ^ word[0] ^ word[1] ^ word[2] ^
                word[6] ^ word[8] ^ word[9] ^ word[16] ^ word[17] ^
                word[20] ^ word[24] ^ word[28];
            csi2_crc16_dword_parallel[13] =
                crc_in[1] ^ crc_in[2] ^ crc_in[3] ^ crc_in[7] ^
                crc_in[9] ^ crc_in[10] ^ word[1] ^ word[2] ^ word[3] ^
                word[7] ^ word[9] ^ word[10] ^ word[17] ^ word[18] ^
                word[21] ^ word[25] ^ word[29];
            csi2_crc16_dword_parallel[14] =
                crc_in[2] ^ crc_in[3] ^ crc_in[4] ^ crc_in[8] ^
                crc_in[10] ^ crc_in[11] ^ word[2] ^ word[3] ^ word[4] ^
                word[8] ^ word[10] ^ word[11] ^ word[18] ^ word[19] ^
                word[22] ^ word[26] ^ word[30];
            csi2_crc16_dword_parallel[15] =
                crc_in[3] ^ crc_in[4] ^ crc_in[5] ^ crc_in[9] ^
                crc_in[11] ^ crc_in[12] ^ word[3] ^ word[4] ^ word[5] ^
                word[9] ^ word[11] ^ word[12] ^ word[19] ^ word[20] ^
                word[23] ^ word[27] ^ word[31];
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

    (* syn_keep = "true" *) reg [15:0] expected_wc_meta;
    (* syn_keep = "true" *) reg [15:0] expected_wc_sync;
    reg [15:0] expected_wc_q;
    reg [15:0] expected_header_word0_q;
    reg [15:0] expected_header_word1_q;
    reg [14:0] expected_pairs_q;
    reg expected_wc_valid_q;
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
            expected_pairs_q <= 15'd1024;
            expected_wc_valid_q <= 1'b1;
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
            expected_pairs_q <= expected_wc_sync[15:1];
            expected_wc_valid_q <= !expected_wc_sync[0] &&
                (expected_wc_sync >= 16'd4);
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

    // Break the protected-IP-to-parser route at the checker boundary. The
    // MIPI lane aligner and these registers share the recovered word clock.
    wire [15:0] rx_pair0_in = {data1[7:0], data0[7:0]};
    wire [15:0] rx_pair1_in = {data1[15:8], data0[15:8]};
    (* syn_keep = "true" *) reg [15:0] rx_pair0;
    (* syn_keep = "true" *) reg [15:0] rx_pair1;
    reg pair0_sot_q;
    reg pair1_sot_q;
    reg pair0_header0_q;
    reg pair1_header0_q;
    reg pair0_header1_q;
    reg pair1_header1_q;
    reg pair0_header1_low_q;
    reg pair1_header1_low_q;
    always @(posedge byte_clk) begin
        rx_pair0 <= rx_pair0_in;
        rx_pair1 <= rx_pair1_in;
        pair0_sot_q <= rx_pair0_in == 16'hb8b8;
        pair1_sot_q <= rx_pair1_in == 16'hb8b8;
        pair0_header0_q <= rx_pair0_in == expected_header_word0_q;
        pair1_header0_q <= rx_pair1_in == expected_header_word0_q;
        pair0_header1_q <= rx_pair0_in == expected_header_word1_q;
        pair1_header1_q <= rx_pair1_in == expected_header_word1_q;
        pair0_header1_low_q <=
            rx_pair0_in[7:0] == expected_header_word1_q[7:0];
        pair1_header1_low_q <=
            rx_pair1_in[7:0] == expected_header_word1_q[7:0];
    end

    reg [2:0] parser_state_q;
    reg [14:0] payload_pairs_remaining_q;
    reg [15:0] crc16_state_q;
    reg packet_countable_q;
    reg [15:0] packet_wc_q;

    reg [2:0] parser_state_work;
    reg [14:0] payload_pairs_remaining_work;
    reg [15:0] crc16_state_work;
    reg packet_countable_work;
    reg [15:0] packet_wc_work;
    reg complete_event_comb;
    reg [15:0] complete_wc_comb;
    reg [15:0] complete_expected_crc_comb;
    reg [15:0] complete_received_crc_comb;
    reg protocol_event_comb;
    reg sot_event_comb;

    assign parser_active = parser_state_q != ST_SEARCH;

    // Explicit two-pair transitions avoid cascading two generic FSM mux trees.
    // A payload cycle consumes two pairs except at a packet boundary.
    always @* begin
        parser_state_work = parser_state_q;
        payload_pairs_remaining_work = payload_pairs_remaining_q;
        crc16_state_work = crc16_state_q;
        packet_countable_work =
            stats_clear_event ? 1'b0 : packet_countable_q;
        packet_wc_work = packet_wc_q;
        complete_event_comb = 1'b0;
        complete_wc_comb = packet_wc_q;
        complete_expected_crc_comb = crc16_state_q;
        complete_received_crc_comb = rx_pair0;
        protocol_event_comb = 1'b0;
        sot_event_comb = 1'b0;

        case (parser_state_q)
            ST_SEARCH: begin
                if (pair0_sot_q || pair1_sot_q) begin
                    sot_event_comb = 1'b1;
                end
                if (pair0_sot_q) begin
                    if (pair1_header0_q) begin
                        parser_state_work = ST_HEADER1;
                    end else begin
                        parser_state_work = ST_SCAN;
                    end
                end else if (pair1_sot_q) begin
                    parser_state_work = ST_SCAN;
                end
            end

            ST_SCAN: begin
                if (pair0_sot_q || pair1_sot_q) begin
                    sot_event_comb = 1'b1;
                end
                if (pair0_header0_q) begin
                    if (pair1_header1_q &&
                        expected_wc_valid_q) begin
                        parser_state_work = ST_PAYLOAD;
                        payload_pairs_remaining_work = expected_pairs_q;
                        crc16_state_work = 16'hffff;
                        packet_countable_work = !stats_clear_event;
                        packet_wc_work = expected_wc_q;
                    end else begin
                        if (pair1_header1_low_q && !pair1_sot_q) begin
                            protocol_event_comb = !stats_clear_event;
                        end
                        if (pair1_header0_q) begin
                            parser_state_work = ST_HEADER1;
                        end else begin
                            parser_state_work = ST_SCAN;
                        end
                    end
                end else if (pair1_header0_q) begin
                    parser_state_work = ST_HEADER1;
                end
            end

            ST_HEADER1: begin
                if (pair0_sot_q || pair1_sot_q) begin
                    sot_event_comb = 1'b1;
                end
                if (pair0_header1_q &&
                    expected_wc_valid_q) begin
                    // Header word1 is in pair0, so pair1 is payload pair 0.
`ifdef PB_DSI_EVEN_WIDTH_FASTPATH
                    if (expected_pairs_q == 15'd2) begin
                        parser_state_work = ST_PAYLOAD_LAST;
                    end else begin
                        parser_state_work = ST_PAYLOAD_ODD;
                    end
`else
                    parser_state_work = ST_PAYLOAD;
`endif
                    payload_pairs_remaining_work =
                        expected_pairs_q - 15'd1;
                    crc16_state_work =
                        csi2_crc16_word_parallel(16'hffff, rx_pair1);
                    packet_countable_work = !stats_clear_event;
                    packet_wc_work = expected_wc_q;
                end else if (pair0_header0_q &&
                             pair1_header1_q &&
                             expected_wc_valid_q) begin
                    // Recover from an overlapping header candidate.
                    parser_state_work = ST_PAYLOAD;
                    payload_pairs_remaining_work = expected_pairs_q;
                    crc16_state_work = 16'hffff;
                    packet_countable_work = !stats_clear_event;
                    packet_wc_work = expected_wc_q;
                end else begin
                    if (pair0_header1_low_q && !pair0_sot_q) begin
                        protocol_event_comb = !stats_clear_event;
                    end
                    if (pair1_header0_q) begin
                        parser_state_work = ST_HEADER1;
                    end else begin
                        parser_state_work = ST_SCAN;
                    end
                end
            end

            ST_PAYLOAD: begin
`ifdef PB_DSI_EVEN_WIDTH_FASTPATH
                // RGB565 produces an even byte count. For even pixel widths,
                // the two-lane payload also contains an even number of
                // chronological 16-bit pairs, so the single-pair terminal
                // branch below is unreachable. Removing that branch from this
                // build keeps the final CRC mux off the 75 MHz critical path.
                crc16_state_work = csi2_crc16_dword_parallel(
                    crc16_state_q, {rx_pair1, rx_pair0}
                );
                payload_pairs_remaining_work =
                    payload_pairs_remaining_q - 15'd2;
                if (payload_pairs_remaining_q == 15'd2) begin
                    parser_state_work = ST_CRC;
                end
`else
                if (payload_pairs_remaining_q == 15'd1) begin
                    // Last payload pair is pair0 and the received CRC is pair1.
                    crc16_state_work = csi2_crc16_word_parallel(
                        crc16_state_q, rx_pair0
                    );
                    if (packet_countable_q && !stats_clear_event) begin
                        complete_event_comb = 1'b1;
                        complete_wc_comb = packet_wc_q;
                        complete_expected_crc_comb = crc16_state_work;
                        complete_received_crc_comb = rx_pair1;
                    end
                    payload_pairs_remaining_work = 15'd0;
                    packet_countable_work = 1'b0;
                    parser_state_work = ST_SCAN;
                end else begin
                    crc16_state_work = csi2_crc16_dword_parallel(
                        crc16_state_q, {rx_pair1, rx_pair0}
                    );
                    payload_pairs_remaining_work =
                        payload_pairs_remaining_q - 15'd2;
                    if (payload_pairs_remaining_q == 15'd2) begin
                        parser_state_work = ST_CRC;
                    end
                end
`endif
            end

`ifdef PB_DSI_EVEN_WIDTH_FASTPATH
            ST_PAYLOAD_ODD: begin
                // One payload pair was consumed beside header word1. Consume
                // complete two-pair cycles until only the final pair remains.
                crc16_state_work = csi2_crc16_dword_parallel(
                    crc16_state_q, {rx_pair1, rx_pair0}
                );
                payload_pairs_remaining_work =
                    payload_pairs_remaining_q - 15'd2;
                if (payload_pairs_remaining_q == 15'd3) begin
                    parser_state_work = ST_PAYLOAD_LAST;
                end
            end

            ST_PAYLOAD_LAST: begin
                // The final payload pair is pair0 and its CRC is pair1. The
                // dedicated state removes the remaining-count comparison from
                // the final single-pair CRC data path.
                crc16_state_work = csi2_crc16_word_parallel(
                    crc16_state_q, rx_pair0
                );
                if (packet_countable_q && !stats_clear_event) begin
                    complete_event_comb = 1'b1;
                    complete_wc_comb = packet_wc_q;
                    complete_expected_crc_comb = crc16_state_work;
                    complete_received_crc_comb = rx_pair1;
                end
                payload_pairs_remaining_work = 15'd0;
                packet_countable_work = 1'b0;
                parser_state_work = ST_SCAN;
            end
`endif

            ST_CRC: begin
                // The payload ended at pair1 of the previous cycle.
                if (packet_countable_q && !stats_clear_event) begin
                    complete_event_comb = 1'b1;
                    complete_wc_comb = packet_wc_q;
                    complete_expected_crc_comb = crc16_state_q;
                    complete_received_crc_comb = rx_pair0;
                end
                packet_countable_work = 1'b0;
                if (pair1_sot_q) begin
                    sot_event_comb = 1'b1;
                end
                if (pair1_header0_q) begin
                    parser_state_work = ST_HEADER1;
                end else begin
                    parser_state_work = ST_SCAN;
                end
            end

            default: begin
                parser_state_work = ST_SEARCH;
                packet_countable_work = 1'b0;
            end
        endcase
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            parser_state_q <= ST_SEARCH;
            payload_pairs_remaining_q <= 15'd0;
            crc16_state_q <= 16'hffff;
            packet_countable_q <= 1'b0;
            packet_wc_q <= 16'd0;
        end else if (link_clear_event) begin
            parser_state_q <= ST_SEARCH;
            payload_pairs_remaining_q <= 15'd0;
            crc16_state_q <= 16'hffff;
            packet_countable_q <= 1'b0;
            packet_wc_q <= 16'd0;
        end else begin
            parser_state_q <= parser_state_work;
            payload_pairs_remaining_q <= payload_pairs_remaining_work;
            crc16_state_q <= crc16_state_work;
            packet_countable_q <= packet_countable_work;
            packet_wc_q <= packet_wc_work;
        end
    end

    reg complete_event_q;
    reg complete_good_q;
    reg [15:0] complete_wc_q;
    reg complete_pending_q;
    reg [15:0] complete_pending_wc_q;
    reg [15:0] complete_pending_expected_crc_q;
    reg [15:0] complete_pending_received_crc_q;
    reg protocol_event_q;
    reg sot_event_q;

    // Counter inputs are registered so parser/CRC decisions never feed the
    // segmented counter carry chains in the same timing cycle.
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            complete_event_q <= 1'b0;
            complete_good_q <= 1'b0;
            complete_wc_q <= 16'd0;
            complete_pending_q <= 1'b0;
            complete_pending_wc_q <= 16'd0;
            complete_pending_expected_crc_q <= 16'd0;
            complete_pending_received_crc_q <= 16'd0;
            protocol_event_q <= 1'b0;
            sot_event_q <= 1'b0;
        end else if (link_clear_event) begin
            complete_event_q <= 1'b0;
            complete_good_q <= 1'b0;
            complete_wc_q <= 16'd0;
            complete_pending_q <= 1'b0;
            complete_pending_wc_q <= 16'd0;
            complete_pending_expected_crc_q <= 16'd0;
            complete_pending_received_crc_q <= 16'd0;
            protocol_event_q <= 1'b0;
            sot_event_q <= 1'b0;
        end else begin
            complete_event_q <= complete_pending_q;
            if (complete_pending_q) begin
                complete_good_q <= complete_pending_received_crc_q ==
                    complete_pending_expected_crc_q;
                complete_wc_q <= complete_pending_wc_q;
            end
            complete_pending_q <= complete_event_comb;
            if (complete_event_comb) begin
                complete_pending_wc_q <= complete_wc_comb;
                complete_pending_expected_crc_q <=
                    complete_expected_crc_comb;
                complete_pending_received_crc_q <=
                    complete_received_crc_comb;
            end
            protocol_event_q <= protocol_event_comb;
            sot_event_q <= sot_event_comb;
        end
    end

    wire complete_event = complete_event_q;
    wire complete_good = complete_good_q;
    wire complete_crc_fail = !complete_good_q;
    wire [15:0] packet_end_wc_q = complete_wc_q;
    wire protocol_event = protocol_event_q;
    wire sot_event = sot_event_q;

    reg [23:0] byte_count_bin;
    reg [7:0] sot_count_bin;
    reg [15:0] b8_lane0_count_bin;
    reg [15:0] b8_lane1_count_bin;
    wire [1:0] b8_lane0_increment =
        {1'b0, data0[7:0] == 8'hb8} +
        {1'b0, data0[15:8] == 8'hb8};
    wire [1:0] b8_lane1_increment =
        {1'b0, data1[7:0] == 8'hb8} +
        {1'b0, data1[15:8] == 8'hb8};
    reg [1:0] b8_lane0_increment_q;
    reg [1:0] b8_lane1_increment_q;
    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            byte_count_bin <= 24'd0;
            byte_count_gray <= 24'd0;
            sot_count_bin <= 8'd0;
            sot_count_gray <= 16'd0;
            b8_lane0_count_bin <= 16'd0;
            b8_lane1_count_bin <= 16'd0;
            b8_lane0_count_gray <= 16'd0;
            b8_lane1_count_gray <= 16'd0;
            b8_lane0_increment_q <= 2'd0;
            b8_lane1_increment_q <= 2'd0;
        end else begin
            byte_count_bin <= byte_count_bin + 24'd1;
            byte_count_gray <= (byte_count_bin >> 1) ^ byte_count_bin;
            sot_count_gray <=
                {8'd0, ((sot_count_bin >> 1) ^ sot_count_bin)};
            b8_lane0_count_gray <=
                (b8_lane0_count_bin >> 1) ^ b8_lane0_count_bin;
            b8_lane1_count_gray <=
                (b8_lane1_count_bin >> 1) ^ b8_lane1_count_bin;
            b8_lane0_increment_q <= b8_lane0_increment;
            b8_lane1_increment_q <= b8_lane1_increment;
            if (link_clear_event) begin
                sot_count_bin <= 8'd0;
                sot_count_gray <= 16'd0;
                b8_lane0_count_bin <= 16'd0;
                b8_lane1_count_bin <= 16'd0;
                b8_lane0_count_gray <= 16'd0;
                b8_lane1_count_gray <= 16'd0;
                b8_lane0_increment_q <= 2'd0;
                b8_lane1_increment_q <= 2'd0;
            end else if (sot_event) begin
                sot_count_bin <= sot_count_bin + 8'd1;
            end
            if (!link_clear_event) begin
                b8_lane0_count_bin <=
                    b8_lane0_count_bin + b8_lane0_increment_q;
                b8_lane1_count_bin <=
                    b8_lane1_count_bin + b8_lane1_increment_q;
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
    (* syn_keep = "true", syn_preserve = "true" *)
    reg [7:0] snapshot_capture_q;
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
            if ((snapshot_wait_q || snapshot_req_event) &&
                all_counters_settled) begin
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

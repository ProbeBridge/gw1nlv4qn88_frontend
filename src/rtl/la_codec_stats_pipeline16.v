`timescale 1ns/1ps

module la_codec_stats_pipeline16 #(
    parameter integer REALTIME_WORD_BUDGET = 1,
    parameter integer RAW_ESCAPE_WORDS = 8
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         in_valid,
    input  wire         fixed2_enable,
    input  wire         pattern_enable,
    input  wire         event_vcd_enable,
    input  wire         rice_gap_enable,
    input  wire         raw_escape_enable,
    input  wire [7:0]   realtime_credit_words,
    input  wire [127:0] prev_channel_major,
    input  wire [127:0] channel_major,
    input  wire [15:0]  fixed_mask,

    output wire         decision_valid,
    output wire         selected_valid,
    output wire [1:0]   selected_id,
    output wire [3:0]   selected_mode,
    output wire [3:0]   selected_count,
    output wire [15:0]  selected_cost,
    output wire [31:0]  selected_meta,
    output wire         overflow_required,

    output wire [3:0]   candidate_valid,
    output wire [3:0]   candidate_realtime_ok,
    output wire [63:0]  candidate_cost_flat,
    output wire [127:0] candidate_meta_flat,
    output wire [15:0]  event_mask,
    output wire [7:0]   rice_gap_bits
);
    localparam [3:0] MODE_FIXED2     = 4'h1;
    localparam [3:0] MODE_RAW_ESCAPE = 4'h3;
    localparam [3:0] MODE_EVENT_VCD  = 4'h4;
    localparam [3:0] MODE_RICE_GAP   = 4'h6;
    localparam [3:0] MODE_PATTERN    = 4'h7;
    localparam [15:0] REALTIME_WORD_BUDGET_W = REALTIME_WORD_BUDGET;
    localparam [15:0] RAW_ESCAPE_WORDS_W = RAW_ESCAPE_WORDS;

    reg         s0_valid;
    reg         s0_fixed2_enable;
    reg         s0_pattern_enable;
    reg         s0_event_vcd_enable;
    reg         s0_rice_gap_enable;
    reg         s0_raw_escape_enable;
    reg [7:0]   s0_realtime_credit_words;
    reg [127:0] s0_prev_channel_major;
    reg [127:0] s0_channel_major;
    reg [15:0]  s0_fixed_mask;

    wire [15:0] s0_event_mask_comb;
    wire [15:0] s0_pattern_mask_comb;
    genvar event_i;
    generate
        for (event_i = 0; event_i < 16; event_i = event_i + 1) begin : gen_event_mask
            assign s0_event_mask_comb[event_i] =
                s0_channel_major[event_i*8 +: 8] != s0_prev_channel_major[event_i*8 +: 8];
            assign s0_pattern_mask_comb[event_i] =
                s0_event_mask_comb[event_i] &&
                ((s0_channel_major[event_i*8 +: 8] == 8'h00) ||
                 (s0_channel_major[event_i*8 +: 8] == 8'hff) ||
                 (s0_channel_major[event_i*8 +: 8] == 8'h55) ||
                 (s0_channel_major[event_i*8 +: 8] == 8'haa));
        end
    endgenerate

    function [4:0] popcount16;
        input [15:0] value;
        reg [1:0] pair0;
        reg [1:0] pair1;
        reg [1:0] pair2;
        reg [1:0] pair3;
        reg [1:0] pair4;
        reg [1:0] pair5;
        reg [1:0] pair6;
        reg [1:0] pair7;
        reg [2:0] quad0;
        reg [2:0] quad1;
        reg [2:0] quad2;
        reg [2:0] quad3;
        reg [3:0] oct0;
        reg [3:0] oct1;
        begin
            pair0 = {1'b0, value[0]} + {1'b0, value[1]};
            pair1 = {1'b0, value[2]} + {1'b0, value[3]};
            pair2 = {1'b0, value[4]} + {1'b0, value[5]};
            pair3 = {1'b0, value[6]} + {1'b0, value[7]};
            pair4 = {1'b0, value[8]} + {1'b0, value[9]};
            pair5 = {1'b0, value[10]} + {1'b0, value[11]};
            pair6 = {1'b0, value[12]} + {1'b0, value[13]};
            pair7 = {1'b0, value[14]} + {1'b0, value[15]};
            quad0 = {1'b0, pair0} + {1'b0, pair1};
            quad1 = {1'b0, pair2} + {1'b0, pair3};
            quad2 = {1'b0, pair4} + {1'b0, pair5};
            quad3 = {1'b0, pair6} + {1'b0, pair7};
            oct0 = {1'b0, quad0} + {1'b0, quad1};
            oct1 = {1'b0, quad2} + {1'b0, quad3};
            popcount16 = {1'b0, oct0} + {1'b0, oct1};
        end
    endfunction

    function [2:0] count4;
        input [3:0] mask;
        begin
            count4 = {2'd0, mask[0]} + {2'd0, mask[1]} +
                     {2'd0, mask[2]} + {2'd0, mask[3]};
        end
    endfunction

    function [1:0] first4;
        input [3:0] mask;
        begin
            casex (mask)
                4'bxxx1: first4 = 2'd0;
                4'bxx10: first4 = 2'd1;
                4'bx100: first4 = 2'd2;
                default: first4 = 2'd3;
            endcase
        end
    endfunction

    function [1:0] last4;
        input [3:0] mask;
        begin
            casex (mask)
                4'b1xxx: last4 = 2'd3;
                4'b01xx: last4 = 2'd2;
                4'b001x: last4 = 2'd1;
                default: last4 = 2'd0;
            endcase
        end
    endfunction

    function [1:0] intra_qsum4;
        input [3:0] mask;
        begin
            intra_qsum4 = (mask == 4'b1001) ? 2'd1 : 2'd0;
        end
    endfunction

    reg        s1_valid;
    reg        s1_fixed2_enable;
    reg        s1_pattern_enable;
    reg        s1_event_vcd_enable;
    reg        s1_rice_gap_enable;
    reg        s1_raw_escape_enable;
    reg [7:0]  s1_realtime_credit_words;
    reg [15:0] s1_event_mask;
    reg [15:0] s1_pattern_mask;
    reg [15:0] s1_fixed_mask;
    reg [4:0]  s1_event_count;
    reg [4:0]  s1_fixed_count;

    reg        s2_valid;
    reg        s2_fixed2_enable;
    reg        s2_pattern_enable;
    reg        s2_event_vcd_enable;
    reg        s2_rice_gap_enable;
    reg        s2_raw_escape_enable;
    reg [7:0]  s2_realtime_credit_words;
    reg [15:0] s2_event_mask;
    reg [4:0]  s2_pattern_count;
    reg [4:0]  s2_event_count;
    reg [4:0]  s2_fixed_count;
    reg [2:0]  s2_cnt0;
    reg [2:0]  s2_cnt1;
    reg [2:0]  s2_cnt2;
    reg [2:0]  s2_cnt3;
    reg [1:0]  s2_first0;
    reg [1:0]  s2_first1;
    reg [1:0]  s2_first2;
    reg [1:0]  s2_first3;
    reg [1:0]  s2_last0;
    reg [1:0]  s2_last1;
    reg [1:0]  s2_last2;
    reg [1:0]  s2_last3;
    reg [1:0]  s2_intra0;
    reg [1:0]  s2_intra1;
    reg [1:0]  s2_intra2;
    reg [1:0]  s2_intra3;

    wire [4:0] s2_first0_abs = {3'd0, s2_first0};
    wire [4:0] s2_last0_abs = {3'd0, s2_last0};
    wire [4:0] s2_first1_abs = 5'd4 + {3'd0, s2_first1};
    wire [4:0] s2_last1_abs = 5'd4 + {3'd0, s2_last1};
    wire [4:0] s2_first2_abs = 5'd8 + {3'd0, s2_first2};
    wire [4:0] s2_last2_abs = 5'd8 + {3'd0, s2_last2};
    wire [4:0] s2_first3_abs = 5'd12 + {3'd0, s2_first3};
    wire [4:0] s2_last3_abs = 5'd12 + {3'd0, s2_last3};
    wire [4:0] s2_gap01 = s2_first1_abs - s2_last0_abs - 5'd1;
    wire [4:0] s2_gap23 = s2_first3_abs - s2_last2_abs - 5'd1;

    reg        s2a_valid;
    reg        s2a_fixed2_enable;
    reg        s2a_pattern_enable;
    reg        s2a_event_vcd_enable;
    reg        s2a_rice_gap_enable;
    reg        s2a_raw_escape_enable;
    reg [7:0]  s2a_realtime_credit_words;
    reg [15:0] s2a_event_mask;
    reg [4:0]  s2a_pattern_count;
    reg [4:0]  s2a_event_count;
    reg [4:0]  s2a_fixed_count;
    reg        s2a_has0;
    reg        s2a_has1;
    reg        s2a_has2;
    reg        s2a_has3;
    reg [4:0]  s2a_last0_abs;
    reg [4:0]  s2a_last1_abs;
    reg [4:0]  s2a_first2_abs;
    reg [4:0]  s2a_first3_abs;
    reg [9:0]  s2a_q0_start;
    reg [9:0]  s2a_q1_start;
    reg [9:0]  s2a_q1_cross;
    reg [9:0]  s2a_q2_start;
    reg [9:0]  s2a_q3_start;
    reg [9:0]  s2a_q3_cross;
    reg [9:0]  s2a_intra2_q;
    reg [9:0]  s2a_intra3_q;

    wire        s2a_low_has = s2a_has0 || s2a_has1;
    wire        s2a_high_has = s2a_has2 || s2a_has3;
    wire [4:0]  s2a_low_last = s2a_has1 ? s2a_last1_abs : s2a_last0_abs;
    wire [4:0]  s2a_high_first = s2a_has2 ? s2a_first2_abs : s2a_first3_abs;
    wire [9:0]  s2a_low_q_start =
        s2a_has0 ? (s2a_q0_start + (s2a_has1 ? s2a_q1_cross : 10'd0)) :
        (s2a_has1 ? s2a_q1_start : 10'd0);
    wire [9:0]  s2a_high_q_start =
        s2a_has2 ? (s2a_q2_start + (s2a_has3 ? s2a_q3_cross : 10'd0)) :
        (s2a_has3 ? s2a_q3_start : 10'd0);
    wire [9:0]  s2a_high_intra_q =
        s2a_has2 ? (s2a_intra2_q + (s2a_has3 ? s2a_q3_cross : 10'd0)) :
        (s2a_has3 ? s2a_intra3_q : 10'd0);

    reg        s3_valid;
    reg        s3_fixed2_enable;
    reg        s3_pattern_enable;
    reg        s3_event_vcd_enable;
    reg        s3_rice_gap_enable;
    reg        s3_raw_escape_enable;
    reg [7:0]  s3_realtime_credit_words;
    reg [15:0] s3_event_mask;
    reg [4:0]  s3_pattern_count;
    reg [4:0]  s3_event_count;
    reg [4:0]  s3_fixed_count;
    reg        s3_low_has;
    reg        s3_high_has;
    reg [4:0]  s3_low_last;
    reg [4:0]  s3_high_first;
    reg [9:0]  s3_low_q_start;
    reg [9:0]  s3_high_q_start;
    reg [9:0]  s3_high_intra_q;

    wire [4:0] s3_cross_gap = s3_high_first - s3_low_last - 5'd1;

    reg        s3b_valid;
    reg        s3b_fixed2_enable;
    reg        s3b_pattern_enable;
    reg        s3b_event_vcd_enable;
    reg        s3b_rice_gap_enable;
    reg        s3b_raw_escape_enable;
    reg [7:0]  s3b_realtime_credit_words;
    reg [15:0] s3b_event_mask;
    reg [4:0]  s3b_pattern_count;
    reg [4:0]  s3b_event_count;
    reg [4:0]  s3b_fixed_count;
    reg        s3b_low_has;
    reg        s3b_high_has;
    reg [9:0]  s3b_low_q_start;
    reg [9:0]  s3b_high_q_start;
    reg [9:0]  s3b_high_intra_q;
    reg [9:0]  s3b_cross_q;

    reg        s3c_valid;
    reg        s3c_fixed2_enable;
    reg        s3c_pattern_enable;
    reg        s3c_event_vcd_enable;
    reg        s3c_rice_gap_enable;
    reg        s3c_raw_escape_enable;
    reg [7:0]  s3c_realtime_credit_words;
    reg [15:0] s3c_event_mask;
    reg [4:0]  s3c_pattern_count;
    reg [4:0]  s3c_event_count;
    reg [4:0]  s3c_fixed_count;
    reg        s3c_low_has;
    reg        s3c_high_has;
    reg [9:0]  s3c_low_q_start;
    reg [9:0]  s3c_high_q_start;
    reg [9:0]  s3c_high_intra_q;
    reg [9:0]  s3c_rice_q_partial;

    wire [9:0] s3c_final_rice_q_sum =
        (s3c_low_has && s3c_high_has) ?
            (s3c_rice_q_partial + s3c_high_intra_q) :
        (s3c_high_has ? s3c_high_q_start : s3c_low_q_start);

    reg        s3d_valid;
    reg        s3d_fixed2_enable;
    reg        s3d_pattern_enable;
    reg        s3d_event_vcd_enable;
    reg        s3d_rice_gap_enable;
    reg        s3d_raw_escape_enable;
    reg [7:0]  s3d_realtime_credit_words;
    reg [15:0] s3d_event_mask;
    reg [4:0]  s3d_pattern_count;
    reg [4:0]  s3d_event_count;
    reg [4:0]  s3d_fixed_count;
    reg [9:0]  s3d_rice_q_sum;

    reg        s4p_valid;
    reg        s4p_fixed2_enable;
    reg        s4p_pattern_enable;
    reg        s4p_event_vcd_enable;
    reg        s4p_rice_gap_enable;
    reg        s4p_raw_escape_enable;
    reg [7:0]  s4p_realtime_credit_words;
    reg [15:0] s4p_event_mask;
    reg [4:0]  s4p_pattern_count;
    reg [4:0]  s4p_event_count;
    reg [4:0]  s4p_fixed_count;
    reg [9:0]  s4p_rice_gap_bits_wide;

    wire [9:0] s4p_rice_gap_bits_next =
        s3d_rice_q_sum + {4'd0, s3d_event_count, 1'd0};

    reg        s4q_valid;
    reg        s4q_fixed2_enable;
    reg        s4q_pattern_enable;
    reg        s4q_event_vcd_enable;
    reg        s4q_rice_gap_enable;
    reg        s4q_raw_escape_enable;
    reg [7:0]  s4q_realtime_credit_words;
    reg [15:0] s4q_event_mask;
    reg [4:0]  s4q_pattern_count;
    reg [4:0]  s4q_event_count;
    reg [4:0]  s4q_fixed_count;
    reg [9:0]  s4q_rice_gap_bits_wide;
    reg [9:0]  s4q_rice_payload_bits;

    wire [9:0] s4q_rice_payload_bits_next =
        10'd16 + {2'd0, s4p_event_count, 3'd0} + s4p_rice_gap_bits_wide;
    wire [15:0] rice_cost = (s4q_event_count == 5'd0) ? 16'd0 :
                            {6'd0, ((s4q_rice_payload_bits + 10'd15) >> 4)};
    wire [15:0] fixed2_cost = 16'd1;
    wire [15:0] pattern_cost = 16'd1 + {13'd0, ((s4q_event_count + 5'd7) >> 3)};
    wire [15:0] vcd_cost = 16'd1 + {11'd0, ((s4q_event_count + 5'd1) >> 1)};
    wire [15:0] raw_cost = RAW_ESCAPE_WORDS_W;
    wire [15:0] realtime_capacity = {8'd0, s4q_realtime_credit_words} +
                                    REALTIME_WORD_BUDGET_W;

    wire fixed2_valid = s4q_fixed2_enable && (s4q_fixed_count == 5'd2);
    wire pattern_valid = s4q_pattern_enable &&
                         (s4q_event_count != 5'd0) &&
                         (s4q_pattern_count == s4q_event_count);
    wire slot0_take_pattern = pattern_valid &&
                              (!fixed2_valid || (pattern_cost < fixed2_cost));
    wire slot0_valid = fixed2_valid || pattern_valid;
    wire [15:0] slot0_cost = slot0_take_pattern ? pattern_cost : fixed2_cost;
    wire vcd_valid = s4q_event_vcd_enable && (s4q_event_count != 5'd0);
    wire rice_valid = s4q_rice_gap_enable;
    wire raw_valid = s4q_raw_escape_enable;

    wire [31:0] fixed2_meta = {MODE_FIXED2, 4'd2, 8'd0, s4q_event_mask};
    wire [31:0] pattern_meta = {MODE_PATTERN, s4q_event_count[3:0], 8'd0, s4q_event_mask};
    wire [31:0] slot0_meta = slot0_take_pattern ? pattern_meta : fixed2_meta;
    wire [31:0] vcd_meta = {MODE_EVENT_VCD, s4q_event_count[3:0], 8'd0, s4q_event_mask};
    wire [31:0] rice_meta = {MODE_RICE_GAP, s4q_event_count[3:0],
                             2'd1, s4q_rice_gap_bits_wide[5:0], s4q_event_mask};
    wire [31:0] raw_meta = {MODE_RAW_ESCAPE, s4q_event_count[3:0], 8'd0, s4q_event_mask};

    reg        s4c_valid;
    reg [3:0]  s4c_candidate_valid;
    reg [63:0] s4c_candidate_cost_flat;
    reg [127:0] s4c_candidate_meta_flat;
    reg [15:0] s4c_realtime_capacity;
    reg [15:0] s4c_event_mask;
    reg [7:0]  s4c_rice_gap_bits;

    wire [15:0] s4c_slot0_cost = s4c_candidate_cost_flat[0*16 +: 16];
    wire [15:0] s4c_vcd_cost = s4c_candidate_cost_flat[1*16 +: 16];
    wire [15:0] s4c_rice_cost = s4c_candidate_cost_flat[2*16 +: 16];
    wire [15:0] s4c_raw_cost = s4c_candidate_cost_flat[3*16 +: 16];

    wire slot0_rt = s4c_candidate_valid[0] &&
                    (s4c_slot0_cost <= s4c_realtime_capacity);
    wire vcd_rt = s4c_candidate_valid[1] &&
                  (s4c_vcd_cost <= s4c_realtime_capacity);
    wire rice_rt = s4c_candidate_valid[2] &&
                   (s4c_rice_cost <= s4c_realtime_capacity);
    wire raw_rt = s4c_candidate_valid[3] &&
                  (s4c_raw_cost <= s4c_realtime_capacity);

    reg        s4_valid;
    reg [3:0]  s4_candidate_valid;
    reg [3:0]  s4_candidate_realtime_ok;
    reg [63:0] s4_candidate_cost_flat;
    reg [127:0] s4_candidate_meta_flat;
    reg [15:0] s4_event_mask;
    reg [7:0]  s4_rice_gap_bits;

    reg [3:0]  s5_candidate_valid;
    reg [3:0]  s5_candidate_realtime_ok;
    reg [63:0] s5_candidate_cost_flat;
    reg [127:0] s5_candidate_meta_flat;
    reg [15:0] s5_event_mask;
    reg [7:0]  s5_rice_gap_bits;

    reg [3:0]  s6_candidate_valid;
    reg [3:0]  s6_candidate_realtime_ok;
    reg [63:0] s6_candidate_cost_flat;
    reg [127:0] s6_candidate_meta_flat;
    reg [15:0] s6_event_mask;
    reg [7:0]  s6_rice_gap_bits;

    reg [3:0]  s7_candidate_valid;
    reg [3:0]  s7_candidate_realtime_ok;
    reg [63:0] s7_candidate_cost_flat;
    reg [127:0] s7_candidate_meta_flat;
    reg [15:0] s7_event_mask;
    reg [7:0]  s7_rice_gap_bits;

    reg [3:0]  s8_candidate_valid;
    reg [3:0]  s8_candidate_realtime_ok;
    reg [63:0] s8_candidate_cost_flat;
    reg [127:0] s8_candidate_meta_flat;
    reg [15:0] s8_event_mask;
    reg [7:0]  s8_rice_gap_bits;

    assign candidate_valid = s8_candidate_valid;
    assign candidate_realtime_ok = s8_candidate_realtime_ok;
    assign candidate_cost_flat = s8_candidate_cost_flat;
    assign candidate_meta_flat = s8_candidate_meta_flat;
    assign event_mask = s8_event_mask;
    assign rice_gap_bits = s8_rice_gap_bits;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            s0_valid <= 1'b0;
            s0_fixed2_enable <= 1'b0;
            s0_pattern_enable <= 1'b0;
            s0_event_vcd_enable <= 1'b0;
            s0_rice_gap_enable <= 1'b0;
            s0_raw_escape_enable <= 1'b0;
            s0_realtime_credit_words <= 8'd0;
            s0_prev_channel_major <= 128'd0;
            s0_channel_major <= 128'd0;
            s0_fixed_mask <= 16'd0;
            s1_valid <= 1'b0;
            s1_fixed2_enable <= 1'b0;
            s1_pattern_enable <= 1'b0;
            s1_event_vcd_enable <= 1'b0;
            s1_rice_gap_enable <= 1'b0;
            s1_raw_escape_enable <= 1'b0;
            s1_realtime_credit_words <= 8'd0;
            s1_event_mask <= 16'd0;
            s1_pattern_mask <= 16'd0;
            s1_fixed_mask <= 16'd0;
            s1_event_count <= 5'd0;
            s1_fixed_count <= 5'd0;
            s2_valid <= 1'b0;
            s2_fixed2_enable <= 1'b0;
            s2_pattern_enable <= 1'b0;
            s2_event_vcd_enable <= 1'b0;
            s2_rice_gap_enable <= 1'b0;
            s2_raw_escape_enable <= 1'b0;
            s2_realtime_credit_words <= 8'd0;
            s2_event_mask <= 16'd0;
            s2_pattern_count <= 5'd0;
            s2_event_count <= 5'd0;
            s2_fixed_count <= 5'd0;
            s2_cnt0 <= 3'd0;
            s2_cnt1 <= 3'd0;
            s2_cnt2 <= 3'd0;
            s2_cnt3 <= 3'd0;
            s2_first0 <= 2'd0;
            s2_first1 <= 2'd0;
            s2_first2 <= 2'd0;
            s2_first3 <= 2'd0;
            s2_last0 <= 2'd0;
            s2_last1 <= 2'd0;
            s2_last2 <= 2'd0;
            s2_last3 <= 2'd0;
            s2_intra0 <= 2'd0;
            s2_intra1 <= 2'd0;
            s2_intra2 <= 2'd0;
            s2_intra3 <= 2'd0;
            s2a_valid <= 1'b0;
            s2a_fixed2_enable <= 1'b0;
            s2a_pattern_enable <= 1'b0;
            s2a_event_vcd_enable <= 1'b0;
            s2a_rice_gap_enable <= 1'b0;
            s2a_raw_escape_enable <= 1'b0;
            s2a_realtime_credit_words <= 8'd0;
            s2a_event_mask <= 16'd0;
            s2a_pattern_count <= 5'd0;
            s2a_event_count <= 5'd0;
            s2a_fixed_count <= 5'd0;
            s2a_has0 <= 1'b0;
            s2a_has1 <= 1'b0;
            s2a_has2 <= 1'b0;
            s2a_has3 <= 1'b0;
            s2a_last0_abs <= 5'd0;
            s2a_last1_abs <= 5'd0;
            s2a_first2_abs <= 5'd0;
            s2a_first3_abs <= 5'd0;
            s2a_q0_start <= 10'd0;
            s2a_q1_start <= 10'd0;
            s2a_q1_cross <= 10'd0;
            s2a_q2_start <= 10'd0;
            s2a_q3_start <= 10'd0;
            s2a_q3_cross <= 10'd0;
            s2a_intra2_q <= 10'd0;
            s2a_intra3_q <= 10'd0;
            s3_valid <= 1'b0;
            s3_fixed2_enable <= 1'b0;
            s3_pattern_enable <= 1'b0;
            s3_event_vcd_enable <= 1'b0;
            s3_rice_gap_enable <= 1'b0;
            s3_raw_escape_enable <= 1'b0;
            s3_realtime_credit_words <= 8'd0;
            s3_event_mask <= 16'd0;
            s3_pattern_count <= 5'd0;
            s3_event_count <= 5'd0;
            s3_fixed_count <= 5'd0;
            s3_low_has <= 1'b0;
            s3_high_has <= 1'b0;
            s3_low_last <= 5'd0;
            s3_high_first <= 5'd0;
            s3_low_q_start <= 10'd0;
            s3_high_q_start <= 10'd0;
            s3_high_intra_q <= 10'd0;
            s3b_valid <= 1'b0;
            s3b_fixed2_enable <= 1'b0;
            s3b_pattern_enable <= 1'b0;
            s3b_event_vcd_enable <= 1'b0;
            s3b_rice_gap_enable <= 1'b0;
            s3b_raw_escape_enable <= 1'b0;
            s3b_realtime_credit_words <= 8'd0;
            s3b_event_mask <= 16'd0;
            s3b_pattern_count <= 5'd0;
            s3b_event_count <= 5'd0;
            s3b_fixed_count <= 5'd0;
            s3b_low_has <= 1'b0;
            s3b_high_has <= 1'b0;
            s3b_low_q_start <= 10'd0;
            s3b_high_q_start <= 10'd0;
            s3b_high_intra_q <= 10'd0;
            s3b_cross_q <= 10'd0;
            s3c_valid <= 1'b0;
            s3c_fixed2_enable <= 1'b0;
            s3c_pattern_enable <= 1'b0;
            s3c_event_vcd_enable <= 1'b0;
            s3c_rice_gap_enable <= 1'b0;
            s3c_raw_escape_enable <= 1'b0;
            s3c_realtime_credit_words <= 8'd0;
            s3c_event_mask <= 16'd0;
            s3c_pattern_count <= 5'd0;
            s3c_event_count <= 5'd0;
            s3c_fixed_count <= 5'd0;
            s3c_low_has <= 1'b0;
            s3c_high_has <= 1'b0;
            s3c_low_q_start <= 10'd0;
            s3c_high_q_start <= 10'd0;
            s3c_high_intra_q <= 10'd0;
            s3c_rice_q_partial <= 10'd0;
            s3d_valid <= 1'b0;
            s3d_fixed2_enable <= 1'b0;
            s3d_pattern_enable <= 1'b0;
            s3d_event_vcd_enable <= 1'b0;
            s3d_rice_gap_enable <= 1'b0;
            s3d_raw_escape_enable <= 1'b0;
            s3d_realtime_credit_words <= 8'd0;
            s3d_event_mask <= 16'd0;
            s3d_pattern_count <= 5'd0;
            s3d_event_count <= 5'd0;
            s3d_fixed_count <= 5'd0;
            s3d_rice_q_sum <= 10'd0;
            s4p_valid <= 1'b0;
            s4p_fixed2_enable <= 1'b0;
            s4p_pattern_enable <= 1'b0;
            s4p_event_vcd_enable <= 1'b0;
            s4p_rice_gap_enable <= 1'b0;
            s4p_raw_escape_enable <= 1'b0;
            s4p_realtime_credit_words <= 8'd0;
            s4p_event_mask <= 16'd0;
            s4p_pattern_count <= 5'd0;
            s4p_event_count <= 5'd0;
            s4p_fixed_count <= 5'd0;
            s4p_rice_gap_bits_wide <= 10'd0;
            s4q_valid <= 1'b0;
            s4q_fixed2_enable <= 1'b0;
            s4q_pattern_enable <= 1'b0;
            s4q_event_vcd_enable <= 1'b0;
            s4q_rice_gap_enable <= 1'b0;
            s4q_raw_escape_enable <= 1'b0;
            s4q_realtime_credit_words <= 8'd0;
            s4q_event_mask <= 16'd0;
            s4q_pattern_count <= 5'd0;
            s4q_event_count <= 5'd0;
            s4q_fixed_count <= 5'd0;
            s4q_rice_gap_bits_wide <= 10'd0;
            s4q_rice_payload_bits <= 10'd0;
            s4c_valid <= 1'b0;
            s4c_candidate_valid <= 4'd0;
            s4c_candidate_cost_flat <= 64'd0;
            s4c_candidate_meta_flat <= 128'd0;
            s4c_realtime_capacity <= 16'd0;
            s4c_event_mask <= 16'd0;
            s4c_rice_gap_bits <= 8'd0;
            s4_valid <= 1'b0;
            s4_candidate_valid <= 4'd0;
            s4_candidate_realtime_ok <= 4'd0;
            s4_candidate_cost_flat <= 64'd0;
            s4_candidate_meta_flat <= 128'd0;
            s4_event_mask <= 16'd0;
            s4_rice_gap_bits <= 8'd0;
            s5_candidate_valid <= 4'd0;
            s5_candidate_realtime_ok <= 4'd0;
            s5_candidate_cost_flat <= 64'd0;
            s5_candidate_meta_flat <= 128'd0;
            s5_event_mask <= 16'd0;
            s5_rice_gap_bits <= 8'd0;
            s6_candidate_valid <= 4'd0;
            s6_candidate_realtime_ok <= 4'd0;
            s6_candidate_cost_flat <= 64'd0;
            s6_candidate_meta_flat <= 128'd0;
            s6_event_mask <= 16'd0;
            s6_rice_gap_bits <= 8'd0;
            s7_candidate_valid <= 4'd0;
            s7_candidate_realtime_ok <= 4'd0;
            s7_candidate_cost_flat <= 64'd0;
            s7_candidate_meta_flat <= 128'd0;
            s7_event_mask <= 16'd0;
            s7_rice_gap_bits <= 8'd0;
            s8_candidate_valid <= 4'd0;
            s8_candidate_realtime_ok <= 4'd0;
            s8_candidate_cost_flat <= 64'd0;
            s8_candidate_meta_flat <= 128'd0;
            s8_event_mask <= 16'd0;
            s8_rice_gap_bits <= 8'd0;
        end else begin
            s0_valid <= in_valid;
            if (in_valid) begin
                s0_fixed2_enable <= fixed2_enable;
                s0_pattern_enable <= pattern_enable;
                s0_event_vcd_enable <= event_vcd_enable;
                s0_rice_gap_enable <= rice_gap_enable;
                s0_raw_escape_enable <= raw_escape_enable;
                s0_realtime_credit_words <= realtime_credit_words;
                s0_prev_channel_major <= prev_channel_major;
                s0_channel_major <= channel_major;
                s0_fixed_mask <= fixed_mask;
            end

            s1_valid <= s0_valid;
            s1_fixed2_enable <= s0_fixed2_enable;
            s1_pattern_enable <= s0_pattern_enable;
            s1_event_vcd_enable <= s0_event_vcd_enable;
            s1_rice_gap_enable <= s0_rice_gap_enable;
            s1_raw_escape_enable <= s0_raw_escape_enable;
            s1_realtime_credit_words <= s0_realtime_credit_words;
            s1_event_mask <= s0_event_mask_comb;
            s1_pattern_mask <= s0_pattern_mask_comb;
            s1_fixed_mask <= s0_fixed_mask;
            s1_event_count <= 5'd0;
            s1_fixed_count <= 5'd0;

            s2_valid <= s1_valid;
            s2_fixed2_enable <= s1_fixed2_enable;
            s2_pattern_enable <= s1_pattern_enable;
            s2_event_vcd_enable <= s1_event_vcd_enable;
            s2_rice_gap_enable <= s1_rice_gap_enable;
            s2_raw_escape_enable <= s1_raw_escape_enable;
            s2_realtime_credit_words <= s1_realtime_credit_words;
            s2_event_mask <= s1_event_mask;
            s2_pattern_count <= popcount16(s1_pattern_mask);
            s2_event_count <= 5'd0;
            s2_fixed_count <= popcount16(s1_fixed_mask);
            s2_cnt0 <= count4(s1_event_mask[3:0]);
            s2_cnt1 <= count4(s1_event_mask[7:4]);
            s2_cnt2 <= count4(s1_event_mask[11:8]);
            s2_cnt3 <= count4(s1_event_mask[15:12]);
            s2_first0 <= first4(s1_event_mask[3:0]);
            s2_first1 <= first4(s1_event_mask[7:4]);
            s2_first2 <= first4(s1_event_mask[11:8]);
            s2_first3 <= first4(s1_event_mask[15:12]);
            s2_last0 <= last4(s1_event_mask[3:0]);
            s2_last1 <= last4(s1_event_mask[7:4]);
            s2_last2 <= last4(s1_event_mask[11:8]);
            s2_last3 <= last4(s1_event_mask[15:12]);
            s2_intra0 <= intra_qsum4(s1_event_mask[3:0]);
            s2_intra1 <= intra_qsum4(s1_event_mask[7:4]);
            s2_intra2 <= intra_qsum4(s1_event_mask[11:8]);
            s2_intra3 <= intra_qsum4(s1_event_mask[15:12]);

            s2a_valid <= s2_valid;
            s2a_fixed2_enable <= s2_fixed2_enable;
            s2a_pattern_enable <= s2_pattern_enable;
            s2a_event_vcd_enable <= s2_event_vcd_enable;
            s2a_rice_gap_enable <= s2_rice_gap_enable;
            s2a_raw_escape_enable <= s2_raw_escape_enable;
            s2a_realtime_credit_words <= s2_realtime_credit_words;
            s2a_event_mask <= s2_event_mask;
            s2a_pattern_count <= s2_pattern_count;
            s2a_event_count <= {2'd0, s2_cnt0} + {2'd0, s2_cnt1} +
                                {2'd0, s2_cnt2} + {2'd0, s2_cnt3};
            s2a_fixed_count <= s2_fixed_count;
            s2a_has0 <= s2_cnt0 != 3'd0;
            s2a_has1 <= s2_cnt1 != 3'd0;
            s2a_has2 <= s2_cnt2 != 3'd0;
            s2a_has3 <= s2_cnt3 != 3'd0;
            s2a_last0_abs <= s2_last0_abs;
            s2a_last1_abs <= s2_last1_abs;
            s2a_first2_abs <= s2_first2_abs;
            s2a_first3_abs <= s2_first3_abs;
            s2a_q0_start <= (s2_cnt0 != 3'd0) ?
                             ({6'd0, s2_first0_abs[4:1]} + {8'd0, s2_intra0}) :
                             10'd0;
            s2a_q1_start <= (s2_cnt1 != 3'd0) ?
                             ({6'd0, s2_first1_abs[4:1]} + {8'd0, s2_intra1}) :
                             10'd0;
            s2a_q1_cross <= (s2_cnt0 != 3'd0 && s2_cnt1 != 3'd0) ?
                             ({6'd0, s2_gap01[4:1]} + {8'd0, s2_intra1}) :
                             10'd0;
            s2a_q2_start <= (s2_cnt2 != 3'd0) ?
                             ({6'd0, s2_first2_abs[4:1]} + {8'd0, s2_intra2}) :
                             10'd0;
            s2a_q3_start <= (s2_cnt3 != 3'd0) ?
                             ({6'd0, s2_first3_abs[4:1]} + {8'd0, s2_intra3}) :
                             10'd0;
            s2a_q3_cross <= (s2_cnt2 != 3'd0 && s2_cnt3 != 3'd0) ?
                             ({6'd0, s2_gap23[4:1]} + {8'd0, s2_intra3}) :
                             10'd0;
            s2a_intra2_q <= {8'd0, s2_intra2};
            s2a_intra3_q <= {8'd0, s2_intra3};

            s3_valid <= s2a_valid;
            s3_fixed2_enable <= s2a_fixed2_enable;
            s3_pattern_enable <= s2a_pattern_enable;
            s3_event_vcd_enable <= s2a_event_vcd_enable;
            s3_rice_gap_enable <= s2a_rice_gap_enable;
            s3_raw_escape_enable <= s2a_raw_escape_enable;
            s3_realtime_credit_words <= s2a_realtime_credit_words;
            s3_event_mask <= s2a_event_mask;
            s3_pattern_count <= s2a_pattern_count;
            s3_event_count <= s2a_event_count;
            s3_fixed_count <= s2a_fixed_count;
            s3_low_has <= s2a_low_has;
            s3_high_has <= s2a_high_has;
            s3_low_last <= s2a_low_last;
            s3_high_first <= s2a_high_first;
            s3_low_q_start <= s2a_low_q_start;
            s3_high_q_start <= s2a_high_q_start;
            s3_high_intra_q <= s2a_high_intra_q;

            s3b_valid <= s3_valid;
            s3b_fixed2_enable <= s3_fixed2_enable;
            s3b_pattern_enable <= s3_pattern_enable;
            s3b_event_vcd_enable <= s3_event_vcd_enable;
            s3b_rice_gap_enable <= s3_rice_gap_enable;
            s3b_raw_escape_enable <= s3_raw_escape_enable;
            s3b_realtime_credit_words <= s3_realtime_credit_words;
            s3b_event_mask <= s3_event_mask;
            s3b_pattern_count <= s3_pattern_count;
            s3b_event_count <= s3_event_count;
            s3b_fixed_count <= s3_fixed_count;
            s3b_low_has <= s3_low_has;
            s3b_high_has <= s3_high_has;
            s3b_low_q_start <= s3_low_q_start;
            s3b_high_q_start <= s3_high_q_start;
            s3b_high_intra_q <= s3_high_intra_q;
            s3b_cross_q <= {6'd0, s3_cross_gap[4:1]};

            s3c_valid <= s3b_valid;
            s3c_fixed2_enable <= s3b_fixed2_enable;
            s3c_pattern_enable <= s3b_pattern_enable;
            s3c_event_vcd_enable <= s3b_event_vcd_enable;
            s3c_rice_gap_enable <= s3b_rice_gap_enable;
            s3c_raw_escape_enable <= s3b_raw_escape_enable;
            s3c_realtime_credit_words <= s3b_realtime_credit_words;
            s3c_event_mask <= s3b_event_mask;
            s3c_pattern_count <= s3b_pattern_count;
            s3c_event_count <= s3b_event_count;
            s3c_fixed_count <= s3b_fixed_count;
            s3c_low_has <= s3b_low_has;
            s3c_high_has <= s3b_high_has;
            s3c_low_q_start <= s3b_low_q_start;
            s3c_high_q_start <= s3b_high_q_start;
            s3c_high_intra_q <= s3b_high_intra_q;
            s3c_rice_q_partial <= s3b_low_q_start + s3b_cross_q;

            s3d_valid <= s3c_valid;
            s3d_fixed2_enable <= s3c_fixed2_enable;
            s3d_pattern_enable <= s3c_pattern_enable;
            s3d_event_vcd_enable <= s3c_event_vcd_enable;
            s3d_rice_gap_enable <= s3c_rice_gap_enable;
            s3d_raw_escape_enable <= s3c_raw_escape_enable;
            s3d_realtime_credit_words <= s3c_realtime_credit_words;
            s3d_event_mask <= s3c_event_mask;
            s3d_pattern_count <= s3c_pattern_count;
            s3d_event_count <= s3c_event_count;
            s3d_fixed_count <= s3c_fixed_count;
            s3d_rice_q_sum <= s3c_final_rice_q_sum;

            s4p_valid <= s3d_valid;
            if (s3d_valid) begin
                s4p_fixed2_enable <= s3d_fixed2_enable;
                s4p_pattern_enable <= s3d_pattern_enable;
                s4p_event_vcd_enable <= s3d_event_vcd_enable;
                s4p_rice_gap_enable <= s3d_rice_gap_enable;
                s4p_raw_escape_enable <= s3d_raw_escape_enable;
                s4p_realtime_credit_words <= s3d_realtime_credit_words;
                s4p_event_mask <= s3d_event_mask;
                s4p_pattern_count <= s3d_pattern_count;
                s4p_event_count <= s3d_event_count;
                s4p_fixed_count <= s3d_fixed_count;
                s4p_rice_gap_bits_wide <= s4p_rice_gap_bits_next;
            end else begin
                s4p_fixed2_enable <= 1'b0;
                s4p_pattern_enable <= 1'b0;
                s4p_event_vcd_enable <= 1'b0;
                s4p_rice_gap_enable <= 1'b0;
                s4p_raw_escape_enable <= 1'b0;
                s4p_realtime_credit_words <= 8'd0;
                s4p_event_mask <= 16'd0;
                s4p_pattern_count <= 5'd0;
                s4p_event_count <= 5'd0;
                s4p_fixed_count <= 5'd0;
                s4p_rice_gap_bits_wide <= 10'd0;
            end

            s4q_valid <= s4p_valid;
            if (s4p_valid) begin
                s4q_fixed2_enable <= s4p_fixed2_enable;
                s4q_pattern_enable <= s4p_pattern_enable;
                s4q_event_vcd_enable <= s4p_event_vcd_enable;
                s4q_rice_gap_enable <= s4p_rice_gap_enable;
                s4q_raw_escape_enable <= s4p_raw_escape_enable;
                s4q_realtime_credit_words <= s4p_realtime_credit_words;
                s4q_event_mask <= s4p_event_mask;
                s4q_pattern_count <= s4p_pattern_count;
                s4q_event_count <= s4p_event_count;
                s4q_fixed_count <= s4p_fixed_count;
                s4q_rice_gap_bits_wide <= s4p_rice_gap_bits_wide;
                s4q_rice_payload_bits <= s4q_rice_payload_bits_next;
            end else begin
                s4q_fixed2_enable <= 1'b0;
                s4q_pattern_enable <= 1'b0;
                s4q_event_vcd_enable <= 1'b0;
                s4q_rice_gap_enable <= 1'b0;
                s4q_raw_escape_enable <= 1'b0;
                s4q_realtime_credit_words <= 8'd0;
                s4q_event_mask <= 16'd0;
                s4q_pattern_count <= 5'd0;
                s4q_event_count <= 5'd0;
                s4q_fixed_count <= 5'd0;
                s4q_rice_gap_bits_wide <= 10'd0;
                s4q_rice_payload_bits <= 10'd0;
            end

            s4c_valid <= s4q_valid;
            if (s4q_valid) begin
                s4c_candidate_valid <= {raw_valid, rice_valid, vcd_valid, slot0_valid};
                s4c_candidate_cost_flat <= {raw_cost, rice_cost, vcd_cost, slot0_cost};
                s4c_candidate_meta_flat <= {raw_meta, rice_meta, vcd_meta, slot0_meta};
                s4c_realtime_capacity <= realtime_capacity;
                s4c_event_mask <= s4q_event_mask;
                s4c_rice_gap_bits <= s4q_rice_gap_bits_wide[7:0];
            end else begin
                s4c_candidate_valid <= 4'd0;
                s4c_candidate_cost_flat <= 64'd0;
                s4c_candidate_meta_flat <= 128'd0;
                s4c_realtime_capacity <= 16'd0;
                s4c_event_mask <= 16'd0;
                s4c_rice_gap_bits <= 8'd0;
            end

            s4_valid <= s4c_valid;
            if (s4c_valid) begin
                s4_candidate_valid <= s4c_candidate_valid;
                s4_candidate_realtime_ok <= {raw_rt, rice_rt, vcd_rt, slot0_rt};
                s4_candidate_cost_flat <= s4c_candidate_cost_flat;
                s4_candidate_meta_flat <= s4c_candidate_meta_flat;
                s4_event_mask <= s4c_event_mask;
                s4_rice_gap_bits <= s4c_rice_gap_bits;
            end else begin
                s4_candidate_valid <= 4'd0;
                s4_candidate_realtime_ok <= 4'd0;
                s4_candidate_cost_flat <= 64'd0;
                s4_candidate_meta_flat <= 128'd0;
                s4_event_mask <= 16'd0;
                s4_rice_gap_bits <= 8'd0;
            end

            if (s4_valid) begin
                s5_candidate_valid <= s4_candidate_valid;
                s5_candidate_realtime_ok <= s4_candidate_realtime_ok;
                s5_candidate_cost_flat <= s4_candidate_cost_flat;
                s5_candidate_meta_flat <= s4_candidate_meta_flat;
                s5_event_mask <= s4_event_mask;
                s5_rice_gap_bits <= s4_rice_gap_bits;
            end else begin
                s5_candidate_valid <= 4'd0;
                s5_candidate_realtime_ok <= 4'd0;
                s5_candidate_cost_flat <= 64'd0;
                s5_candidate_meta_flat <= 128'd0;
                s5_event_mask <= 16'd0;
                s5_rice_gap_bits <= 8'd0;
            end

            s6_candidate_valid <= s5_candidate_valid;
            s6_candidate_realtime_ok <= s5_candidate_realtime_ok;
            s6_candidate_cost_flat <= s5_candidate_cost_flat;
            s6_candidate_meta_flat <= s5_candidate_meta_flat;
            s6_event_mask <= s5_event_mask;
            s6_rice_gap_bits <= s5_rice_gap_bits;

            s7_candidate_valid <= s6_candidate_valid;
            s7_candidate_realtime_ok <= s6_candidate_realtime_ok;
            s7_candidate_cost_flat <= s6_candidate_cost_flat;
            s7_candidate_meta_flat <= s6_candidate_meta_flat;
            s7_event_mask <= s6_event_mask;
            s7_rice_gap_bits <= s6_rice_gap_bits;

            s8_candidate_valid <= s7_candidate_valid;
            s8_candidate_realtime_ok <= s7_candidate_realtime_ok;
            s8_candidate_cost_flat <= s7_candidate_cost_flat;
            s8_candidate_meta_flat <= s7_candidate_meta_flat;
            s8_event_mask <= s7_event_mask;
            s8_rice_gap_bits <= s7_rice_gap_bits;
        end
    end

    la_codec_candidate_selector #(
        .CANDIDATES(4),
        .COST_WIDTH(16),
        .META_WIDTH(32)
    ) selector (
        .clk(clk),
        .reset(reset),
        .in_valid(s4_valid),
        .cand_valid(s4_candidate_valid),
        .cand_realtime_ok(s4_candidate_realtime_ok),
        .cand_cost_flat(s4_candidate_cost_flat),
        .cand_meta_flat(s4_candidate_meta_flat),
        .decision_valid(decision_valid),
        .select_valid(selected_valid),
        .select_id(selected_id),
        .select_onehot(),
        .select_cost(selected_cost),
        .select_meta(selected_meta),
        .overflow_required(overflow_required)
    );

    assign selected_mode = selected_meta[31:28];
    assign selected_count = selected_meta[27:24];
endmodule

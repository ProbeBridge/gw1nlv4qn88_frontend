`timescale 1ns/1ps

module la_codec_stats_fabric8 #(
    parameter integer REALTIME_WORD_BUDGET = 2,
    parameter integer RAW_WORDS = 8
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         in_valid,
    input  wire [7:0]   enable_mask,
    input  wire [7:0]   realtime_credit_words,
    input  wire [7:0]   encoder_cycle_budget,
    input  wire [127:0] prev_channel_major,
    input  wire [127:0] channel_major,
    input  wire [15:0]  fixed_mask,

    output wire         decision_valid,
    output wire         selected_valid,
    output wire [2:0]   selected_id,
    output wire [3:0]   selected_mode,
    output wire [15:0]  selected_cost,
    output wire [15:0]  selected_cycles,
    output wire [31:0]  selected_meta,
    output wire         overflow_required,

    output wire [7:0]   candidate_valid,
    output wire [7:0]   candidate_realtime_ok,
    output wire [127:0] candidate_cost_flat,
    output wire [127:0] candidate_cycles_flat,
    output wire [255:0] candidate_meta_flat,
    output wire [15:0]  event_mask,
    output wire [4:0]   event_count
);
    localparam [3:0] MODE_RAW       = 4'h3;
    localparam [3:0] MODE_STATIC    = 4'h0;
    localparam [3:0] MODE_FIXED2    = 4'h1;
    localparam [3:0] MODE_EVENT_VCD = 4'h4;
    localparam [3:0] MODE_RICE_GAP  = 4'h6;
    localparam [3:0] MODE_PATTERN   = 4'h7;
    localparam [3:0] MODE_BPD       = 4'h8;
    localparam [3:0] MODE_RLE       = 4'h9;

    localparam [15:0] REALTIME_WORD_BUDGET_W = REALTIME_WORD_BUDGET;
    localparam [15:0] RAW_WORDS_W = RAW_WORDS;

    reg         s0_valid;
    reg [7:0]   s0_enable_mask;
    reg [7:0]   s0_realtime_credit_words;
    reg [7:0]   s0_encoder_cycle_budget;
    reg [127:0] s0_prev_channel_major;
    reg [127:0] s0_channel_major;
    reg [15:0]  s0_fixed_mask;

    wire [15:0] s0_event_mask_comb;
    wire [15:0] s0_pattern_mask_comb;
    genvar ch_i;
    generate
        for (ch_i = 0; ch_i < 16; ch_i = ch_i + 1) begin : gen_masks
            assign s0_event_mask_comb[ch_i] =
                s0_channel_major[ch_i*8 +: 8] != s0_prev_channel_major[ch_i*8 +: 8];
            assign s0_pattern_mask_comb[ch_i] =
                s0_event_mask_comb[ch_i] &&
                ((s0_channel_major[ch_i*8 +: 8] == 8'h00) ||
                 (s0_channel_major[ch_i*8 +: 8] == 8'hff) ||
                 (s0_channel_major[ch_i*8 +: 8] == 8'h55) ||
                 (s0_channel_major[ch_i*8 +: 8] == 8'haa));
        end
    endgenerate

    function [2:0] popcount4;
        input [3:0] value;
        begin
            case (value)
                4'h0: popcount4 = 3'd0;
                4'h1: popcount4 = 3'd1;
                4'h2: popcount4 = 3'd1;
                4'h3: popcount4 = 3'd2;
                4'h4: popcount4 = 3'd1;
                4'h5: popcount4 = 3'd2;
                4'h6: popcount4 = 3'd2;
                4'h7: popcount4 = 3'd3;
                4'h8: popcount4 = 3'd1;
                4'h9: popcount4 = 3'd2;
                4'ha: popcount4 = 3'd2;
                4'hb: popcount4 = 3'd3;
                4'hc: popcount4 = 3'd2;
                4'hd: popcount4 = 3'd3;
                4'he: popcount4 = 3'd3;
                default: popcount4 = 3'd4;
            endcase
        end
    endfunction

    function [4:0] popcount16;
        input [15:0] value;
        reg [3:0] low_count;
        reg [3:0] high_count;
        begin
            low_count = {1'b0, popcount4(value[3:0])} +
                        {1'b0, popcount4(value[7:4])};
            high_count = {1'b0, popcount4(value[11:8])} +
                         {1'b0, popcount4(value[15:12])};
            popcount16 = {1'b0, low_count} + {1'b0, high_count};
        end
    endfunction

    reg        s1_valid;
    reg [7:0]  s1_enable_mask;
    reg [7:0]  s1_realtime_credit_words;
    reg [7:0]  s1_encoder_cycle_budget;
    reg [15:0] s1_event_mask;
    reg [15:0] s1_pattern_mask;
    reg [15:0] s1_fixed_mask;

    reg        s2p_valid;
    reg [7:0]  s2p_enable_mask;
    reg [7:0]  s2p_realtime_credit_words;
    reg [7:0]  s2p_encoder_cycle_budget;
    reg [15:0] s2p_event_mask;
    reg [15:0] s2p_fixed_mask;
    reg [3:0]  s2p_event_low_count;
    reg [3:0]  s2p_event_high_count;
    reg [3:0]  s2p_pattern_low_count;
    reg [3:0]  s2p_pattern_high_count;
    reg [3:0]  s2p_fixed_low_count;
    reg [3:0]  s2p_fixed_high_count;

    reg        s2_valid;
    reg [7:0]  s2_enable_mask;
    reg [7:0]  s2_realtime_credit_words;
    reg [7:0]  s2_encoder_cycle_budget;
    reg [15:0] s2_event_mask;
    reg [15:0] s2_fixed_mask;
    reg [4:0]  s2_event_count;
    reg [4:0]  s2_pattern_count;
    reg [4:0]  s2_fixed_count;

    reg        s3_valid;
    reg [7:0]  s3_candidate_valid;
    reg [7:0]  s3_candidate_realtime_ok;
    reg [127:0] s3_candidate_cost_flat;
    reg [127:0] s3_candidate_cycles_flat;
    reg [255:0] s3_candidate_meta_flat;
    reg [15:0] s3_event_mask;
    reg [4:0]  s3_event_count;

    wire [15:0] realtime_capacity =
        {8'd0, s2_realtime_credit_words} + REALTIME_WORD_BUDGET_W;
    wire [15:0] cycle_budget = {8'd0, s2_encoder_cycle_budget};

    wire raw_valid = s2_enable_mask[0];
    wire static_valid = s2_enable_mask[1] && (s2_event_count == 5'd0);
    wire fixed2_valid = s2_enable_mask[2] && (s2_fixed_count == 5'd2);
    wire event_valid = s2_enable_mask[3] && (s2_event_count != 5'd0);
    wire rice_valid = s2_enable_mask[4];
    wire pattern_valid = s2_enable_mask[5] &&
                         (s2_event_count != 5'd0) &&
                         (s2_pattern_count == s2_event_count);
    wire bpd_valid = s2_enable_mask[6] && (s2_event_count != 5'd0) &&
                     (s2_event_count <= 5'd8);
    wire rle_valid = s2_enable_mask[7] && (s2_event_count <= 5'd4);

    wire [15:0] raw_cost = RAW_WORDS_W;
    wire [15:0] static_cost = 16'd0;
    wire [15:0] fixed2_cost = 16'd1;
    wire [15:0] event_cost = 16'd1 + {11'd0, ((s2_event_count + 5'd1) >> 1)};
    wire [15:0] rice_cost = (s2_event_count == 5'd0) ? 16'd0 :
                            (16'd1 + {12'd0, ((s2_event_count + 5'd3) >> 2)});
    wire [15:0] pattern_cost = 16'd1 + {13'd0, ((s2_event_count + 5'd7) >> 3)};
    wire [15:0] bpd_cost = 16'd2;
    wire [15:0] rle_cost = (s2_event_count == 5'd0) ? 16'd0 :
                           (16'd1 + {12'd0, ((s2_event_count + 5'd1) >> 1)});

    wire [15:0] raw_cycles = 16'd8;
    wire [15:0] static_cycles = 16'd1;
    wire [15:0] fixed2_cycles = 16'd1;
    wire [15:0] event_cycles = 16'd1 + {11'd0, s2_event_count};
    wire [15:0] rice_cycles = 16'd2 + {11'd0, s2_event_count};
    wire [15:0] pattern_cycles = 16'd2;
    wire [15:0] bpd_cycles = 16'd3;
    wire [15:0] rle_cycles = 16'd1 + {11'd0, s2_event_count};

    wire raw_rt = raw_valid && (raw_cost <= realtime_capacity) &&
                  (raw_cycles <= cycle_budget);
    wire static_rt = static_valid && (static_cost <= realtime_capacity) &&
                     (static_cycles <= cycle_budget);
    wire fixed2_rt = fixed2_valid && (fixed2_cost <= realtime_capacity) &&
                     (fixed2_cycles <= cycle_budget);
    wire event_rt = event_valid && (event_cost <= realtime_capacity) &&
                    (event_cycles <= cycle_budget);
    wire rice_rt = rice_valid && (rice_cost <= realtime_capacity) &&
                   (rice_cycles <= cycle_budget);
    wire pattern_rt = pattern_valid && (pattern_cost <= realtime_capacity) &&
                      (pattern_cycles <= cycle_budget);
    wire bpd_rt = bpd_valid && (bpd_cost <= realtime_capacity) &&
                  (bpd_cycles <= cycle_budget);
    wire rle_rt = rle_valid && (rle_cost <= realtime_capacity) &&
                  (rle_cycles <= cycle_budget);

    reg        s4_valid;
    reg [7:0]  s4_candidate_valid;
    reg [7:0]  s4_candidate_realtime_ok;
    reg [127:0] s4_candidate_cost_flat;
    reg [127:0] s4_candidate_cycles_flat;
    reg [255:0] s4_candidate_meta_flat;
    reg [15:0] s4_event_mask;
    reg [4:0]  s4_event_count;

    assign candidate_valid = s4_candidate_valid;
    assign candidate_realtime_ok = s4_candidate_realtime_ok;
    assign candidate_cost_flat = s4_candidate_cost_flat;
    assign candidate_cycles_flat = s4_candidate_cycles_flat;
    assign candidate_meta_flat = s4_candidate_meta_flat;
    assign event_mask = s4_event_mask;
    assign event_count = s4_event_count;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            s0_valid <= 1'b0;
            s0_enable_mask <= 8'd0;
            s0_realtime_credit_words <= 8'd0;
            s0_encoder_cycle_budget <= 8'd0;
            s0_prev_channel_major <= 128'd0;
            s0_channel_major <= 128'd0;
            s0_fixed_mask <= 16'd0;
            s1_valid <= 1'b0;
            s1_enable_mask <= 8'd0;
            s1_realtime_credit_words <= 8'd0;
            s1_encoder_cycle_budget <= 8'd0;
            s1_event_mask <= 16'd0;
            s1_pattern_mask <= 16'd0;
            s1_fixed_mask <= 16'd0;
            s2p_valid <= 1'b0;
            s2p_enable_mask <= 8'd0;
            s2p_realtime_credit_words <= 8'd0;
            s2p_encoder_cycle_budget <= 8'd0;
            s2p_event_mask <= 16'd0;
            s2p_fixed_mask <= 16'd0;
            s2p_event_low_count <= 4'd0;
            s2p_event_high_count <= 4'd0;
            s2p_pattern_low_count <= 4'd0;
            s2p_pattern_high_count <= 4'd0;
            s2p_fixed_low_count <= 4'd0;
            s2p_fixed_high_count <= 4'd0;
            s2_valid <= 1'b0;
            s2_enable_mask <= 8'd0;
            s2_realtime_credit_words <= 8'd0;
            s2_encoder_cycle_budget <= 8'd0;
            s2_event_mask <= 16'd0;
            s2_fixed_mask <= 16'd0;
            s2_event_count <= 5'd0;
            s2_pattern_count <= 5'd0;
            s2_fixed_count <= 5'd0;
            s3_valid <= 1'b0;
            s3_candidate_valid <= 8'd0;
            s3_candidate_realtime_ok <= 8'd0;
            s3_candidate_cost_flat <= 128'd0;
            s3_candidate_cycles_flat <= 128'd0;
            s3_candidate_meta_flat <= 256'd0;
            s3_event_mask <= 16'd0;
            s3_event_count <= 5'd0;
            s4_valid <= 1'b0;
            s4_candidate_valid <= 8'd0;
            s4_candidate_realtime_ok <= 8'd0;
            s4_candidate_cost_flat <= 128'd0;
            s4_candidate_cycles_flat <= 128'd0;
            s4_candidate_meta_flat <= 256'd0;
            s4_event_mask <= 16'd0;
            s4_event_count <= 5'd0;
        end else begin
            s0_valid <= in_valid;
            if (in_valid) begin
                s0_enable_mask <= enable_mask;
                s0_realtime_credit_words <= realtime_credit_words;
                s0_encoder_cycle_budget <= encoder_cycle_budget;
                s0_prev_channel_major <= prev_channel_major;
                s0_channel_major <= channel_major;
                s0_fixed_mask <= fixed_mask;
            end

            s1_valid <= s0_valid;
            s1_enable_mask <= s0_enable_mask;
            s1_realtime_credit_words <= s0_realtime_credit_words;
            s1_encoder_cycle_budget <= s0_encoder_cycle_budget;
            s1_event_mask <= s0_event_mask_comb;
            s1_pattern_mask <= s0_pattern_mask_comb;
            s1_fixed_mask <= s0_fixed_mask;

            s2p_valid <= s1_valid;
            s2p_enable_mask <= s1_enable_mask;
            s2p_realtime_credit_words <= s1_realtime_credit_words;
            s2p_encoder_cycle_budget <= s1_encoder_cycle_budget;
            s2p_event_mask <= s1_event_mask;
            s2p_fixed_mask <= s1_fixed_mask;
            s2p_event_low_count <= {1'b0, popcount4(s1_event_mask[3:0])} +
                                    {1'b0, popcount4(s1_event_mask[7:4])};
            s2p_event_high_count <= {1'b0, popcount4(s1_event_mask[11:8])} +
                                     {1'b0, popcount4(s1_event_mask[15:12])};
            s2p_pattern_low_count <= {1'b0, popcount4(s1_pattern_mask[3:0])} +
                                      {1'b0, popcount4(s1_pattern_mask[7:4])};
            s2p_pattern_high_count <= {1'b0, popcount4(s1_pattern_mask[11:8])} +
                                       {1'b0, popcount4(s1_pattern_mask[15:12])};
            s2p_fixed_low_count <= {1'b0, popcount4(s1_fixed_mask[3:0])} +
                                    {1'b0, popcount4(s1_fixed_mask[7:4])};
            s2p_fixed_high_count <= {1'b0, popcount4(s1_fixed_mask[11:8])} +
                                     {1'b0, popcount4(s1_fixed_mask[15:12])};

            s2_valid <= s2p_valid;
            s2_enable_mask <= s2p_enable_mask;
            s2_realtime_credit_words <= s2p_realtime_credit_words;
            s2_encoder_cycle_budget <= s2p_encoder_cycle_budget;
            s2_event_mask <= s2p_event_mask;
            s2_fixed_mask <= s2p_fixed_mask;
            s2_event_count <= {1'b0, s2p_event_low_count} + {1'b0, s2p_event_high_count};
            s2_pattern_count <= {1'b0, s2p_pattern_low_count} + {1'b0, s2p_pattern_high_count};
            s2_fixed_count <= {1'b0, s2p_fixed_low_count} + {1'b0, s2p_fixed_high_count};

            s3_valid <= s2_valid;
            if (s2_valid) begin
                s3_candidate_valid <= {
                    rle_valid, bpd_valid, pattern_valid, rice_valid,
                    event_valid, fixed2_valid, static_valid, raw_valid
                };
                s3_candidate_realtime_ok <= {
                    rle_rt, bpd_rt, pattern_rt, rice_rt,
                    event_rt, fixed2_rt, static_rt, raw_rt
                };
                s3_candidate_cost_flat <= {
                    rle_cost, bpd_cost, pattern_cost, rice_cost,
                    event_cost, fixed2_cost, static_cost, raw_cost
                };
                s3_candidate_cycles_flat <= {
                    rle_cycles, bpd_cycles, pattern_cycles, rice_cycles,
                    event_cycles, fixed2_cycles, static_cycles, raw_cycles
                };
                s3_candidate_meta_flat <= {
                    {MODE_RLE, s2_event_count[3:0], 8'd0, s2_event_mask},
                    {MODE_BPD, s2_event_count[3:0], 8'd0, s2_event_mask},
                    {MODE_PATTERN, s2_event_count[3:0], 8'd0, s2_event_mask},
                    {MODE_RICE_GAP, s2_event_count[3:0], 8'd0, s2_event_mask},
                    {MODE_EVENT_VCD, s2_event_count[3:0], 8'd0, s2_event_mask},
                    {MODE_FIXED2, 4'd2, 8'd0, s2_fixed_mask},
                    {MODE_STATIC, 4'd0, 8'd0, s2_event_mask},
                    {MODE_RAW, s2_event_count[3:0], 8'd0, s2_event_mask}
                };
                s3_event_mask <= s2_event_mask;
                s3_event_count <= s2_event_count;
            end else begin
                s3_candidate_valid <= 8'd0;
                s3_candidate_realtime_ok <= 8'd0;
                s3_candidate_cost_flat <= 128'd0;
                s3_candidate_cycles_flat <= 128'd0;
                s3_candidate_meta_flat <= 256'd0;
                s3_event_mask <= 16'd0;
                s3_event_count <= 5'd0;
            end

            s4_valid <= s3_valid;
            s4_candidate_valid <= s3_candidate_valid;
            s4_candidate_realtime_ok <= s3_candidate_realtime_ok;
            s4_candidate_cost_flat <= s3_candidate_cost_flat;
            s4_candidate_cycles_flat <= s3_candidate_cycles_flat;
            s4_candidate_meta_flat <= s3_candidate_meta_flat;
            s4_event_mask <= s3_event_mask;
            s4_event_count <= s3_event_count;
        end
    end

    la_codec_candidate_selector8 selector (
        .clk(clk),
        .reset(reset),
        .in_valid(s4_valid),
        .cand_valid(s4_candidate_valid),
        .cand_realtime_ok(s4_candidate_realtime_ok),
        .cand_cost_flat(s4_candidate_cost_flat),
        .cand_cycles_flat(s4_candidate_cycles_flat),
        .cand_meta_flat(s4_candidate_meta_flat),
        .decision_valid(decision_valid),
        .select_valid(selected_valid),
        .select_id(selected_id),
        .select_onehot(),
        .select_cost(selected_cost),
        .select_cycles(selected_cycles),
        .select_meta(selected_meta),
        .overflow_required(overflow_required)
    );

    assign selected_mode = selected_meta[31:28];
endmodule

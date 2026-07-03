`timescale 1ns/1ps

module la_codec_stats_pipeline16_selftest_lq144 #(
    parameter integer FRAME_GROUPS = 1024
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,

    output wire        par_clk,
    output reg         par_valid,
    output reg  [15:0] par_d,

    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire par_clk_d;
    wire reset = ~reset_n | ~pll_lock;

    reg [7:0] warmup_count;
    reg [15:0] group_count;
    reg [15:0] sample_seed;
    reg [127:0] prev_channel_major;
    reg [127:0] channel_major;
    reg in_valid;

    wire decision_valid;
    wire selected_valid;
    wire [1:0] selected_id;
    wire [3:0] selected_mode;
    wire [3:0] selected_count;
    wire [15:0] selected_cost;
    wire [31:0] selected_meta;
    wire overflow_required;
    wire [3:0] candidate_valid;
    wire [3:0] candidate_realtime_ok;
    wire [15:0] event_mask;
    wire [7:0] rice_gap_bits;

    assign par_clk = par_clk_d;
    assign status_lock = pll_lock;
    assign status_overflow = overflow_required;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(par_clk_d)
    );

    function [127:0] pattern_group;
        input [15:0] seed;
        input mode;
        integer ch;
        begin
            pattern_group = 128'd0;
            if (mode) begin
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    pattern_group[ch*8 +: 8] = seed[7:0] + ch[7:0];
                end
            end else begin
                pattern_group[0*8 +: 8] = seed[7:0];
                pattern_group[1*8 +: 8] = seed[7:0] + 8'd3;
                pattern_group[5*8 +: 8] = seed[7:0] + 8'd5;
                pattern_group[15*8 +: 8] = seed[7:0] + 8'd15;
            end
        end
    endfunction

    la_codec_stats_pipeline16 stats_pipeline (
        .clk(par_clk_d),
        .reset(reset),
        .in_valid(in_valid),
        .fixed2_enable(1'b1),
        .pattern_enable(1'b1),
        .event_vcd_enable(1'b1),
        .rice_gap_enable(1'b1),
        .raw_escape_enable(1'b1),
        .realtime_credit_words(test_mode ? 8'd8 : 8'd3),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(16'h0003),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_count(selected_count),
        .selected_cost(selected_cost),
        .selected_meta(selected_meta),
        .overflow_required(overflow_required),
        .candidate_valid(candidate_valid),
        .candidate_realtime_ok(candidate_realtime_ok),
        .candidate_cost_flat(),
        .candidate_meta_flat(),
        .event_mask(event_mask),
        .rice_gap_bits(rice_gap_bits)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            warmup_count <= 8'd0;
            group_count <= 16'd0;
            sample_seed <= 16'd0;
            prev_channel_major <= 128'd0;
            channel_major <= 128'd0;
            in_valid <= 1'b0;
        end else begin
            in_valid <= 1'b0;
            if (warmup_count != 8'hff) begin
                warmup_count <= warmup_count + 8'd1;
            end else begin
                in_valid <= 1'b1;
                prev_channel_major <= channel_major;
                channel_major <= pattern_group(sample_seed, test_mode);
                sample_seed <= sample_seed + 16'd1;
                if (group_count == (FRAME_GROUPS[15:0] - 16'd1)) begin
                    group_count <= 16'd0;
                end else begin
                    group_count <= group_count + 16'd1;
                end
            end
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            par_valid <= decision_valid;
            par_d <= selected_meta[15:0] ^ selected_cost ^
                     {8'd0, rice_gap_bits} ^ {12'd0, selected_mode};
            status_input_xor <= status_input_xor ^ decision_valid ^ selected_valid ^
                                overflow_required ^ (^selected_id) ^
                                (^selected_mode) ^ (^selected_count) ^
                                (^selected_cost) ^ (^candidate_valid) ^
                                (^candidate_realtime_ok) ^ (^event_mask) ^
                                (^rice_gap_bits);
        end
    end
endmodule

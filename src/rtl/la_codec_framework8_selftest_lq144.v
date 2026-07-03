`timescale 1ns/1ps

module la_codec_framework8_selftest_lq144 #(
    parameter integer ISSUE_PERIOD = 8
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
    reg [2:0] issue_div;
    reg [15:0] block_count;
    reg [15:0] sample_seed;
    reg [127:0] prev_channel_major;
    reg [127:0] channel_major;
    reg [15:0] fixed_mask;
    reg [7:0] enable_mask;
    reg in_valid;

    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire decision_valid;
    wire selected_valid;
    wire [2:0] selected_id;
    wire [3:0] selected_mode;
    wire [15:0] selected_cost;
    wire [15:0] selected_cycles;
    wire [31:0] selected_meta;
    wire [7:0] candidate_valid;
    wire [7:0] candidate_realtime_ok;
    wire [15:0] event_mask;
    wire [4:0] event_count;
    wire [2:0] decision_level;
    wire [15:0] dispatched_blocks;

    assign par_clk = par_clk_d;
    assign status_lock = pll_lock;
    assign status_overflow = overflow;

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

    function [127:0] make_group;
        input [2:0] pattern;
        input [15:0] seed;
        integer ch;
        begin
            make_group = 128'd0;
            case (pattern)
                3'd0: begin
                    make_group = 128'd0;
                end
                3'd1: begin
                    make_group[0*8 +: 8] = seed[7:0];
                    make_group[1*8 +: 8] = seed[7:0] ^ 8'h3c;
                end
                3'd2: begin
                    for (ch = 0; ch < 16; ch = ch + 1) begin
                        make_group[ch*8 +: 8] = ch[0] ? 8'haa : 8'h55;
                    end
                end
                3'd3: begin
                    make_group[2*8 +: 8] = seed[7:0] ^ 8'h5a;
                    make_group[7*8 +: 8] = seed[7:0] ^ 8'ha5;
                end
                default: begin
                    make_group[0*8 +: 8] = seed[7:0] ^ 8'h01;
                    make_group[1*8 +: 8] = seed[7:0] ^ 8'h13;
                    make_group[2*8 +: 8] = seed[7:0] ^ 8'h27;
                    make_group[3*8 +: 8] = seed[7:0] ^ 8'h39;
                    make_group[4*8 +: 8] = seed[7:0] ^ 8'h4b;
                    make_group[5*8 +: 8] = seed[7:0] ^ 8'h5d;
                    make_group[6*8 +: 8] = seed[7:0] ^ 8'h6f;
                    make_group[7*8 +: 8] = seed[7:0] ^ 8'h81;
                    make_group[8*8 +: 8] = seed[7:0] ^ 8'h92;
                    make_group[9*8 +: 8] = seed[7:0] ^ 8'ha4;
                    make_group[10*8 +: 8] = seed[7:0] ^ 8'hb6;
                    make_group[11*8 +: 8] = seed[7:0] ^ 8'hc8;
                    make_group[12*8 +: 8] = seed[7:0] ^ 8'hda;
                    make_group[13*8 +: 8] = seed[7:0] ^ 8'hec;
                    make_group[14*8 +: 8] = seed[7:0] ^ 8'hf1;
                    make_group[15*8 +: 8] = seed[7:0] ^ 8'h0e;
                end
            endcase
        end
    endfunction

    function [7:0] mask_for_case;
        input [2:0] pattern;
        begin
            case (pattern)
                3'd3: mask_for_case = 8'b1000_0001;
                default: mask_for_case = 8'b1111_1111;
            endcase
        end
    endfunction

    function [15:0] fixed_for_case;
        input [2:0] pattern;
        begin
            case (pattern)
                3'd1: fixed_for_case = 16'h0003;
                default: fixed_for_case = 16'h0000;
            endcase
        end
    endfunction

    la_codec_framework8 framework (
        .clk(par_clk_d),
        .reset(reset),
        .in_valid(in_valid),
        .enable_mask(enable_mask),
        .realtime_credit_words(test_mode ? 8'd8 : 8'd6),
        .encoder_cycle_budget(8'd8),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(fixed_mask),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_cost(selected_cost),
        .selected_cycles(selected_cycles),
        .selected_meta(selected_meta),
        .candidate_valid(candidate_valid),
        .candidate_realtime_ok(candidate_realtime_ok),
        .event_mask(event_mask),
        .event_count(event_count),
        .decision_level(decision_level),
        .dispatched_blocks(dispatched_blocks)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            warmup_count <= 8'd0;
            issue_div <= 3'd0;
            block_count <= 16'd0;
            sample_seed <= 16'd1;
            prev_channel_major <= 128'd0;
            channel_major <= 128'd0;
            fixed_mask <= 16'd0;
            enable_mask <= 8'd0;
            in_valid <= 1'b0;
        end else begin
            in_valid <= 1'b0;
            if (warmup_count != 8'hff) begin
                warmup_count <= warmup_count + 8'd1;
            end else if (issue_div == (ISSUE_PERIOD[2:0] - 3'd1)) begin
                issue_div <= 3'd0;
                in_valid <= 1'b1;
                prev_channel_major <= channel_major;
                channel_major <= make_group(block_count[2:0], sample_seed);
                fixed_mask <= fixed_for_case(block_count[2:0]);
                enable_mask <= mask_for_case(block_count[2:0]);
                sample_seed <= sample_seed + 16'd13;
                block_count <= block_count + 16'd1;
            end else begin
                issue_div <= issue_div + 3'd1;
            end
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            par_valid <= out_valid;
            par_d <= out_data;
            status_input_xor <= status_input_xor ^ out_valid ^ decision_valid ^
                                selected_valid ^ overflow;
        end
    end
endmodule

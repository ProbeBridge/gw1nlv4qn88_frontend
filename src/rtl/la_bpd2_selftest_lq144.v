`timescale 1ns/1ps

module la_bpd2_selftest_lq144 #(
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
    localparam [2:0] S_WARMUP  = 3'd0;
    localparam [2:0] S_START   = 3'd1;
    localparam [2:0] S_HEADER  = 3'd2;
    localparam [2:0] S_PAYLOAD = 3'd3;
    localparam [2:0] S_END     = 3'd4;
    localparam [2:0] S_GAP     = 3'd5;
    localparam [9:0] FRAME_LAST_GROUP = FRAME_GROUPS - 1;

    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire par_clk_d;
    wire reset;

    reg [2:0] state;
    reg [7:0] warmup_count;
    reg [9:0] group_count;
    reg [7:0] gap_count;
    reg [15:0] frame_seq;
    reg [7:0] ch0_byte;
    reg [7:0] ch1_byte;
    reg [15:0] sample_value;
    reg start_frame;
    reg end_frame;
    reg in_valid;
    reg [127:0] channel_major;
    reg [127:0] rice_prev_channel_major;

    wire enc_valid;
    wire [15:0] enc_data;
    wire enc_overflow;
    wire enc_frame_active;
    wire enc_frame_done;
    wire [31:0] enc_in_groups;
    wire [31:0] enc_out_words;
    wire [4:0] enc_fifo_level;
    wire [3:0] enc_final_mode;
    wire [15:0] enc_est_fixed2_groups;
    wire [15:0] enc_est_event_groups;
    wire [15:0] enc_est_aux_groups;
    wire [15:0] enc_est_external_groups;
    wire estimator_decision_valid;
    wire estimator_selected_valid;
    wire [1:0] estimator_selected_id;
    wire [3:0] estimator_selected_mode;
    wire [15:0] estimator_selected_cost;
    wire estimator_overflow_required;
    wire [3:0] estimator_candidate_valid;
    wire [3:0] estimator_candidate_realtime_ok;
    wire use_counter_mode = test_mode;
    wire rice_candidate_valid;
    wire rice_candidate_realtime_ok;
    wire [15:0] rice_candidate_cost;
    wire [31:0] rice_candidate_meta;
    wire [15:0] rice_event_mask;
    wire [4:0] rice_event_count;
    wire [7:0] rice_gap_bits;
    wire rice_candidate_enable = in_valid && enc_frame_active && !enc_overflow;
    wire [7:0] estimator_credit_words = 8'd0;

    assign reset = ~reset_n | ~pll_lock;
    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign par_clk = par_clk_d;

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

    function [127:0] counter_group;
        input [15:0] base;
        integer bit_index;
        integer ch;
        reg [15:0] sample;
        begin
            counter_group = 128'd0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                sample = base + bit_index[15:0];
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    counter_group[ch * 8 + bit_index] = sample[ch];
                end
            end
        end
    endfunction

    la_rice_gap_candidate16 #(
        .RICE_K(1),
        .REALTIME_WORD_BUDGET(1)
    ) rice_gap_candidate (
        .enable(rice_candidate_enable),
        .realtime_credit_words(estimator_credit_words),
        .active_mask(16'hffff),
        .prev_channel_major(rice_prev_channel_major),
        .channel_major(channel_major),
        .candidate_valid(rice_candidate_valid),
        .candidate_realtime_ok(rice_candidate_realtime_ok),
        .candidate_cost(rice_candidate_cost),
        .candidate_meta(rice_candidate_meta),
        .event_mask(rice_event_mask),
        .event_count(rice_event_count),
        .rice_gap_bits(rice_gap_bits)
    );

    la_bpd2_adaptive_encoder16 #(
        .OUT_FIFO_ADDR_BITS(4)
    ) encoder (
        .clk(par_clk_d),
        .reset(reset),
        .start_frame(start_frame),
        .end_frame(end_frame),
        .in_valid(in_valid),
        .channel_major(channel_major),
        .fixed2_enable(!use_counter_mode),
        .event_enable(1'b1),
        .event_vcd_enable(1'b1),
        .bus_counter16_enable(use_counter_mode),
        .raw_escape_enable(1'b1),
        .fixed_mask(16'h0003),
        .frame_groups(FRAME_GROUPS[15:0]),
        .realtime_credit_words(estimator_credit_words),
        .external_valid(rice_candidate_valid),
        .external_realtime_ok(rice_candidate_realtime_ok),
        .external_cost(rice_candidate_cost),
        .external_meta(rice_candidate_meta),
        .out_ready(1'b1),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .frame_active(enc_frame_active),
        .frame_done(enc_frame_done),
        .in_groups(enc_in_groups),
        .out_words(enc_out_words),
        .final_mode(enc_final_mode),
        .counter_start(),
        .counter_step(),
        .counter_samples(),
        .counter16_valid_so_far(),
        .est_fixed2_groups(enc_est_fixed2_groups),
        .est_event_groups(enc_est_event_groups),
        .est_aux_groups(enc_est_aux_groups),
        .est_external_groups(enc_est_external_groups),
        .output_fifo_level(enc_fifo_level),
        .estimator_decision_valid(estimator_decision_valid),
        .estimator_selected_valid(estimator_selected_valid),
        .estimator_selected_id(estimator_selected_id),
        .estimator_selected_mode(estimator_selected_mode),
        .estimator_selected_cost(estimator_selected_cost),
        .estimator_overflow_required(estimator_overflow_required),
        .estimator_candidate_valid(estimator_candidate_valid),
        .estimator_candidate_realtime_ok(estimator_candidate_realtime_ok)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            state <= S_WARMUP;
            warmup_count <= 8'd0;
            group_count <= 16'd0;
            gap_count <= 8'd0;
            frame_seq <= 16'd0;
            ch0_byte <= 8'd0;
            ch1_byte <= 8'd0;
            sample_value <= 16'd0;
            start_frame <= 1'b0;
            end_frame <= 1'b0;
            in_valid <= 1'b0;
            channel_major <= 128'd0;
            rice_prev_channel_major <= 128'd0;
            status_input_xor <= 1'b0;
        end else begin
            start_frame <= 1'b0;
            end_frame <= 1'b0;
            in_valid <= 1'b0;

            status_input_xor <= test_mode ^ frame_seq[0] ^ enc_frame_active ^ enc_frame_done ^
                                enc_fifo_level[0] ^ enc_final_mode[0] ^
                                (^enc_est_fixed2_groups) ^ (^enc_est_event_groups) ^
                                (^enc_est_aux_groups) ^ (^enc_est_external_groups) ^
                                estimator_decision_valid ^
                                estimator_selected_valid ^ (^estimator_selected_id) ^
                                (^estimator_selected_mode) ^ (^estimator_selected_cost) ^
                                estimator_overflow_required ^ (^estimator_candidate_valid) ^
                                (^estimator_candidate_realtime_ok);

            case (state)
                S_WARMUP: begin
                    warmup_count <= warmup_count + 1'b1;
                    if (warmup_count == 8'h3f) begin
                        state <= S_START;
                    end
                end

                S_START: begin
                    if (!enc_overflow) begin
                        start_frame <= 1'b1;
                        group_count <= 10'd0;
                        rice_prev_channel_major <= 128'd0;
                        ch0_byte <= frame_seq[7:0];
                        ch1_byte <= frame_seq[7:0];
                        sample_value <= frame_seq;
                        gap_count <= 8'd0;
                        state <= S_HEADER;
                    end
                end

                S_HEADER: begin
                    gap_count <= gap_count + 1'b1;
                    if (gap_count == 8'd5) begin
                        state <= S_PAYLOAD;
                    end
                end

                S_PAYLOAD: begin
                    in_valid <= 1'b1;
                    if (use_counter_mode) begin
                        channel_major <= counter_group(sample_value);
                        sample_value <= sample_value + 16'd8;
                    end else begin
                        channel_major <= 128'd0;
                        channel_major[0 * 8 +: 8] <= ch0_byte;
                        channel_major[1 * 8 +: 8] <= ch1_byte;
                        ch0_byte <= ch0_byte + 8'd1;
                        ch1_byte <= ch1_byte + 8'd3;
                    end

                    if (group_count == FRAME_LAST_GROUP) begin
                        group_count <= 10'd0;
                        state <= S_END;
                    end else begin
                        group_count <= group_count + 1'b1;
                    end
                end

                S_END: begin
                    end_frame <= 1'b1;
                    gap_count <= 8'd0;
                    frame_seq <= frame_seq + 1'b1;
                    state <= S_GAP;
                end

                S_GAP: begin
                    gap_count <= gap_count + 1'b1;
                    if (gap_count == 8'h3f) begin
                        state <= S_START;
                    end
                end

                default: state <= S_WARMUP;
            endcase

            if (rice_candidate_enable) begin
                rice_prev_channel_major <= channel_major;
            end
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= enc_data;
            par_valid <= enc_valid;
        end
    end
endmodule

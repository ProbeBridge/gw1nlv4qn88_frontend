`timescale 1ns/1ps

module la_capture_1g4b_selftest_lq144 (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,

    output wire        par_clk,
    output reg         par_valid,
    output reg  [7:0]  par_d,

    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor,

    output wire        csi_lp_clk_p,
    output wire        csi_lp_clk_n,
    output wire        csi_lp_d0_p,
    output wire        csi_lp_d0_n,
    output wire        csi_lp_d1_p,
    output wire        csi_lp_d1_n,
    output wire        csi_hs_clk_p,
    output wire        csi_hs_clk_n,
    output wire        csi_hs_d0_p,
    output wire        csi_hs_d0_n,
    output wire        csi_hs_d1_p,
    output wire        csi_hs_d1_n
);
    wire ides_fclk;
    wire ides_pclk;
    wire pll_lock;
    wire reset;
    wire [127:0] counter_sample_major;
    wire [127:0] channel_major;
    wire stream_valid;
    wire [7:0] stream_data;
    wire stream_overflow;
    wire stream_busy;
    wire capture_active;
    wire [15:0] block_seq;
    wire stream_reset;

    assign status_lock = pll_lock;
    assign status_overflow = stream_overflow;
    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(ides_fclk),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk)
    );

    reg [15:0] sample_base;

    genvar sample_idx;
    genvar ch_idx;
    generate
        for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin : gen_sample_word
            localparam [15:0] SAMPLE_OFFSET = sample_idx;
            wire [15:0] sample_word;
            assign sample_word = sample_base + SAMPLE_OFFSET;
            for (ch_idx = 0; ch_idx < 16; ch_idx = ch_idx + 1) begin : gen_sample_bit
                assign counter_sample_major[sample_idx * 16 + ch_idx] = sample_word[ch_idx];
            end
        end
    endgenerate

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            sample_base <= 16'd0;
            status_input_xor <= 1'b0;
        end else begin
            sample_base <= sample_base + 16'd8;
            status_input_xor <= ^la_din_p ^ ^la_ref_n ^ block_seq[0];
        end
    end

    la_sample_to_channel_major transpose (
        .pclk(ides_pclk),
        .reset(reset),
        .sample_major(counter_sample_major),
        .channel_major(channel_major)
    );

    reg [3:0] warmup_count;
    reg warmup_done;

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
        end else if (!warmup_done) begin
            warmup_count <= warmup_count + 4'd1;
            if (warmup_count == 4'd7) begin
                warmup_done <= 1'b1;
            end
        end
    end

    assign stream_reset = reset | !warmup_done;

    la_raw_stream_4bsram8 #(
        .BLOCK_FRAMES(64)
    ) stream (
        .pclk(ides_pclk),
        .reset(stream_reset),
        .enable(test_mode),
        .channel_major(channel_major),
        .out_valid(stream_valid),
        .out_data(stream_data),
        .overflow(stream_overflow),
        .block_seq(block_seq),
        .capture_active(capture_active),
        .stream_busy(stream_busy)
    );

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            par_d <= 8'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= stream_data;
            par_valid <= stream_valid;
        end
    end

    assign par_clk = ~ides_pclk & par_valid;

    assign csi_lp_clk_p = 1'b1;
    assign csi_lp_clk_n = 1'b1;
    assign csi_lp_d0_p = 1'b1;
    assign csi_lp_d0_n = 1'b1;
    assign csi_lp_d1_p = 1'b1;
    assign csi_lp_d1_n = 1'b1;

    assign csi_hs_clk_p = 1'b0;
    assign csi_hs_clk_n = 1'b1;
    assign csi_hs_d0_p = 1'b0;
    assign csi_hs_d0_n = 1'b1;
    assign csi_hs_d1_p = 1'b0;
    assign csi_hs_d1_n = 1'b1;
endmodule

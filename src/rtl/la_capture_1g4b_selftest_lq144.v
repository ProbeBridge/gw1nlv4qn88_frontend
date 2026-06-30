`timescale 1ns/1ps

`ifndef LA_1G4B_COUNTER_START
`define LA_1G4B_COUNTER_START 16'h0000
`endif

`ifndef LA_1G4B_CAPTURE_BLOCKS
`define LA_1G4B_CAPTURE_BLOCKS 1
`endif

`ifndef LA_1G4B_FORCE_RAW
`define LA_1G4B_FORCE_RAW 0
`endif

module la_capture_1g4b_selftest_lq144 #(
    parameter [15:0] COUNTER_START = `LA_1G4B_COUNTER_START,
    parameter integer CAPTURE_BLOCKS = `LA_1G4B_CAPTURE_BLOCKS,
    parameter integer FORCE_RAW = `LA_1G4B_FORCE_RAW,
    parameter [31:0] FILTER_RATE_SEL = 32'h0000_0000
) (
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
    wire [127:0] filtered_channel_major;
    wire enc_valid;
    wire [7:0] enc_data;
    wire enc_overflow;
    wire encoder_busy;
    wire capture_active;
    wire [15:0] block_seq;
    wire encoder_reset;
    localparam [15:0] CAPTURE_BLOCK_LIMIT = CAPTURE_BLOCKS;
    wire capture_enable;
    wire source_advance;

    reg [3:0] warmup_count;
    reg warmup_done;
    reg capture_enable_d;
    reg capture_active_q;
    reg [15:0] capture_start_count;

    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign reset = ~reset_n | ~pll_lock;
    assign capture_enable = test_mode && (capture_start_count < CAPTURE_BLOCK_LIMIT);
    assign source_advance = warmup_done && (capture_enable || capture_active);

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
            sample_base <= COUNTER_START;
            status_input_xor <= 1'b0;
        end else begin
            if (source_advance) begin
                sample_base <= sample_base + 16'd8;
            end
            status_input_xor <= ^la_din_p ^ ^la_ref_n ^ block_seq[0];
        end
    end

    la_sample_to_channel_major transpose (
        .pclk(ides_pclk),
        .reset(reset),
        .sample_major(counter_sample_major),
        .channel_major(channel_major)
    );

    la_iir_glitch_filter16 filter16 (
        .pclk(ides_pclk),
        .reset(reset),
        .enable(warmup_done),
        .channel_major_in(channel_major),
        .rate_sel_flat(FILTER_RATE_SEL),
        .channel_major_out(filtered_channel_major)
    );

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

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            capture_enable_d <= 1'b0;
            capture_active_q <= 1'b0;
            capture_start_count <= 16'd0;
        end else begin
            capture_enable_d <= warmup_done && capture_enable;
            capture_active_q <= capture_active;
            if (capture_active && !capture_active_q) begin
                capture_start_count <= capture_start_count + 16'd1;
            end
        end
    end

    assign encoder_reset = reset | !warmup_done;

    la_raw_rle_mix_encoder8 #(
        .BLOCK_FRAMES(64),
        .RLE_MARGIN_BYTES(8),
        .FORCE_RAW_ONLY(FORCE_RAW != 0)
    ) encoder (
        .pclk(ides_pclk),
        .reset(encoder_reset),
        .enable(capture_enable_d),
        .force_raw(FORCE_RAW != 0),
        .channel_major(filtered_channel_major),
        .test_mode(1'b0),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .block_seq(block_seq),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy)
    );

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            par_d <= 8'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= enc_data;
            par_valid <= enc_valid;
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

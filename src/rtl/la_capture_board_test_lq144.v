`timescale 1ns/1ps

module la_capture_board_test_lq144 (
    input  wire        osc_20m,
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
    wire pll_lock;
    wire reset;
    wire ides_pclk;
    wire [127:0] ides_sample_major;
    wire [127:0] selected_sample_major;
    wire [127:0] channel_major;
    wire enc_valid;
    wire [7:0] enc_data;
    wire enc_overflow;
    wire encoder_busy;
    wire capture_active;
    wire [15:0] block_seq;
    wire encoder_reset;

    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_20m_to_200m pll_20m_to_200m (
        .clkin(osc_20m),
        .clkout(ides_fclk),
        .lock(pll_lock)
    );

    Gowin_DDR ides16 (
        .din(la_din_p),
        .fclk(ides_fclk),
        .pclk(ides_pclk),
        .reset(reset),
        .calib(1'b0),
        .q(ides_sample_major)
    );

    reg [15:0] test_counter;
    wire [127:0] counter_sample_major;

    genvar bit_idx;
    genvar ch_idx;
    generate
        for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin : gen_counter_bit
            for (ch_idx = 0; ch_idx < 16; ch_idx = ch_idx + 1) begin : gen_counter_ch
                assign counter_sample_major[bit_idx * 16 + ch_idx] = test_counter[ch_idx];
            end
        end
    endgenerate

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            test_counter <= 16'd0;
            status_input_xor <= 1'b0;
        end else begin
            test_counter <= test_counter + 16'd1;
            status_input_xor <= ^la_ref_n;
        end
    end

    assign selected_sample_major = test_mode ? counter_sample_major : ides_sample_major;

    la_sample_to_channel_major transpose (
        .pclk(ides_pclk),
        .reset(reset),
        .sample_major(selected_sample_major),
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

    assign encoder_reset = reset | !warmup_done;

    la_raw_rle_mix_encoder8 #(
        .BLOCK_FRAMES(64),
        .RLE_MARGIN_BYTES(8)
    ) encoder (
        .pclk(ides_pclk),
        .reset(encoder_reset),
        .enable(1'b1),
        .force_raw(1'b0),
        .channel_major(channel_major),
        .test_mode(test_mode),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .block_seq(block_seq),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy)
    );

    always @(negedge ides_pclk or posedge reset) begin
        if (reset) begin
            par_d <= 8'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= enc_data;
            par_valid <= enc_valid;
        end
    end

    assign par_clk = ides_pclk & par_valid;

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

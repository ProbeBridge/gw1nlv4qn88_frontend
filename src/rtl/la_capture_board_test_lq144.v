`timescale 1ns/1ps

module la_capture_board_test_lq144 (
    input  wire        osc_20m,
    input  wire        reset_n,
    input  wire        test_mode,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,

    output wire        par_clk,
    output reg         par_valid,
    output reg  [15:0] par_d,

    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor
);
    wire ides_fclk;
    wire pll_lock;
    wire reset;
    wire ides_pclk;
    wire enc_clk;
    wire [127:0] ides_sample_major;
    wire [127:0] selected_sample_major;
    wire [127:0] channel_major;
    wire enc_valid;
    wire [15:0] enc_data;
    wire enc_overflow;
    wire encoder_busy;
    wire capture_active;
    wire [15:0] block_seq;
    wire encoder_reset;
    wire [9:0] out_fifo_level;

    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_20m_to_200m pll_20m_to_200m (
        .clkin(osc_20m),
        .clkout(ides_fclk),
        .clkoutd(enc_clk),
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
    reg encoder_enable;

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
            encoder_enable <= 1'b0;
        end else if (!warmup_done) begin
            warmup_count <= warmup_count + 4'd1;
            if (warmup_count == 4'd7) begin
                warmup_done <= 1'b1;
            end
        end else begin
            encoder_enable <= 1'b1;
        end
    end

    assign encoder_reset = reset;

    la_raw_rle_mix_encoder16 #(
        .BLOCK_FRAMES(64),
        .RLE_MARGIN_WORDS(4)
    ) encoder (
        .cap_clk(ides_pclk),
        .enc_clk(enc_clk),
        .out_clk(enc_clk),
        .reset(encoder_reset),
        .enable(encoder_enable),
        .force_raw(1'b0),
        .channel_major(channel_major),
        .test_mode(test_mode),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .block_seq(block_seq),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy),
        .out_fifo_level(out_fifo_level)
    );

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= enc_data;
            par_valid <= enc_valid;
        end
    end

    assign par_clk = enc_clk;
endmodule

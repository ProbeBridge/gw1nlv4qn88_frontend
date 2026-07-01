`timescale 1ns/1ps

module la_tile_hybrid_selftest_lq144 (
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
    wire par_clk_d;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;
    wire enc_valid;
    wire [15:0] enc_data;
    wire enc_overflow;
    wire capture_active;
    wire encoder_busy;
    wire [15:0] tile_seq;
    wire [9:0] out_fifo_level;

    reg [7:0] warmup;
    reg [7:0] run_count;
    reg enable;
    reg [127:0] channel_major;

    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign par_clk = par_clk_d;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(par_clk_d)
    );

    integer ch;

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            warmup <= 8'd0;
            run_count <= 8'd0;
            enable <= 1'b0;
            channel_major <= 128'd0;
            status_input_xor <= 1'b0;
        end else begin
            if (warmup != 8'hff) begin
                warmup <= warmup + 1'b1;
            end

            if (warmup < 8'd16) begin
                enable <= 1'b0;
                run_count <= 8'd0;
            end else if (test_mode) begin
                enable <= run_count < 8'd64;
                if (run_count < 8'd72) begin
                    run_count <= run_count + 1'b1;
                end
            end else begin
                enable <= run_count < 8'd32;
                if (run_count < 8'd40) begin
                    run_count <= run_count + 1'b1;
                end
            end

            channel_major <= 128'd0;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                channel_major[ch * 8 +: 8] <= 8'h00;
            end

            if (test_mode) begin
                channel_major[0 * 8 +: 8] <= run_count;
                channel_major[1 * 8 +: 8] <= run_count ^ 8'h80;
            end else begin
                channel_major[0 * 8 +: 8] <= 8'haa;
                channel_major[8 * 8 +: 8] <= 8'haa;
                channel_major[12 * 8 +: 8] <= 8'haa;
                if (run_count >= 8'd10) begin
                    channel_major[4 * 8 +: 8] <= 8'haa;
                end
            end

            status_input_xor <= test_mode ^ capture_active ^ encoder_busy ^
                                tile_seq[0] ^ out_fifo_level[0];
        end
    end

    la_tile_hybrid_encoder16 encoder (
        .clk(par_clk_d),
        .reset(reset),
        .enable(enable),
        .fixed2_mode(test_mode),
        .fixed_ch0(4'd0),
        .fixed_ch1(4'd1),
        .fixed_mask(16'h0003),
        .channel_major(channel_major),
        .out_ready(1'b1),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy),
        .tile_seq(tile_seq),
        .out_fifo_level(out_fifo_level)
    );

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

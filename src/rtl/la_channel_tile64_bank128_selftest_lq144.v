`timescale 1ns/1ps

module la_channel_tile64_bank128_selftest_lq144 (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,
    output reg  [15:0] par_d,
    output wire        par_clk,
    output reg         par_valid,
    output reg         status_lock,
    output reg         status_overflow,
    output reg         status_input_xor
);
    wire pll_fclk;
    wire pll_clkoutd;
    wire pll_lock;
    wire par_clk_d;
    wire reset = ~reset_n | ~pll_lock;

    reg [15:0] sample_base;
    reg [127:0] sample_major;
    wire [127:0] channel_major;
    wire capture_enable = 1'b1;

    wire capture_overflow;
    wire rd_issued;
    wire rd_valid;
    wire [5:0] rd_chunk;
    wire [2:0] rd_pair;
    wire [127:0] rd_data;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    integer sample_idx;
    integer ch_idx;
    reg [15:0] sample_word;
    wire [15:0] rd_fold =
        rd_data[15:0] ^ rd_data[31:16] ^ rd_data[47:32] ^ rd_data[63:48] ^
        rd_data[79:64] ^ rd_data[95:80] ^ rd_data[111:96] ^ rd_data[127:112];

    assign par_clk = par_clk_d;

    gowin_rpll_50m_to_500m pll_pclk (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local clkdiv_pclk (
        .hclkin(pll_fclk),
        .reset(~pll_lock),
        .clkout(par_clk_d)
    );

    la_sample_to_channel_major transpose (
        .pclk(par_clk_d),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    la_channel_tile64_bank128 tile_bank (
        .pclk(par_clk_d),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .rd_ready(1'b1),
        .rd_issued(rd_issued),
        .capture_overflow(capture_overflow),
        .rd_valid(rd_valid),
        .rd_chunk(rd_chunk),
        .rd_pair(rd_pair),
        .rd_data(rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            sample_base <= 16'd0;
            sample_major <= 128'd0;
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_lock <= 1'b0;
            status_overflow <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin
                sample_word = sample_base + sample_idx[15:0];
                if (test_mode) begin
                    sample_word = sample_word ^ 16'h5a3c;
                end
                for (ch_idx = 0; ch_idx < 16; ch_idx = ch_idx + 1) begin
                    sample_major[sample_idx * 16 + ch_idx] <= sample_word[ch_idx];
                end
            end
            sample_base <= sample_base + 16'd8;
            par_valid <= rd_valid;
            par_d <= rd_fold ^ rd_crc ^ {8'd0, committed_chunks} ^
                     {7'd0, rd_chunk, rd_pair};
            status_lock <= pll_lock;
            status_overflow <= capture_overflow;
            status_input_xor <= ^channel_major ^ ^par_d ^ capture_enable;
        end
    end
endmodule

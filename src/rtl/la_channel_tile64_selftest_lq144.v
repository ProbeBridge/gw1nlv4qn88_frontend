`timescale 1ns/1ps

module la_channel_tile64_selftest_lq144 (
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
    wire pll_lock_500;
    wire ram_clk;
    wire pll_lock_300;
    wire par_clk_d;
    wire reset = ~reset_n | ~pll_lock_500 | ~pll_lock_300;

    reg [15:0] sample_base;
    reg [127:0] sample_major;
    wire [127:0] channel_major;
    reg [3:0] warmup_count;
    wire capture_enable = warmup_count[3];

    wire capture_overflow;
    wire rd_valid;
    wire [4:0] rd_chunk;
    wire [3:0] rd_ch;
    wire [63:0] rd_data;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    reg rd_valid_sync1;
    reg rd_valid_sync2;
    reg [15:0] rd_crc_sync1;
    reg [15:0] rd_crc_sync2;
    reg [7:0] committed_sync1;
    reg [7:0] committed_sync2;
    reg [63:0] rd_data_xor_hold;
    reg [7:0] rd_meta_hold;

    integer sample_idx;
    integer ch_idx;
    reg [15:0] sample_word;

    assign par_clk = par_clk_d;

    gowin_rpll_50m_to_500m pll_pclk (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock_500)
    );

    gowin_clkdiv4_local clkdiv_pclk (
        .hclkin(pll_fclk),
        .reset(~pll_lock_500),
        .clkout(par_clk_d)
    );

    gowin_rpll_50m_to_300m pll_ram (
        .clkin(osc_50m),
        .clkout(ram_clk),
        .lock(pll_lock_300)
    );

    la_sample_to_channel_major transpose (
        .pclk(par_clk_d),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    la_channel_tile64_bank64 tile_bank (
        .pclk(par_clk_d),
        .ram_clk(ram_clk),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .capture_overflow(capture_overflow),
        .rd_valid(rd_valid),
        .rd_chunk(rd_chunk),
        .rd_ch(rd_ch),
        .rd_data(rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            sample_base <= 16'd0;
            sample_major <= 128'd0;
            warmup_count <= 4'd0;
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
            if (!warmup_count[3]) begin
                warmup_count <= warmup_count + 1'b1;
            end
        end
    end

    always @(posedge ram_clk or posedge reset) begin
        if (reset) begin
            rd_data_xor_hold <= 64'd0;
            rd_meta_hold <= 8'd0;
        end else if (rd_valid) begin
            rd_data_xor_hold <= rd_data_xor_hold ^ rd_data;
            rd_meta_hold <= {rd_chunk[3:0], rd_ch};
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            rd_valid_sync1 <= 1'b0;
            rd_valid_sync2 <= 1'b0;
            rd_crc_sync1 <= 16'd0;
            rd_crc_sync2 <= 16'd0;
            committed_sync1 <= 8'd0;
            committed_sync2 <= 8'd0;
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_lock <= 1'b0;
            status_overflow <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            rd_valid_sync1 <= rd_valid;
            rd_valid_sync2 <= rd_valid_sync1;
            rd_crc_sync1 <= rd_crc ^ rd_data_xor_hold[15:0] ^
                            rd_data_xor_hold[31:16] ^
                            rd_data_xor_hold[47:32] ^
                            rd_data_xor_hold[63:48];
            rd_crc_sync2 <= rd_crc_sync1;
            committed_sync1 <= committed_chunks;
            committed_sync2 <= committed_sync1;

            par_d <= rd_crc_sync2 ^ {8'd0, committed_sync2} ^ {8'd0, rd_meta_hold};
            par_valid <= rd_valid_sync2;
            status_lock <= pll_lock_500 & pll_lock_300;
            status_overflow <= capture_overflow;
            status_input_xor <= ^par_d ^ capture_enable;
        end
    end
endmodule

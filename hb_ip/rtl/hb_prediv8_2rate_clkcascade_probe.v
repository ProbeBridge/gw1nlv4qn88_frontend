`timescale 1ns/1ps

/*
 * Two-rate clock-cascade probe for the fixed prediv8 majority frontend.
 *
 * Clock tree:
 *   50 MHz -> rPLL 500 MHz
 *     fast: FCLK 500 MHz -> CLKDIV/4 PCLK 125 MHz
 *     slow: FCLK 500 MHz -> CLKDIV/4 FCLK 125 MHz -> CLKDIV/4 PCLK 31.25 MHz
 *
 * Groups 0/1 use the fast FCLK/PCLK pair. Groups 2/3 use the cascaded
 * slow FCLK/PCLK pair. The encoder/read side runs on the fast PCLK and
 * immediately releases committed slots; this validates clocking, fixed
 * majority8, BSRAM rings, and CDC wiring without implementing compression.
 */

module hb_prediv8_2rate_clkcascade_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire fclk_fast;
    wire fclk_slow;
    wire pclk_fast;
    wire pclk_slow;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(fclk_fast),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_fast_div4 (
        .hclkin(fclk_fast),
        .reset(reset),
        .clkout(pclk_fast)
    );

    gowin_clkdiv4_local fclk_slow_div4 (
        .hclkin(fclk_fast),
        .reset(reset),
        .clkout(fclk_slow)
    );

    gowin_clkdiv4_local pclk_slow_div4 (
        .hclkin(fclk_slow),
        .reset(reset),
        .clkout(pclk_slow)
    );

    reg [8:0] rd_addr0;
    reg [8:0] rd_addr1;
    reg [8:0] rd_addr2;
    reg [8:0] rd_addr3;
    wire [35:0] rd_data0;
    wire [35:0] rd_data1;
    wire [35:0] rd_data2;
    wire [35:0] rd_data3;

    wire [23:0] desc_data0;
    wire [23:0] desc_data1;
    wire [23:0] desc_data2;
    wire [23:0] desc_data3;
    wire        desc_valid0;
    wire        desc_valid1;
    wire        desc_valid2;
    wire        desc_valid3;
    wire        desc_empty0;
    wire        desc_empty1;
    wire        desc_empty2;
    wire        desc_empty3;
    wire        rel_full0;
    wire        rel_full1;
    wire        rel_full2;
    wire        rel_full3;
    wire        desc_rd_en0 = !desc_empty0 && !rel_full0;
    wire        desc_rd_en1 = !desc_empty1 && !rel_full1;
    wire        desc_rd_en2 = !desc_empty2 && !rel_full2;
    wire        desc_rd_en3 = !desc_empty3 && !rel_full3;

    reg        rel_wr_en0;
    reg        rel_wr_en1;
    reg        rel_wr_en2;
    reg        rel_wr_en3;
    reg [1:0]  rel_slot0;
    reg [1:0]  rel_slot1;
    reg [1:0]  rel_slot2;
    reg [1:0]  rel_slot3;

    wire [15:0] wr_blocks0;
    wire [15:0] wr_blocks1;
    wire [15:0] wr_blocks2;
    wire [15:0] wr_blocks3;
    wire [15:0] wr_overflow0;
    wire [15:0] wr_overflow1;
    wire [15:0] wr_overflow2;
    wire [15:0] wr_overflow3;

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd0)) group0 (
        .ides_fclk(fclk_fast),
        .wr_clk(pclk_fast),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr0),
        .rd_data(rd_data0),
        .desc_rd_en(desc_rd_en0),
        .desc_rd_data(desc_data0),
        .desc_rd_valid(desc_valid0),
        .desc_empty(desc_empty0),
        .rel_wr_en(rel_wr_en0),
        .rel_slot(rel_slot0),
        .rel_full(rel_full0),
        .wr_block_count(wr_blocks0),
        .wr_overflow_count(wr_overflow0)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd1)) group1 (
        .ides_fclk(fclk_fast),
        .wr_clk(pclk_fast),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr1),
        .rd_data(rd_data1),
        .desc_rd_en(desc_rd_en1),
        .desc_rd_data(desc_data1),
        .desc_rd_valid(desc_valid1),
        .desc_empty(desc_empty1),
        .rel_wr_en(rel_wr_en1),
        .rel_slot(rel_slot1),
        .rel_full(rel_full1),
        .wr_block_count(wr_blocks1),
        .wr_overflow_count(wr_overflow1)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd2)) group2 (
        .ides_fclk(fclk_slow),
        .wr_clk(pclk_slow),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr2),
        .rd_data(rd_data2),
        .desc_rd_en(desc_rd_en2),
        .desc_rd_data(desc_data2),
        .desc_rd_valid(desc_valid2),
        .desc_empty(desc_empty2),
        .rel_wr_en(rel_wr_en2),
        .rel_slot(rel_slot2),
        .rel_full(rel_full2),
        .wr_block_count(wr_blocks2),
        .wr_overflow_count(wr_overflow2)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd3)) group3 (
        .ides_fclk(fclk_slow),
        .wr_clk(pclk_slow),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr3),
        .rd_data(rd_data3),
        .desc_rd_en(desc_rd_en3),
        .desc_rd_data(desc_data3),
        .desc_rd_valid(desc_valid3),
        .desc_empty(desc_empty3),
        .rel_wr_en(rel_wr_en3),
        .rel_slot(rel_slot3),
        .rel_full(rel_full3),
        .wr_block_count(wr_blocks3),
        .wr_overflow_count(wr_overflow3)
    );

    reg [31:0] digest;
    reg [15:0] release_count;

    always @(posedge pclk_fast or posedge reset) begin
        if (reset) begin
            rd_addr0 <= 9'd0;
            rd_addr1 <= 9'd0;
            rd_addr2 <= 9'd0;
            rd_addr3 <= 9'd0;
            rel_wr_en0 <= 1'b0;
            rel_wr_en1 <= 1'b0;
            rel_wr_en2 <= 1'b0;
            rel_wr_en3 <= 1'b0;
            rel_slot0 <= 2'd0;
            rel_slot1 <= 2'd0;
            rel_slot2 <= 2'd0;
            rel_slot3 <= 2'd0;
            digest <= 32'h2c4a_6e80;
            release_count <= 16'd0;
        end else begin
            rd_addr0 <= rd_addr0 + 9'd1;
            rd_addr1 <= rd_addr1 + 9'd3;
            rd_addr2 <= rd_addr2 + 9'd5;
            rd_addr3 <= rd_addr3 + 9'd7;

            rel_wr_en0 <= desc_valid0 && !rel_full0;
            rel_wr_en1 <= desc_valid1 && !rel_full1;
            rel_wr_en2 <= desc_valid2 && !rel_full2;
            rel_wr_en3 <= desc_valid3 && !rel_full3;
            rel_slot0 <= desc_data0[13:12];
            rel_slot1 <= desc_data1[13:12];
            rel_slot2 <= desc_data2[13:12];
            rel_slot3 <= desc_data3[13:12];

            if (desc_valid0 || desc_valid1 || desc_valid2 || desc_valid3) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          rd_data0[31:0] ^ rd_data1[31:0] ^
                          rd_data2[31:0] ^ rd_data3[31:0] ^
                          {desc_data0[7:0], desc_data1[7:0],
                           desc_data2[7:0], desc_data3[7:0]};
                release_count <= release_count +
                                 {12'd0, desc_valid3, desc_valid2,
                                  desc_valid1, desc_valid0};
            end
        end
    end

    assign status = digest[7:0] ^ digest[15:8] ^
                    digest[23:16] ^ digest[31:24] ^
                    wr_blocks0[7:0] ^ wr_blocks1[7:0] ^
                    wr_blocks2[7:0] ^ wr_blocks3[7:0] ^
                    release_count[7:0] ^
                    wr_overflow0[7:0] ^ wr_overflow1[7:0] ^
                    wr_overflow2[7:0] ^ wr_overflow3[7:0];
endmodule

/*
 * Current reduced product target probe:
 *   50 MHz -> rPLL 400 MHz
 *     fast: FCLK 400 MHz -> CLKDIV/4 PCLK 100 MHz
 *     slow: FCLK 400 MHz -> CLKDIV/4 FCLK 100 MHz -> CLKDIV/4 PCLK 25 MHz
 *
 * This is the same boundary as hb_prediv8_2rate_clkcascade_pr_top, but the
 * physical clock source matches the 800MS/s maximum product rate instead of
 * the older 1GS/s raw-rate stress case.
 */
module hb_prediv8_2rate_clkcascade_r800_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire fclk_fast;
    wire fclk_slow;
    wire pclk_fast;
    wire pclk_slow;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_400m pll_50m_to_400m (
        .clkin(osc_50m),
        .clkout(fclk_fast),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_fast_div4 (
        .hclkin(fclk_fast),
        .reset(reset),
        .clkout(pclk_fast)
    );

    gowin_clkdiv4_local fclk_slow_div4 (
        .hclkin(fclk_fast),
        .reset(reset),
        .clkout(fclk_slow)
    );

    gowin_clkdiv4_local pclk_slow_div4 (
        .hclkin(fclk_slow),
        .reset(reset),
        .clkout(pclk_slow)
    );

    reg [8:0] rd_addr0;
    reg [8:0] rd_addr1;
    reg [8:0] rd_addr2;
    reg [8:0] rd_addr3;
    wire [35:0] rd_data0;
    wire [35:0] rd_data1;
    wire [35:0] rd_data2;
    wire [35:0] rd_data3;

    wire [23:0] desc_data0;
    wire [23:0] desc_data1;
    wire [23:0] desc_data2;
    wire [23:0] desc_data3;
    wire        desc_valid0;
    wire        desc_valid1;
    wire        desc_valid2;
    wire        desc_valid3;
    wire        desc_empty0;
    wire        desc_empty1;
    wire        desc_empty2;
    wire        desc_empty3;
    wire        rel_full0;
    wire        rel_full1;
    wire        rel_full2;
    wire        rel_full3;
    wire        desc_rd_en0 = !desc_empty0 && !rel_full0;
    wire        desc_rd_en1 = !desc_empty1 && !rel_full1;
    wire        desc_rd_en2 = !desc_empty2 && !rel_full2;
    wire        desc_rd_en3 = !desc_empty3 && !rel_full3;

    reg        rel_wr_en0;
    reg        rel_wr_en1;
    reg        rel_wr_en2;
    reg        rel_wr_en3;
    reg [1:0]  rel_slot0;
    reg [1:0]  rel_slot1;
    reg [1:0]  rel_slot2;
    reg [1:0]  rel_slot3;

    wire [15:0] wr_blocks0;
    wire [15:0] wr_blocks1;
    wire [15:0] wr_blocks2;
    wire [15:0] wr_blocks3;
    wire [15:0] wr_overflow0;
    wire [15:0] wr_overflow1;
    wire [15:0] wr_overflow2;
    wire [15:0] wr_overflow3;

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd0)) group0 (
        .ides_fclk(fclk_fast),
        .wr_clk(pclk_fast),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr0),
        .rd_data(rd_data0),
        .desc_rd_en(desc_rd_en0),
        .desc_rd_data(desc_data0),
        .desc_rd_valid(desc_valid0),
        .desc_empty(desc_empty0),
        .rel_wr_en(rel_wr_en0),
        .rel_slot(rel_slot0),
        .rel_full(rel_full0),
        .wr_block_count(wr_blocks0),
        .wr_overflow_count(wr_overflow0)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd1)) group1 (
        .ides_fclk(fclk_fast),
        .wr_clk(pclk_fast),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr1),
        .rd_data(rd_data1),
        .desc_rd_en(desc_rd_en1),
        .desc_rd_data(desc_data1),
        .desc_rd_valid(desc_valid1),
        .desc_empty(desc_empty1),
        .rel_wr_en(rel_wr_en1),
        .rel_slot(rel_slot1),
        .rel_full(rel_full1),
        .wr_block_count(wr_blocks1),
        .wr_overflow_count(wr_overflow1)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd2)) group2 (
        .ides_fclk(fclk_slow),
        .wr_clk(pclk_slow),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr2),
        .rd_data(rd_data2),
        .desc_rd_en(desc_rd_en2),
        .desc_rd_data(desc_data2),
        .desc_rd_valid(desc_valid2),
        .desc_empty(desc_empty2),
        .rel_wr_en(rel_wr_en2),
        .rel_slot(rel_slot2),
        .rel_full(rel_full2),
        .wr_block_count(wr_blocks2),
        .wr_overflow_count(wr_overflow2)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd3)) group3 (
        .ides_fclk(fclk_slow),
        .wr_clk(pclk_slow),
        .rd_clk(pclk_fast),
        .reset(reset),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(4'h0),
        .rd_addr(rd_addr3),
        .rd_data(rd_data3),
        .desc_rd_en(desc_rd_en3),
        .desc_rd_data(desc_data3),
        .desc_rd_valid(desc_valid3),
        .desc_empty(desc_empty3),
        .rel_wr_en(rel_wr_en3),
        .rel_slot(rel_slot3),
        .rel_full(rel_full3),
        .wr_block_count(wr_blocks3),
        .wr_overflow_count(wr_overflow3)
    );

    reg [31:0] digest;
    reg [15:0] release_count;

    always @(posedge pclk_fast or posedge reset) begin
        if (reset) begin
            rd_addr0 <= 9'd0;
            rd_addr1 <= 9'd0;
            rd_addr2 <= 9'd0;
            rd_addr3 <= 9'd0;
            rel_wr_en0 <= 1'b0;
            rel_wr_en1 <= 1'b0;
            rel_wr_en2 <= 1'b0;
            rel_wr_en3 <= 1'b0;
            rel_slot0 <= 2'd0;
            rel_slot1 <= 2'd0;
            rel_slot2 <= 2'd0;
            rel_slot3 <= 2'd0;
            digest <= 32'h2c4a_6e80;
            release_count <= 16'd0;
        end else begin
            rd_addr0 <= rd_addr0 + 9'd1;
            rd_addr1 <= rd_addr1 + 9'd3;
            rd_addr2 <= rd_addr2 + 9'd5;
            rd_addr3 <= rd_addr3 + 9'd7;

            rel_wr_en0 <= desc_valid0 && !rel_full0;
            rel_wr_en1 <= desc_valid1 && !rel_full1;
            rel_wr_en2 <= desc_valid2 && !rel_full2;
            rel_wr_en3 <= desc_valid3 && !rel_full3;
            rel_slot0 <= desc_data0[13:12];
            rel_slot1 <= desc_data1[13:12];
            rel_slot2 <= desc_data2[13:12];
            rel_slot3 <= desc_data3[13:12];

            if (desc_valid0 || desc_valid1 || desc_valid2 || desc_valid3) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          rd_data0[31:0] ^ rd_data1[31:0] ^
                          rd_data2[31:0] ^ rd_data3[31:0] ^
                          {desc_data0[7:0], desc_data1[7:0],
                           desc_data2[7:0], desc_data3[7:0]};
                release_count <= release_count +
                                 {12'd0, desc_valid3, desc_valid2,
                                  desc_valid1, desc_valid0};
            end
        end
    end

    assign status = digest[7:0] ^ digest[15:8] ^
                    digest[23:16] ^ digest[31:24] ^
                    wr_blocks0[7:0] ^ wr_blocks1[7:0] ^
                    wr_blocks2[7:0] ^ wr_blocks3[7:0] ^
                    release_count[7:0] ^
                    wr_overflow0[7:0] ^ wr_overflow1[7:0] ^
                    wr_overflow2[7:0] ^ wr_overflow3[7:0];
endmodule

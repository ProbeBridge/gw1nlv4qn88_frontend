`timescale 1ns / 1ps

module pb_csi2_f1_custom_2lane_500m_1920x546_top (
    input  wire osc_50m,
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,
    inout  wire csi_lp_clk_n,
    inout  wire csi_lp_clk_p,
    inout  wire csi_lp_d0_n,
    inout  wire csi_lp_d0_p,
    inout  wire csi_lp_d1_n,
    inout  wire csi_lp_d1_p,
    output wire csi_hs_clk_n,
    output wire csi_hs_clk_p,
    output wire csi_hs_d0_n,
    output wire csi_hs_d0_p,
    output wire csi_hs_d1_n,
    output wire csi_hs_d1_p,
    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30
);
    wire clk_bit_raw;
    wire clk_bit_90_raw;
    wire byteclk;
    wire pll_lock;

    gowin_rpll_50m_to_500m_90_20260719 u_tx_pll (
        .clkin(osc_50m),
        .clk_bit(clk_bit_raw),
        .clk_bit_90(clk_bit_90_raw),
        .byteclk(byteclk),
        .lock(pll_lock)
    );

    pb_csi2_custom_tx_shell #(
        .BUILD_ID(8'hf1),
        .LANE_RATE_MBPS(16'd500),
        .BYTECLK_KHZ(24'd62500),
        .BYTECLK_MHZ(8'd62),
        .LPX_CYCLES(5),
        .HS_PREP_CYCLES(5),
        .HS_ZERO_CYCLES(20),
        .CLK_PREP_CYCLES(5),
        .CLK_ZERO_CYCLES(15),
        .HS_TRAIL_CYCLES(10),
        .HS_EXIT_CYCLES(10)
    ) u_shell (
        .osc_50m(osc_50m),
        .clk_bit_raw(clk_bit_raw),
        .clk_bit_90_raw(clk_bit_90_raw),
        .byteclk(byteclk),
        .pll_lock(pll_lock),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .csi_lp_clk_n(csi_lp_clk_n),
        .csi_lp_clk_p(csi_lp_clk_p),
        .csi_lp_d0_n(csi_lp_d0_n),
        .csi_lp_d0_p(csi_lp_d0_p),
        .csi_lp_d1_n(csi_lp_d1_n),
        .csi_lp_d1_p(csi_lp_d1_p),
        .csi_hs_clk_n(csi_hs_clk_n),
        .csi_hs_clk_p(csi_hs_clk_p),
        .csi_hs_d0_n(csi_hs_d0_n),
        .csi_hs_d0_p(csi_hs_d0_p),
        .csi_hs_d1_n(csi_hs_d1_n),
        .csi_hs_d1_p(csi_hs_d1_p),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30)
    );
endmodule

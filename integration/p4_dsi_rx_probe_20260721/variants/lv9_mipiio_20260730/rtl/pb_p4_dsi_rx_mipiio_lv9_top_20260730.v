`timescale 1ns / 1ps

module pb_p4_dsi_rx_mipiio_lv9_top_20260730 (
    input  wire osc_50m,

    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    inout  wire dsi_mipi_clk_p,
    inout  wire dsi_mipi_clk_n,
    inout  wire dsi_mipi_d0_p,
    inout  wire dsi_mipi_d0_n,
    inout  wire dsi_mipi_d1_p,
    inout  wire dsi_mipi_d1_n
);
    // The new MIPI IO pairs carry both HS and LP. Connecting each physical net
    // to both legacy ports lets the complete validated d5/22 top remain
    // unchanged; the compatibility PHY consumes only the LP inout ports.
    pb_p4_dsi_rx_probe_lq144_top_20260721 u_legacy_core (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dsi_hs_clk_n(dsi_mipi_clk_n),
        .dsi_hs_clk_p(dsi_mipi_clk_p),
        .dsi_hs_d0_n(dsi_mipi_d0_n),
        .dsi_hs_d0_p(dsi_mipi_d0_p),
        .dsi_hs_d1_n(dsi_mipi_d1_n),
        .dsi_hs_d1_p(dsi_mipi_d1_p),
        .dsi_lp_clk_n(dsi_mipi_clk_n),
        .dsi_lp_clk_p(dsi_mipi_clk_p),
        .dsi_lp_d0_n(dsi_mipi_d0_n),
        .dsi_lp_d0_p(dsi_mipi_d0_p),
        .dsi_lp_d1_n(dsi_mipi_d1_n),
        .dsi_lp_d1_p(dsi_mipi_d1_p)
    );
endmodule


`timescale 1ns / 1ps

module pb_lv9_la_pipeline_16ch_top_20260731 (
    input  wire        osc_50m,
    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output wire        spi_miso,
    output wire        irq,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire        la_activity,
    inout  wire        csi_lp_clk_n,
    inout  wire        csi_lp_clk_p,
    inout  wire        csi_lp_d0_n,
    inout  wire        csi_lp_d0_p,
    inout  wire        csi_lp_d1_n,
    inout  wire        csi_lp_d1_p,
    output wire        csi_hs_clk_n,
    output wire        csi_hs_clk_p,
    output wire        csi_hs_d0_n,
    output wire        csi_hs_d0_p,
    output wire        csi_hs_d1_n,
    output wire        csi_hs_d1_p
);
    pb_lv9_la_io_param_top_20260730 #(
        .NUM_CHANNELS(16),
        .BUILD_ID(8'hf0),
        .ENABLE_CAPTURE_ENCODER_FIFO(1),
        .ENABLE_CSI_TELEMETRY(0)
    ) u_product (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .la_activity(la_activity),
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
        .csi_hs_d1_p(csi_hs_d1_p)
    );
endmodule

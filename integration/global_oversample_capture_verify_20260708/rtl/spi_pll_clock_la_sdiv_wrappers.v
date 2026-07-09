`timescale 1ns/1ps

module spi_pll_clock_la_sdiv10_lq144_top (
    input  wire osc_50m,
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,
    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30,
    output wire dbg_pin38,
    output wire dbg_pin39,
    output wire dbg_pin40,
    output wire dbg_pin41,
    output wire dbg_pin42,
    output wire dbg_pin43,
    output wire dbg_pin44,
    output wire dbg_pin45
);
    spi_pll_clock_la_lq144_top #(
        .CLKOUTD_SDIV(10)
    ) u_top (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .dbg_pin38(dbg_pin38),
        .dbg_pin39(dbg_pin39),
        .dbg_pin40(dbg_pin40),
        .dbg_pin41(dbg_pin41),
        .dbg_pin42(dbg_pin42),
        .dbg_pin43(dbg_pin43),
        .dbg_pin44(dbg_pin44),
        .dbg_pin45(dbg_pin45)
    );
endmodule

module spi_pll_clock_la_sdiv20_lq144_top (
    input  wire osc_50m,
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,
    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30,
    output wire dbg_pin38,
    output wire dbg_pin39,
    output wire dbg_pin40,
    output wire dbg_pin41,
    output wire dbg_pin42,
    output wire dbg_pin43,
    output wire dbg_pin44,
    output wire dbg_pin45
);
    spi_pll_clock_la_lq144_top #(
        .CLKOUTD_SDIV(20)
    ) u_top (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .dbg_pin38(dbg_pin38),
        .dbg_pin39(dbg_pin39),
        .dbg_pin40(dbg_pin40),
        .dbg_pin41(dbg_pin41),
        .dbg_pin42(dbg_pin42),
        .dbg_pin43(dbg_pin43),
        .dbg_pin44(dbg_pin44),
        .dbg_pin45(dbg_pin45)
    );
endmodule

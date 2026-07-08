`timescale 1ns / 1ps

module spi_slave_qn88_probe_top (
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,

    output wire cs_out,
    output wire sck_out,
    output wire mosi_out,
    output wire miso_out,
    output wire irq_out
);
    wire spi_miso_dbg;
    wire irq_w;

    spi_slave u_spi_slave (
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq_w)
    );

    // Pin 4 is JTAGSEL_N on GW1N-LV4 QN88. Keep it high in this probe so
    // JTAG-multiplexed pins can remain user GPIO while SPI CS is active.
    assign cs_out = 1'b1;
    assign sck_out = spi_sck;
    assign mosi_out = spi_mosi;
    assign miso_out = spi_miso_dbg;
    assign irq_out = irq_w;
endmodule

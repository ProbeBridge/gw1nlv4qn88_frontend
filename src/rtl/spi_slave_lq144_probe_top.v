`timescale 1ns / 1ps

module spi_slave_lq144_probe_top (
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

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

    assign irq = irq_w;
    assign cs_out = spi_cs_n;
    assign sck_out = spi_sck;
    assign mosi_out = spi_mosi;
    assign miso_out = spi_miso_dbg;
    assign irq_out = irq_w;
endmodule

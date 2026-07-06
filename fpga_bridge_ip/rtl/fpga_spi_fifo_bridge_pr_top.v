`timescale 1ns/1ps

module fpga_spi_fifo_bridge_pr_top (
    input  wire       sys_clk,
    input  wire       reset_n,
    input  wire       spi_sck,
    input  wire       spi_cs_n,
    input  wire       spi_mosi,
    output wire       spi_miso,
    output wire [7:0] debug
);
    wire reset = ~reset_n;

    reg rx_rd_en;
    wire [7:0] rx_rd_data;
    wire rx_rd_valid;
    wire rx_empty;
    wire [11:0] rx_level;

    reg tx_wr_en;
    reg [7:0] tx_wr_data;
    wire tx_full;
    wire [11:0] tx_space;

    wire rx_overflow;
    wire tx_underflow;
    reg [7:0] rx_checksum;
    reg [7:0] tx_lfsr;

    fpga_spi_fifo_bridge #(
        .FIFO_ADDR_BITS(11)
    ) bridge (
        .reset(reset),
        .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .sys_clk(sys_clk),
        .rx_rd_en(rx_rd_en),
        .rx_rd_data(rx_rd_data),
        .rx_rd_valid(rx_rd_valid),
        .rx_empty(rx_empty),
        .rx_level(rx_level),
        .tx_wr_en(tx_wr_en),
        .tx_wr_data(tx_wr_data),
        .tx_full(tx_full),
        .tx_space(tx_space),
        .rx_overflow(rx_overflow),
        .tx_underflow(tx_underflow)
    );

    always @(posedge sys_clk or posedge reset) begin
        if (reset) begin
            rx_rd_en <= 1'b0;
            tx_wr_en <= 1'b0;
            tx_wr_data <= 8'd0;
            rx_checksum <= 8'd0;
            tx_lfsr <= 8'h5a;
        end else begin
            rx_rd_en <= !rx_empty;
            if (rx_rd_valid) begin
                rx_checksum <= rx_checksum + rx_rd_data;
            end

            tx_wr_en <= !tx_full;
            tx_wr_data <= tx_lfsr;
            if (!tx_full) begin
                tx_lfsr <= {tx_lfsr[6:0], tx_lfsr[7] ^ tx_lfsr[5] ^ tx_lfsr[4] ^ tx_lfsr[3]};
            end
        end
    end

    assign debug = rx_checksum ^ tx_lfsr ^ rx_level[7:0] ^ tx_space[7:0] ^
                   {6'd0, tx_underflow, rx_overflow};
endmodule

`timescale 1ns/1ps

module fpga_bridge_swd_protocol_pr_top (
    input  wire       osc_50m,
    input  wire       reset_n,

    input  wire       spi_sck,
    input  wire       spi_cs_n,
    input  wire       spi_mosi,
    output wire       spi_miso,

    input  wire       swdio_in,
    output wire       swclk,
    output wire       swdio_out,
    output wire       swdio_oe,

    output wire [7:0] debug
);
    wire fclk;
    wire pclk;
    wire ctrl_clk;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    fpga_bridge_rpll_50m_to_160m_80m pll (
        .clkin(osc_50m),
        .clkout_160m(fclk),
        .clkout_80m(pclk),
        .lock(pll_lock)
    );

    fpga_bridge_clkdiv2 ctrl_clk_div (
        .clk_in(pclk),
        .reset(reset),
        .clk_out(ctrl_clk)
    );

    wire rx_rd_en;
    wire [7:0] rx_rd_data;
    wire rx_rd_valid;
    wire rx_empty;
    wire [11:0] rx_level;

    wire tx_wr_en;
    wire [7:0] tx_wr_data;
    wire tx_full;
    wire [11:0] tx_space;

    wire rx_overflow;
    wire tx_underflow;

    fpga_spi_fifo_bridge #(
        .FIFO_ADDR_BITS(11)
    ) spi_bridge (
        .reset(reset),
        .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .sys_clk(ctrl_clk),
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

    wire swd_start_ctrl;
    wire [3:0] swd_request_ctrl;
    wire [31:0] swd_write_data_ctrl;
    wire [2:0] swd_turnaround_ctrl;
    wire [7:0] swd_idle_cycles_ctrl;
    wire swd_data_phase_ctrl;

    wire swd_busy_ctrl;
    wire swd_done_ctrl;
    wire [2:0] swd_ack_ctrl;
    wire [3:0] swd_response_ctrl;
    wire [31:0] swd_read_data_ctrl;
    wire swd_parity_error_ctrl;
    wire swd_protocol_error_ctrl;

    wire swd_start_pclk;
    wire [3:0] swd_request_pclk;
    wire [31:0] swd_write_data_pclk;
    wire [2:0] swd_turnaround_pclk;
    wire [7:0] swd_idle_cycles_pclk;
    wire swd_data_phase_pclk;

    wire swd_busy_pclk;
    wire swd_done_pclk;
    wire [2:0] swd_ack_pclk;
    wire [3:0] swd_response_pclk;
    wire [31:0] swd_read_data_pclk;
    wire swd_parity_error_pclk;
    wire swd_protocol_error_pclk;
    wire [7:0] protocol_state;
    wire [7:0] protocol_errors;

    fpga_bridge_protocol_swd #(
        .FIFO_ADDR_BITS(11),
        .BUILD_ID(32'h20260706)
    ) protocol (
        .clk(ctrl_clk),
        .reset(reset),
        .rx_rd_en(rx_rd_en),
        .rx_rd_data(rx_rd_data),
        .rx_rd_valid(rx_rd_valid),
        .rx_empty(rx_empty),
        .rx_level(rx_level),
        .tx_wr_en(tx_wr_en),
        .tx_wr_data(tx_wr_data),
        .tx_full(tx_full),
        .tx_space(tx_space),
        .swd_start(swd_start_ctrl),
        .swd_request(swd_request_ctrl),
        .swd_write_data(swd_write_data_ctrl),
        .swd_turnaround(swd_turnaround_ctrl),
        .swd_idle_cycles(swd_idle_cycles_ctrl),
        .swd_data_phase(swd_data_phase_ctrl),
        .swd_busy(swd_busy_ctrl),
        .swd_done(swd_done_ctrl),
        .swd_ack(swd_ack_ctrl),
        .swd_response(swd_response_ctrl),
        .swd_read_data(swd_read_data_ctrl),
        .swd_parity_error(swd_parity_error_ctrl),
        .swd_protocol_error(swd_protocol_error_ctrl),
        .state_debug(protocol_state),
        .error_flags(protocol_errors)
    );

    fpga_swd_transfer_cdc swd_cdc (
        .ctrl_clk(ctrl_clk),
        .ctrl_reset(reset),
        .ctrl_start(swd_start_ctrl),
        .ctrl_request(swd_request_ctrl),
        .ctrl_write_data(swd_write_data_ctrl),
        .ctrl_turnaround(swd_turnaround_ctrl),
        .ctrl_idle_cycles(swd_idle_cycles_ctrl),
        .ctrl_data_phase(swd_data_phase_ctrl),
        .ctrl_busy(swd_busy_ctrl),
        .ctrl_done(swd_done_ctrl),
        .ctrl_ack(swd_ack_ctrl),
        .ctrl_response(swd_response_ctrl),
        .ctrl_read_data(swd_read_data_ctrl),
        .ctrl_parity_error(swd_parity_error_ctrl),
        .ctrl_protocol_error(swd_protocol_error_ctrl),
        .swd_clk(pclk),
        .swd_reset(reset),
        .swd_start(swd_start_pclk),
        .swd_request(swd_request_pclk),
        .swd_write_data(swd_write_data_pclk),
        .swd_turnaround(swd_turnaround_pclk),
        .swd_idle_cycles(swd_idle_cycles_pclk),
        .swd_data_phase(swd_data_phase_pclk),
        .swd_busy(swd_busy_pclk),
        .swd_done(swd_done_pclk),
        .swd_ack(swd_ack_pclk),
        .swd_response(swd_response_pclk),
        .swd_read_data(swd_read_data_pclk),
        .swd_parity_error(swd_parity_error_pclk),
        .swd_protocol_error(swd_protocol_error_pclk)
    );

    wire phy_swclk_en;
    wire phy_swdio_drive;
    wire phy_swdio_oe;
    wire [1:0] phy_sample_sel;
    wire phy_calib;
    wire [3:0] sample_bits;
    wire sample;

    fpga_swd_transfer_phy4x swd_transfer (
        .pclk(pclk),
        .reset(reset),
        .start(swd_start_pclk),
        .request(swd_request_pclk),
        .write_data(swd_write_data_pclk),
        .turnaround(swd_turnaround_pclk),
        .idle_cycles(swd_idle_cycles_pclk),
        .data_phase(swd_data_phase_pclk),
        .swdio_sample(sample),
        .phy_swclk_en(phy_swclk_en),
        .phy_swdio_drive(phy_swdio_drive),
        .phy_swdio_oe(phy_swdio_oe),
        .phy_sample_sel(phy_sample_sel),
        .phy_calib(phy_calib),
        .busy(swd_busy_pclk),
        .done(swd_done_pclk),
        .ack(swd_ack_pclk),
        .response(swd_response_pclk),
        .read_data(swd_read_data_pclk),
        .parity_error(swd_parity_error_pclk),
        .protocol_error(swd_protocol_error_pclk)
    );

    fpga_swd_phy_4x phy (
        .pclk(pclk),
        .fclk(fclk),
        .reset(reset),
        .calib(phy_calib),
        .swclk_en(phy_swclk_en),
        .swdio_drive(phy_swdio_drive),
        .swdio_oe_bit(phy_swdio_oe),
        .sample_sel(phy_sample_sel),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .sample_bits(sample_bits),
        .sample(sample)
    );

    assign debug = protocol_state ^ protocol_errors ^ rx_level[7:0] ^ tx_space[7:0] ^
                   {pll_lock, rx_overflow, tx_underflow, swd_busy_ctrl, swd_done_ctrl,
                    swd_parity_error_ctrl, swd_protocol_error_ctrl, sample};
endmodule

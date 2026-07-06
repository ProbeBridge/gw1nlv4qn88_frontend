`timescale 1ns/1ps

module fpga_swd_phy_4x_pll_pr_top (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire       swdio_in,
    output wire       swclk,
    output wire       swdio_out,
    output wire       swdio_oe,
    output wire [7:0] debug
);
    wire fclk;
    wire pclk;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    fpga_bridge_rpll_50m_to_160m_80m pll (
        .clkin(osc_50m),
        .clkout_160m(fclk),
        .clkout_80m(pclk),
        .lock(pll_lock)
    );

    reg [6:0] bit_count;
    reg [15:0] lfsr;
    reg swclk_en;
    reg swdio_drive;
    reg swdio_oe_bit;
    reg [1:0] sample_sel;
    reg calib;
    reg [7:0] checksum;

    wire [3:0] sample_bits;
    wire sample;

    fpga_swd_phy_4x phy (
        .pclk(pclk),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .swclk_en(swclk_en),
        .swdio_drive(swdio_drive),
        .swdio_oe_bit(swdio_oe_bit),
        .sample_sel(sample_sel),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .sample_bits(sample_bits),
        .sample(sample)
    );

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            bit_count <= 7'd0;
            lfsr <= 16'hace1;
            swclk_en <= 1'b0;
            swdio_drive <= 1'b1;
            swdio_oe_bit <= 1'b1;
            sample_sel <= 2'd1;
            calib <= 1'b0;
            checksum <= 8'd0;
        end else begin
            bit_count <= bit_count + 7'd1;
            swclk_en <= 1'b1;
            sample_sel <= 2'd1;
            calib <= (bit_count == 7'd3);

            lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            swdio_drive <= lfsr[0];

            if (bit_count < 7'd8) begin
                swdio_oe_bit <= 1'b1;
            end else if (bit_count < 7'd12) begin
                swdio_oe_bit <= 1'b0;
            end else if (bit_count < 7'd46) begin
                swdio_oe_bit <= 1'b1;
            end else if (bit_count < 7'd50) begin
                swdio_oe_bit <= 1'b0;
            end else begin
                swdio_oe_bit <= 1'b1;
            end

            if (bit_count == 7'd63) begin
                bit_count <= 7'd0;
            end

            checksum <= checksum ^ sample_bits ^ {7'd0, sample};
        end
    end

    assign debug = checksum ^ {bit_count[2:0], pll_lock, lfsr[3:0]};
endmodule

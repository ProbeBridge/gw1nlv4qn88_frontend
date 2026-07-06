`timescale 1ns/1ps

module fpga_swd_transfer_phy4x_pll_pr_top (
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

    reg start;
    reg [3:0] request;
    reg [31:0] write_data;
    reg [15:0] gap_count;
    reg [7:0] transfer_count;
    reg [7:0] checksum;

    wire phy_swclk_en;
    wire phy_swdio_drive;
    wire phy_swdio_oe;
    wire [1:0] phy_sample_sel;
    wire phy_calib;

    wire [3:0] sample_bits;
    wire sample;

    wire busy;
    wire done;
    wire [2:0] ack;
    wire [3:0] response;
    wire [31:0] read_data;
    wire parity_error;
    wire protocol_error;

    fpga_swd_transfer_phy4x swd_transfer (
        .pclk(pclk),
        .reset(reset),
        .start(start),
        .request(request),
        .write_data(write_data),
        .turnaround(3'd2),
        .idle_cycles(8'd2),
        .data_phase(1'b1),
        .swdio_sample(sample),
        .phy_swclk_en(phy_swclk_en),
        .phy_swdio_drive(phy_swdio_drive),
        .phy_swdio_oe(phy_swdio_oe),
        .phy_sample_sel(phy_sample_sel),
        .phy_calib(phy_calib),
        .busy(busy),
        .done(done),
        .ack(ack),
        .response(response),
        .read_data(read_data),
        .parity_error(parity_error),
        .protocol_error(protocol_error)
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

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            start <= 1'b0;
            request <= 4'b0010;
            write_data <= 32'ha5a55a5a;
            gap_count <= 16'd0;
            transfer_count <= 8'd0;
            checksum <= 8'd0;
        end else begin
            start <= 1'b0;

            if (done) begin
                transfer_count <= transfer_count + 8'd1;
                checksum <= checksum ^ read_data[7:0] ^ read_data[15:8] ^
                            read_data[23:16] ^ read_data[31:24] ^
                            {busy, done, parity_error, protocol_error, response} ^
                            {5'd0, ack} ^ {4'd0, sample_bits};
                request <= transfer_count[0] ? 4'b0010 : 4'b0000;
                write_data <= {write_data[30:0],
                               write_data[31] ^ write_data[21] ^
                               write_data[1] ^ write_data[0]};
                gap_count <= 16'd16;
            end else if (!busy) begin
                if (gap_count != 16'd0) begin
                    gap_count <= gap_count - 16'd1;
                end else begin
                    start <= 1'b1;
                end
            end
        end
    end

    assign debug = checksum ^ transfer_count ^
                   {busy, done, parity_error, protocol_error, response} ^
                   {pll_lock, 3'd0, ack, sample};
endmodule

`timescale 1ns/1ps

module la_board_raw_bank128_dc #(
    parameter READ_MODE = 1'b0
) (
    input  wire         wr_clk,
    input  wire         rd_clk,
    input  wire         reset,
    input  wire         wr_en,
    input  wire [8:0]   wr_addr,
    input  wire [127:0] wr_data,
    input  wire [8:0]   rd_addr,
    output wire [127:0] rd_data
);
    wire [35:0] rd0;
    wire [35:0] rd1;
    wire [35:0] rd2;
    wire [35:0] rd3;

    la_board_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram0 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[31:0]}),
        .rd_addr(rd_addr),
        .rd_data(rd0)
    );

    la_board_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram1 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[63:32]}),
        .rd_addr(rd_addr),
        .rd_data(rd1)
    );

    la_board_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram2 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[95:64]}),
        .rd_addr(rd_addr),
        .rd_data(rd2)
    );

    la_board_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram3 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[127:96]}),
        .rd_addr(rd_addr),
        .rd_data(rd3)
    );

    assign rd_data = {rd3[31:0], rd2[31:0], rd1[31:0], rd0[31:0]};
endmodule

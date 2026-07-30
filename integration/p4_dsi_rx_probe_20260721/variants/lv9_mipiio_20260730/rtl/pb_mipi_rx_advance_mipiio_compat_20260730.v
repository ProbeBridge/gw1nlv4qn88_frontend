`timescale 1ns / 1ps

// Preserve the exact module ABI consumed by the validated GW1N-4 d5/22 top.
// The separate legacy HS inputs are intentionally unused: the new board uses
// shared MIPI IO pins, presented through LP_CLK/LP_DATA<n>.
module MIPI_RX_Advance_TLVDS_2Lane_Top (
    input  wire       reset_n,
    input  wire       HS_CLK_P,
    input  wire       HS_CLK_N,
    output wire       clk_byte_out,
    input  wire       HS_DATA1_P,
    input  wire       HS_DATA1_N,
    output wire [7:0] data_out1,
    input  wire       HS_DATA0_P,
    input  wire       HS_DATA0_N,
    output wire [7:0] data_out0,
    inout  wire [1:0] LP_CLK,
    output wire [1:0] lp_clk_out,
    input  wire [1:0] lp_clk_in,
    input  wire       lp_clk_dir,
    inout  wire [1:0] LP_DATA1,
    output wire [1:0] lp_data1_out,
    input  wire [1:0] lp_data1_in,
    input  wire       lp_data1_dir,
    inout  wire [1:0] LP_DATA0,
    output wire [1:0] lp_data0_out,
    input  wire [1:0] lp_data0_in,
    input  wire       lp_data0_dir,
    input  wire       clk_hs_en,
    input  wire       data_hs_en,
    input  wire       clk_term_en,
    input  wire       data_term_en,
    output wire [3:0] ready
);
    MIPI_RX_Advance_MIPIIO_2Lane_Top u_mipiio (
        .reset_n(reset_n),
        .MIPI_CLK_P(LP_CLK[1]),
        .MIPI_CLK_N(LP_CLK[0]),
        .lp_clk_out(lp_clk_out),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(lp_clk_dir),
        .clk_byte_out(clk_byte_out),
        .MIPI_LANE1_P(LP_DATA1[1]),
        .MIPI_LANE1_N(LP_DATA1[0]),
        .data_out1(data_out1),
        .lp_data1_out(lp_data1_out),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(lp_data1_dir),
        .MIPI_LANE0_P(LP_DATA0[1]),
        .MIPI_LANE0_N(LP_DATA0[0]),
        .data_out0(data_out0),
        .lp_data0_out(lp_data0_out),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(lp_data0_dir),
        .clk_hs_en(clk_hs_en),
        .data_hs_en(data_hs_en),
        .clk_term_en(clk_term_en),
        .data_term_en(data_term_en),
        .ready(ready)
    );

    wire unused_legacy_hs = HS_CLK_P ^ HS_CLK_N ^
                            HS_DATA1_P ^ HS_DATA1_N ^
                            HS_DATA0_P ^ HS_DATA0_N;
endmodule


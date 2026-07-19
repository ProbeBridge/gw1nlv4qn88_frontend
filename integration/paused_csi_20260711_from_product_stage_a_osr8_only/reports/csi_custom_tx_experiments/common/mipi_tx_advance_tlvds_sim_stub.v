`timescale 1ns / 1ps

// Simulation boundary for the encrypted serializer/IO wrapper. The shell TB
// checks the registered parallel commands at this module's inputs.
module MIPI_TX_Advance_TLVDS_Top (
    input wire reset_n,
    output wire HS_CLK_P,
    output wire HS_CLK_N,
    input wire [7:0] clk_data,
    input wire clk_bit,
    input wire clk_bit_90,
    input wire sclk,
    input wire clk_lock,
    output wire hs_ready,
    output wire HS_DATA1_P,
    output wire HS_DATA1_N,
    input wire [7:0] data_in1,
    output wire HS_DATA0_P,
    output wire HS_DATA0_N,
    input wire [7:0] data_in0,
    inout wire [1:0] LP_CLK,
    input wire [1:0] lp_clk_out,
    output wire [1:0] lp_clk_in,
    input wire lp_clk_dir,
    inout wire [1:0] LP_DATA1,
    input wire [1:0] lp_data1_out,
    output wire [1:0] lp_data1_in,
    input wire lp_data1_dir,
    inout wire [1:0] LP_DATA0,
    input wire [1:0] lp_data0_out,
    output wire [1:0] lp_data0_in,
    input wire lp_data0_dir,
    input wire hs_clk_en,
    input wire hs_data_en
);
    assign hs_ready = reset_n && clk_lock;
    assign HS_CLK_P = 1'b0;
    assign HS_CLK_N = 1'b0;
    assign HS_DATA1_P = 1'b0;
    assign HS_DATA1_N = 1'b0;
    assign HS_DATA0_P = 1'b0;
    assign HS_DATA0_N = 1'b0;
    assign LP_CLK = 2'bzz;
    assign LP_DATA1 = 2'bzz;
    assign LP_DATA0 = 2'bzz;
    assign lp_clk_in = 2'b00;
    assign lp_data1_in = 2'b00;
    assign lp_data0_in = 2'b00;
endmodule


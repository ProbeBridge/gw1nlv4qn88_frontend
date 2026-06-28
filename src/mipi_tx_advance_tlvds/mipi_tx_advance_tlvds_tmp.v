//Copyright (C)2014-2026 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: Template file for instantiation
//Tool Version: V1.9.12.03 (64-bit)
//IP Version: 2.1
//Part Number: GW1N-LV4QN88C6/I5
//Device: GW1N-4
//Created Time: Sun Jun 28 13:04:49 2026

//Change the instance name and port connections to the signal names
//--------Copy here to design--------

	MIPI_TX_Advance_TLVDS_Top your_instance_name(
		.reset_n(reset_n), //input reset_n
		.HS_CLK_P(HS_CLK_P), //output HS_CLK_P
		.HS_CLK_N(HS_CLK_N), //output HS_CLK_N
		.clk_data(clk_data), //input [7:0] clk_data
		.clk_bit(clk_bit), //input clk_bit
		.clk_bit_90(clk_bit_90), //input clk_bit_90
		.sclk(sclk), //input sclk
		.clk_lock(clk_lock), //input clk_lock
		.hs_ready(hs_ready), //output hs_ready
		.HS_DATA1_P(HS_DATA1_P), //output HS_DATA1_P
		.HS_DATA1_N(HS_DATA1_N), //output HS_DATA1_N
		.data_in1(data_in1), //input [7:0] data_in1
		.HS_DATA0_P(HS_DATA0_P), //output HS_DATA0_P
		.HS_DATA0_N(HS_DATA0_N), //output HS_DATA0_N
		.data_in0(data_in0), //input [7:0] data_in0
		.LP_CLK(LP_CLK), //inout [1:0] LP_CLK
		.lp_clk_out(lp_clk_out), //input [1:0] lp_clk_out
		.lp_clk_in(lp_clk_in), //output [1:0] lp_clk_in
		.lp_clk_dir(lp_clk_dir), //input lp_clk_dir
		.LP_DATA1(LP_DATA1), //inout [1:0] LP_DATA1
		.lp_data1_out(lp_data1_out), //input [1:0] lp_data1_out
		.lp_data1_in(lp_data1_in), //output [1:0] lp_data1_in
		.lp_data1_dir(lp_data1_dir), //input lp_data1_dir
		.LP_DATA0(LP_DATA0), //inout [1:0] LP_DATA0
		.lp_data0_out(lp_data0_out), //input [1:0] lp_data0_out
		.lp_data0_in(lp_data0_in), //output [1:0] lp_data0_in
		.lp_data0_dir(lp_data0_dir), //input lp_data0_dir
		.hs_clk_en(hs_clk_en), //input hs_clk_en
		.hs_data_en(hs_data_en) //input hs_data_en
	);

//--------Copy end-------------------

//Copyright (C)2014-2026 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: Template file for instantiation
//Tool Version: V1.9.12.03 (64-bit)
//IP Version: 1.1
//Part Number: GW1N-LV4QN88C6/I5
//Device: GW1N-4
//Created Time: Sun Jun 28 09:03:13 2026

//Change the instance name and port connections to the signal names
//--------Copy here to design--------

	MIPI_DSI_CSI2_TX_Top your_instance_name(
		.I_RSTN(I_RSTN), //input I_RSTN
		.I_BYTE_CLK(I_BYTE_CLK), //input I_BYTE_CLK
		.I_FV_START(I_FV_START), //input I_FV_START
		.I_FV_END(I_FV_END), //input I_FV_END
		.I_WC(I_WC), //input [15:0] I_WC
		.I_VC(I_VC), //input [1:0] I_VC
		.I_DT(I_DT), //input [5:0] I_DT
		.I_DATA_EN(I_DATA_EN), //input I_DATA_EN
		.I_DATA(I_DATA), //input [15:0] I_DATA
		.O_LP_CLK(O_LP_CLK), //output [1:0] O_LP_CLK
		.O_HS_CLK_EN(O_HS_CLK_EN), //output O_HS_CLK_EN
		.O_HS_CLK(O_HS_CLK), //output [7:0] O_HS_CLK
		.O_LP_DATA0(O_LP_DATA0), //output [1:0] O_LP_DATA0
		.O_HS_DATA_EN(O_HS_DATA_EN), //output O_HS_DATA_EN
		.O_HS_DATA0(O_HS_DATA0), //output [7:0] O_HS_DATA0
		.O_HS_DATA1(O_HS_DATA1) //output [7:0] O_HS_DATA1
	);

//--------Copy end-------------------

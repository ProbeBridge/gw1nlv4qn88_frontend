`timescale 1ns / 1ps

// 1:16 counterpart of the validated MIPI-IO compatibility wrapper. The
// legacy top still owns LP/HS control and register plumbing; only the recovered
// lane width changes.
module MIPI_RX_Advance_TLVDS_2Lane_1to16_Top (
    input  wire        reset_n,
    input  wire        HS_CLK_P,
    input  wire        HS_CLK_N,
    output wire        clk_byte_out,
    input  wire        HS_DATA1_P,
    input  wire        HS_DATA1_N,
    output wire [15:0] data_out1,
    input  wire        HS_DATA0_P,
    input  wire        HS_DATA0_N,
    output wire [15:0] data_out0,
    inout  wire [1:0]  LP_CLK,
    output wire [1:0]  lp_clk_out,
    input  wire [1:0]  lp_clk_in,
    input  wire        lp_clk_dir,
    inout  wire [1:0]  LP_DATA1,
    output wire [1:0]  lp_data1_out,
    input  wire [1:0]  lp_data1_in,
    input  wire        lp_data1_dir,
    inout  wire [1:0]  LP_DATA0,
    output wire [1:0]  lp_data0_out,
    input  wire [1:0]  lp_data0_in,
    input  wire        lp_data0_dir,
    input  wire        clk_hs_en,
    input  wire        data_hs_en,
    input  wire        clk_term_en,
    input  wire        data_term_en,
`ifdef PB_DSI_DYNAMIC_DELAY
    input  wire [1:0]  delay_sdtap,
    input  wire [1:0]  delay_setn,
    input  wire [1:0]  delay_value,
    output wire [1:0]  delay_flag,
`endif
    output wire [3:0]  ready
);
`ifdef PB_DSI_RAW_IDES_B8_ALIGN
    wire [15:0] mipi_raw_data0;
    wire [15:0] mipi_raw_data1;
    wire        raw_align_locked;
`endif

    MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top u_mipiio (
        .reset_n(reset_n),
        .MIPI_CLK_P(LP_CLK[1]),
        .MIPI_CLK_N(LP_CLK[0]),
        .lp_clk_out(lp_clk_out),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(lp_clk_dir),
        .clk_byte_out(clk_byte_out),
        .MIPI_LANE1_P(LP_DATA1[1]),
        .MIPI_LANE1_N(LP_DATA1[0]),
`ifdef PB_DSI_RAW_IDES_B8_ALIGN
        .data_out1(mipi_raw_data1),
`else
        .data_out1(data_out1),
`endif
        .lp_data1_out(lp_data1_out),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(lp_data1_dir),
        .MIPI_LANE0_P(LP_DATA0[1]),
        .MIPI_LANE0_N(LP_DATA0[0]),
`ifdef PB_DSI_RAW_IDES_B8_ALIGN
        .data_out0(mipi_raw_data0),
`else
        .data_out0(data_out0),
`endif
        .lp_data0_out(lp_data0_out),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(lp_data0_dir),
        .clk_hs_en(clk_hs_en),
        .data_hs_en(data_hs_en),
        .clk_term_en(clk_term_en),
        .data_term_en(data_term_en),
`ifdef PB_DSI_DYNAMIC_DELAY
        .delay_sdtap(delay_sdtap),
        .delay_setn(delay_setn),
        .delay_value(delay_value),
        .delay_flag(delay_flag),
`endif
        .ready(ready)
    );

`ifdef PB_DSI_RAW_IDES_B8_ALIGN
    pb_dsi_b8_aligner_2lane_1to16_20260730 u_raw_b8_aligner (
        .word_clk(clk_byte_out),
        .reset_n(reset_n),
        .enable(data_hs_en),
        .raw_data0(mipi_raw_data0),
        .raw_data1(mipi_raw_data1),
        .data_out0(data_out0),
        .data_out1(data_out1),
        .locked(raw_align_locked)
    );
`endif

    wire unused_legacy_hs = HS_CLK_P ^ HS_CLK_N ^
                            HS_DATA1_P ^ HS_DATA1_N ^
                            HS_DATA0_P ^ HS_DATA0_N
`ifdef PB_DSI_RAW_IDES_B8_ALIGN
                            ^ raw_align_locked
`endif
                            ;
endmodule

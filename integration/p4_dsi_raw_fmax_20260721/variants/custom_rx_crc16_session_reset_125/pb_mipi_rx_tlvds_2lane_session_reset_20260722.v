`timescale 1ns / 1ps

// d5/27 A/B front end. Session reset holds the dedicated clock/IDES chain
// inactive between DSI starts, and B8 enable releases synchronously to PCLK.
module pb_mipi_rx_tlvds_2lane_session_reset_20260722 #(
    parameter integer DATA0_DLY = 0,
    parameter integer DATA1_DLY = 0
) (
    input  wire       reset_n,
    input  wire [2:0] delay_sdtap,
    input  wire [2:0] delay_setn,
    input  wire [2:0] delay_value,
    output wire [2:0] delay_flag,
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
    wire hs_clk_input;
    wire hs_clk_delayed;
    wire hs_fclk;
    wire hs_data0_input;
    wire hs_data1_input;
    wire hs_data0_delayed;
    wire hs_data1_delayed;
    wire hs_clock_delay_flag;
    wire hs_data0_delay_flag;
    wire hs_data1_delay_flag;
    wire [7:0] raw_data0;
    wire [7:0] raw_data1;
    wire align_locked;

    TLVDS_IBUF u_hs_clk_ibuf (
        .O(hs_clk_input),
        .I(HS_CLK_P),
        .IB(HS_CLK_N)
    );

    IODELAY u_hs_clk_delay (
        .DO(hs_clk_delayed),
        .DF(hs_clock_delay_flag),
        .DI(hs_clk_input),
        .SDTAP(delay_sdtap[2]),
        .SETN(delay_setn[2]),
        .VALUE(delay_value[2])
    );
    defparam u_hs_clk_delay.C_STATIC_DLY = 0;

    // DHCEN CE is active high disable. Closing the gate while reset is held
    // prevents stop/start edges from advancing CLKDIV or either IDES8.
    wire hs_clock_gate_disable = !reset_n;
    DHCEN u_hs_clock_enable (
        .CLKOUT(hs_fclk),
        .CLKIN(hs_clk_delayed),
        .CE(hs_clock_gate_disable)
    );

    CLKDIV u_byte_clock_divider (
        .CLKOUT(clk_byte_out),
        .CALIB(1'b0),
        .HCLKIN(hs_fclk),
        .RESETN(reset_n)
    );
    defparam u_byte_clock_divider.GSREN = "false";
    defparam u_byte_clock_divider.DIV_MODE = "4";

    TLVDS_IBUF u_hs_data0_ibuf (
        .O(hs_data0_input),
        .I(HS_DATA0_P),
        .IB(HS_DATA0_N)
    );
    TLVDS_IBUF u_hs_data1_ibuf (
        .O(hs_data1_input),
        .I(HS_DATA1_P),
        .IB(HS_DATA1_N)
    );

    IODELAY u_hs_data0_delay (
        .DO(hs_data0_delayed),
        .DF(hs_data0_delay_flag),
        .DI(hs_data0_input),
        .SDTAP(delay_sdtap[0]),
        .SETN(delay_setn[0]),
        .VALUE(delay_value[0])
    );
    defparam u_hs_data0_delay.C_STATIC_DLY = DATA0_DLY;

    IODELAY u_hs_data1_delay (
        .DO(hs_data1_delayed),
        .DF(hs_data1_delay_flag),
        .DI(hs_data1_input),
        .SDTAP(delay_sdtap[1]),
        .SETN(delay_setn[1]),
        .VALUE(delay_value[1])
    );
    defparam u_hs_data1_delay.C_STATIC_DLY = DATA1_DLY;

    IDES8 u_hs_data0_ides8 (
        .Q0(raw_data0[0]),
        .Q1(raw_data0[1]),
        .Q2(raw_data0[2]),
        .Q3(raw_data0[3]),
        .Q4(raw_data0[4]),
        .Q5(raw_data0[5]),
        .Q6(raw_data0[6]),
        .Q7(raw_data0[7]),
        .D(hs_data0_delayed),
        .CALIB(1'b0),
        .PCLK(clk_byte_out),
        .FCLK(hs_fclk),
        .RESET(!reset_n)
    );
    defparam u_hs_data0_ides8.GSREN = "false";
    defparam u_hs_data0_ides8.LSREN = "true";

    IDES8 u_hs_data1_ides8 (
        .Q0(raw_data1[0]),
        .Q1(raw_data1[1]),
        .Q2(raw_data1[2]),
        .Q3(raw_data1[3]),
        .Q4(raw_data1[4]),
        .Q5(raw_data1[5]),
        .Q6(raw_data1[6]),
        .Q7(raw_data1[7]),
        .D(hs_data1_delayed),
        .CALIB(1'b0),
        .PCLK(clk_byte_out),
        .FCLK(hs_fclk),
        .RESET(!reset_n)
    );
    defparam u_hs_data1_ides8.GSREN = "false";
    defparam u_hs_data1_ides8.LSREN = "true";

    // Keep d5/27 as a single-variable session-reset experiment.  A byte-clock
    // synchronizer for this enable is deferred because its high-fanout clear
    // disturbed placement enough to break the 125 MHz diagnostic constraint.
    wire align_enable = data_hs_en;

    pb_dsi_b8_aligner_2lane_20260721 u_b8_aligner (
        .byte_clk(clk_byte_out),
        .reset_n(reset_n),
        .enable(align_enable),
        .raw_data0(raw_data0),
        .raw_data1(raw_data1),
        .data_out0(data_out0),
        .data_out1(data_out1),
        .locked(align_locked)
    );

    wire lp_clk_oen = !clk_term_en && !lp_clk_dir;
    wire lp_data0_oen = !data_term_en && !lp_data0_dir;
    wire lp_data1_oen = !data_term_en && !lp_data1_dir;
    wire [1:0] lp_clk_drive = {2{!clk_term_en}} & lp_clk_in;
    wire [1:0] lp_data0_drive = {2{!data_term_en}} & lp_data0_in;
    wire [1:0] lp_data1_drive = {2{!data_term_en}} & lp_data1_in;

    IOBUF u_lp_clk0 (
        .O(lp_clk_out[0]), .IO(LP_CLK[0]),
        .I(lp_clk_drive[0]), .OEN(lp_clk_oen)
    );
    IOBUF u_lp_clk1 (
        .O(lp_clk_out[1]), .IO(LP_CLK[1]),
        .I(lp_clk_drive[1]), .OEN(lp_clk_oen)
    );
    IOBUF u_lp_data0_0 (
        .O(lp_data0_out[0]), .IO(LP_DATA0[0]),
        .I(lp_data0_drive[0]), .OEN(lp_data0_oen)
    );
    IOBUF u_lp_data0_1 (
        .O(lp_data0_out[1]), .IO(LP_DATA0[1]),
        .I(lp_data0_drive[1]), .OEN(lp_data0_oen)
    );
    IOBUF u_lp_data1_0 (
        .O(lp_data1_out[0]), .IO(LP_DATA1[0]),
        .I(lp_data1_drive[0]), .OEN(lp_data1_oen)
    );
    IOBUF u_lp_data1_1 (
        .O(lp_data1_out[1]), .IO(LP_DATA1[1]),
        .I(lp_data1_drive[1]), .OEN(lp_data1_oen)
    );

    assign ready = {2'b00, align_locked, align_locked};
    assign delay_flag = {
        hs_clock_delay_flag, hs_data1_delay_flag, hs_data0_delay_flag
    };
    wire unused_controls = clk_hs_en;
endmodule

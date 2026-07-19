`timescale 1ns / 1ps

module gowin_rpll_50m_to_800m_90_20260719 #(
    parameter DEVICE = "GW1N-4B",
    parameter PSDA_SEL = "0100",
    parameter DYN_DA_EN = "false",
    parameter [3:0] PSDA_DYN = 4'b0100,
    parameter [3:0] DUTYDA_DYN = 4'b1100,
    parameter [3:0] FDLY_DYN = 4'b1111,
    parameter integer SIM_PHASE_PS = 625
) (
    input  wire clkin,
    output wire clk_bit,
    output wire clk_bit_90,
    output wire byteclk,
    output wire lock
);
`ifdef SIM
    reg clk_bit_r = 1'b0;
    reg clk_bit_90_r = 1'b0;
    reg byteclk_r = 1'b0;
    reg lock_r = 1'b0;

    assign clk_bit = clk_bit_r;
    assign clk_bit_90 = clk_bit_90_r;
    assign byteclk = byteclk_r;
    assign lock = lock_r;

    // OSER8 is DDR: an 800 Mbps lane uses 400 MHz FCLK and 100 MHz PCLK.
    always #1.25 clk_bit_r = ~clk_bit_r;
    initial begin
        #(SIM_PHASE_PS / 1000.0);
        forever #1.25 clk_bit_90_r = ~clk_bit_90_r;
    end
    always #5 byteclk_r = ~byteclk_r;

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;

    rPLL rpll_inst (
        .CLKOUT(clk_bit),
        .LOCK(lock),
        .CLKOUTP(clk_bit_90),
        .CLKOUTD(byteclk),
        .CLKOUTD3(clkoutd3_o),
        .RESET(gw_gnd),
        .RESET_P(gw_gnd),
        .CLKIN(clkin),
        .CLKFB(gw_gnd),
        .FBDSEL({6{gw_gnd}}),
        .IDSEL({6{gw_gnd}}),
        .ODSEL({6{gw_gnd}}),
        .PSDA(PSDA_DYN),
        .DUTYDA(DUTYDA_DYN),
        .FDLY(FDLY_DYN)
    );

    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "false";
    defparam rpll_inst.IDIV_SEL = 0;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = 7;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
    defparam rpll_inst.ODIV_SEL = 2;
    defparam rpll_inst.PSDA_SEL = PSDA_SEL;
    defparam rpll_inst.DYN_DA_EN = DYN_DA_EN;
    defparam rpll_inst.DUTYDA_SEL = "1000";
    defparam rpll_inst.CLKOUT_FT_DIR = 1'b1;
    defparam rpll_inst.CLKOUTP_FT_DIR = 1'b1;
    defparam rpll_inst.CLKOUT_DLY_STEP = 0;
    defparam rpll_inst.CLKOUTP_DLY_STEP = 0;
    defparam rpll_inst.CLKFB_SEL = "internal";
    defparam rpll_inst.CLKOUT_BYPASS = "false";
    defparam rpll_inst.CLKOUTP_BYPASS = "false";
    defparam rpll_inst.CLKOUTD_BYPASS = "false";
    defparam rpll_inst.DYN_SDIV_SEL = 4;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = DEVICE;
`endif
endmodule

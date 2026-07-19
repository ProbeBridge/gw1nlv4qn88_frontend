`timescale 1ns / 1ps

// Shared clock tree for 1 Gbps/lane CSI and the encoder datapath. CLKOUTD3 is
// fixed at one third of the 500 MHz PLL output; CLKDIV/2 produces 83.333 MHz
// without consuming the second rPLL needed by the sample clock.
module pb_csi_encoder_clock_1000m_20260719 (
    input  wire clkin_50m,
    input  wire fast_div_reset,
    output wire clk_bit_500m,
    output wire clk_bit_90_500m,
    output wire byteclk_125m,
    output wire fastclk_83m333,
    output wire lock
);
`ifdef SIM
    reg clk_bit_r = 1'b0;
    reg clk_bit_90_r = 1'b0;
    reg byteclk_r = 1'b0;
    reg fastclk_r = 1'b0;
    reg lock_r = 1'b0;

    assign clk_bit_500m = clk_bit_r;
    assign clk_bit_90_500m = clk_bit_90_r;
    assign byteclk_125m = byteclk_r;
    assign fastclk_83m333 = fastclk_r;
    assign lock = lock_r;

    always #1 clk_bit_r = ~clk_bit_r;
    initial begin
        #0.5;
        forever #1 clk_bit_90_r = ~clk_bit_90_r;
    end
    always #4 byteclk_r = ~byteclk_r;
    always #6 fastclk_r = ~fastclk_r;

    initial begin
        repeat (20) @(posedge clkin_50m);
        lock_r = 1'b1;
    end
`else
    wire clkoutd3_166m667;
    wire gw_gnd = 1'b0;
    reg fast_div_reset_meta = 1'b1;
    reg fast_div_reset_sync = 1'b1;
    reg [2:0] fast_div_release_q = 3'b000;

    rPLL rpll_inst (
        .CLKOUT(clk_bit_500m),
        .LOCK(lock),
        .CLKOUTP(clk_bit_90_500m),
        .CLKOUTD(byteclk_125m),
        .CLKOUTD3(clkoutd3_166m667),
        .RESET(gw_gnd),
        .RESET_P(gw_gnd),
        .CLKIN(clkin_50m),
        .CLKFB(gw_gnd),
        .FBDSEL({6{gw_gnd}}),
        .IDSEL({6{gw_gnd}}),
        .ODSEL({6{gw_gnd}}),
        .PSDA(4'b0100),
        .DUTYDA(4'b1100),
        .FDLY(4'b1111)
    );

    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "false";
    defparam rpll_inst.IDIV_SEL = 0;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = 9;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
    defparam rpll_inst.ODIV_SEL = 2;
    defparam rpll_inst.PSDA_SEL = "0100";
    defparam rpll_inst.DYN_DA_EN = "false";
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
    defparam rpll_inst.DEVICE = "GW1N-4B";

    // RESETN is asynchronous at the CLKDIV primitive. Synchronize the reset
    // request and release it only after three CLKOUTD3 edges so the primitive
    // never sees the 50 MHz lock qualifier directly on its recovery path.
    always @(posedge clkoutd3_166m667) begin
        fast_div_reset_meta <= fast_div_reset;
        fast_div_reset_sync <= fast_div_reset_meta;
        if (fast_div_reset_sync)
            fast_div_release_q <= 3'b000;
        else
            fast_div_release_q <= {fast_div_release_q[1:0], 1'b1};
    end

    CLKDIV u_fast_div (
        .CLKOUT(fastclk_83m333),
        .CALIB(gw_gnd),
        .HCLKIN(clkoutd3_166m667),
        .RESETN(fast_div_release_q[2])
    );
    defparam u_fast_div.DIV_MODE = "2";
`endif
endmodule

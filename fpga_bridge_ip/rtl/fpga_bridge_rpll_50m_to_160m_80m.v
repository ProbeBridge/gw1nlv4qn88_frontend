`timescale 1ns/1ps

module fpga_bridge_rpll_50m_to_160m_80m #(
    parameter DEVICE = "GW1N-4"
) (
    input  wire clkin,
    output wire clkout_160m,
    output wire clkout_80m,
    output wire lock
);
`ifdef SIM
    reg clk160_r = 1'b0;
    reg clk80_r = 1'b0;
    reg lock_r = 1'b0;

    assign clkout_160m = clk160_r;
    assign clkout_80m = clk80_r;
    assign lock = lock_r;

    always #3.125 clk160_r = ~clk160_r;
    always #6.25 clk80_r = ~clk80_r;

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire clkoutp_o;
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;

    rPLL rpll_inst (
        .CLKOUT(clkout_160m),
        .LOCK(lock),
        .CLKOUTP(clkoutp_o),
        .CLKOUTD(clkout_80m),
        .CLKOUTD3(clkoutd3_o),
        .RESET(gw_gnd),
        .RESET_P(gw_gnd),
        .CLKIN(clkin),
        .CLKFB(gw_gnd),
        .FBDSEL({6{gw_gnd}}),
        .IDSEL({6{gw_gnd}}),
        .ODSEL({6{gw_gnd}}),
        .PSDA({4{gw_gnd}}),
        .DUTYDA({4{gw_gnd}}),
        .FDLY({4{gw_vcc}})
    );

    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "false";
    defparam rpll_inst.IDIV_SEL = 4;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = 15;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
    defparam rpll_inst.ODIV_SEL = 4;
    defparam rpll_inst.PSDA_SEL = "0000";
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
    defparam rpll_inst.DYN_SDIV_SEL = 2;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = DEVICE;
`endif
endmodule

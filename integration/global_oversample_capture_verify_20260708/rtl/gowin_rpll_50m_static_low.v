`timescale 1ns/1ps

module gowin_rpll_50m_static_low #(
    parameter DEVICE = "GW1N-4B",
    parameter integer IDIV_SEL = 9,
    parameter integer FBDIV_SEL = 0,
    parameter integer ODIV_SEL = 128,
    parameter integer SDIV_SEL = 2
) (
    input  wire clkin,
    input  wire reset,
    output wire clkout,
    output wire clkoutd,
    output wire lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg clkoutd_r = 1'b0;
    reg lock_r = 1'b0;

    assign clkout = clkout_r;
    assign clkoutd = clkoutd_r;
    assign lock = lock_r;

    always #100 clkout_r = ~clkout_r;
    always #200 clkoutd_r = ~clkoutd_r;

    always @(posedge clkin or posedge reset) begin
        if (reset) begin
            lock_r <= 1'b0;
        end else begin
            lock_r <= 1'b1;
        end
    end
`else
    wire clkoutp_o;
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;

    rPLL rpll_inst (
        .CLKOUT(clkout),
        .LOCK(lock),
        .CLKOUTP(clkoutp_o),
        .CLKOUTD(clkoutd),
        .CLKOUTD3(clkoutd3_o),
        .RESET(reset),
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
    defparam rpll_inst.IDIV_SEL = IDIV_SEL;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = FBDIV_SEL;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
    defparam rpll_inst.ODIV_SEL = ODIV_SEL;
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
    defparam rpll_inst.DYN_SDIV_SEL = SDIV_SEL;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = DEVICE;
`endif
endmodule

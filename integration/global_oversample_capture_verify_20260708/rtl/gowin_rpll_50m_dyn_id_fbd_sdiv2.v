`timescale 1ns/1ps

module gowin_rpll_50m_dyn_id_fbd_sdiv2 #(
    parameter DEVICE = "GW1N-4B",
    parameter integer SDIV_SEL = 2
) (
    input  wire       clkin,
    input  wire       reset,
    input  wire [5:0] idsel,
    input  wire [5:0] fbdsel,
    input  wire [5:0] odsel,
    output wire       clkout,
    output wire       clkoutd,
    output wire       lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg clkoutd_r = 1'b0;
    reg lock_r = 1'b0;

    assign clkout = clkout_r;
    assign clkoutd = clkoutd_r;
    assign lock = lock_r;

    always #1 clkout_r = ~clkout_r;
    always #2 clkoutd_r = ~clkoutd_r;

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
        .FBDSEL(fbdsel),
        .IDSEL(idsel),
        .ODSEL(odsel),
        .PSDA({4{gw_gnd}}),
        .DUTYDA({4{gw_gnd}}),
        .FDLY({4{gw_vcc}})
    );

    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "true";
    defparam rpll_inst.IDIV_SEL = 0;
    defparam rpll_inst.DYN_FBDIV_SEL = "true";
    defparam rpll_inst.FBDIV_SEL = 15;
    defparam rpll_inst.DYN_ODIV_SEL = "true";
    defparam rpll_inst.ODIV_SEL = 2;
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

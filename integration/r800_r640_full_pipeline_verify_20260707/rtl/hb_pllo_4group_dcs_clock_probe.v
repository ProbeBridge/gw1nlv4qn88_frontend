`timescale 1ns/1ps

/*
 * Minimal LV4 clock-resource probe for four independently configured
 * 4-channel capture groups.
 *
 * Purpose:
 *   Verify whether the target can route:
 *     2x PLLO -> per-group DCS -> DHCEN -> IDES8 FCLK and CLKDIV/4 PCLK.
 *
 * This probe intentionally stops at a small per-PCLK digest. It does not
 * instantiate raw rings or encoders, so any PnR failure is attributable to
 * clocking/resource legality rather than downstream datapath pressure.
 */

module hb_dcs2_glitchless (
    input  wire clk_h,
    input  wire clk_m,
    input  wire sel_h,
    output wire clkout
);
`ifdef SIM
    assign clkout = sel_h ? clk_h : clk_m;
`else
    wire [3:0] clksel = sel_h ? 4'b0010 : 4'b0001;

    DCS dcs_inst (
        .CLK0(clk_m),
        .CLK1(clk_h),
        .CLK2(1'b0),
        .CLK3(1'b0),
        .CLKSEL(clksel),
        .SELFORCE(1'b0),
        .CLKOUT(clkout)
    );
    defparam dcs_inst.DCS_MODE = "RISING";
`endif
endmodule

module hb_dhcen_gate (
    input  wire clkin,
    input  wire clk_disable,
    output wire clkout
);
`ifdef SIM
    assign clkout = clk_disable ? 1'b0 : clkin;
`else
    DHCEN dhcen_inst (
        .CLKIN(clkin),
        .CE(clk_disable),
        .CLKOUT(clkout)
    );
`endif
endmodule

module hb_pllo_family_h_1000 (
    input  wire       clkin,
    input  wire       reset,
    output wire       clkout0,
    output wire       clkout1,
    output wire       clkout2,
    output wire       clkout3,
    output wire       lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg lock_r = 1'b0;
    assign clkout0 = clkout_r;
    assign clkout1 = clkout_r;
    assign clkout2 = clkout_r;
    assign clkout3 = clkout_r;
    assign lock = lock_r;

    always #1 clkout_r = ~clkout_r; // 500 MHz FCLK

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire [5:0] idsel = 6'd0;
    wire [5:0] fbdsel = 6'd0;
    wire [6:0] odsel2 = 7'd126; // dynamic encoding: actual ODIV=2
    wire [3:0] duty_a = 4'd8;
    wire [3:0] duty_b = 4'd8;
    wire [4:0] icpsel = 5'd0;
    wire [2:0] lpfres = 3'd0;
    wire [1:0] pssel = 2'd0;

    PLLO pllo_inst (
        .LOCK(lock),
        .CLKOUTA(clkout0),
        .CLKOUTB(clkout1),
        .CLKOUTC(clkout2),
        .CLKOUTD(clkout3),
        .CLKIN(clkin),
        .CLKFB(1'b0),
        .RESET(reset),
        .RESET_P(1'b0),
        .RESET_I(reset),
        .RESET_S(reset),
        .FBDSEL(fbdsel),
        .IDSEL(idsel),
        .ODSELA(odsel2),
        .ODSELB(odsel2),
        .ODSELC(odsel2),
        .ODSELD(odsel2),
        .DTA(duty_a),
        .DTB(duty_b),
        .ICPSEL(icpsel),
        .LPFRES(lpfres),
        .PSSEL(pssel),
        .PSDIR(1'b0),
        .PSPULSE(1'b0),
        .ENCLKA(1'b1),
        .ENCLKB(1'b1),
        .ENCLKC(1'b1),
        .ENCLKD(1'b1)
    );

    defparam pllo_inst.FCLKIN = "50";
    defparam pllo_inst.DYN_IDIV_SEL = "FALSE";
    defparam pllo_inst.IDIV_SEL = 0;
    defparam pllo_inst.DYN_FBDIV_SEL = "FALSE";
    defparam pllo_inst.FBDIV_SEL = 19; // 50 MHz * 20 = 1000 MHz VCO target
    defparam pllo_inst.DYN_ODIVA_SEL = "FALSE";
    defparam pllo_inst.ODIVA_SEL = 2;
    defparam pllo_inst.DYN_ODIVB_SEL = "FALSE";
    defparam pllo_inst.ODIVB_SEL = 2;
    defparam pllo_inst.DYN_ODIVC_SEL = "FALSE";
    defparam pllo_inst.ODIVC_SEL = 2;
    defparam pllo_inst.DYN_ODIVD_SEL = "FALSE";
    defparam pllo_inst.ODIVD_SEL = 2;
    defparam pllo_inst.CLKOUTA_EN = "TRUE";
    defparam pllo_inst.CLKOUTB_EN = "TRUE";
    defparam pllo_inst.CLKOUTC_EN = "TRUE";
    defparam pllo_inst.CLKOUTD_EN = "TRUE";
    defparam pllo_inst.DYN_DTA_SEL = "FALSE";
    defparam pllo_inst.DYN_DTB_SEL = "FALSE";
    defparam pllo_inst.CLKOUTA_DT_DIR = 1'b1;
    defparam pllo_inst.CLKOUTB_DT_DIR = 1'b1;
    defparam pllo_inst.CLKOUTA_DT_STEP = 0;
    defparam pllo_inst.CLKOUTB_DT_STEP = 0;
    defparam pllo_inst.CLKA_IN_SEL = 2'b00;
    defparam pllo_inst.CLKA_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKB_IN_SEL = 2'b00;
    defparam pllo_inst.CLKB_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKC_IN_SEL = 2'b00;
    defparam pllo_inst.CLKC_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKD_IN_SEL = 2'b00;
    defparam pllo_inst.CLKD_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKFB_SEL = "INTERNAL";
    defparam pllo_inst.DYN_DPA_EN = "FALSE";
    defparam pllo_inst.DYN_PSB_SEL = "FALSE";
    defparam pllo_inst.DYN_PSC_SEL = "FALSE";
    defparam pllo_inst.DYN_PSD_SEL = "FALSE";
    defparam pllo_inst.PSB_COARSE = 1;
    defparam pllo_inst.PSB_FINE = 0;
    defparam pllo_inst.PSC_COARSE = 1;
    defparam pllo_inst.PSC_FINE = 0;
    defparam pllo_inst.PSD_COARSE = 1;
    defparam pllo_inst.PSD_FINE = 0;
`endif
endmodule

module hb_pllo_family_m_800 (
    input  wire       clkin,
    input  wire       reset,
    input  wire [6:0] odsela,
    input  wire [6:0] odselb,
    input  wire [6:0] odselc,
    input  wire [6:0] odseld,
    output wire       clkout0,
    output wire       clkout1,
    output wire       clkout2,
    output wire       clkout3,
    output wire       lock
);
`ifdef SIM
    reg clk400 = 1'b0;
    reg clk200 = 1'b0;
    reg clk80 = 1'b0;
    reg clk40 = 1'b0;
    reg lock_r = 1'b0;
    assign clkout0 = clk400;
    assign clkout1 = clk200;
    assign clkout2 = clk80;
    assign clkout3 = clk40;
    assign lock = lock_r;

    always #1.25  clk400 = ~clk400;
    always #2.5   clk200 = ~clk200;
    always #6.25  clk80 = ~clk80;
    always #12.5  clk40 = ~clk40;

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire [5:0] idsel = 6'd0;
    wire [5:0] fbdsel = 6'd0;
    wire [3:0] duty_a = 4'd8;
    wire [3:0] duty_b = 4'd8;
    wire [4:0] icpsel = 5'd0;
    wire [2:0] lpfres = 3'd0;
    wire [1:0] pssel = 2'd0;

    PLLO pllo_inst (
        .LOCK(lock),
        .CLKOUTA(clkout0),
        .CLKOUTB(clkout1),
        .CLKOUTC(clkout2),
        .CLKOUTD(clkout3),
        .CLKIN(clkin),
        .CLKFB(1'b0),
        .RESET(reset),
        .RESET_P(1'b0),
        .RESET_I(reset),
        .RESET_S(reset),
        .FBDSEL(fbdsel),
        .IDSEL(idsel),
        .ODSELA(odsela),
        .ODSELB(odselb),
        .ODSELC(odselc),
        .ODSELD(odseld),
        .DTA(duty_a),
        .DTB(duty_b),
        .ICPSEL(icpsel),
        .LPFRES(lpfres),
        .PSSEL(pssel),
        .PSDIR(1'b0),
        .PSPULSE(1'b0),
        .ENCLKA(1'b1),
        .ENCLKB(1'b1),
        .ENCLKC(1'b1),
        .ENCLKD(1'b1)
    );

    defparam pllo_inst.FCLKIN = "50";
    defparam pllo_inst.DYN_IDIV_SEL = "FALSE";
    defparam pllo_inst.IDIV_SEL = 0;
    defparam pllo_inst.DYN_FBDIV_SEL = "FALSE";
    defparam pllo_inst.FBDIV_SEL = 15; // 50 MHz * 16 = 800 MHz VCO target
    defparam pllo_inst.DYN_ODIVA_SEL = "TRUE";
    defparam pllo_inst.ODIVA_SEL = 2;
    defparam pllo_inst.DYN_ODIVB_SEL = "TRUE";
    defparam pllo_inst.ODIVB_SEL = 4;
    defparam pllo_inst.DYN_ODIVC_SEL = "TRUE";
    defparam pllo_inst.ODIVC_SEL = 10;
    defparam pllo_inst.DYN_ODIVD_SEL = "TRUE";
    defparam pllo_inst.ODIVD_SEL = 20;
    defparam pllo_inst.CLKOUTA_EN = "TRUE";
    defparam pllo_inst.CLKOUTB_EN = "TRUE";
    defparam pllo_inst.CLKOUTC_EN = "TRUE";
    defparam pllo_inst.CLKOUTD_EN = "TRUE";
    defparam pllo_inst.DYN_DTA_SEL = "FALSE";
    defparam pllo_inst.DYN_DTB_SEL = "FALSE";
    defparam pllo_inst.CLKOUTA_DT_DIR = 1'b1;
    defparam pllo_inst.CLKOUTB_DT_DIR = 1'b1;
    defparam pllo_inst.CLKOUTA_DT_STEP = 0;
    defparam pllo_inst.CLKOUTB_DT_STEP = 0;
    defparam pllo_inst.CLKA_IN_SEL = 2'b00;
    defparam pllo_inst.CLKA_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKB_IN_SEL = 2'b00;
    defparam pllo_inst.CLKB_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKC_IN_SEL = 2'b00;
    defparam pllo_inst.CLKC_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKD_IN_SEL = 2'b00;
    defparam pllo_inst.CLKD_OUT_SEL = 1'b0;
    defparam pllo_inst.CLKFB_SEL = "INTERNAL";
    defparam pllo_inst.DYN_DPA_EN = "FALSE";
    defparam pllo_inst.DYN_PSB_SEL = "FALSE";
    defparam pllo_inst.DYN_PSC_SEL = "FALSE";
    defparam pllo_inst.DYN_PSD_SEL = "FALSE";
    defparam pllo_inst.PSB_COARSE = 1;
    defparam pllo_inst.PSB_FINE = 0;
    defparam pllo_inst.PSC_COARSE = 1;
    defparam pllo_inst.PSC_FINE = 0;
    defparam pllo_inst.PSD_COARSE = 1;
    defparam pllo_inst.PSD_FINE = 0;
`endif
endmodule

module hb_pllo_dcs_group_stub #(
    parameter [1:0] GROUP_ID = 2'd0
) (
    input  wire       fclk_h,
    input  wire       fclk_m,
    input  wire       sel_h,
    input  wire       disable_clk,
    input  wire       reset,
    input  wire [3:0] la_din_p,
    output wire       group_fclk,
    output wire       group_pclk,
    output reg  [7:0] digest
);
    wire fclk_muxed;
    wire [31:0] ides_bytes;

    hb_dcs2_glitchless dcs_sel (
        .clk_h(fclk_h),
        .clk_m(fclk_m),
        .sel_h(sel_h),
        .clkout(fclk_muxed)
    );

    hb_dhcen_gate dhcen_fclk (
        .clkin(fclk_muxed),
        .clk_disable(disable_clk),
        .clkout(group_fclk)
    );

    gowin_clkdiv4_local pclk_div4 (
        .hclkin(group_fclk),
        .reset(reset | disable_clk),
        .clkout(group_pclk)
    );

`ifdef SIM
    reg [31:0] sim_lfsr;
    initial begin
        sim_lfsr = {8'hca, 6'd0, GROUP_ID, 16'h1021};
        digest = {6'd0, GROUP_ID};
    end

    always @(posedge group_pclk or posedge reset) begin
        if (reset) begin
            sim_lfsr <= {8'hca, 6'd0, GROUP_ID, 16'h1021};
        end else if (!disable_clk) begin
            sim_lfsr <= {sim_lfsr[30:0],
                         sim_lfsr[31] ^ sim_lfsr[22] ^
                         sim_lfsr[2] ^ sim_lfsr[0]};
        end
    end
    assign ides_bytes = sim_lfsr ^ {4{6'd0, GROUP_ID}};
`else
    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_ides_lane
            Gowin_DDR ides8_1bit (
                .din(la_din_p[lane +: 1]),
                .fclk(group_fclk),
                .pclk(group_pclk),
                .reset(reset | disable_clk),
                .calib(1'b0),
                .q(ides_bytes[lane*8 +: 8])
            );
        end
    endgenerate
`endif

    always @(posedge group_pclk or posedge reset) begin
        if (reset) begin
            digest <= {6'd0, GROUP_ID};
        end else if (!disable_clk) begin
            digest <= digest ^ ides_bytes[7:0] ^ ides_bytes[15:8] ^
                      ides_bytes[23:16] ^ ides_bytes[31:24] ^
                      {4'h5, GROUP_ID, sel_h, disable_clk};
        end
    end
endmodule

module hb_pllo_4group_dcs_clock_probe_top #(
    parameter [19:0] CFG_SWITCH_COUNT = 20'h3ffff,
    parameter [19:0] CFG_RELEASE_COUNT = 20'h4003f
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    localparam [6:0] ODSEL_DIV2  = 7'd126;
    localparam [6:0] ODSEL_DIV4  = 7'd124;
    localparam [6:0] ODSEL_DIV10 = 7'd118;
    localparam [6:0] ODSEL_DIV20 = 7'd108;

    wire reset = ~reset_n;

    wire h0;
    wire h1;
    wire h2;
    wire h3;
    wire m0;
    wire m1;
    wire m2;
    wire m3;
    wire lock_h;
    wire lock_m;

    reg [19:0] cfg_counter;
    reg [1:0]  cfg_phase;
    reg [3:0]  sel_h_q;
    reg [3:0]  disable_q;
    reg [6:0]  odsela_q;
    reg [6:0]  odselb_q;
    reg [6:0]  odselc_q;
    reg [6:0]  odseld_q;

    hb_pllo_family_h_1000 pllo_h (
        .clkin(osc_50m),
        .reset(reset),
        .clkout0(h0),
        .clkout1(h1),
        .clkout2(h2),
        .clkout3(h3),
        .lock(lock_h)
    );

    hb_pllo_family_m_800 pllo_m (
        .clkin(osc_50m),
        .reset(reset),
        .odsela(odsela_q),
        .odselb(odselb_q),
        .odselc(odselc_q),
        .odseld(odseld_q),
        .clkout0(m0),
        .clkout1(m1),
        .clkout2(m2),
        .clkout3(m3),
        .lock(lock_m)
    );

    wire clocks_ready = lock_h & lock_m;
    wire group_reset = reset | ~clocks_ready | (|disable_q);

    always @(posedge osc_50m or posedge reset) begin
        if (reset) begin
            cfg_counter <= 20'd0;
            cfg_phase <= 2'd0;
            sel_h_q <= 4'b0000;
            disable_q <= 4'hf;
            odsela_q <= ODSEL_DIV2;
            odselb_q <= ODSEL_DIV4;
            odselc_q <= ODSEL_DIV10;
            odseld_q <= ODSEL_DIV20;
        end else begin
            cfg_counter <= cfg_counter + 20'd1;
            if (cfg_counter == CFG_SWITCH_COUNT) begin
                cfg_phase <= cfg_phase + 2'd1;
                disable_q <= 4'hf;
                case (cfg_phase)
                    2'd0: begin
                        sel_h_q <= 4'b0011; // groups 0/1 use H, 2/3 use M
                        odsela_q <= ODSEL_DIV2;
                        odselb_q <= ODSEL_DIV4;
                        odselc_q <= ODSEL_DIV10;
                        odseld_q <= ODSEL_DIV20;
                    end
                    2'd1: begin
                        sel_h_q <= 4'b0101;
                        odsela_q <= ODSEL_DIV4;
                        odselb_q <= ODSEL_DIV2;
                        odselc_q <= ODSEL_DIV20;
                        odseld_q <= ODSEL_DIV10;
                    end
                    2'd2: begin
                        sel_h_q <= 4'b1000;
                        odsela_q <= ODSEL_DIV10;
                        odselb_q <= ODSEL_DIV20;
                        odselc_q <= ODSEL_DIV2;
                        odseld_q <= ODSEL_DIV4;
                    end
                    default: begin
                        sel_h_q <= 4'b0000;
                        odsela_q <= ODSEL_DIV2;
                        odselb_q <= ODSEL_DIV2;
                        odselc_q <= ODSEL_DIV4;
                        odseld_q <= ODSEL_DIV20;
                    end
                endcase
            end else if (cfg_counter == CFG_RELEASE_COUNT) begin
                disable_q <= 4'h0;
            end
        end
    end

    wire fclk0;
    wire fclk1;
    wire fclk2;
    wire fclk3;
    wire pclk0;
    wire pclk1;
    wire pclk2;
    wire pclk3;
    wire [7:0] digest0;
    wire [7:0] digest1;
    wire [7:0] digest2;
    wire [7:0] digest3;

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd0)) group0 (
        .fclk_h(h0),
        .fclk_m(m0),
        .sel_h(sel_h_q[0]),
        .disable_clk(disable_q[0]),
        .reset(group_reset),
        .la_din_p(la_din_p[3:0]),
        .group_fclk(fclk0),
        .group_pclk(pclk0),
        .digest(digest0)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd1)) group1 (
        .fclk_h(h1),
        .fclk_m(m1),
        .sel_h(sel_h_q[1]),
        .disable_clk(disable_q[1]),
        .reset(group_reset),
        .la_din_p(la_din_p[7:4]),
        .group_fclk(fclk1),
        .group_pclk(pclk1),
        .digest(digest1)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd2)) group2 (
        .fclk_h(h2),
        .fclk_m(m2),
        .sel_h(sel_h_q[2]),
        .disable_clk(disable_q[2]),
        .reset(group_reset),
        .la_din_p(la_din_p[11:8]),
        .group_fclk(fclk2),
        .group_pclk(pclk2),
        .digest(digest2)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd3)) group3 (
        .fclk_h(h3),
        .fclk_m(m3),
        .sel_h(sel_h_q[3]),
        .disable_clk(disable_q[3]),
        .reset(group_reset),
        .la_din_p(la_din_p[15:12]),
        .group_fclk(fclk3),
        .group_pclk(pclk3),
        .digest(digest3)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_m;
    assign status[2] = clocks_ready;
    assign status[3] = ^sel_h_q;
    assign status[4] = ^disable_q;
    assign status[5] = ^(digest0 ^ digest1);
    assign status[6] = ^(digest2 ^ digest3);
    assign status[7] = ^{digest0, digest1, digest2, digest3, cfg_phase};
endmodule

module hb_rpll_50m_to_400m (
    input  wire clkin,
    output wire clkout,
    output wire lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg lock_r = 1'b0;
    assign clkout = clkout_r;
    assign lock = lock_r;

    always #1.25 clkout_r = ~clkout_r; // 400 MHz FCLK

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire clkoutp_o;
    wire clkoutd_o;
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;

    rPLL rpll_inst (
        .CLKOUT(clkout),
        .LOCK(lock),
        .CLKOUTP(clkoutp_o),
        .CLKOUTD(clkoutd_o),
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
    defparam rpll_inst.IDIV_SEL = 0;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = 7;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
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
    defparam rpll_inst.DYN_SDIV_SEL = 8;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = "GW1N-4B";
`endif
endmodule

module hb_rpll2_4group_dcs_clock_probe_top #(
    parameter [19:0] CFG_SWITCH_COUNT = 20'h3ffff,
    parameter [19:0] CFG_RELEASE_COUNT = 20'h4003f
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_h_500;
    wire fclk_m_400;
    wire pll_h_clkoutd_unused;
    wire lock_h;
    wire lock_m;

    reg [19:0] cfg_counter;
    reg [1:0]  cfg_phase;
    reg [3:0]  sel_h_q;
    reg [3:0]  disable_q;

    gowin_rpll_50m_to_500m rpll_h (
        .clkin(osc_50m),
        .clkout(fclk_h_500),
        .clkoutd(pll_h_clkoutd_unused),
        .lock(lock_h)
    );

    hb_rpll_50m_to_400m rpll_m (
        .clkin(osc_50m),
        .clkout(fclk_m_400),
        .lock(lock_m)
    );

    wire clocks_ready = lock_h & lock_m;
    wire group_reset = reset | ~clocks_ready | (|disable_q);

    always @(posedge osc_50m or posedge reset) begin
        if (reset) begin
            cfg_counter <= 20'd0;
            cfg_phase <= 2'd0;
            sel_h_q <= 4'b0000;
            disable_q <= 4'hf;
        end else begin
            cfg_counter <= cfg_counter + 20'd1;
            if (cfg_counter == CFG_SWITCH_COUNT) begin
                cfg_phase <= cfg_phase + 2'd1;
                disable_q <= 4'hf;
                case (cfg_phase)
                    2'd0: sel_h_q <= 4'b0011;
                    2'd1: sel_h_q <= 4'b0101;
                    2'd2: sel_h_q <= 4'b1000;
                    default: sel_h_q <= 4'b0000;
                endcase
            end else if (cfg_counter == CFG_RELEASE_COUNT) begin
                disable_q <= 4'h0;
            end
        end
    end

    wire fclk0;
    wire fclk1;
    wire fclk2;
    wire fclk3;
    wire pclk0;
    wire pclk1;
    wire pclk2;
    wire pclk3;
    wire [7:0] digest0;
    wire [7:0] digest1;
    wire [7:0] digest2;
    wire [7:0] digest3;

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd0)) group0 (
        .fclk_h(fclk_h_500),
        .fclk_m(fclk_m_400),
        .sel_h(sel_h_q[0]),
        .disable_clk(disable_q[0]),
        .reset(group_reset),
        .la_din_p(la_din_p[3:0]),
        .group_fclk(fclk0),
        .group_pclk(pclk0),
        .digest(digest0)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd1)) group1 (
        .fclk_h(fclk_h_500),
        .fclk_m(fclk_m_400),
        .sel_h(sel_h_q[1]),
        .disable_clk(disable_q[1]),
        .reset(group_reset),
        .la_din_p(la_din_p[7:4]),
        .group_fclk(fclk1),
        .group_pclk(pclk1),
        .digest(digest1)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd2)) group2 (
        .fclk_h(fclk_h_500),
        .fclk_m(fclk_m_400),
        .sel_h(sel_h_q[2]),
        .disable_clk(disable_q[2]),
        .reset(group_reset),
        .la_din_p(la_din_p[11:8]),
        .group_fclk(fclk2),
        .group_pclk(pclk2),
        .digest(digest2)
    );

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd3)) group3 (
        .fclk_h(fclk_h_500),
        .fclk_m(fclk_m_400),
        .sel_h(sel_h_q[3]),
        .disable_clk(disable_q[3]),
        .reset(group_reset),
        .la_din_p(la_din_p[15:12]),
        .group_fclk(fclk3),
        .group_pclk(pclk3),
        .digest(digest3)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_m;
    assign status[2] = clocks_ready;
    assign status[3] = ^sel_h_q;
    assign status[4] = ^disable_q;
    assign status[5] = ^(digest0 ^ digest1);
    assign status[6] = ^(digest2 ^ digest3);
    assign status[7] = ^{digest0, digest1, digest2, digest3, cfg_phase};
endmodule

module hb_rpll2_1group_dcs_clock_probe_top #(
    parameter [19:0] CFG_SWITCH_COUNT = 20'h3ffff,
    parameter [19:0] CFG_RELEASE_COUNT = 20'h4003f
) (
    input  wire       osc_50m,
    input  wire       reset_n,
    input  wire [3:0] la_din_p,
    output wire [7:0] status
);
    wire reset = ~reset_n;

    wire fclk_h_500;
    wire fclk_m_400;
    wire pll_h_clkoutd_unused;
    wire lock_h;
    wire lock_m;

    reg [19:0] cfg_counter;
    reg        sel_h_q;
    reg        disable_q;

    gowin_rpll_50m_to_500m rpll_h (
        .clkin(osc_50m),
        .clkout(fclk_h_500),
        .clkoutd(pll_h_clkoutd_unused),
        .lock(lock_h)
    );

    hb_rpll_50m_to_400m rpll_m (
        .clkin(osc_50m),
        .clkout(fclk_m_400),
        .lock(lock_m)
    );

    wire clocks_ready = lock_h & lock_m;
    wire group_reset = reset | ~clocks_ready | disable_q;

    always @(posedge osc_50m or posedge reset) begin
        if (reset) begin
            cfg_counter <= 20'd0;
            sel_h_q <= 1'b0;
            disable_q <= 1'b1;
        end else begin
            cfg_counter <= cfg_counter + 20'd1;
            if (cfg_counter == CFG_SWITCH_COUNT) begin
                disable_q <= 1'b1;
                sel_h_q <= ~sel_h_q;
            end else if (cfg_counter == CFG_RELEASE_COUNT) begin
                disable_q <= 1'b0;
            end
        end
    end

    wire fclk0;
    wire pclk0;
    wire [7:0] digest0;

    hb_pllo_dcs_group_stub #(.GROUP_ID(2'd0)) group0 (
        .fclk_h(fclk_h_500),
        .fclk_m(fclk_m_400),
        .sel_h(sel_h_q),
        .disable_clk(disable_q),
        .reset(group_reset),
        .la_din_p(la_din_p),
        .group_fclk(fclk0),
        .group_pclk(pclk0),
        .digest(digest0)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_m;
    assign status[2] = clocks_ready;
    assign status[3] = sel_h_q;
    assign status[4] = disable_q;
    assign status[5] = ^digest0[3:0];
    assign status[6] = ^digest0[7:4];
    assign status[7] = ^{digest0, sel_h_q, disable_q};
endmodule

module hb_rpll_50m_to_320m (
    input  wire clkin,
    output wire clkout,
    output wire lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg lock_r = 1'b0;
    assign clkout = clkout_r;
    assign lock = lock_r;

    always #1.5625 clkout_r = ~clkout_r; // 320 MHz FCLK

    initial begin
        repeat (20) @(posedge clkin);
        lock_r = 1'b1;
    end
`else
    wire clkoutp_o;
    wire clkoutd_o;
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;

    rPLL rpll_inst (
        .CLKOUT(clkout),
        .LOCK(lock),
        .CLKOUTP(clkoutp_o),
        .CLKOUTD(clkoutd_o),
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

    // 50 MHz / 5 * 32 = 320 MHz CLKOUT, with ODIV=2 keeping VCO at 640 MHz.
    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "false";
    defparam rpll_inst.IDIV_SEL = 4;
    defparam rpll_inst.DYN_FBDIV_SEL = "false";
    defparam rpll_inst.FBDIV_SEL = 31;
    defparam rpll_inst.DYN_ODIV_SEL = "false";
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
    defparam rpll_inst.DYN_SDIV_SEL = 8;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = "GW1N-4B";
`endif
endmodule

module hb_tlvds_ides8_1bit (
    input  wire din_p,
    input  wire ref_n,
    input  wire fclk,
    input  wire pclk,
    input  wire reset,
    output wire [7:0] q
);
`ifdef SIM
    reg [7:0] q_r = 8'h00;
    assign q = q_r;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            q_r <= 8'h00;
        end else begin
            q_r <= {q_r[6:0], din_p & ~ref_n};
        end
    end
`else
    wire tlvds_d;

    TLVDS_IBUF tlvds_in (
        .O(tlvds_d),
        .I(din_p),
        .IB(ref_n)
    );

    IDES8 ides8_inst (
        .Q0(q[0]),
        .Q1(q[1]),
        .Q2(q[2]),
        .Q3(q[3]),
        .Q4(q[4]),
        .Q5(q[5]),
        .Q6(q[6]),
        .Q7(q[7]),
        .D(tlvds_d),
        .CALIB(1'b0),
        .PCLK(pclk),
        .FCLK(fclk),
        .RESET(reset)
    );
`endif
endmodule

module hb_dcs_ides_digest_cluster #(
    parameter integer LANES = 4,
    parameter [1:0] GROUP_ID = 2'd0
) (
    input  wire             fclk_h,
    input  wire             fclk_l,
    input  wire             sel_h,
    input  wire             disable_clk,
    input  wire             reset,
    input  wire [LANES-1:0] la_din_p,
    input  wire [LANES-1:0] la_ref_n,
    output wire             cluster_fclk,
    output wire             cluster_pclk,
    output reg  [7:0]       digest
);
    wire fclk_muxed;
    wire [LANES*8-1:0] ides_bytes;

    hb_dcs2_glitchless dcs_sel (
        .clk_h(fclk_h),
        .clk_m(fclk_l),
        .sel_h(sel_h),
        .clkout(fclk_muxed)
    );

    hb_dhcen_gate dhcen_fclk (
        .clkin(fclk_muxed),
        .clk_disable(disable_clk),
        .clkout(cluster_fclk)
    );

    gowin_clkdiv4_local pclk_div4 (
        .hclkin(cluster_fclk),
        .reset(reset | disable_clk),
        .clkout(cluster_pclk)
    );

`ifdef SIM
    reg [LANES*8-1:0] sim_lfsr;
    integer sim_i;

    initial begin
        sim_lfsr = {LANES{8'h5a}} ^ {{(LANES*8-8){1'b0}}, 4'hc, GROUP_ID, 2'b01};
        digest = {6'd0, GROUP_ID};
    end

    always @(posedge cluster_pclk or posedge reset) begin
        if (reset) begin
            sim_lfsr <= {LANES{8'ha5}} ^ {{(LANES*8-8){1'b0}}, 4'h3, GROUP_ID, 2'b10};
        end else if (!disable_clk) begin
            for (sim_i = 0; sim_i < LANES; sim_i = sim_i + 1) begin
                sim_lfsr[sim_i*8 +: 8] <= sim_lfsr[sim_i*8 +: 8] +
                                           {4'd0, GROUP_ID, sel_h, disable_clk};
            end
        end
    end

    assign ides_bytes = sim_lfsr;
`else
    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane + 1) begin : gen_ides_lane
            hb_tlvds_ides8_1bit ides8_1bit (
                .din_p(la_din_p[lane]),
                .ref_n(la_ref_n[lane]),
                .fclk(cluster_fclk),
                .pclk(cluster_pclk),
                .reset(reset | disable_clk),
                .q(ides_bytes[lane*8 +: 8])
            );
        end
    endgenerate
`endif

    function [7:0] fold_ides_bytes;
        input [LANES*8-1:0] data;
        integer idx;
        begin
            fold_ides_bytes = 8'h00;
            for (idx = 0; idx < LANES; idx = idx + 1) begin
                fold_ides_bytes = fold_ides_bytes ^ data[idx*8 +: 8];
            end
        end
    endfunction

    always @(posedge cluster_pclk or posedge reset) begin
        if (reset) begin
            digest <= {6'd0, GROUP_ID};
        end else if (!disable_clk) begin
            digest <= digest ^ fold_ides_bytes(ides_bytes) ^
                      {3'h5, GROUP_ID, sel_h, disable_clk, 1'b1};
        end
    end
endmodule

module hb_dcs_ides_margin_cluster #(
    parameter integer LANES = 4,
    parameter [1:0] GROUP_ID = 2'd0,
    parameter SEL_HIGH = 1'b1
) (
    input  wire             fclk_h,
    input  wire             fclk_l,
    input  wire             disable_clk,
    input  wire             reset,
    input  wire [LANES-1:0] la_din_p,
    input  wire [LANES-1:0] la_ref_n,
    output wire             cluster_fclk,
    output wire             cluster_pclk,
    output reg  [7:0]       digest
);
    localparam integer PARTS = (LANES + 3) / 4;

    wire fclk_muxed;
    wire [LANES*8-1:0] ides_bytes;
    wire [PARTS*8-1:0] part_xor;

    reg [PARTS*8-1:0] part_xor_q;
    reg [7:0]         fold_q;

    hb_dcs2_glitchless dcs_sel (
        .clk_h(fclk_h),
        .clk_m(fclk_l),
        .sel_h(SEL_HIGH),
        .clkout(fclk_muxed)
    );

    hb_dhcen_gate dhcen_fclk (
        .clkin(fclk_muxed),
        .clk_disable(disable_clk),
        .clkout(cluster_fclk)
    );

    gowin_clkdiv4_local pclk_div4 (
        .hclkin(cluster_fclk),
        .reset(reset | disable_clk),
        .clkout(cluster_pclk)
    );

`ifdef SIM
    reg [LANES*8-1:0] sim_lfsr;
    integer sim_i;

    initial begin
        sim_lfsr = {LANES{8'h3c}} ^ {{(LANES*8-8){1'b0}}, 4'h9, GROUP_ID, 2'b11};
        digest = {6'd0, GROUP_ID};
        part_xor_q = {PARTS{8'h00}};
        fold_q = 8'h00;
    end

    always @(posedge cluster_pclk or posedge reset) begin
        if (reset) begin
            sim_lfsr <= {LANES{8'hc3}} ^ {{(LANES*8-8){1'b0}}, 4'h6, GROUP_ID, 2'b01};
        end else if (!disable_clk) begin
            for (sim_i = 0; sim_i < LANES; sim_i = sim_i + 1) begin
                sim_lfsr[sim_i*8 +: 8] <= sim_lfsr[sim_i*8 +: 8] +
                                           {4'd0, GROUP_ID, SEL_HIGH, disable_clk};
            end
        end
    end

    assign ides_bytes = sim_lfsr;
`else
    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane + 1) begin : gen_ides_lane
            hb_tlvds_ides8_1bit ides8_1bit (
                .din_p(la_din_p[lane]),
                .ref_n(la_ref_n[lane]),
                .fclk(cluster_fclk),
                .pclk(cluster_pclk),
                .reset(reset | disable_clk),
                .q(ides_bytes[lane*8 +: 8])
            );
        end
    endgenerate
`endif

    function [7:0] fold_part;
        input [LANES*8-1:0] data;
        input integer start_lane;
        integer idx;
        begin
            fold_part = 8'h00;
            for (idx = 0; idx < 4; idx = idx + 1) begin
                if ((start_lane + idx) < LANES) begin
                    fold_part = fold_part ^ data[(start_lane + idx)*8 +: 8];
                end
            end
        end
    endfunction

    function [7:0] fold_parts;
        input [PARTS*8-1:0] data;
        integer idx;
        begin
            fold_parts = 8'h00;
            for (idx = 0; idx < PARTS; idx = idx + 1) begin
                fold_parts = fold_parts ^ data[idx*8 +: 8];
            end
        end
    endfunction

    genvar part;
    generate
        for (part = 0; part < PARTS; part = part + 1) begin : gen_part_fold
            assign part_xor[part*8 +: 8] = fold_part(ides_bytes, part * 4);
        end
    endgenerate

    always @(posedge cluster_pclk or posedge reset) begin
        if (reset) begin
            part_xor_q <= {PARTS{8'h00}};
            fold_q <= 8'h00;
            digest <= {6'd0, GROUP_ID};
        end else if (!disable_clk) begin
            part_xor_q <= part_xor;
            fold_q <= fold_parts(part_xor_q);
            digest <= digest ^ fold_q ^ {3'h6, GROUP_ID, SEL_HIGH, disable_clk, 1'b1};
        end
    end
endmodule

module hb_rpll2_2dcs_split_margin_probe_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [1:0]  bank33_anchor,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_h_500;
    wire fclk_l_320;
    wire pll_h_clkoutd_unused;
    wire lock_h;
    wire lock_l;

    gowin_rpll_50m_to_500m rpll_h (
        .clkin(osc_50m),
        .clkout(fclk_h_500),
        .clkoutd(pll_h_clkoutd_unused),
        .lock(lock_h)
    );

    hb_rpll_50m_to_320m rpll_l (
        .clkin(osc_50m),
        .clkout(fclk_l_320),
        .lock(lock_l)
    );

    wire clocks_ready = lock_h & lock_l;
    wire split_reset = reset | ~clocks_ready;

    wire fclk_4ch;
    wire pclk_4ch;
    wire fclk_12ch;
    wire pclk_12ch;
    wire [7:0] digest_4ch;
    wire [7:0] digest_12ch;

    hb_dcs_ides_margin_cluster #(
        .LANES(4),
        .GROUP_ID(2'd0),
        .SEL_HIGH(1'b1)
    ) cluster_4ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .disable_clk(1'b0),
        .reset(split_reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .cluster_fclk(fclk_4ch),
        .cluster_pclk(pclk_4ch),
        .digest(digest_4ch)
    );

    hb_dcs_ides_margin_cluster #(
        .LANES(12),
        .GROUP_ID(2'd1),
        .SEL_HIGH(1'b1)
    ) cluster_12ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .disable_clk(1'b0),
        .reset(split_reset),
        .la_din_p(la_din_p[15:4]),
        .la_ref_n(la_ref_n[15:4]),
        .cluster_fclk(fclk_12ch),
        .cluster_pclk(pclk_12ch),
        .digest(digest_12ch)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_l;
    assign status[2] = clocks_ready;
    assign status[3] = digest_4ch[0];
    assign status[4] = digest_12ch[0];
    assign status[5] = ^digest_4ch;
    assign status[6] = ^digest_12ch;
    assign status[7] = ^{digest_4ch, digest_12ch};
    assign bank33_anchor[0] = digest_12ch[1] ^ lock_l; // Bank2 LVCMOS33 anchor.
    assign bank33_anchor[1] = digest_4ch[1] ^ lock_h;  // Bank3 LVCMOS33 anchor.
endmodule

module hb_rpll2_2dcs_split_clock_probe_top #(
    parameter [19:0] CFG_SWITCH_COUNT = 20'h3ffff,
    parameter [19:0] CFG_RELEASE_COUNT = 20'h4003f
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [1:0]  bank33_anchor,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_h_500;
    wire fclk_l_320;
    wire pll_h_clkoutd_unused;
    wire lock_h;
    wire lock_l;

    reg [19:0] cfg_counter;
    reg [1:0]  cfg_phase;
    reg [1:0]  sel_h_q;
    reg [1:0]  disable_q;

    gowin_rpll_50m_to_500m rpll_h (
        .clkin(osc_50m),
        .clkout(fclk_h_500),
        .clkoutd(pll_h_clkoutd_unused),
        .lock(lock_h)
    );

    hb_rpll_50m_to_320m rpll_l (
        .clkin(osc_50m),
        .clkout(fclk_l_320),
        .lock(lock_l)
    );

    wire clocks_ready = lock_h & lock_l;
    wire split_reset = reset | ~clocks_ready | (|disable_q);

    always @(posedge osc_50m or posedge reset) begin
        if (reset) begin
            cfg_counter <= 20'd0;
            cfg_phase <= 2'd0;
            sel_h_q <= 2'b01; // CH0-3 high, CH4-15 low.
            disable_q <= 2'b11;
        end else begin
            cfg_counter <= cfg_counter + 20'd1;
            if (cfg_counter == CFG_SWITCH_COUNT) begin
                cfg_phase <= cfg_phase + 2'd1;
                disable_q <= 2'b11;
                case (cfg_phase)
                    2'd0: sel_h_q <= 2'b01; // 4ch R1000, 12ch R640
                    2'd1: sel_h_q <= 2'b00; // both R640
                    2'd2: sel_h_q <= 2'b10; // 4ch R640, 12ch R1000
                    default: sel_h_q <= 2'b11; // both R1000
                endcase
            end else if (cfg_counter == CFG_RELEASE_COUNT) begin
                disable_q <= 2'b00;
            end
        end
    end

    wire fclk_4ch;
    wire pclk_4ch;
    wire fclk_12ch;
    wire pclk_12ch;
    wire [7:0] digest_4ch;
    wire [7:0] digest_12ch;

    hb_dcs_ides_digest_cluster #(
        .LANES(4),
        .GROUP_ID(2'd0)
    ) cluster_4ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .sel_h(sel_h_q[0]),
        .disable_clk(disable_q[0]),
        .reset(split_reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .cluster_fclk(fclk_4ch),
        .cluster_pclk(pclk_4ch),
        .digest(digest_4ch)
    );

    hb_dcs_ides_digest_cluster #(
        .LANES(12),
        .GROUP_ID(2'd1)
    ) cluster_12ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .sel_h(sel_h_q[1]),
        .disable_clk(disable_q[1]),
        .reset(split_reset),
        .la_din_p(la_din_p[15:4]),
        .la_ref_n(la_ref_n[15:4]),
        .cluster_fclk(fclk_12ch),
        .cluster_pclk(pclk_12ch),
        .digest(digest_12ch)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_l;
    assign status[2] = clocks_ready;
    assign status[3] = ^sel_h_q;
    assign status[4] = ^disable_q;
    assign status[5] = ^digest_4ch;
    assign status[6] = ^digest_12ch;
    assign status[7] = ^{digest_4ch, digest_12ch, cfg_phase};
    assign bank33_anchor[0] = digest_12ch[1] ^ sel_h_q[1]; // Bank2 LVCMOS33 anchor.
    assign bank33_anchor[1] = digest_4ch[1] ^ sel_h_q[0];  // Bank3 LVCMOS33 anchor.
endmodule

module hb_dcs_frontend_clock_cluster #(
    parameter SEL_HIGH = 1'b1
) (
    input  wire fclk_h,
    input  wire fclk_l,
    input  wire disable_clk,
    input  wire reset,
    output wire cluster_fclk,
    output wire cluster_pclk
);
    wire fclk_muxed;

    hb_dcs2_glitchless dcs_sel (
        .clk_h(fclk_h),
        .clk_m(fclk_l),
        .sel_h(SEL_HIGH),
        .clkout(fclk_muxed)
    );

    hb_dhcen_gate dhcen_fclk (
        .clkin(fclk_muxed),
        .clk_disable(disable_clk),
        .clkout(cluster_fclk)
    );

    gowin_clkdiv4_local pclk_div4 (
        .hclkin(cluster_fclk),
        .reset(reset | disable_clk),
        .clkout(cluster_pclk)
    );
endmodule

module hb_rate_filter_lane #(
    parameter integer FILTER_N_INIT = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        cfg_we,
    input  wire [16:0] cfg_filter_n,
    input  wire        in_valid,
    input  wire [7:0]  in_byte,
    output reg         byte_valid,
    output reg  [7:0]  byte_out,
    output reg  [16:0] active_filter_n
);
    localparam [1:0] MODE_FAST1 = 2'd0;
    localparam [1:0] MODE_FAST2 = 2'd1;
    localparam [1:0] MODE_FAST4 = 2'd2;
    localparam [1:0] MODE_BYTE  = 2'd3;
    localparam [16:0] INIT_FILTER_N = FILTER_N_INIT;

    reg [1:0]  mode_q;
    reg [13:0] byte_limit_m1_q;
    reg [16:0] threshold_q;
    reg [13:0] byte_count_q;
    reg [16:0] ones_accum_q;
    reg [7:0]  pack_q;
    reg [2:0]  pack_count_q;
    reg [3:0]  fast2_half_q;
    reg        fast2_half_valid_q;
    reg [5:0]  fast4_pack_q;
    reg [1:0]  fast4_count_q;
    reg        sample_valid_q;
    reg [7:0]  sample_byte_q;
    reg [4:0]  sample_pop_q;
    reg [3:0]  sample_fast2_bits_q;
    reg [1:0]  sample_fast4_bits_q;
    reg        window_done_q;
    reg [16:0] window_sum_q;
    reg        byte_emit_valid_q;
    reg        byte_emit_bit_q;

    reg [16:0] norm_n_v;
    reg [1:0]  mode_v;
    reg [13:0] byte_limit_m1_v;
    reg [16:0] threshold_v;
    reg [16:0] total_ones_v;
    reg        filtered_bit_v;

    function [3:0] pop4;
        input [3:0] bits;
        reg [1:0] s01;
        reg [1:0] s23;
        begin
            s01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            s23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            pop4 = {2'd0, s01} + {2'd0, s23};
        end
    endfunction

    function [4:0] pop8;
        input [7:0] bits;
        begin
            pop8 = {1'b0, pop4(bits[3:0])} + {1'b0, pop4(bits[7:4])};
        end
    endfunction

    function majority2;
        input [1:0] bits;
        begin
            majority2 = bits[0] & bits[1];
        end
    endfunction

    function majority4;
        input [3:0] bits;
        begin
            majority4 = (pop4(bits) >= 4'd3);
        end
    endfunction

    function [16:0] normalize_filter_n;
        input [16:0] raw_n;
        begin
            if (raw_n == 17'd0) begin
                normalize_filter_n = 17'd1;
            end else if ((raw_n == 17'd1) ||
                         (raw_n == 17'd2) ||
                         (raw_n == 17'd4)) begin
                normalize_filter_n = raw_n;
            end else if ((raw_n[2:0] == 3'b000) &&
                         (raw_n <= 17'd80000)) begin
                normalize_filter_n = raw_n;
            end else begin
                normalize_filter_n = 17'd8;
            end
        end
    endfunction

    function [1:0] mode_from_filter_n;
        input [16:0] n;
        begin
            case (n)
                17'd1: mode_from_filter_n = MODE_FAST1;
                17'd2: mode_from_filter_n = MODE_FAST2;
                17'd4: mode_from_filter_n = MODE_FAST4;
                default: mode_from_filter_n = MODE_BYTE;
            endcase
        end
    endfunction

    function [13:0] byte_limit_m1_from_filter_n;
        input [16:0] n;
        begin
            if (n <= 17'd8) begin
                byte_limit_m1_from_filter_n = 14'd0;
            end else begin
                byte_limit_m1_from_filter_n = n[16:3] - 14'd1;
            end
        end
    endfunction

    function [16:0] threshold_from_filter_n;
        input [16:0] n;
        begin
            if (n <= 17'd4) begin
                threshold_from_filter_n = 17'd1;
            end else begin
                threshold_from_filter_n = {1'b0, n[16:1]} + 17'd1;
            end
        end
    endfunction

    task load_filter_config;
        input [16:0] raw_n;
        begin
            norm_n_v = normalize_filter_n(raw_n);
            mode_v = mode_from_filter_n(norm_n_v);
            byte_limit_m1_v = byte_limit_m1_from_filter_n(norm_n_v);
            threshold_v = threshold_from_filter_n(norm_n_v);
            active_filter_n <= norm_n_v;
            mode_q <= mode_v;
            byte_limit_m1_q <= byte_limit_m1_v;
            threshold_q <= threshold_v;
        end
    endtask

    task clear_filter_state;
        begin
            byte_count_q <= byte_limit_m1_q;
            ones_accum_q <= 17'd0;
            pack_q <= 8'd0;
            pack_count_q <= 3'd0;
            fast2_half_q <= 4'd0;
            fast2_half_valid_q <= 1'b0;
            fast4_pack_q <= 6'd0;
            fast4_count_q <= 2'd0;
            sample_valid_q <= 1'b0;
            sample_byte_q <= 8'd0;
            sample_pop_q <= 5'd0;
            sample_fast2_bits_q <= 4'd0;
            sample_fast4_bits_q <= 2'd0;
            window_done_q <= 1'b0;
            window_sum_q <= 17'd0;
            byte_emit_valid_q <= 1'b0;
            byte_emit_bit_q <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end
    endtask

    initial begin
        active_filter_n = normalize_filter_n(INIT_FILTER_N);
        mode_q = mode_from_filter_n(active_filter_n);
        byte_limit_m1_q = byte_limit_m1_from_filter_n(active_filter_n);
        threshold_q = threshold_from_filter_n(active_filter_n);
        byte_count_q = byte_limit_m1_from_filter_n(active_filter_n);
        ones_accum_q = 17'd0;
        pack_q = 8'd0;
        pack_count_q = 3'd0;
        fast2_half_q = 4'd0;
        fast2_half_valid_q = 1'b0;
        fast4_pack_q = 6'd0;
        fast4_count_q = 2'd0;
        sample_valid_q = 1'b0;
        sample_byte_q = 8'd0;
        sample_pop_q = 5'd0;
        sample_fast2_bits_q = 4'd0;
        sample_fast4_bits_q = 2'd0;
        window_done_q = 1'b0;
        window_sum_q = 17'd0;
        byte_emit_valid_q = 1'b0;
        byte_emit_bit_q = 1'b0;
        byte_valid = 1'b0;
        byte_out = 8'd0;
    end

    always @(posedge clk) begin
        if (reset) begin
            load_filter_config(INIT_FILTER_N);
            clear_filter_state();
            byte_count_q <= byte_limit_m1_v;
        end else if (clear) begin
            clear_filter_state();
        end else if (cfg_we) begin
            load_filter_config(cfg_filter_n);
            clear_filter_state();
            byte_count_q <= byte_limit_m1_v;
        end else begin
            byte_valid <= 1'b0;
            byte_emit_valid_q <= 1'b0;
            window_done_q <= 1'b0;

            if (byte_emit_valid_q) begin
                if (pack_count_q == 3'd7) begin
                    byte_out <= {byte_emit_bit_q, pack_q[6:0]};
                    byte_valid <= 1'b1;
                    pack_q <= 8'd0;
                    pack_count_q <= 3'd0;
                end else begin
                    pack_q[pack_count_q] <= byte_emit_bit_q;
                    pack_count_q <= pack_count_q + 3'd1;
                end
            end

            if (window_done_q) begin
                byte_emit_valid_q <= 1'b1;
                byte_emit_bit_q <= (window_sum_q >= threshold_q);
            end

            if (in_valid) begin
                sample_valid_q <= 1'b1;
                sample_byte_q <= in_byte;
                sample_pop_q <= pop8(in_byte);
                sample_fast2_bits_q <= {
                    majority2(in_byte[7:6]),
                    majority2(in_byte[5:4]),
                    majority2(in_byte[3:2]),
                    majority2(in_byte[1:0])
                };
                sample_fast4_bits_q <= {
                    majority4(in_byte[7:4]),
                    majority4(in_byte[3:0])
                };
            end else begin
                sample_valid_q <= 1'b0;
            end

            if (sample_valid_q) begin
                case (mode_q)
                    MODE_FAST1: begin
                        byte_out <= sample_byte_q;
                        byte_valid <= 1'b1;
                    end

                    MODE_FAST2: begin
                        if (fast2_half_valid_q) begin
                            byte_out <= {sample_fast2_bits_q, fast2_half_q};
                            byte_valid <= 1'b1;
                            fast2_half_valid_q <= 1'b0;
                        end else begin
                            fast2_half_q <= sample_fast2_bits_q;
                            fast2_half_valid_q <= 1'b1;
                        end
                    end

                    MODE_FAST4: begin
                        case (fast4_count_q)
                            2'd0: begin
                                fast4_pack_q[1:0] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd1;
                            end
                            2'd1: begin
                                fast4_pack_q[3:2] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd2;
                            end
                            2'd2: begin
                                fast4_pack_q[5:4] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd3;
                            end
                            default: begin
                                byte_out <= {sample_fast4_bits_q[1], sample_fast4_bits_q[0], fast4_pack_q};
                                byte_valid <= 1'b1;
                                fast4_count_q <= 2'd0;
                            end
                        endcase
                    end

                    default: begin
                        total_ones_v = ones_accum_q + {12'd0, sample_pop_q};
                        if (byte_count_q == 14'd0) begin
                            byte_count_q <= byte_limit_m1_q;
                            ones_accum_q <= 17'd0;
                            window_done_q <= 1'b1;
                            window_sum_q <= total_ones_v;
                        end else begin
                            ones_accum_q <= total_ones_v;
                            byte_count_q <= byte_count_q - 14'd1;
                        end
                    end
                endcase
            end
        end
    end
endmodule

module hb_rate_filter_lane_shared (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire [1:0]  mode,
    input  wire [16:0] threshold,
    input  wire        byte_window_done,
    input  wire        in_valid,
    input  wire [7:0]  in_byte,
    output reg         byte_valid,
    output reg  [7:0]  byte_out
);
    localparam [1:0] MODE_FAST1 = 2'd0;
    localparam [1:0] MODE_FAST2 = 2'd1;
    localparam [1:0] MODE_FAST4 = 2'd2;
    localparam [1:0] MODE_BYTE  = 2'd3;

    reg [16:0] ones_accum_q;
    reg [7:0]  pack_q;
    reg [2:0]  pack_count_q;
    reg [3:0]  fast2_half_q;
    reg        fast2_half_valid_q /* synthesis syn_keep=1 */;
    reg [5:0]  fast4_pack_q;
    reg [1:0]  fast4_count_q /* synthesis syn_keep=1 */;
    reg        raw_valid_q /* synthesis syn_keep=1 */;
    reg        raw_window_done_q /* synthesis syn_keep=1 */;
    reg [7:0]  raw_byte_q;
    reg        pre_valid_q /* synthesis syn_keep=1 */;
    reg        pre_window_done_q /* synthesis syn_keep=1 */;
    reg [7:0]  pre_byte_q;
    reg [3:0]  pre_pop_lo_q;
    reg [3:0]  pre_pop_hi_q;
    reg [3:0]  pre_fast2_bits_q;
    reg [1:0]  pre_fast4_bits_q;
    reg        sample_valid_q /* synthesis syn_keep=1 */;
    reg        sample_window_done_q /* synthesis syn_keep=1 */;
    reg [7:0]  sample_byte_q;
    reg [4:0]  sample_pop_q;
    reg [3:0]  sample_fast2_bits_q;
    reg [1:0]  sample_fast4_bits_q;
    reg        window_done_q /* synthesis syn_keep=1 */;
    reg [16:0] window_sum_q;
    reg        byte_emit_valid_q /* synthesis syn_keep=1 */;
    reg        byte_emit_bit_q;

    reg [16:0] total_ones_v;
    reg        filtered_bit_v;
    reg [3:0]  pop_lo_v;
    reg [3:0]  pop_hi_v;

    function [3:0] pop4;
        input [3:0] bits;
        reg [1:0] s01;
        reg [1:0] s23;
        begin
            s01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            s23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            pop4 = {2'd0, s01} + {2'd0, s23};
        end
    endfunction

    function [4:0] pop8;
        input [7:0] bits;
        begin
            pop8 = {1'b0, pop4(bits[3:0])} + {1'b0, pop4(bits[7:4])};
        end
    endfunction

    function majority2;
        input [1:0] bits;
        begin
            majority2 = bits[0] & bits[1];
        end
    endfunction

    function majority4;
        input [3:0] bits;
        begin
            majority4 = (pop4(bits) >= 4'd3);
        end
    endfunction

    task clear_filter_state;
        begin
            ones_accum_q <= 17'd0;
            pack_q <= 8'd0;
            pack_count_q <= 3'd0;
            fast2_half_q <= 4'd0;
            fast2_half_valid_q <= 1'b0;
            fast4_pack_q <= 6'd0;
            fast4_count_q <= 2'd0;
            raw_valid_q <= 1'b0;
            raw_window_done_q <= 1'b0;
            raw_byte_q <= 8'd0;
            pre_valid_q <= 1'b0;
            pre_window_done_q <= 1'b0;
            pre_byte_q <= 8'd0;
            pre_pop_lo_q <= 4'd0;
            pre_pop_hi_q <= 4'd0;
            pre_fast2_bits_q <= 4'd0;
            pre_fast4_bits_q <= 2'd0;
            sample_valid_q <= 1'b0;
            sample_window_done_q <= 1'b0;
            sample_byte_q <= 8'd0;
            sample_pop_q <= 5'd0;
            sample_fast2_bits_q <= 4'd0;
            sample_fast4_bits_q <= 2'd0;
            window_done_q <= 1'b0;
            window_sum_q <= 17'd0;
            byte_emit_valid_q <= 1'b0;
            byte_emit_bit_q <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end
    endtask

    initial begin
        ones_accum_q = 17'd0;
        pack_q = 8'd0;
        pack_count_q = 3'd0;
        fast2_half_q = 4'd0;
        fast2_half_valid_q = 1'b0;
        fast4_pack_q = 6'd0;
        fast4_count_q = 2'd0;
        raw_valid_q = 1'b0;
        raw_window_done_q = 1'b0;
        raw_byte_q = 8'd0;
        pre_valid_q = 1'b0;
        pre_window_done_q = 1'b0;
        pre_byte_q = 8'd0;
        pre_pop_lo_q = 4'd0;
        pre_pop_hi_q = 4'd0;
        pre_fast2_bits_q = 4'd0;
        pre_fast4_bits_q = 2'd0;
        sample_valid_q = 1'b0;
        sample_window_done_q = 1'b0;
        sample_byte_q = 8'd0;
        sample_pop_q = 5'd0;
        sample_fast2_bits_q = 4'd0;
        sample_fast4_bits_q = 2'd0;
        window_done_q = 1'b0;
        window_sum_q = 17'd0;
        byte_emit_valid_q = 1'b0;
        byte_emit_bit_q = 1'b0;
        byte_valid = 1'b0;
        byte_out = 8'd0;
    end

    always @(posedge clk) begin
        if (reset || clear) begin
            clear_filter_state();
        end else begin
            byte_valid <= 1'b0;
            byte_emit_valid_q <= 1'b0;
            window_done_q <= 1'b0;

            if (byte_emit_valid_q) begin
                if (pack_count_q == 3'd7) begin
                    byte_out <= {byte_emit_bit_q, pack_q[6:0]};
                    byte_valid <= 1'b1;
                    pack_q <= 8'd0;
                    pack_count_q <= 3'd0;
                end else begin
                    pack_q[pack_count_q] <= byte_emit_bit_q;
                    pack_count_q <= pack_count_q + 3'd1;
                end
            end

            if (window_done_q) begin
                filtered_bit_v = (window_sum_q >= threshold);
                byte_emit_valid_q <= 1'b1;
                byte_emit_bit_q <= filtered_bit_v;
            end

            raw_valid_q <= in_valid;
            raw_window_done_q <= byte_window_done;
            if (in_valid) begin
                raw_byte_q <= in_byte;
            end

            if (raw_valid_q) begin
                pop_lo_v = pop4(raw_byte_q[3:0]);
                pop_hi_v = pop4(raw_byte_q[7:4]);
                pre_valid_q <= 1'b1;
                pre_window_done_q <= raw_window_done_q;
                pre_byte_q <= raw_byte_q;
                pre_pop_lo_q <= pop_lo_v;
                pre_pop_hi_q <= pop_hi_v;
                pre_fast2_bits_q <= {
                    majority2(raw_byte_q[7:6]),
                    majority2(raw_byte_q[5:4]),
                    majority2(raw_byte_q[3:2]),
                    majority2(raw_byte_q[1:0])
                };
                pre_fast4_bits_q <= {
                    (pop_hi_v >= 4'd3),
                    (pop_lo_v >= 4'd3)
                };
            end else begin
                pre_valid_q <= 1'b0;
                pre_window_done_q <= 1'b0;
            end

            if (pre_valid_q) begin
                sample_valid_q <= 1'b1;
                sample_window_done_q <= pre_window_done_q;
                sample_byte_q <= pre_byte_q;
                sample_pop_q <= {1'b0, pre_pop_lo_q} + {1'b0, pre_pop_hi_q};
                sample_fast2_bits_q <= pre_fast2_bits_q;
                sample_fast4_bits_q <= pre_fast4_bits_q;
            end else begin
                sample_valid_q <= 1'b0;
                sample_window_done_q <= 1'b0;
            end

            if (sample_valid_q) begin
                case (mode)
                    MODE_FAST1: begin
                        byte_out <= sample_byte_q;
                        byte_valid <= 1'b1;
                    end

                    MODE_FAST2: begin
                        if (fast2_half_valid_q) begin
                            byte_out <= {sample_fast2_bits_q, fast2_half_q};
                            byte_valid <= 1'b1;
                            fast2_half_valid_q <= 1'b0;
                        end else begin
                            fast2_half_q <= sample_fast2_bits_q;
                            fast2_half_valid_q <= 1'b1;
                        end
                    end

                    MODE_FAST4: begin
                        case (fast4_count_q)
                            2'd0: begin
                                fast4_pack_q[1:0] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd1;
                            end
                            2'd1: begin
                                fast4_pack_q[3:2] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd2;
                            end
                            2'd2: begin
                                fast4_pack_q[5:4] <= sample_fast4_bits_q;
                                fast4_count_q <= 2'd3;
                            end
                            default: begin
                                byte_out <= {sample_fast4_bits_q[1], sample_fast4_bits_q[0], fast4_pack_q};
                                byte_valid <= 1'b1;
                                fast4_count_q <= 2'd0;
                            end
                        endcase
                    end

                    default: begin
                        total_ones_v = ones_accum_q + {12'd0, sample_pop_q};
                        if (sample_window_done_q) begin
                            ones_accum_q <= 17'd0;
                            window_done_q <= 1'b1;
                            window_sum_q <= total_ones_v;
                        end else begin
                            ones_accum_q <= total_ones_v;
                        end
                    end
                endcase
            end
        end
    end
endmodule

module hb_rate_filter_group4 #(
    parameter integer FILTER_N_INIT = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        cfg_we,
    input  wire [16:0] cfg_filter_n,
    input  wire        in_valid,
    input  wire [7:0]  in_ch0,
    input  wire [7:0]  in_ch1,
    input  wire [7:0]  in_ch2,
    input  wire [7:0]  in_ch3,
    output wire [3:0]  byte_valid,
    output wire [7:0]  byte_ch0,
    output wire [7:0]  byte_ch1,
    output wire [7:0]  byte_ch2,
    output wire [7:0]  byte_ch3,
    output reg  [16:0] active_filter_n
);
    localparam [1:0] MODE_FAST1 = 2'd0;
    localparam [1:0] MODE_FAST2 = 2'd1;
    localparam [1:0] MODE_FAST4 = 2'd2;
    localparam [1:0] MODE_BYTE  = 2'd3;
    localparam [16:0] INIT_FILTER_N = FILTER_N_INIT;

    reg [1:0]  cfg_mode_q;
    reg [13:0] cfg_byte_limit_m1_q;
    reg [7:0]  cfg_byte_limit_lo_q;
    reg [5:0]  cfg_byte_limit_hi_q;
    reg [7:0]  cfg_byte_prelimit_lo_q;
    reg [5:0]  cfg_byte_prelimit_hi_q;
    reg        cfg_byte_single_q;
    reg [16:0] cfg_threshold_q;
    reg [7:0]  byte_count_lo_q;
    reg [5:0]  byte_count_hi_q;
    reg        byte_done_pending_q;
    reg        byte_window_done_q;

    reg [16:0] norm_n_v;
    reg [1:0]  mode_v;
    reg [13:0] byte_limit_m1_v;
    reg [13:0] byte_prelimit_v;
    reg [16:0] threshold_v;

    wire lane_clear = clear | cfg_we;
    wire byte_count_active = in_valid && (cfg_mode_q == MODE_BYTE);
    wire byte_preterminal_now = byte_count_active &&
                                ~cfg_byte_single_q &&
                                ~byte_done_pending_q &&
                                (byte_count_lo_q == cfg_byte_prelimit_lo_q) &&
                                (byte_count_hi_q == cfg_byte_prelimit_hi_q);
    wire byte_window_done_now = byte_count_active &&
                                (cfg_byte_single_q | byte_done_pending_q);
    wire byte_count_lo_wrap = byte_count_active &&
                              ~byte_window_done_now &&
                              (byte_count_lo_q == 8'hff);
    wire [7:0] byte_count_lo_inc = byte_count_lo_q + 8'd1;
    wire [5:0] byte_count_hi_inc = byte_count_hi_q + {5'd0, byte_count_lo_wrap};
    wire [7:0] byte_count_lo_next =
        byte_window_done_now ? 8'd0 :
        (byte_count_active ? byte_count_lo_inc : byte_count_lo_q);
    wire [5:0] byte_count_hi_next =
        byte_window_done_now ? 6'd0 : byte_count_hi_inc;

    function [16:0] normalize_filter_n;
        input [16:0] raw_n;
        begin
            if (raw_n == 17'd0) begin
                normalize_filter_n = 17'd1;
            end else if ((raw_n == 17'd1) ||
                         (raw_n == 17'd2) ||
                         (raw_n == 17'd4)) begin
                normalize_filter_n = raw_n;
            end else if ((raw_n[2:0] == 3'b000) &&
                         (raw_n <= 17'd80000)) begin
                normalize_filter_n = raw_n;
            end else begin
                normalize_filter_n = 17'd8;
            end
        end
    endfunction

    function [1:0] mode_from_filter_n;
        input [16:0] n;
        begin
            case (n)
                17'd1: mode_from_filter_n = MODE_FAST1;
                17'd2: mode_from_filter_n = MODE_FAST2;
                17'd4: mode_from_filter_n = MODE_FAST4;
                default: mode_from_filter_n = MODE_BYTE;
            endcase
        end
    endfunction

    function [13:0] byte_limit_m1_from_filter_n;
        input [16:0] n;
        begin
            if (n <= 17'd8) begin
                byte_limit_m1_from_filter_n = 14'd0;
            end else begin
                byte_limit_m1_from_filter_n = n[16:3] - 14'd1;
            end
        end
    endfunction

    function [16:0] threshold_from_filter_n;
        input [16:0] n;
        begin
            if (n <= 17'd4) begin
                threshold_from_filter_n = 17'd1;
            end else begin
                threshold_from_filter_n = {1'b0, n[16:1]} + 17'd1;
            end
        end
    endfunction

    task load_filter_config;
        input [16:0] raw_n;
        begin
            norm_n_v = normalize_filter_n(raw_n);
            mode_v = mode_from_filter_n(norm_n_v);
            byte_limit_m1_v = byte_limit_m1_from_filter_n(norm_n_v);
            threshold_v = threshold_from_filter_n(norm_n_v);
            active_filter_n <= norm_n_v;
            cfg_mode_q <= mode_v;
            cfg_byte_limit_m1_q <= byte_limit_m1_v;
            cfg_byte_limit_lo_q <= byte_limit_m1_v[7:0];
            cfg_byte_limit_hi_q <= byte_limit_m1_v[13:8];
            byte_prelimit_v = (byte_limit_m1_v == 14'd0) ?
                14'd0 : (byte_limit_m1_v - 14'd1);
            cfg_byte_prelimit_lo_q <= byte_prelimit_v[7:0];
            cfg_byte_prelimit_hi_q <= byte_prelimit_v[13:8];
            cfg_byte_single_q <= (byte_limit_m1_v == 14'd0);
            cfg_threshold_q <= threshold_v;
        end
    endtask

    initial begin
        active_filter_n = normalize_filter_n(INIT_FILTER_N);
        cfg_mode_q = mode_from_filter_n(active_filter_n);
        cfg_byte_limit_m1_q = byte_limit_m1_from_filter_n(active_filter_n);
        cfg_byte_limit_lo_q = cfg_byte_limit_m1_q[7:0];
        cfg_byte_limit_hi_q = cfg_byte_limit_m1_q[13:8];
        byte_prelimit_v = (cfg_byte_limit_m1_q == 14'd0) ?
            14'd0 : (cfg_byte_limit_m1_q - 14'd1);
        cfg_byte_prelimit_lo_q = byte_prelimit_v[7:0];
        cfg_byte_prelimit_hi_q = byte_prelimit_v[13:8];
        cfg_byte_single_q = (cfg_byte_limit_m1_q == 14'd0);
        cfg_threshold_q = threshold_from_filter_n(active_filter_n);
        byte_count_lo_q = 8'd0;
        byte_count_hi_q = 6'd0;
        byte_done_pending_q = 1'b0;
        byte_window_done_q = 1'b0;
    end

    always @(posedge clk) begin
        if (reset) begin
            load_filter_config(INIT_FILTER_N);
            byte_count_lo_q <= 8'd0;
            byte_count_hi_q <= 6'd0;
            byte_done_pending_q <= 1'b0;
            byte_window_done_q <= 1'b0;
        end else if (clear) begin
            byte_count_lo_q <= 8'd0;
            byte_count_hi_q <= 6'd0;
            byte_done_pending_q <= 1'b0;
            byte_window_done_q <= 1'b0;
        end else if (cfg_we) begin
            load_filter_config(cfg_filter_n);
            byte_count_lo_q <= 8'd0;
            byte_count_hi_q <= 6'd0;
            byte_done_pending_q <= 1'b0;
            byte_window_done_q <= 1'b0;
        end else begin
            byte_window_done_q <= byte_window_done_now;
            byte_count_lo_q <= byte_count_lo_next;
            byte_count_hi_q <= byte_count_hi_next;
            if (byte_count_active) begin
                byte_done_pending_q <= byte_window_done_now ?
                    1'b0 : byte_preterminal_now;
            end
        end
    end

    hb_rate_filter_lane_shared ch0 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .threshold(cfg_threshold_q),
        .byte_window_done(byte_window_done_now),
        .in_valid(in_valid), .in_byte(in_ch0),
        .byte_valid(byte_valid[0]), .byte_out(byte_ch0)
    );

    hb_rate_filter_lane_shared ch1 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .threshold(cfg_threshold_q),
        .byte_window_done(byte_window_done_now),
        .in_valid(in_valid), .in_byte(in_ch1),
        .byte_valid(byte_valid[1]), .byte_out(byte_ch1)
    );

    hb_rate_filter_lane_shared ch2 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .threshold(cfg_threshold_q),
        .byte_window_done(byte_window_done_now),
        .in_valid(in_valid), .in_byte(in_ch2),
        .byte_valid(byte_valid[2]), .byte_out(byte_ch2)
    );

    hb_rate_filter_lane_shared ch3 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .threshold(cfg_threshold_q),
        .byte_window_done(byte_window_done_now),
        .in_valid(in_valid), .in_byte(in_ch3),
        .byte_valid(byte_valid[3]), .byte_out(byte_ch3)
    );
endmodule

module hb_frontend_ring_group4 #(
    parameter [1:0] GROUP_ID = 2'd0,
    parameter integer FILTER_DIV = 1
) (
    input  wire        fclk,
    input  wire        pclk,
    input  wire        reset,
    input  wire        cfg_filter_we,
    input  wire [16:0] cfg_filter_n,
    input  wire [3:0]  la_din_p,
    input  wire [3:0]  la_ref_n,
    output reg  [15:0] block_count,
    output reg  [31:0] digest,
    output wire [16:0] active_filter_n,
    output wire        raw_tap
);
    wire [31:0] ides_bytes;
    wire [3:0]  filtered_byte_valid;
    wire [7:0]  filtered_byte_ch0;
    wire [7:0]  filtered_byte_ch1;
    wire [7:0]  filtered_byte_ch2;
    wire [7:0]  filtered_byte_ch3;

    wire        word_valid = (filtered_byte_valid == 4'hf);
    wire [31:0] word_data = {filtered_byte_ch3, filtered_byte_ch2,
                             filtered_byte_ch1, filtered_byte_ch0};
    reg [3:0] warmup_count;
    reg       warmup_done;

    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_ides_lane
            hb_tlvds_ides8_1bit ides8_1bit (
                .din_p(la_din_p[lane]),
                .ref_n(la_ref_n[lane]),
                .fclk(fclk),
                .pclk(pclk),
                .reset(reset),
                .q(ides_bytes[lane*8 +: 8])
            );
        end
    endgenerate

    hb_rate_filter_group4 #(
        .FILTER_N_INIT(FILTER_DIV)
    ) rate_filter (
        .clk(pclk),
        .reset(reset),
        .clear(~warmup_done),
        .cfg_we(cfg_filter_we),
        .cfg_filter_n(cfg_filter_n),
        .in_valid(warmup_done),
        .in_ch0(ides_bytes[7:0]),
        .in_ch1(ides_bytes[15:8]),
        .in_ch2(ides_bytes[23:16]),
        .in_ch3(ides_bytes[31:24]),
        .byte_valid(filtered_byte_valid),
        .byte_ch0(filtered_byte_ch0),
        .byte_ch1(filtered_byte_ch1),
        .byte_ch2(filtered_byte_ch2),
        .byte_ch3(filtered_byte_ch3),
        .active_filter_n(active_filter_n)
    );

    reg        word_valid_q;
    reg [31:0] word_data_q;
    reg        ram_wr_en;
    reg [8:0]  ram_wr_addr;
    reg [35:0] ram_wr_data;
    reg [1:0]  wr_slot;
    reg [6:0]  wr_index;
    reg [8:0]  rd_addr;
    reg        rd_enable;
    wire [35:0] rd_data;

    la_board_sdp36 raw_ring (
        .clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );
    assign raw_tap = ^{rd_data, rd_addr};

    initial begin
        word_valid_q = 1'b0;
        word_data_q = 32'd0;
        ram_wr_en = 1'b0;
        ram_wr_addr = 9'd0;
        ram_wr_data = 36'd0;
        wr_slot = 2'd0;
        wr_index = 7'd0;
        rd_addr = 9'd0;
        rd_enable = 1'b0;
        warmup_count = 4'd0;
        warmup_done = 1'b0;
        block_count = 16'd0;
        digest = {16'hcafe, 14'd0, GROUP_ID};
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            word_valid_q <= 1'b0;
            word_data_q <= 32'd0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 36'd0;
            wr_slot <= 2'd0;
            wr_index <= 7'd0;
            rd_addr <= 9'd0;
            rd_enable <= 1'b0;
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
            block_count <= 16'd0;
            digest <= {16'hcafe, 14'd0, GROUP_ID};
        end else begin
            if (!warmup_done) begin
                warmup_count <= warmup_count + 4'd1;
                if (warmup_count == 4'd15) begin
                    warmup_done <= 1'b1;
                end
            end

            word_valid_q <= word_valid;
            word_data_q <= word_data;
            ram_wr_en <= word_valid_q;
            ram_wr_addr <= {wr_slot, wr_index};
            ram_wr_data <= {GROUP_ID, wr_slot, word_data_q};

            if (rd_enable) begin
                rd_addr <= rd_addr + 9'd1;
            end

            if (word_valid_q) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          word_data_q ^
                          {23'd0, wr_slot, wr_index};
                if (wr_index == 7'd127) begin
                    wr_index <= 7'd0;
                    wr_slot <= wr_slot + 2'd1;
                    block_count <= block_count + 16'd1;
                    rd_enable <= 1'b1;
                end else begin
                    wr_index <= wr_index + 7'd1;
                end
            end
        end
    end
endmodule

module hb_rpll2_2dcs_frontend_ring_probe_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [1:0]  bank33_anchor,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_h_500;
    wire fclk_l_320;
    wire pll_h_clkoutd_unused;
    wire lock_h;
    wire lock_l;

    gowin_rpll_50m_to_500m rpll_h (
        .clkin(osc_50m),
        .clkout(fclk_h_500),
        .clkoutd(pll_h_clkoutd_unused),
        .lock(lock_h)
    );

    hb_rpll_50m_to_320m rpll_l (
        .clkin(osc_50m),
        .clkout(fclk_l_320),
        .lock(lock_l)
    );

    wire clocks_ready = lock_h & lock_l;
    wire split_reset = reset | ~clocks_ready;
    wire fclk_4ch;
    wire pclk_4ch;
    wire fclk_12ch;
    wire pclk_12ch;

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b1)) cluster_4ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_4ch),
        .cluster_pclk(pclk_4ch)
    );

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b1)) cluster_12ch (
        .fclk_h(fclk_h_500),
        .fclk_l(fclk_l_320),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_12ch),
        .cluster_pclk(pclk_12ch)
    );

    wire [15:0] blocks0;
    wire [15:0] blocks1;
    wire [15:0] blocks2;
    wire [15:0] blocks3;
    wire [31:0] digest0;
    wire [31:0] digest1;
    wire [31:0] digest2;
    wire [31:0] digest3;
    wire raw_tap0;
    wire raw_tap1;
    wire raw_tap2;
    wire raw_tap3;

    hb_frontend_ring_group4 #(.GROUP_ID(2'd0), .FILTER_DIV(1)) group0 (
        .fclk(fclk_4ch),
        .pclk(pclk_4ch),
        .reset(split_reset),
        .cfg_filter_we(1'b0),
        .cfg_filter_n(17'd1),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .block_count(blocks0),
        .digest(digest0),
        .active_filter_n(),
        .raw_tap(raw_tap0)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd1), .FILTER_DIV(8)) group1 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(1'b0),
        .cfg_filter_n(17'd8),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(la_ref_n[7:4]),
        .block_count(blocks1),
        .digest(digest1),
        .active_filter_n(),
        .raw_tap(raw_tap1)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd2), .FILTER_DIV(1)) group2 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(1'b0),
        .cfg_filter_n(17'd1),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(la_ref_n[11:8]),
        .block_count(blocks2),
        .digest(digest2),
        .active_filter_n(),
        .raw_tap(raw_tap2)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd3), .FILTER_DIV(8)) group3 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(1'b0),
        .cfg_filter_n(17'd8),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(la_ref_n[15:12]),
        .block_count(blocks3),
        .digest(digest3),
        .active_filter_n(),
        .raw_tap(raw_tap3)
    );

    assign status[0] = lock_h;
    assign status[1] = lock_l;
    assign status[2] = clocks_ready;
    assign status[3] = |blocks0;
    assign status[4] = |blocks1;
    assign status[5] = |blocks2;
    assign status[6] = |blocks3;
    assign status[7] = ^{digest0, digest1, digest2, digest3, raw_tap0, raw_tap1, raw_tap2, raw_tap3};
    assign bank33_anchor[0] = digest2[5] ^ blocks2[0]; // Bank2 LVCMOS33 anchor.
    assign bank33_anchor[1] = digest0[5] ^ blocks0[0]; // Bank3 LVCMOS33 anchor.
endmodule

module hb_rpll2_r800_r640_rate_frontend_pr_top #(
    parameter [11:0] CFG_PERIOD = 12'h3ff
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [1:0]  bank33_anchor,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_800;
    wire fclk_640;
    wire lock_800;
    wire lock_640;

    hb_rpll_50m_to_400m rpll_800 (
        .clkin(osc_50m),
        .clkout(fclk_800),
        .lock(lock_800)
    );

    hb_rpll_50m_to_320m rpll_640 (
        .clkin(osc_50m),
        .clkout(fclk_640),
        .lock(lock_640)
    );

    wire clocks_ready = lock_800 & lock_640;
    wire split_reset = reset | ~clocks_ready;
    wire fclk_4ch;
    wire pclk_4ch;
    wire fclk_12ch;
    wire pclk_12ch;

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b1)) cluster_4ch (
        .fclk_h(fclk_800),
        .fclk_l(fclk_640),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_4ch),
        .cluster_pclk(pclk_4ch)
    );

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b0)) cluster_12ch (
        .fclk_h(fclk_800),
        .fclk_l(fclk_640),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_12ch),
        .cluster_pclk(pclk_12ch)
    );

    reg [11:0] cfg_count_4ch;
    reg [11:0] cfg_count_12ch;
    reg [5:0]  rate_idx_4ch;
    reg [5:0]  rate_idx_12ch;
    reg        cfg_we_4ch;
    reg        cfg_we_12ch;
    reg [16:0] cfg_filter_n_4ch;
    reg [16:0] cfg_filter_n_12ch;

    initial begin
        cfg_count_4ch = 12'd0;
        cfg_count_12ch = 12'd0;
        rate_idx_4ch = 6'd0;
        rate_idx_12ch = 6'd0;
        cfg_we_4ch = 1'b0;
        cfg_we_12ch = 1'b0;
        cfg_filter_n_4ch = 17'd1;
        cfg_filter_n_12ch = 17'd1;
    end

    function [16:0] r800_probe_filter_n;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: r800_probe_filter_n = 17'd1;
                3'd1: r800_probe_filter_n = 17'd2;
                3'd2: r800_probe_filter_n = 17'd4;
                3'd3: r800_probe_filter_n = 17'd8;
                3'd4: r800_probe_filter_n = 17'd40;
                3'd5: r800_probe_filter_n = 17'd800;
                3'd6: r800_probe_filter_n = 17'd10000;
                default: r800_probe_filter_n = 17'd80000;
            endcase
        end
    endfunction

    function [16:0] r640_probe_filter_n;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: r640_probe_filter_n = 17'd1;
                3'd1: r640_probe_filter_n = 17'd2;
                3'd2: r640_probe_filter_n = 17'd4;
                3'd3: r640_probe_filter_n = 17'd8;
                3'd4: r640_probe_filter_n = 17'd32;
                3'd5: r640_probe_filter_n = 17'd640;
                3'd6: r640_probe_filter_n = 17'd8000;
                default: r640_probe_filter_n = 17'd64000;
            endcase
        end
    endfunction

    always @(posedge pclk_4ch or posedge split_reset) begin
        if (split_reset) begin
            cfg_count_4ch <= 12'd0;
            rate_idx_4ch <= 6'd0;
            cfg_filter_n_4ch <= 17'd1;
            cfg_we_4ch <= 1'b1;
        end else begin
            cfg_we_4ch <= 1'b0;
            cfg_count_4ch <= cfg_count_4ch + 12'd1;
            if (cfg_count_4ch == CFG_PERIOD) begin
                cfg_count_4ch <= 12'd0;
                rate_idx_4ch <= (rate_idx_4ch == 6'd7) ? 6'd0 : (rate_idx_4ch + 6'd1);
                cfg_filter_n_4ch <= r800_probe_filter_n((rate_idx_4ch == 6'd7) ? 3'd0 : (rate_idx_4ch[2:0] + 3'd1));
                cfg_we_4ch <= 1'b1;
            end
        end
    end

    always @(posedge pclk_12ch or posedge split_reset) begin
        if (split_reset) begin
            cfg_count_12ch <= 12'd0;
            rate_idx_12ch <= 6'd0;
            cfg_filter_n_12ch <= 17'd1;
            cfg_we_12ch <= 1'b1;
        end else begin
            cfg_we_12ch <= 1'b0;
            cfg_count_12ch <= cfg_count_12ch + 12'd1;
            if (cfg_count_12ch == CFG_PERIOD) begin
                cfg_count_12ch <= 12'd0;
                rate_idx_12ch <= (rate_idx_12ch == 6'd7) ? 6'd0 : (rate_idx_12ch + 6'd1);
                cfg_filter_n_12ch <= r640_probe_filter_n((rate_idx_12ch == 6'd7) ? 3'd0 : (rate_idx_12ch[2:0] + 3'd1));
                cfg_we_12ch <= 1'b1;
            end
        end
    end

    wire [15:0] blocks0;
    wire [15:0] blocks1;
    wire [15:0] blocks2;
    wire [15:0] blocks3;
    wire [31:0] digest0;
    wire [31:0] digest1;
    wire [31:0] digest2;
    wire [31:0] digest3;
    wire [16:0] active_n0;
    wire [16:0] active_n1;
    wire [16:0] active_n2;
    wire [16:0] active_n3;
    wire raw_tap0;
    wire raw_tap1;
    wire raw_tap2;
    wire raw_tap3;

    hb_frontend_ring_group4 #(.GROUP_ID(2'd0), .FILTER_DIV(1)) group0 (
        .fclk(fclk_4ch),
        .pclk(pclk_4ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_4ch),
        .cfg_filter_n(cfg_filter_n_4ch),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .block_count(blocks0),
        .digest(digest0),
        .active_filter_n(active_n0),
        .raw_tap(raw_tap0)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd1), .FILTER_DIV(1)) group1 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(la_ref_n[7:4]),
        .block_count(blocks1),
        .digest(digest1),
        .active_filter_n(active_n1),
        .raw_tap(raw_tap1)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd2), .FILTER_DIV(1)) group2 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(la_ref_n[11:8]),
        .block_count(blocks2),
        .digest(digest2),
        .active_filter_n(active_n2),
        .raw_tap(raw_tap2)
    );

    hb_frontend_ring_group4 #(.GROUP_ID(2'd3), .FILTER_DIV(1)) group3 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(la_ref_n[15:12]),
        .block_count(blocks3),
        .digest(digest3),
        .active_filter_n(active_n3),
        .raw_tap(raw_tap3)
    );

    assign status[0] = lock_800;
    assign status[1] = lock_640;
    assign status[2] = clocks_ready;
    assign status[3] = cfg_we_4ch ^ cfg_we_12ch;
    assign status[4] = |blocks0;
    assign status[5] = |(blocks1 | blocks2 | blocks3);
    assign status[6] = ^{active_n0, active_n1, active_n2, active_n3};
    assign status[7] = ^{digest0, digest1, digest2, digest3,
                         raw_tap0, raw_tap1, raw_tap2, raw_tap3,
                         rate_idx_4ch, rate_idx_12ch};
    assign bank33_anchor[0] = digest2[4] ^ active_n2[3]; // Bank2 LVCMOS33 anchor.
    assign bank33_anchor[1] = digest0[4] ^ active_n0[3]; // Bank3 LVCMOS33 anchor.
endmodule

`timescale 1ns / 1ps

// Fixed 80 MHz sample clock derived only from the external 50 MHz reference.
// RESET_P guarantees that the PLL outputs are low while the IDES and CLKDIV
// resets are released. The PLL is started only after that stopped-clock gap.
module pb_sample_clock_fixed_80_ext_qualified_20260720 #(
    parameter integer LOCK_STABLE_CYCLES = 100000,
    parameter integer STOP_CYCLES = 4,
    parameter integer PRESTART_CYCLES = 4
) (
    input  wire ref_clk_50m,
    input  wire reset,
    output wire sample_fclk,
    output wire sample_pclk,
    output wire sample_io_reset,
    output wire pll_lock,
    output wire ready
);
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;
    localparam [15:0] STOP_LAST_U16 = STOP_CYCLES - 1;
    localparam [15:0] PRESTART_LAST_U16 = PRESTART_CYCLES - 1;
    localparam [1:0] ST_STOP = 2'd0;
    localparam [1:0] ST_PRESTART = 2'd1;
    localparam [1:0] ST_LOCK = 2'd2;
    localparam [1:0] ST_RUN = 2'd3;

    reg [1:0] start_state = ST_STOP;
    reg [15:0] start_count = 16'd0;
    reg pll_reset_q = 1'b1;
    reg pll_power_down_q = 1'b1;
    reg sample_io_reset_q = 1'b1;

    wire sample_fclk_raw;
    wire pll_lock_raw;

`ifdef SIM
    reg sample_fclk_free_r = 1'b0;
    reg pll_lock_r = 1'b0;
    always #6.25 sample_fclk_free_r = ~sample_fclk_free_r;
    always @(posedge ref_clk_50m or posedge pll_power_down_q) begin
        if (pll_power_down_q || pll_reset_q)
            pll_lock_r <= 1'b0;
        else
            pll_lock_r <= 1'b1;
    end
    assign sample_fclk_raw = pll_power_down_q ?
                              1'b0 : sample_fclk_free_r;
    assign pll_lock_raw = pll_lock_r;
`else
    wire sample_clkoutp_unused;
    wire sample_clkoutd_unused;
    wire sample_clkoutd3_unused;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;
    rPLL u_sample_rpll (
        .CLKOUT(sample_fclk_raw),
        .LOCK(pll_lock_raw),
        .CLKOUTP(sample_clkoutp_unused),
        .CLKOUTD(sample_clkoutd_unused),
        .CLKOUTD3(sample_clkoutd3_unused),
        .RESET(pll_reset_q),
        .RESET_P(pll_power_down_q),
        .CLKIN(ref_clk_50m),
        .CLKFB(gw_gnd),
        .FBDSEL({6{gw_gnd}}),
        .IDSEL({6{gw_gnd}}),
        .ODSEL({6{gw_gnd}}),
        .PSDA({4{gw_gnd}}),
        .DUTYDA({4{gw_gnd}}),
        .FDLY({4{gw_vcc}})
    );
    defparam u_sample_rpll.FCLKIN = "50";
    defparam u_sample_rpll.DYN_IDIV_SEL = "false";
    defparam u_sample_rpll.IDIV_SEL = 4;
    defparam u_sample_rpll.DYN_FBDIV_SEL = "false";
    defparam u_sample_rpll.FBDIV_SEL = 7;
    defparam u_sample_rpll.DYN_ODIV_SEL = "false";
    defparam u_sample_rpll.ODIV_SEL = 8;
    defparam u_sample_rpll.PSDA_SEL = "0000";
    defparam u_sample_rpll.DYN_DA_EN = "false";
    defparam u_sample_rpll.DUTYDA_SEL = "1000";
    defparam u_sample_rpll.CLKOUT_FT_DIR = 1'b1;
    defparam u_sample_rpll.CLKOUTP_FT_DIR = 1'b1;
    defparam u_sample_rpll.CLKOUT_DLY_STEP = 0;
    defparam u_sample_rpll.CLKOUTP_DLY_STEP = 0;
    defparam u_sample_rpll.CLKFB_SEL = "internal";
    defparam u_sample_rpll.CLKOUT_BYPASS = "false";
    defparam u_sample_rpll.CLKOUTP_BYPASS = "false";
    defparam u_sample_rpll.CLKOUTD_BYPASS = "false";
    defparam u_sample_rpll.DYN_SDIV_SEL = 4;
    defparam u_sample_rpll.CLKOUTD_SRC = "CLKOUT";
    defparam u_sample_rpll.CLKOUTD3_SRC = "CLKOUT";
    defparam u_sample_rpll.DEVICE = "GW1N-4B";
`endif

    assign sample_fclk = sample_fclk_raw;
    assign pll_lock = pll_lock_raw;
    assign sample_io_reset = sample_io_reset_q;

    wire lock_counter_reset = reset || pll_power_down_q || !pll_lock_raw;
    reg lock_meta = 1'b0;
    reg lock_sync = 1'b0;
    reg [16:0] lock_stable_count = 17'd0;
    wire lock_qualified =
        lock_stable_count == LOCK_STABLE_CYCLES_U17;
    always @(posedge ref_clk_50m or posedge lock_counter_reset) begin
        if (lock_counter_reset) begin
            lock_meta <= 1'b0;
            lock_sync <= 1'b0;
            lock_stable_count <= 17'd0;
        end else begin
            lock_meta <= pll_lock_raw;
            lock_sync <= lock_meta;
            if (!lock_sync)
                lock_stable_count <= 17'd0;
            else if (!lock_qualified)
                lock_stable_count <= lock_stable_count + 17'd1;
        end
    end

    wire running_lock_fault = (start_state == ST_RUN) && !pll_lock_raw;
    always @(posedge ref_clk_50m or posedge reset or
             posedge running_lock_fault) begin
        if (reset || running_lock_fault) begin
            start_state <= ST_STOP;
            start_count <= 16'd0;
            pll_reset_q <= 1'b1;
            pll_power_down_q <= 1'b1;
            sample_io_reset_q <= 1'b1;
        end else begin
            case (start_state)
                ST_STOP: begin
                    pll_reset_q <= 1'b1;
                    pll_power_down_q <= 1'b1;
                    sample_io_reset_q <= 1'b1;
                    if (start_count == STOP_LAST_U16) begin
                        sample_io_reset_q <= 1'b0;
                        start_count <= 16'd0;
                        start_state <= ST_PRESTART;
                    end else begin
                        start_count <= start_count + 16'd1;
                    end
                end
                ST_PRESTART: begin
                    sample_io_reset_q <= 1'b0;
                    if (start_count == PRESTART_LAST_U16) begin
                        pll_reset_q <= 1'b0;
                        pll_power_down_q <= 1'b0;
                        start_count <= 16'd0;
                        start_state <= ST_LOCK;
                    end else begin
                        start_count <= start_count + 16'd1;
                    end
                end
                ST_LOCK: begin
                    if (lock_qualified)
                        start_state <= ST_RUN;
                end
                default: begin
                    start_state <= ST_RUN;
                end
            endcase
        end
    end

    pb_clkdiv4_20260711 u_sample_pclk_div4 (
        .hclkin(sample_fclk),
        .reset(sample_io_reset_q),
        .clkout(sample_pclk)
    );

    reg pclk_seen = 1'b0;
    always @(posedge sample_pclk or posedge sample_io_reset_q) begin
        if (sample_io_reset_q)
            pclk_seen <= 1'b0;
        else
            pclk_seen <= 1'b1;
    end

    reg pclk_seen_meta = 1'b0;
    reg pclk_seen_sync = 1'b0;
    always @(posedge ref_clk_50m or posedge sample_io_reset_q) begin
        if (sample_io_reset_q) begin
            pclk_seen_meta <= 1'b0;
            pclk_seen_sync <= 1'b0;
        end else begin
            pclk_seen_meta <= pclk_seen;
            pclk_seen_sync <= pclk_seen_meta;
        end
    end

    assign ready = (start_state == ST_RUN) && lock_qualified &&
                   pclk_seen_sync && !sample_io_reset_q;

    initial begin
        if (LOCK_STABLE_CYCLES < 1 || LOCK_STABLE_CYCLES > 131071 ||
            STOP_CYCLES < 1 || PRESTART_CYCLES < 1)
            $error("Clock qualification parameter is outside its supported range");
    end
endmodule

`timescale 1ns / 1ps

// The 50 MHz oscillator is only the sample-rPLL reference.  Configuration,
// lock qualification, and the register-facing status all live in ctrl_clk.
module pb_sample_clock_ctrl_80_20260712 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire       ref_clk_50m,
    input  wire       ctrl_clk,
    input  wire       ctrl_reset,
    input  wire [7:0] pll_idsel_shadow,
    input  wire [7:0] pll_fbdsel_shadow,
    input  wire [7:0] pll_odsel_shadow,
    input  wire       pll_reconfig_req_toggle,
    input  wire       fclk_div_path,

    output wire       pll_clkout,
    output wire       pll_clkoutd,
    output wire       sample_fclk,
    output wire       sample_pclk,
    output wire       sample_io_reset,
    output wire       pll_raw_lock,
    output wire       pll_reset,
    output wire       pll_busy,
    output wire       pll_ready,
    output reg [16:0] lock_stable_count,
    output reg        path_reset_active
);
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;
    localparam [9:0] PATH_RESET_CYCLES = 10'd512;

    reg [15:0] reset_count;
    reg req_seen;
    reg [5:0] idsel_q;
    reg [5:0] fbdsel_q;
    reg [5:0] odsel_q;
    reg fclk_div_path_q;
    reg [9:0] path_reset_count;
    reg pll_lock_meta;
    reg pll_lock_sync;
    reg io_reset_hold_q;
    reg dcs_run_q;
    reg [1:0] io_release_count;

    wire [5:0] idsel_w = pll_idsel_shadow[5:0];
    wire [5:0] fbdsel_w = pll_fbdsel_shadow[5:0];
    wire [5:0] odsel_w = pll_odsel_shadow[5:0];
    wire param_changed = (idsel_q != idsel_w) ||
                         (fbdsel_q != fbdsel_w) ||
                         (odsel_q != odsel_w);
    wire path_changed = (fclk_div_path_q != fclk_div_path);
    wire restart_event = (pll_reconfig_req_toggle != req_seen) ||
                         param_changed || path_changed;
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES_U17);
    wire sample_stop_async = ctrl_reset || !pll_raw_lock;
    wire selected_pll_clock = fclk_div_path_q ? pll_clkoutd : pll_clkout;
    wire [3:0] target_fclk_dcs_sel = fclk_div_path_q ?
        4'b0010 : 4'b0001;
    wire [3:0] fclk_dcs_sel = dcs_run_q ?
        target_fclk_dcs_sel : 4'b0100;

    assign pll_reset = ctrl_reset || (reset_count != 16'd0);
    assign sample_io_reset = io_reset_hold_q || pll_reset || !pll_raw_lock;
    assign pll_busy = !pll_ready;
    assign pll_ready = dcs_run_q && !sample_io_reset && pll_lock_sync &&
                       lock_stable && !path_reset_active;

    pb_rpll_sdiv4_dyn_20260711 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(20)
    ) u_sample_rpll (
        .clkin(ref_clk_50m),
        .reset(pll_reset),
        .idsel(idsel_q),
        .fbdsel(fbdsel_q),
        .odsel(odsel_q),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_raw_lock)
    );

`ifdef SIM
    // The hardware DCS holds its output low in FALLING mode while CLK2 is
    // selected. Keep the same stop/start contract in functional simulation.
    assign sample_fclk = dcs_run_q ? selected_pll_clock : 1'b0;
`else
    wire gw_gnd = 1'b0;

    DCS u_fclk_dcs (
        .CLKOUT(sample_fclk),
        .CLK0(pll_clkout),
        .CLK1(pll_clkoutd),
        .CLK2(gw_gnd),
        .CLK3(gw_gnd),
        .CLKSEL(fclk_dcs_sel),
        .SELFORCE(gw_gnd)
    );
    defparam u_fclk_dcs.DCS_MODE = "FALLING";
`endif

    pb_clkdiv4_20260711 u_pclk_div4 (
        .hclkin(sample_fclk),
        .reset(sample_io_reset),
        .clkout(sample_pclk)
    );

    // A raw lock drop clears both stages immediately. This prevents a short
    // lock outage from reusing the pre-fault synchronized-high state.
    always @(posedge ctrl_clk or posedge sample_stop_async) begin
        if (sample_stop_async) begin
            pll_lock_meta <= 1'b0;
            pll_lock_sync <= 1'b0;
        end else begin
            pll_lock_meta <= pll_raw_lock;
            pll_lock_sync <= pll_lock_meta;
        end
    end

    // RESET assertion is asynchronous to the sample clocks. Its release is
    // deliberately performed while DCS selects the grounded input. Four full
    // ctrl_clk periods then elapse before the first sample clock is admitted.
    always @(posedge ctrl_clk or posedge sample_stop_async) begin
        if (sample_stop_async) begin
            io_reset_hold_q <= 1'b1;
            dcs_run_q <= 1'b0;
            io_release_count <= 2'd0;
        end else if (restart_event || pll_reset || !pll_lock_sync ||
                     !lock_stable || path_reset_active) begin
            io_reset_hold_q <= 1'b1;
            dcs_run_q <= 1'b0;
            io_release_count <= 2'd0;
        end else if (io_reset_hold_q) begin
            io_reset_hold_q <= 1'b0;
            dcs_run_q <= 1'b0;
            io_release_count <= 2'd0;
        end else if (!dcs_run_q) begin
            if (io_release_count == 2'd3) begin
                dcs_run_q <= 1'b1;
            end else begin
                io_release_count <= io_release_count + 2'd1;
            end
        end
    end

    always @(posedge ctrl_clk or posedge ctrl_reset) begin
        if (ctrl_reset) begin
            reset_count <= RESET_HOLD_CYCLES_U16;
            req_seen <= 1'b0;
            idsel_q <= 6'd63;
            fbdsel_q <= 6'd56;
            odsel_q <= 6'h3f;
            fclk_div_path_q <= 1'b0;
            path_reset_count <= PATH_RESET_CYCLES;
            path_reset_active <= 1'b1;
            lock_stable_count <= 17'd0;
        end else begin
            if ((pll_reconfig_req_toggle != req_seen) || param_changed) begin
                req_seen <= pll_reconfig_req_toggle;
                idsel_q <= idsel_w;
                fbdsel_q <= fbdsel_w;
                odsel_q <= odsel_w;
                reset_count <= RESET_HOLD_CYCLES_U16;
                path_reset_count <= PATH_RESET_CYCLES;
                path_reset_active <= 1'b1;
                lock_stable_count <= 17'd0;
            end else if (reset_count != 16'd0) begin
                reset_count <= reset_count - 16'd1;
            end

            if (path_changed) begin
                fclk_div_path_q <= fclk_div_path;
                path_reset_count <= PATH_RESET_CYCLES;
                path_reset_active <= 1'b1;
            end else if (path_reset_count != 10'd0) begin
                path_reset_count <= path_reset_count - 10'd1;
                path_reset_active <= 1'b1;
            end else begin
                path_reset_active <= 1'b0;
            end

            if (pll_reset || !pll_lock_sync || path_reset_active) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end
        end
    end
endmodule

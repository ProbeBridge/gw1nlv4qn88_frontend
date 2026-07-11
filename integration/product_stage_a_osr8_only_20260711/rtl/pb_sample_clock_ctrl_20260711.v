`timescale 1ns / 1ps

module pb_sample_clock_ctrl_20260711 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire        sys_clk,
    input  wire        sys_reset,
    input  wire [7:0]  pll_idsel_shadow,
    input  wire [7:0]  pll_fbdsel_shadow,
    input  wire [7:0]  pll_odsel_shadow,
    input  wire        pll_reconfig_req_toggle,

    output wire        sample_fclk,
    output wire        sample_pclk,
    output wire        pll_raw_lock,
    output wire        pll_reset,
    output wire        pll_busy,
    output wire        pll_ready,
    output reg  [16:0] lock_stable_count
);
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;

    reg [15:0] reset_count;
    reg req_seen;
    reg [5:0] idsel_q;
    reg [5:0] fbdsel_q;
    reg [5:0] odsel_q;

    wire [5:0] idsel_w = pll_idsel_shadow[5:0];
    wire [5:0] fbdsel_w = pll_fbdsel_shadow[5:0];
    wire [5:0] odsel_w = pll_odsel_shadow[5:0];
    wire param_changed = (idsel_q != idsel_w) ||
                         (fbdsel_q != fbdsel_w) ||
                         (odsel_q != odsel_w);
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES_U17);

    wire pll_clkout;
    wire pll_clkoutd;

    assign pll_reset = sys_reset || (reset_count != 16'd0);
    assign pll_busy = pll_reset || !pll_raw_lock || !lock_stable;
    assign pll_ready = !sys_reset && pll_raw_lock && lock_stable && !pll_reset;
    assign sample_fclk = pll_clkout;
    assign sample_pclk = pll_clkoutd;

    pb_rpll_sdiv4_dyn_20260711 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(4)
    ) u_sample_rpll (
        .clkin(sys_clk),
        .reset(pll_reset),
        .idsel(idsel_q),
        .fbdsel(fbdsel_q),
        .odsel(odsel_q),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_raw_lock)
    );

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            reset_count <= RESET_HOLD_CYCLES_U16;
            req_seen <= 1'b0;
            idsel_q <= 6'd63;
            fbdsel_q <= 6'd56;
            odsel_q <= 6'h3f;
            lock_stable_count <= 17'd0;
        end else begin
            if ((pll_reconfig_req_toggle != req_seen) || param_changed) begin
                req_seen <= pll_reconfig_req_toggle;
                idsel_q <= idsel_w;
                fbdsel_q <= fbdsel_w;
                odsel_q <= odsel_w;
                reset_count <= RESET_HOLD_CYCLES_U16;
                lock_stable_count <= 17'd0;
            end else if (reset_count != 16'd0) begin
                reset_count <= reset_count - 16'd1;
            end

            if (pll_reset || !pll_raw_lock) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end
        end
    end
endmodule

`timescale 1ns / 1ps

module pb_fast_clock_125_20260711 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire        sys_clk,
    input  wire        sys_reset,
    output wire        fast_clk,
    output wire        fast_raw_lock,
    output wire        fast_reset,
    output wire        fast_ready,
    output reg  [16:0] lock_stable_count
);
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;

    reg [15:0] reset_count;
    wire unused_clkoutd;
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES_U17);

    assign fast_reset = sys_reset || (reset_count != 16'd0);
    assign fast_ready = !sys_reset && fast_raw_lock && lock_stable && !fast_reset;

    pb_rpll_sdiv4_dyn_20260711 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(4)
    ) u_fast_rpll (
        .clkin(sys_clk),
        .reset(fast_reset),
        .idsel(6'd62),   // IDIV=2
        .fbdsel(6'd59),  // FBDIV=5, 50 MHz * 5 / 2 = 125 MHz
        .odsel(6'h3e),   // ODIV=4, FVCO=500 MHz
        .clkout(fast_clk),
        .clkoutd(unused_clkoutd),
        .lock(fast_raw_lock)
    );

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            reset_count <= RESET_HOLD_CYCLES_U16;
            lock_stable_count <= 17'd0;
        end else begin
            if (reset_count != 16'd0) begin
                reset_count <= reset_count - 16'd1;
            end

            if (fast_reset || !fast_raw_lock) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end
        end
    end
endmodule

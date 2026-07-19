`timescale 1ns / 1ps

// First-board validation clock: fixed 80 MHz IDES FCLK and 20 MHz PCLK.
module pb_sample_clock_fixed_80_20260719 (
    input  wire ref_clk_50m,
    input  wire reset,
    output wire sample_fclk,
    output wire sample_pclk,
    output wire sample_io_reset,
    output wire pll_lock,
    output wire ready
);
    pb_rpll_sdiv4_dyn_20260711 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(4)
    ) u_sample_rpll (
        .clkin(ref_clk_50m),
        .reset(reset),
        .idsel(6'h3b),  // IDIV=5
        .fbdsel(6'h38), // FBDIV=8: 50 * 8 / 5 = 80 MHz
        .odsel(6'h3c),  // ODIV=8: 640 MHz VCO
        .clkout(sample_fclk),
        .clkoutd(),
        .lock(pll_lock)
    );

    wire clock_stop = reset || !pll_lock;
    reg sample_div_reset_meta = 1'b1;
    reg sample_div_reset_sync = 1'b1;
    reg [2:0] sample_div_release_q = 3'b000;
    always @(posedge sample_fclk) begin
        sample_div_reset_meta <= clock_stop;
        sample_div_reset_sync <= sample_div_reset_meta;
        if (sample_div_reset_sync)
            sample_div_release_q <= 3'b000;
        else
            sample_div_release_q <=
                {sample_div_release_q[1:0], 1'b1};
    end
    wire sample_div_reset = !sample_div_release_q[2];

    pb_clkdiv4_20260711 u_sample_pclk_div4 (
        .hclkin(sample_fclk),
        .reset(sample_div_reset),
        .clkout(sample_pclk)
    );

    reg [2:0] pclk_reset_pipe = 3'b111;
    always @(posedge sample_pclk or posedge sample_div_reset) begin
        if (sample_div_reset)
            pclk_reset_pipe <= 3'b111;
        else
            pclk_reset_pipe <= {pclk_reset_pipe[1:0], 1'b0};
    end
    wire pclk_reset_hold = pclk_reset_pipe[2];

    // IDES8 RESET is asynchronous. Deassert it through two rising-edge stages
    // so the final reset net has a complete FCLK period before the next edge
    // checked by the primitive's recovery timing arc.
    reg [1:0] ides_reset_pipe = 2'b11;
    always @(posedge sample_fclk or posedge pclk_reset_hold) begin
        if (pclk_reset_hold)
            ides_reset_pipe <= 2'b11;
        else
            ides_reset_pipe <= {ides_reset_pipe[0], 1'b0};
    end

    assign sample_io_reset = ides_reset_pipe[1];
    assign ready = pll_lock && sample_div_release_q[2] && !sample_io_reset;
endmodule

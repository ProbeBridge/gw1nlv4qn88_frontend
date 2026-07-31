`timescale 1ns / 1ps

module pb_lv9_sample_clock_dyn_sdiv4_20260730 #(
    parameter [5:0] DEFAULT_IDSEL = 6'd63,
    parameter [5:0] DEFAULT_FBDSEL = 6'd56,
    parameter [5:0] DEFAULT_ODSEL = 6'h3f,
    parameter real SIM_FCLK_HALF_NS = 1.25,
    parameter real SIM_PCLK_HALF_NS = 5.00,
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000,
    parameter integer WARMUP_PCLK_CYCLES = 16,
    parameter integer SIM_LOCK_REF_CYCLES = 3
) (
    input  wire       ref_clk_50m,
    input  wire       reset,
    input  wire       capture_run,

    input  wire       cfg_apply,
    input  wire [5:0] cfg_idsel,
    input  wire [5:0] cfg_fbdsel,
    input  wire [5:0] cfg_odsel,

    output wire       sample_fclk,
    output wire       sample_pclk,
    output wire       sample_reset,
    output wire       clock_ready,
    output wire       capture_ready,
    output wire       pll_raw_lock,
    output wire       pll_reset,
    output wire       busy,

    output reg        cfg_accepted,
    output reg        cfg_rejected,
    output reg  [5:0] active_idsel,
    output reg  [5:0] active_fbdsel,
    output reg  [5:0] active_odsel
);
    localparam [31:0] RESET_HOLD_CYCLES_U32 = RESET_HOLD_CYCLES;
    localparam [31:0] LOCK_STABLE_CYCLES_U32 = LOCK_STABLE_CYCLES;
    localparam [7:0] WARMUP_PCLK_CYCLES_U8 = WARMUP_PCLK_CYCLES;
    localparam [31:0] SIM_LOCK_REF_CYCLES_U32 = SIM_LOCK_REF_CYCLES;

    reg         cfg_apply_d;
    reg  [31:0] pll_reset_count;
    reg  [1:0]  pll_lock_sync;
    reg  [31:0] lock_stable_count;
    reg  [1:0]  lock_qualified_pclk_sync;
    reg  [7:0]  warmup_pclk_count;
    reg         warmup_done_pclk;
    reg  [1:0]  warmup_done_ref_sync;
    reg  [1:0]  sample_reset_pipe;

    wire pll_clkout;
    wire pll_clkoutd;
    wire cfg_apply_pulse = cfg_apply && !cfg_apply_d;
    wire pll_lock_seen = pll_lock_sync[1];
    wire lock_qualified =
        (LOCK_STABLE_CYCLES == 0) ? pll_lock_seen :
        (lock_stable_count >= LOCK_STABLE_CYCLES_U32);
    wire warmup_async_reset = reset || pll_reset || !pll_raw_lock;
    wire sample_reset_async =
        reset || pll_reset || !pll_raw_lock || !clock_ready || !capture_run;

    assign sample_fclk = pll_clkout;
    assign sample_pclk = pll_clkoutd;
    assign pll_reset = reset || (pll_reset_count != 32'd0);
    assign clock_ready =
        !reset && !pll_reset && lock_qualified && warmup_done_ref_sync[1];
    assign sample_reset = sample_reset_pipe[1];
    assign capture_ready = capture_run && clock_ready && !sample_reset;
    assign busy = !clock_ready;

    always @(posedge ref_clk_50m or posedge reset) begin
        if (reset) begin
            cfg_apply_d <= 1'b0;
            cfg_accepted <= 1'b0;
            cfg_rejected <= 1'b0;
            active_idsel <= DEFAULT_IDSEL;
            active_fbdsel <= DEFAULT_FBDSEL;
            active_odsel <= DEFAULT_ODSEL;
            pll_reset_count <= RESET_HOLD_CYCLES_U32;
        end else begin
            cfg_apply_d <= cfg_apply;
            cfg_accepted <= 1'b0;
            cfg_rejected <= 1'b0;

            if (cfg_apply_pulse) begin
                if (capture_run) begin
                    cfg_rejected <= 1'b1;
                end else begin
                    active_idsel <= cfg_idsel;
                    active_fbdsel <= cfg_fbdsel;
                    active_odsel <= cfg_odsel;
                    pll_reset_count <= RESET_HOLD_CYCLES_U32;
                    cfg_accepted <= 1'b1;
                end
            end else if (pll_reset_count != 32'd0) begin
                pll_reset_count <= pll_reset_count - 32'd1;
            end
        end
    end

    always @(posedge ref_clk_50m or posedge pll_reset) begin
        if (pll_reset) begin
            pll_lock_sync <= 2'b00;
        end else begin
            pll_lock_sync <= {pll_lock_sync[0], pll_raw_lock};
        end
    end

    always @(posedge ref_clk_50m or posedge pll_reset) begin
        if (pll_reset) begin
            lock_stable_count <= 32'd0;
        end else if (!pll_lock_seen) begin
            lock_stable_count <= 32'd0;
        end else if ((LOCK_STABLE_CYCLES != 0) &&
                     (lock_stable_count < LOCK_STABLE_CYCLES_U32)) begin
            lock_stable_count <= lock_stable_count + 32'd1;
        end
    end

    always @(posedge pll_clkoutd or posedge warmup_async_reset) begin
        if (warmup_async_reset) begin
            lock_qualified_pclk_sync <= 2'b00;
        end else begin
            lock_qualified_pclk_sync <=
                {lock_qualified_pclk_sync[0], lock_qualified};
        end
    end

    always @(posedge pll_clkoutd or posedge warmup_async_reset) begin
        if (warmup_async_reset) begin
            warmup_pclk_count <= 8'd0;
            warmup_done_pclk <= 1'b0;
        end else if (!lock_qualified_pclk_sync[1]) begin
            warmup_pclk_count <= 8'd0;
            warmup_done_pclk <= 1'b0;
        end else if (WARMUP_PCLK_CYCLES == 0) begin
            warmup_done_pclk <= 1'b1;
        end else if (!warmup_done_pclk) begin
            if (warmup_pclk_count >= (WARMUP_PCLK_CYCLES_U8 - 8'd1)) begin
                warmup_done_pclk <= 1'b1;
            end else begin
                warmup_pclk_count <= warmup_pclk_count + 8'd1;
            end
        end
    end

    always @(posedge ref_clk_50m or posedge warmup_async_reset) begin
        if (warmup_async_reset) begin
            warmup_done_ref_sync <= 2'b00;
        end else begin
            warmup_done_ref_sync <=
                {warmup_done_ref_sync[0], warmup_done_pclk};
        end
    end

    always @(posedge pll_clkoutd or posedge sample_reset_async) begin
        if (sample_reset_async) begin
            sample_reset_pipe <= 2'b11;
        end else begin
            sample_reset_pipe <= {sample_reset_pipe[0], 1'b0};
        end
    end

`ifdef SIM
    reg        sim_fclk_r;
    reg        sim_pclk_r;
    reg        sim_lock_r;
    reg [31:0] sim_lock_count;

    initial begin
        sim_fclk_r = 1'b0;
        sim_pclk_r = 1'b0;
    end

    always #(SIM_FCLK_HALF_NS) sim_fclk_r = !sim_fclk_r;
    always #(SIM_PCLK_HALF_NS) sim_pclk_r = !sim_pclk_r;

    always @(posedge ref_clk_50m or posedge pll_reset) begin
        if (pll_reset) begin
            sim_lock_r <= 1'b0;
            sim_lock_count <= 32'd0;
        end else if (SIM_LOCK_REF_CYCLES == 0) begin
            sim_lock_r <= 1'b1;
        end else if (!sim_lock_r) begin
            if (sim_lock_count >= (SIM_LOCK_REF_CYCLES_U32 - 32'd1)) begin
                sim_lock_r <= 1'b1;
            end else begin
                sim_lock_count <= sim_lock_count + 32'd1;
            end
        end
    end

    assign pll_clkout = sim_fclk_r;
    assign pll_clkoutd = sim_pclk_r;
    assign pll_raw_lock = sim_lock_r;
`else
    pb_rpll_sdiv4_dyn_20260711 #(
        .DEVICE("GW1N-9C"),
        .SDIV_SEL(4)
    ) u_sample_rpll (
        .clkin(ref_clk_50m),
        .reset(pll_reset),
        .idsel(active_idsel),
        .fbdsel(active_fbdsel),
        .odsel(active_odsel),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_raw_lock)
    );
`endif
endmodule

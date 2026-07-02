`timescale 1ns/1ps

module la_output_fifo_parallel16_selftest_lq144 (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,

    output wire        par_clk,
    output reg         par_valid,
    output reg  [15:0] par_d,

    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor
);
    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire par_clk_d;
    wire reset = ~reset_n | ~pll_lock;

    reg [15:0] wr_counter;
    reg [7:0]  warmup_count;
    reg        feed_enable;

    wire fifo_full;
    wire fifo_empty;
    wire fifo_rd_valid;
    wire [17:0] fifo_rd_data;
    wire [9:0] fifo_level;
    wire fifo_wr_en = feed_enable && !fifo_full;
    wire fifo_rd_en = feed_enable && !fifo_empty;

    assign par_clk = par_clk_d;
    assign status_lock = pll_lock;
    assign status_overflow = fifo_full;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(par_clk_d)
    );

    wire fifo_almost_full_unused;

    la_sync_fifo18 #(
        .ALMOST_FULL_LEVEL(500)
    ) output_fifo (
        .clk(par_clk_d),
        .reset(reset),
        .wr_en(fifo_wr_en),
        .wr_data({2'b00, wr_counter}),
        .rd_en(fifo_rd_en),
        .rd_data(fifo_rd_data),
        .rd_valid(fifo_rd_valid),
        .full(fifo_full),
        .almost_full(fifo_almost_full_unused),
        .empty(fifo_empty),
        .level(fifo_level)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            wr_counter <= 16'd0;
            warmup_count <= 8'd0;
            feed_enable <= 1'b0;
        end else begin
            if (!feed_enable) begin
                warmup_count <= warmup_count + 8'd1;
                if (warmup_count == 8'h0f) begin
                    feed_enable <= 1'b1;
                end
            end else if (fifo_wr_en) begin
                wr_counter <= wr_counter + 16'd1;
            end
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            par_valid <= fifo_rd_valid;
            if (fifo_rd_valid) begin
                par_d <= fifo_rd_data[15:0] ^ {15'd0, test_mode};
            end
            status_input_xor <= status_input_xor ^ par_valid ^ par_d[0] ^
                                fifo_empty ^ fifo_full ^ fifo_level[0] ^
                                wr_counter[0];
        end
    end
endmodule

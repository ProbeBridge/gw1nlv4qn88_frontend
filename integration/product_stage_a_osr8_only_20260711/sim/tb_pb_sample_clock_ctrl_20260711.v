`timescale 1ns / 1ps

module tb_pb_sample_clock_ctrl_20260711;
    reg sys_clk = 1'b0;
    reg sys_reset = 1'b1;
    reg [7:0] pll_idsel_shadow = 8'h3f;
    reg [7:0] pll_fbdsel_shadow = 8'h38;
    reg [7:0] pll_odsel_shadow = 8'h3f;
    reg pll_reconfig_req_toggle = 1'b0;

    wire sample_fclk;
    wire sample_pclk;
    wire pll_raw_lock;
    wire pll_reset;
    wire pll_busy;
    wire pll_ready;
    wire [16:0] lock_stable_count;

    always #10 sys_clk = ~sys_clk;

    pb_sample_clock_ctrl_20260711 #(
        .RESET_HOLD_CYCLES(4),
        .LOCK_STABLE_CYCLES(8)
    ) dut (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .pll_raw_lock(pll_raw_lock),
        .pll_reset(pll_reset),
        .pll_busy(pll_busy),
        .pll_ready(pll_ready),
        .lock_stable_count(lock_stable_count)
    );

    task wait_ready;
        integer i;
        begin
            for (i = 0; i < 64; i = i + 1) begin
                @(posedge sys_clk);
                if (pll_ready && !pll_busy && pll_raw_lock) begin
                    disable wait_ready;
                end
            end
            if (!pll_ready || pll_busy || !pll_raw_lock) begin
                $fatal(1, "FAIL pll did not become ready: ready=%0d busy=%0d raw_lock=%0d count=%0d",
                       pll_ready, pll_busy, pll_raw_lock, lock_stable_count);
            end
        end
    endtask

    initial begin
        repeat (5) @(posedge sys_clk);
        sys_reset = 1'b0;
        wait_ready();

        pll_fbdsel_shadow = 8'h3c;
        pll_odsel_shadow = 8'h3e;
        pll_reconfig_req_toggle = ~pll_reconfig_req_toggle;
        @(posedge sys_clk);
        #1;
        if (!pll_busy) begin
            $fatal(1, "FAIL pll_busy did not assert after reconfig");
        end
        wait_ready();

        if (sample_fclk === 1'bx || sample_pclk === 1'bx) begin
            $fatal(1, "FAIL sample clocks unknown");
        end

        $display("PASS tb_pb_sample_clock_ctrl_20260711");
        $finish;
    end
endmodule

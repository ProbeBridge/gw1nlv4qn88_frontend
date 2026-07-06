`timescale 1ns/1ps

module tb_fpga_swd_phy_4x_pll_top;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg swdio_in = 1'b0;

    wire swclk;
    wire swdio_out;
    wire swdio_oe;
    wire [7:0] debug;

    real t0;
    real t1;
    real period_ns;
    integer errors = 0;

    always #10 osc_50m = ~osc_50m;

    fpga_swd_phy_4x_pll_pr_top dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .debug(debug)
    );

    always #4 swdio_in = ~swdio_in;

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_swd_phy_4x_pll_top.vcd");
        $dumpvars(0, tb_fpga_swd_phy_4x_pll_top);
`endif

        repeat (4) @(posedge osc_50m);
        reset_n = 1'b1;

        wait (dut.pll_lock === 1'b1);
        repeat (16) @(posedge dut.pclk);

        @(posedge swclk);
        t0 = $realtime;
        @(posedge swclk);
        t1 = $realtime;
        period_ns = t1 - t0;
        if ((period_ns < 12.45) || (period_ns > 12.55)) begin
            $display("FAIL swclk period %0.3f ns", period_ns);
            errors = errors + 1;
        end

        if (swdio_oe !== 1'b1 && swdio_oe !== 1'b0) begin
            $display("FAIL swdio_oe unknown");
            errors = errors + 1;
        end

        repeat (128) @(posedge dut.pclk);
        if (debug === 8'hxx) begin
            $display("FAIL debug unknown");
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_fpga_swd_phy_4x_pll_top swclk_period_ns=%0.3f", period_ns);
            $finish;
        end else begin
            $fatal(1, "FAIL tb_fpga_swd_phy_4x_pll_top errors=%0d", errors);
        end
    end
endmodule

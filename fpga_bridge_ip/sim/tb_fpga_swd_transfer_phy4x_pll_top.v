`timescale 1ns/1ps

module tb_fpga_swd_transfer_phy4x_pll_top;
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
    integer swclk_edges = 0;
    integer oe_release_seen = 0;
    integer oe_drive_seen = 0;

    always #10 osc_50m = ~osc_50m;

    fpga_swd_transfer_phy4x_pll_pr_top dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .debug(debug)
    );

    always @(posedge swclk) begin
        if (reset_n) begin
            swclk_edges = swclk_edges + 1;
        end
    end

    task fail_if;
        input condition;
        input [1023:0] msg;
        begin
            if (condition) begin
                $display("FAIL %0s", msg);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_swd_transfer_phy4x_pll_top.vcd");
        $dumpvars(0, tb_fpga_swd_transfer_phy4x_pll_top);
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
        fail_if((period_ns < 12.45) || (period_ns > 12.55),
                "swclk period is not 12.5 ns");

        repeat (512) begin
            @(posedge dut.pclk);
            if (swdio_oe === 1'b0) begin
                oe_release_seen = 1;
            end
            if (swdio_oe === 1'b1) begin
                oe_drive_seen = 1;
            end
            fail_if((^debug) === 1'bx, "debug contains unknown bit");
            fail_if((swdio_out !== 1'b0) && (swdio_out !== 1'b1),
                    "swdio_out contains unknown bit");
        end

        fail_if(swclk_edges < 64, "too few swclk edges");
        fail_if(!oe_release_seen, "swdio_oe never released");
        fail_if(!oe_drive_seen, "swdio_oe never drove");

        if (errors == 0) begin
            $display("PASS tb_fpga_swd_transfer_phy4x_pll_top swclk_period_ns=%0.3f edges=%0d",
                     period_ns, swclk_edges);
            $finish;
        end else begin
            $fatal(1, "FAIL tb_fpga_swd_transfer_phy4x_pll_top errors=%0d", errors);
        end
    end
endmodule

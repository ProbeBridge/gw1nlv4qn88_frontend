`timescale 1ns / 1ps

module tb_pb_sample_clock_ctrl_80_20260712;
    reg ref_clk_50m = 1'b0;
    reg ctrl_clk = 1'b0;
    reg ctrl_reset = 1'b1;
    reg [7:0] pll_idsel_shadow = 8'h3f;
    reg [7:0] pll_fbdsel_shadow = 8'h38;
    reg [7:0] pll_odsel_shadow = 8'h3f;
    reg pll_reconfig_req_toggle = 1'b0;
    reg fclk_div_path = 1'b0;

    wire pll_clkout;
    wire pll_clkoutd;
    wire sample_fclk;
    wire sample_pclk;
    wire sample_io_reset;
    wire pll_raw_lock;
    wire pll_reset;
    wire pll_busy;
    wire pll_ready;
    wire [16:0] lock_stable_count;
    wire path_reset_active;

    integer ctrl_cycle = 0;
    integer release_cycle = 0;
    integer release_events = 0;
    integer first_edge_checks = 0;
    integer waiting_first_fclk = 0;

    always #10 ref_clk_50m = ~ref_clk_50m;
    always #6.25 ctrl_clk = ~ctrl_clk;

    pb_sample_clock_ctrl_80_20260712 #(
        .RESET_HOLD_CYCLES(2),
        .LOCK_STABLE_CYCLES(4)
    ) dut (
        .ref_clk_50m(ref_clk_50m),
        .ctrl_clk(ctrl_clk),
        .ctrl_reset(ctrl_reset),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .fclk_div_path(fclk_div_path),
        .pll_clkout(pll_clkout),
        .pll_clkoutd(pll_clkoutd),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_io_reset(sample_io_reset),
        .pll_raw_lock(pll_raw_lock),
        .pll_reset(pll_reset),
        .pll_busy(pll_busy),
        .pll_ready(pll_ready),
        .lock_stable_count(lock_stable_count),
        .path_reset_active(path_reset_active)
    );

    always @(posedge ctrl_clk)
        ctrl_cycle = ctrl_cycle + 1;

    always @(negedge sample_io_reset) begin
        if (sample_fclk !== 1'b0 || sample_pclk !== 1'b0)
            $fatal(1, "FAIL IO reset released while sample clock was active");
        release_cycle = ctrl_cycle;
        release_events = release_events + 1;
        waiting_first_fclk = 1;
    end

    always @(posedge sample_fclk) begin
        if (sample_io_reset)
            $fatal(1, "FAIL sample_fclk edge while sample_io_reset asserted");
        if (waiting_first_fclk) begin
            if ((ctrl_cycle - release_cycle) < 4)
                $fatal(1, "FAIL only %0d ctrl clocks from reset release to FCLK",
                       ctrl_cycle - release_cycle);
            waiting_first_fclk = 0;
            first_edge_checks = first_edge_checks + 1;
        end
    end

    always @(posedge sample_pclk) begin
        if (sample_io_reset)
            $fatal(1, "FAIL sample_pclk edge while sample_io_reset asserted");
    end

    always @(posedge ctrl_clk) begin
        #0.1;
        if (pll_ready && (sample_io_reset || !dut.dcs_run_q))
            $fatal(1, "FAIL pll_ready before DCS run/reset release");
        if (!dut.dcs_run_q && sample_fclk !== 1'b0)
            $fatal(1, "FAIL stopped DCS did not hold sample_fclk low");
        if (pll_busy === pll_ready)
            $fatal(1, "FAIL pll_busy/pll_ready are not complementary");
    end

    task wait_ready;
        integer i;
        begin : wait_ready_block
            for (i = 0; i < 2000; i = i + 1) begin
                @(posedge ctrl_clk);
                #0.2;
                if (pll_ready)
                    disable wait_ready_block;
            end
            $fatal(1, "FAIL timeout waiting for pll_ready");
        end
    endtask

    task wait_first_fclk;
        integer i;
        begin : wait_first_fclk_block
            for (i = 0; i < 100; i = i + 1) begin
                @(posedge ctrl_clk);
                if (!waiting_first_fclk)
                    disable wait_first_fclk_block;
            end
            $fatal(1, "FAIL timeout waiting for first sample_fclk edge");
        end
    endtask

    task expect_restart;
        begin
            @(posedge ctrl_clk);
            #0.5;
            if (!sample_io_reset || pll_ready || dut.dcs_run_q ||
                sample_fclk !== 1'b0)
                $fatal(1, "FAIL restart did not immediately reset and stop clock");
        end
    endtask

    initial begin
        #50;
        ctrl_reset = 1'b0;

        // Startup: lock qualification, stopped reset release, four-cycle arm.
        wait_ready();
        wait_first_fclk();
        if (dut.fclk_dcs_sel !== 4'b0001)
            $fatal(1, "FAIL startup selected wrong direct FCLK path");

        // Profile parameter update plus request toggle restarts the full path.
        @(negedge ctrl_clk);
        pll_idsel_shadow = 8'h3e;
        pll_reconfig_req_toggle = ~pll_reconfig_req_toggle;
        expect_restart();
        wait_ready();
        wait_first_fclk();
        if (dut.fclk_dcs_sel !== 4'b0001)
            $fatal(1, "FAIL profile restart changed direct FCLK path");

        // A path-only change must stop before selecting CLKOUTD.
        @(negedge ctrl_clk);
        fclk_div_path = 1'b1;
        expect_restart();
        wait_ready();
        wait_first_fclk();
        if (dut.fclk_dcs_sel !== 4'b0010)
            $fatal(1, "FAIL divided profile selected wrong DCS input");

        // Raw LOCK loss asynchronously asserts reset and clears DCS run.
        #1;
        force dut.pll_raw_lock = 1'b0;
        #0.2;
        if (!sample_io_reset || pll_ready || dut.dcs_run_q ||
            sample_fclk !== 1'b0)
            $fatal(1, "FAIL raw lock drop was not immediate");
        #20;
        release dut.pll_raw_lock;
        wait_ready();
        wait_first_fclk();

        if (release_events != 4 || first_edge_checks != 4)
            $fatal(1, "FAIL sequence coverage releases=%0d first_edges=%0d",
                   release_events, first_edge_checks);

        $display("PASS tb_pb_sample_clock_ctrl_80_20260712 startup/profile/path/lock-drop releases=%0d",
                 release_events);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "FAIL sample clock controller timeout");
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_sample_clock_fixed_80_ext_qualified_20260720;
    reg ref_clk_50m = 1'b0;
    always #10 ref_clk_50m = ~ref_clk_50m;

    reg reset = 1'b1;
    wire sample_fclk;
    wire sample_pclk;
    wire sample_io_reset;
    wire pll_lock;
    wire ready;
    wire sample_fclk_long;
    wire sample_pclk_long;
    wire sample_io_reset_long;
    wire pll_lock_long;
    wire ready_long;

    pb_sample_clock_fixed_80_ext_qualified_20260720 #(
        .LOCK_STABLE_CYCLES(4),
        .STOP_CYCLES(4),
        .PRESTART_CYCLES(4)
    ) dut (
        .ref_clk_50m(ref_clk_50m),
        .reset(reset),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_io_reset(sample_io_reset),
        .pll_lock(pll_lock),
        .ready(ready)
    );

    pb_sample_clock_fixed_80_ext_qualified_20260720 #(
        .LOCK_STABLE_CYCLES(100000),
        .STOP_CYCLES(4),
        .PRESTART_CYCLES(4)
    ) dut_long (
        .ref_clk_50m(ref_clk_50m),
        .reset(reset),
        .sample_fclk(sample_fclk_long),
        .sample_pclk(sample_pclk_long),
        .sample_io_reset(sample_io_reset_long),
        .pll_lock(pll_lock_long),
        .ready(ready_long)
    );

    integer ref_cycle = 0;
    integer release_cycle = 0;
    integer release_events = 0;
    integer first_fclk_checks = 0;
    integer ready_events = 0;
    integer waiting_first_fclk = 0;
    integer session_pclk_edges = 0;

    always @(posedge ref_clk_50m)
        ref_cycle = ref_cycle + 1;

    always @(posedge sample_io_reset)
        session_pclk_edges = 0;

    always @(negedge sample_io_reset) begin
        if (!dut.pll_power_down_q || sample_fclk !== 1'b0 ||
            sample_pclk !== 1'b0)
            $fatal(1, "FAIL reset released without PLL output stopped");
        release_cycle = ref_cycle;
        release_events = release_events + 1;
        waiting_first_fclk = 1;
    end

    always @(posedge sample_fclk) begin
        if (sample_io_reset)
            $fatal(1, "FAIL FCLK edge while sample reset asserted");
        if (waiting_first_fclk) begin
            if ((ref_cycle - release_cycle) < 4)
                $fatal(1, "FAIL only %0d ref cycles before first FCLK",
                       ref_cycle - release_cycle);
            waiting_first_fclk = 0;
            first_fclk_checks = first_fclk_checks + 1;
        end
    end

    always @(posedge sample_pclk) begin
        if (sample_io_reset)
            $fatal(1, "FAIL PCLK edge while sample reset asserted");
        session_pclk_edges = session_pclk_edges + 1;
    end

    reg ready_last = 1'b0;
    always @(posedge ref_clk_50m) begin
        #0.2;
        if (dut.pll_power_down_q && sample_fclk !== 1'b0)
            $fatal(1, "FAIL RESET_P did not hold FCLK low");
        if (ready && (sample_io_reset ||
                      dut.start_state != dut.ST_RUN ||
                      !dut.pclk_seen_sync || session_pclk_edges == 0))
            $fatal(1, "FAIL ready asserted before clocks were qualified");
        if (ready && !ready_last)
            ready_events = ready_events + 1;
        ready_last = ready;
    end

    task wait_ready;
        integer timeout;
        begin : wait_ready_block
            for (timeout = 0; timeout < 250; timeout = timeout + 1) begin
                @(posedge ref_clk_50m);
                #0.3;
                if (ready)
                    disable wait_ready_block;
            end
            $fatal(1, "FAIL timeout waiting for ready");
        end
    endtask

    task wait_long_ready;
        integer timeout;
        begin : wait_long_ready_block
            for (timeout = 0; timeout < 100600; timeout = timeout + 1) begin
                @(posedge ref_clk_50m);
                #0.3;
                if (ready_long)
                    disable wait_long_ready_block;
            end
            $fatal(1, "FAIL timeout waiting for long qualification");
        end
    endtask

    initial begin
        repeat (4) @(posedge ref_clk_50m);
        @(negedge ref_clk_50m);
        reset = 1'b0;
        wait_ready();

        #3 force dut.pll_lock_raw = 1'b0;
        #0.3;
        if (!sample_io_reset || ready || !dut.pll_power_down_q ||
            sample_fclk !== 1'b0 || sample_pclk !== 1'b0)
            $fatal(1, "FAIL lock drop did not stop/reset immediately");
        #25 release dut.pll_lock_raw;
        wait_ready();

        #7 reset = 1'b1;
        #0.3;
        if (!sample_io_reset || ready || !dut.pll_power_down_q ||
            sample_fclk !== 1'b0 || sample_pclk !== 1'b0)
            $fatal(1, "FAIL external reset did not stop/reset immediately");
        repeat (2) @(posedge ref_clk_50m);
        @(negedge ref_clk_50m);
        reset = 1'b0;
        wait_ready();
        repeat (3) @(posedge ref_clk_50m);
        wait_long_ready();

        if (dut_long.lock_stable_count !== 17'd100000)
            $fatal(1, "FAIL long lock count=%0d",
                   dut_long.lock_stable_count);
        if (release_events != 3 || first_fclk_checks != 3 ||
            ready_events != 3)
            $fatal(1, "FAIL coverage release=%0d first=%0d ready=%0d",
                   release_events, first_fclk_checks, ready_events);
        $display("PASS tb_pb_sample_clock_fixed_80_ext_qualified_20260720 releases=%0d first_fclk=%0d ready=%0d long_count=%0d",
                 release_events, first_fclk_checks, ready_events,
                 dut_long.lock_stable_count);
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "FAIL external-qualified sample clock timeout");
    end
endmodule

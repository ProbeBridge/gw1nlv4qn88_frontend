`timescale 1ns / 1ps

module tb_pb_lv9_sample_clock_dyn_sdiv4_20260730;
    reg        ref_clk_50m;
    reg        reset;
    reg        capture_run;
    reg        cfg_apply;
    reg  [5:0] cfg_idsel;
    reg  [5:0] cfg_fbdsel;
    reg  [5:0] cfg_odsel;

    wire       sample_fclk;
    wire       sample_pclk;
    wire       sample_reset;
    wire       clock_ready;
    wire       capture_ready;
    wire       pll_raw_lock;
    wire       pll_reset;
    wire       busy;
    wire       cfg_accepted;
    wire       cfg_rejected;
    wire [5:0] active_idsel;
    wire [5:0] active_fbdsel;
    wire [5:0] active_odsel;

    integer failures;
    integer timeout_count;
    realtime fclk_edge_0;
    realtime fclk_edge_1;
    realtime pclk_edge_0;
    realtime pclk_edge_1;
    realtime fclk_period;
    realtime pclk_period;

    pb_lv9_sample_clock_dyn_sdiv4_20260730 #(
        .RESET_HOLD_CYCLES(4),
        .LOCK_STABLE_CYCLES(4),
        .WARMUP_PCLK_CYCLES(4),
        .SIM_LOCK_REF_CYCLES(3)
    ) dut (
        .ref_clk_50m(ref_clk_50m),
        .reset(reset),
        .capture_run(capture_run),
        .cfg_apply(cfg_apply),
        .cfg_idsel(cfg_idsel),
        .cfg_fbdsel(cfg_fbdsel),
        .cfg_odsel(cfg_odsel),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_reset(sample_reset),
        .clock_ready(clock_ready),
        .capture_ready(capture_ready),
        .pll_raw_lock(pll_raw_lock),
        .pll_reset(pll_reset),
        .busy(busy),
        .cfg_accepted(cfg_accepted),
        .cfg_rejected(cfg_rejected),
        .active_idsel(active_idsel),
        .active_fbdsel(active_fbdsel),
        .active_odsel(active_odsel)
    );

    always #10 ref_clk_50m = !ref_clk_50m;

    task check;
        input condition;
        input [8*160-1:0] message;
        begin
            if (!condition) begin
                failures = failures + 1;
                $display("FAIL: %0s at %0t", message, $time);
            end
        end
    endtask

    task wait_for_clock_ready;
        begin
            timeout_count = 0;
            while ((clock_ready !== 1'b1) && (timeout_count < 80)) begin
                @(posedge ref_clk_50m);
                #1;
                timeout_count = timeout_count + 1;
            end
            check(clock_ready === 1'b1, "clock_ready timeout");
        end
    endtask

    task wait_for_capture_ready;
        begin
            timeout_count = 0;
            while ((capture_ready !== 1'b1) && (timeout_count < 40)) begin
                @(posedge ref_clk_50m);
                #1;
                timeout_count = timeout_count + 1;
            end
            check(capture_ready === 1'b1, "capture_ready timeout");
        end
    endtask

    task pulse_cfg_apply;
        begin
            @(negedge ref_clk_50m);
            cfg_apply = 1'b1;
            @(negedge ref_clk_50m);
            cfg_apply = 1'b0;
            #1;
        end
    endtask

    initial begin
        ref_clk_50m = 1'b0;
        reset = 1'b1;
        capture_run = 1'b0;
        cfg_apply = 1'b0;
        cfg_idsel = 6'd63;
        cfg_fbdsel = 6'd56;
        cfg_odsel = 6'h3f;
        failures = 0;

        repeat (3) @(posedge ref_clk_50m);
        @(negedge ref_clk_50m);
        reset = 1'b0;

        wait_for_clock_ready();
        check(active_idsel == 6'd63, "default IDSEL mismatch");
        check(active_fbdsel == 6'd56, "default FBDSEL mismatch");
        check(active_odsel == 6'h3f, "default ODSEL mismatch");
        check(busy === 1'b0, "busy stayed asserted after startup");
        check(sample_reset === 1'b1,
              "sample_reset deasserted while capture was stopped");

        @(posedge sample_fclk);
        fclk_edge_0 = $realtime;
        @(posedge sample_fclk);
        fclk_edge_1 = $realtime;
        fclk_period = fclk_edge_1 - fclk_edge_0;

        @(posedge sample_pclk);
        pclk_edge_0 = $realtime;
        @(posedge sample_pclk);
        pclk_edge_1 = $realtime;
        pclk_period = pclk_edge_1 - pclk_edge_0;

        check((fclk_period > 2.49) && (fclk_period < 2.51),
              "default FCLK is not 400 MHz");
        check((pclk_period > 9.99) && (pclk_period < 10.01),
              "SDIV4 PCLK is not 100 MHz");
        check((pclk_period / fclk_period > 3.99) &&
              (pclk_period / fclk_period < 4.01),
              "PCLK/FCLK divide ratio is not four");

        @(negedge ref_clk_50m);
        capture_run = 1'b1;
        wait_for_capture_ready();
        check(sample_reset === 1'b0,
              "sample_reset stayed asserted during capture");

        cfg_idsel = 6'd59;
        cfg_fbdsel = 6'd32;
        cfg_odsel = 6'h3f;
        pulse_cfg_apply();
        check(cfg_rejected === 1'b1,
              "running-capture reconfiguration was not rejected");
        check(cfg_accepted === 1'b0,
              "running-capture reconfiguration was accepted");
        check(active_idsel == 6'd63, "rejected IDSEL changed active state");
        check(active_fbdsel == 6'd56,
              "rejected FBDSEL changed active state");
        check(active_odsel == 6'h3f, "rejected ODSEL changed active state");
        check(clock_ready === 1'b1,
              "rejected reconfiguration disturbed clock_ready");
        check(capture_ready === 1'b1,
              "rejected reconfiguration disturbed capture_ready");

        @(negedge ref_clk_50m);
        capture_run = 1'b0;
        #1;
        check(sample_reset === 1'b1,
              "stopping capture did not assert sample_reset");

        pulse_cfg_apply();
        check(cfg_accepted === 1'b1,
              "stopped-capture reconfiguration was not accepted");
        check(cfg_rejected === 1'b0,
              "stopped-capture reconfiguration was rejected");
        check(active_idsel == 6'd59, "accepted IDSEL did not update");
        check(active_fbdsel == 6'd32, "accepted FBDSEL did not update");
        check(active_odsel == 6'h3f, "accepted ODSEL did not update");
        check(pll_reset === 1'b1,
              "accepted reconfiguration did not reset the PLL");
        check(clock_ready === 1'b0,
              "clock_ready stayed high during reconfiguration");
        check(busy === 1'b1, "busy stayed low during reconfiguration");

        wait_for_clock_ready();
        check(sample_reset === 1'b1,
              "sample_reset deasserted before capture restart");

        @(negedge ref_clk_50m);
        capture_run = 1'b1;
        wait_for_capture_ready();

        @(negedge ref_clk_50m);
        force dut.sim_lock_r = 1'b0;
        #1;
        check(pll_raw_lock === 1'b0, "forced lock loss was not observed");
        check(sample_reset === 1'b1,
              "lock loss did not asynchronously assert sample_reset");
        check(capture_ready === 1'b0,
              "capture_ready stayed high after lock loss");

        repeat (4) begin
            @(posedge ref_clk_50m);
            #1;
        end
        check(clock_ready === 1'b0,
              "clock_ready did not clear after synchronized lock loss");

        release dut.sim_lock_r;
        wait_for_clock_ready();
        wait_for_capture_ready();
        check(sample_reset === 1'b0,
              "sample_reset did not release after lock recovery");

        if (failures == 0) begin
            $display("PASS tb_pb_lv9_sample_clock_dyn_sdiv4_20260730");
        end else begin
            $display("FAIL tb_pb_lv9_sample_clock_dyn_sdiv4_20260730: %0d checks failed",
                     failures);
        end
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_sample_pll_fault_recovery_20260720;
    reg osc_50m = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    reg [3:0] la_din_p = 4'd0;
    reg [3:0] la_ref_n = 4'd0;

    wire spi_miso;
    wire irq;
    wire csi_lp_clk_n;
    wire csi_lp_clk_p;
    wire csi_lp_d0_n;
    wire csi_lp_d0_p;
    wire csi_lp_d1_n;
    wire csi_lp_d1_p;
    wire csi_hs_clk_n;
    wire csi_hs_clk_p;
    wire csi_hs_d0_n;
    wire csi_hs_d0_p;
    wire csi_hs_d1_n;
    wire csi_hs_d1_p;
    wire dbg_pin23;
    wire dbg_pin24;
    wire dbg_pin29;
    wire dbg_pin30;
    wire bank2_vccio33_anchor;

    integer clear_toggle_count = 0;
    integer cap_clear_count = 0;
    integer timeout_count;
    integer baseline_clear_toggle_count;
    integer baseline_cap_clear_count;
    reg previous_clear_toggle = 1'b0;

    always #10 osc_50m = ~osc_50m;

    pb_stage_a_ides_stats_frame_csi_8ch_top_20260719 #(
        .FAST_LOCK_STABLE_CYCLES(4),
        .SAMPLE_LOCK_STABLE_CYCLES(4),
        .CSI_LINES_PER_FRAME(1)
    ) dut (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .csi_lp_clk_n(csi_lp_clk_n),
        .csi_lp_clk_p(csi_lp_clk_p),
        .csi_lp_d0_n(csi_lp_d0_n),
        .csi_lp_d0_p(csi_lp_d0_p),
        .csi_lp_d1_n(csi_lp_d1_n),
        .csi_lp_d1_p(csi_lp_d1_p),
        .csi_hs_clk_n(csi_hs_clk_n),
        .csi_hs_clk_p(csi_hs_clk_p),
        .csi_hs_d0_n(csi_hs_d0_n),
        .csi_hs_d0_p(csi_hs_d0_p),
        .csi_hs_d1_n(csi_hs_d1_n),
        .csi_hs_d1_p(csi_hs_d1_p),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .bank2_vccio33_anchor(bank2_vccio33_anchor)
    );

    always @(posedge osc_50m) begin
        if (!dut.sys_reset &&
            ((dut.clear_req_toggle_fast ^ previous_clear_toggle) === 1'b1))
            clear_toggle_count = clear_toggle_count + 1;
        previous_clear_toggle <= dut.clear_req_toggle_fast;
    end

    always @(posedge dut.sample_pclk) begin
        if (dut.cap_clear === 1'b1)
            cap_clear_count = cap_clear_count + 1;
    end

    task sys_write;
        input [7:0] address;
        input [7:0] data;
        begin
            @(negedge osc_50m);
            force dut.sys_addr = address;
            force dut.sys_wdata = data;
            force dut.sys_wr_en = 1'b1;
            @(negedge osc_50m);
            release dut.sys_wr_en;
            release dut.sys_wdata;
            release dut.sys_addr;
            @(posedge osc_50m);
        end
    endtask

    task wait_capture_pipeline_active;
        begin
            timeout_count = 0;
            while ((dut.capture_active !== 1'b1 ||
                    dut.capture_enable_cap !== 1'b1 ||
                    dut.clear_busy_fast !== 1'b0) &&
                   timeout_count < 1000) begin
                @(posedge osc_50m);
                timeout_count = timeout_count + 1;
            end
            if (timeout_count == 1000)
                $fatal(1, "FAIL capture pipeline did not become active");
        end
    endtask

    initial begin
        // Keep CSI from consuming the words used to prove FIFO flushing.
        force dut.csi_fifo_read_req = 1'b0;

        timeout_count = 0;
        while ((dut.sys_reset !== 1'b0 ||
                dut.sample_pll_ready_fast_sync !== 1'b1) &&
               timeout_count < 1000) begin
            @(posedge osc_50m);
            timeout_count = timeout_count + 1;
        end
        if (timeout_count == 1000)
            $fatal(1, "FAIL clocks did not become ready");

        // START through the integrated register bank, using its post-SPI
        // system-domain interface so this test remains focused on fault CDC.
        sys_write(8'h04, 8'h01);
        wait_capture_pipeline_active();

        timeout_count = 0;
        while ((dut.u_ring.capture_slot == 3'd0 ||
                dut.u_frame_fifo.wr_bin == 13'd0) &&
               timeout_count < 4000) begin
            @(posedge osc_50m);
            timeout_count = timeout_count + 1;
        end
        if (timeout_count == 4000)
            $fatal(1, "FAIL capture did not populate ring and frame FIFO");
        if (dut.u_encoder.producer_bin_cap == 4'd0)
            $fatal(1, "FAIL encoder producer state was not populated");

        baseline_clear_toggle_count = clear_toggle_count;
        baseline_cap_clear_count = cap_clear_count;

        // Drop only the sample PLL. The external 50 MHz system clock and CSI
        // clock keep running, while sample_pclk is allowed to stop naturally.
        @(negedge dut.sample_fclk);
        force dut.u_sample_clock.pll_lock_r = 1'b0;

        timeout_count = 0;
        while ((dut.capture_active !== 1'b0 ||
                dut.u_frame_fifo.wr_bin !== 13'd0 ||
                dut.u_frame_fifo.rd_bin !== 13'd0) &&
               timeout_count < 1000) begin
            @(posedge osc_50m);
            timeout_count = timeout_count + 1;
        end
        if (timeout_count == 1000)
            $fatal(1, "FAIL sample clock fault did not stop and flush fast state");

        repeat (50) @(posedge osc_50m);
        if (clear_toggle_count != baseline_clear_toggle_count + 1)
            $fatal(1, "FAIL one PLL fault generated %0d clear requests",
                   clear_toggle_count - baseline_clear_toggle_count);
        if (dut.capture_active !== 1'b0)
            $fatal(1, "FAIL capture restarted while PLL remained unlocked");

        // A START while ready is low must be rejected.
        sys_write(8'h04, 8'h01);
        repeat (5) @(posedge osc_50m);
        if (dut.capture_active !== 1'b0)
            $fatal(1, "FAIL START was accepted while sample PLL was unlocked");

        release dut.u_sample_clock.pll_lock_r;

        timeout_count = 0;
        while ((dut.sample_pll_ready_fast_sync !== 1'b1 ||
                dut.clear_busy_fast !== 1'b0 ||
                cap_clear_count < baseline_cap_clear_count + 1) &&
               timeout_count < 2000) begin
            @(posedge osc_50m);
            timeout_count = timeout_count + 1;
        end
        if (timeout_count == 2000)
            $fatal(1, "FAIL clear handshake did not finish after PLL recovery");
        if (cap_clear_count != baseline_cap_clear_count + 1)
            $fatal(1, "FAIL one PLL fault generated %0d cap_clear pulses",
                   cap_clear_count - baseline_cap_clear_count);

        if (dut.u_ring.capture_slot !== 3'd0 ||
            dut.u_ring.word_index !== 5'd0 ||
            dut.u_ring.block_active !== 1'b0 ||
            dut.u_ring.pending_valid !== 1'b0)
            $fatal(1, "FAIL capture-domain ring state was not cleared");
        if (dut.u_encoder.producer_bin_cap !== 4'd0 ||
            dut.u_encoder.producer_gray_cap !== 4'd0 ||
            dut.u_encoder.consumer_bin_fast !== 4'd0 ||
            dut.u_encoder.consumer_gray_fast !== 4'd0)
            $fatal(1, "FAIL dual-domain ring ownership was not cleared");
        if (dut.u_frame_fifo.wr_bin !== 13'd0 ||
            dut.u_frame_fifo.wr_gray !== 13'd0 ||
            dut.u_frame_fifo.rd_bin !== 13'd0 ||
            dut.u_frame_fifo.rd_gray !== 13'd0 ||
            dut.frame_fifo_wr_level !== 13'd0 ||
            dut.frame_fifo_rd_level !== 13'd0)
            $fatal(1, "FAIL dual-domain frame FIFO was not cleared");

        // PLL recovery alone must not resume the old capture session.
        repeat (30) @(posedge dut.sample_pclk);
        if (dut.capture_active !== 1'b0 ||
            dut.capture_enable_cap !== 1'b0 ||
            dut.u_ring.capture_slot !== 3'd0)
            $fatal(1, "FAIL capture auto-resumed after PLL recovery");

        sys_write(8'h04, 8'h01);
        wait_capture_pipeline_active();
        timeout_count = 0;
        while (dut.u_ring.word_index == 5'd0 && timeout_count < 100) begin
            @(posedge dut.sample_pclk);
            timeout_count = timeout_count + 1;
        end
        if (timeout_count == 100)
            $fatal(1, "FAIL fresh START did not restart capture");

        release dut.csi_fifo_read_req;
        $display("PASS tb_pb_sample_pll_fault_recovery_20260720 fault_clear_requests=1 cap_clear_pulses=1 fresh_start=1");
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_csi_phy_clock_start_sequence_20260720;
    reg osc_50m = 1'b0;
    always #10 osc_50m = ~osc_50m;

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

    integer byte_cycle = 0;
    integer reset_release_cycle = 0;
    integer reset_release_events = 0;
    integer first_hs_clock_events = 0;
    integer waiting_first_hs_clock = 0;

    always @(posedge dut.csi_byteclk)
        byte_cycle = byte_cycle + 1;

    always @(posedge dut.phy_reset_n) begin
        #0.1;
        if (dut.csi_clk_bit !== 1'b0 || dut.csi_clk_bit_90 !== 1'b0 ||
            dut.phy_clock_run !== 1'b0)
            $fatal(1, "FAIL PHY reset released while HS clock was active");
        reset_release_cycle = byte_cycle;
        reset_release_events = reset_release_events + 1;
        waiting_first_hs_clock = 1;
    end

    always @(posedge dut.csi_clk_bit) begin
        if (waiting_first_hs_clock) begin
            if ((byte_cycle - reset_release_cycle) < 4)
                $fatal(1, "FAIL only %0d byte cycles before HS clock",
                       byte_cycle - reset_release_cycle);
            waiting_first_hs_clock = 0;
            first_hs_clock_events = first_hs_clock_events + 1;
        end
    end

    task wait_phy_ready;
        integer timeout;
        begin : wait_phy_ready_block
            for (timeout = 0; timeout < 500; timeout = timeout + 1) begin
                @(posedge osc_50m);
                #0.2;
                if (dut.phy_clocks_ready)
                    disable wait_phy_ready_block;
            end
            $fatal(1, "FAIL timeout waiting for PHY clocks");
        end
    endtask

    initial begin
        wait_phy_ready();
        if (reset_release_events != 1 || first_hs_clock_events != 1)
            $fatal(1, "FAIL first start coverage release=%0d clock=%0d",
                   reset_release_events, first_hs_clock_events);

        #3 force dut.fast_raw_lock = 1'b0;
        #0.2;
        if (dut.phy_reset_n || dut.phy_clock_run ||
            dut.csi_clk_bit !== 1'b0 || dut.csi_clk_bit_90 !== 1'b0)
            $fatal(1, "FAIL lock loss did not stop/reset CSI PHY");
        #25 release dut.fast_raw_lock;
        wait_phy_ready();

        if (reset_release_events != 2 || first_hs_clock_events != 2)
            $fatal(1, "FAIL restart coverage release=%0d clock=%0d",
                   reset_release_events, first_hs_clock_events);
        $display("PASS tb_pb_csi_phy_clock_start_sequence_20260720 releases=%0d first_hs=%0d",
                 reset_release_events, first_hs_clock_events);
        $finish;
    end

    initial begin
        #50000;
        $fatal(1, "FAIL CSI PHY start sequence timeout");
    end
endmodule

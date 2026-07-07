`timescale 1ns/1ps

module tb_hb_prediv8_4x4_cdc_ring_probe;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b1;
    reg [15:0] la_din_p = 16'h0000;
    reg [15:0] la_ref_n = 16'hffff;
    wire [7:0] status;

    always #10 osc_50m = ~osc_50m;

    always @(posedge osc_50m) begin
        la_din_p <= {la_din_p[14:0], la_din_p[15] ^ la_din_p[4] ^ 1'b1};
        la_ref_n <= {la_ref_n[0], la_ref_n[15:1]};
    end

    hb_prediv8_4x4_cdc_ring_pr_top dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .status(status)
    );

    initial begin
        $dumpfile("hb_ip/reports/sim/tb_hb_prediv8_4x4_cdc_ring_probe.vcd");
        $dumpvars(0, tb_hb_prediv8_4x4_cdc_ring_probe);

        repeat (30) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (5) @(posedge osc_50m);
        reset_n = 1'b1;

        repeat (12000) @(posedge osc_50m);

        if (dut.completed_blocks < 16'd16) begin
            $display("FAIL completed_blocks too low: %0d", dut.completed_blocks);
            $display("debug state=%0d rr=%0d empty=%b%b%b%b valid=%b%b%b%b",
                     dut.state, dut.rr_group,
                     dut.desc_empty3, dut.desc_empty2, dut.desc_empty1, dut.desc_empty0,
                     dut.desc_valid3, dut.desc_valid2, dut.desc_valid1, dut.desc_valid0);
            $display("debug reset_n=%b pll_lock=%b reset=%b enc_clk=%b pclk0=%b pclk1=%b pclk2=%b pclk3=%b",
                     reset_n, dut.pll_lock, dut.reset, dut.enc_clk,
                     dut.ides_pclk0, dut.ides_pclk1, dut.ides_pclk2, dut.ides_pclk3);
            $display("debug fclk=%b clkdiv0_count=%b clkdiv0_out=%b",
                     dut.ides_fclk, dut.pclk_clkdiv0.div_count, dut.pclk_clkdiv0.clkout_r);
            $display("debug blocks=%0d/%0d/%0d/%0d overflow=%0d/%0d/%0d/%0d",
                     dut.wr_blocks0, dut.wr_blocks1, dut.wr_blocks2, dut.wr_blocks3,
                     dut.wr_overflow0, dut.wr_overflow1, dut.wr_overflow2, dut.wr_overflow3);
            $display("debug group0 warm=%0d byte_valid=%b active=%0d idx=%0d pending=%0d free=%b",
                     dut.group0.warmup_done, dut.group0.byte_valid,
                     dut.group0.block_active, dut.group0.word_idx,
                     dut.group0.pending_desc_valid, dut.group0.free_slots);
            $finish;
        end

        if (dut.wr_blocks0 < 16'd4 || dut.wr_blocks1 < 16'd4 ||
            dut.wr_blocks2 < 16'd4 || dut.wr_blocks3 < 16'd4) begin
            $display("FAIL writer block counts g0=%0d g1=%0d g2=%0d g3=%0d",
                     dut.wr_blocks0, dut.wr_blocks1,
                     dut.wr_blocks2, dut.wr_blocks3);
            $finish;
        end

        if (dut.wr_overflow0 != 16'd0 || dut.wr_overflow1 != 16'd0 ||
            dut.wr_overflow2 != 16'd0 || dut.wr_overflow3 != 16'd0) begin
            $display("FAIL writer overflow g0=%0d g1=%0d g2=%0d g3=%0d",
                     dut.wr_overflow0, dut.wr_overflow1,
                     dut.wr_overflow2, dut.wr_overflow3);
            $finish;
        end

        if (status === 8'hxx) begin
            $display("FAIL status unknown");
            $finish;
        end

        $display("PASS tb_hb_prediv8_4x4_cdc_ring_probe completed=%0d blocks=%0d/%0d/%0d/%0d status=%02x",
                 dut.completed_blocks,
                 dut.wr_blocks0, dut.wr_blocks1,
                 dut.wr_blocks2, dut.wr_blocks3,
                 status);
        $finish;
    end
endmodule

`timescale 1ns/1ps

module tb_la_capture_1g4b_selftest_lq144;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg test_mode = 1'b1;
    reg [15:0] la_din_p = 16'd0;
    reg [15:0] la_ref_n = 16'd0;

    wire par_clk;
    wire par_valid;
    wire [7:0] par_d;
    wire status_lock;
    wire status_overflow;
    wire status_input_xor;
    wire csi_lp_clk_p;
    wire csi_lp_clk_n;
    wire csi_lp_d0_p;
    wire csi_lp_d0_n;
    wire csi_lp_d1_p;
    wire csi_lp_d1_n;
    wire csi_hs_clk_p;
    wire csi_hs_clk_n;
    wire csi_hs_d0_p;
    wire csi_hs_d0_n;
    wire csi_hs_d1_p;
    wire csi_hs_d1_n;

    integer fd;
    integer byte_count = 0;
    integer timeout_cycles = 0;
    reg logging_enabled = 1'b1;

    la_capture_1g4b_selftest_lq144 dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .test_mode(test_mode),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .par_clk(par_clk),
        .par_valid(par_valid),
        .par_d(par_d),
        .status_lock(status_lock),
        .status_overflow(status_overflow),
        .status_input_xor(status_input_xor),
        .csi_lp_clk_p(csi_lp_clk_p),
        .csi_lp_clk_n(csi_lp_clk_n),
        .csi_lp_d0_p(csi_lp_d0_p),
        .csi_lp_d0_n(csi_lp_d0_n),
        .csi_lp_d1_p(csi_lp_d1_p),
        .csi_lp_d1_n(csi_lp_d1_n),
        .csi_hs_clk_p(csi_hs_clk_p),
        .csi_hs_clk_n(csi_hs_clk_n),
        .csi_hs_d0_p(csi_hs_d0_p),
        .csi_hs_d0_n(csi_hs_d0_n),
        .csi_hs_d1_p(csi_hs_d1_p),
        .csi_hs_d1_n(csi_hs_d1_n)
    );

    always #10 osc_50m = ~osc_50m;

    always @(posedge dut.ides_pclk) begin
        la_din_p <= la_din_p + 16'h0101;
        la_ref_n <= ~la_din_p;
    end

    always @(posedge par_clk) begin
        if (logging_enabled && par_valid) begin
            $fwrite(fd, "%0t,%02x\n", $time, par_d);
            byte_count = byte_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/1g4b_selftest_lq144/tb_la_capture_1g4b_selftest_lq144.vcd");
        $dumpvars(0, osc_50m);
        $dumpvars(0, reset_n);
        $dumpvars(0, test_mode);
        $dumpvars(0, par_clk);
        $dumpvars(0, par_valid);
        $dumpvars(0, par_d);
        $dumpvars(0, status_lock);
        $dumpvars(0, status_overflow);
        $dumpvars(0, dut.ides_fclk);
        $dumpvars(0, dut.ides_pclk);
        $dumpvars(0, dut.sample_base);
        $dumpvars(0, dut.stream.capture_active);
        $dumpvars(0, dut.stream.bank_filled);
        $dumpvars(0, dut.stream.wr_bank);
        $dumpvars(0, dut.stream.cap_frame);
        $dumpvars(0, dut.stream.stream_state);
        $dumpvars(0, dut.stream.ram_wr_en);
        $dumpvars(0, dut.stream.ram_wr_addr);
        $dumpvars(0, dut.stream.ram_rd_addr);
`endif

        fd = $fopen("reports/sim/1g4b_selftest_lq144/board_test_parallel8.csv", "w");
        $fwrite(fd, "time_ps,byte_hex\n");

        repeat (10) @(posedge osc_50m);
        reset_n = 1'b1;
        wait (status_lock == 1'b1);
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b1;

        while (byte_count < 2200 && timeout_cycles < 3000) begin
            @(posedge osc_50m);
            timeout_cycles = timeout_cycles + 1;
        end

        logging_enabled = 1'b0;
        $fclose(fd);
        if (byte_count < 2000) begin
            $display("FAIL tb_la_capture_1g4b_selftest_lq144 byte_count=%0d", byte_count);
            $finish(1);
        end

        $display("PASS tb_la_capture_1g4b_selftest_lq144 byte_count=%0d overflow=%0d", byte_count, status_overflow);
        $finish;
    end

    initial begin
        #60000;
        $display("FAIL tb_la_capture_1g4b_selftest_lq144 watchdog byte_count=%0d lock=%0d", byte_count, status_lock);
        $finish(1);
    end
endmodule

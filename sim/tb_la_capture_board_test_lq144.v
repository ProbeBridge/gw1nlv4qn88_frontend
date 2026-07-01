`timescale 1ns/1ps

module tb_la_capture_board_test_lq144;
    reg osc_20m = 1'b0;
    reg reset_n = 1'b0;
    reg test_mode = 1'b1;
    reg [15:0] la_din_p = 16'd0;
    reg [15:0] la_ref_n = 16'd0;

    wire par_clk;
    wire par_valid;
    wire [15:0] par_d;
    wire status_lock;
    wire status_overflow;
    wire status_input_xor;

    integer fd_byte;
    integer fd_word;
    integer byte_count = 0;
    integer word_count = 0;
    integer timeout_cycles = 0;
    reg logging_enabled = 1'b1;
`ifdef DEBUG_BOARD
    integer debug_pclk_count = 0;
`endif

    la_capture_board_test_lq144 dut (
        .osc_20m(osc_20m),
        .reset_n(reset_n),
        .test_mode(test_mode),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .par_clk(par_clk),
        .par_valid(par_valid),
        .par_d(par_d),
        .status_lock(status_lock),
        .status_overflow(status_overflow),
        .status_input_xor(status_input_xor)
    );

    always #25 osc_20m = ~osc_20m;

    always @(posedge dut.ides_fclk or negedge dut.ides_fclk) begin
        la_din_p <= la_din_p + 16'h0001;
        la_ref_n <= ~la_din_p;
    end

    always @(posedge par_clk) begin
        if (logging_enabled && par_valid) begin
            $fwrite(fd_word, "%0t,%04x,%02x,%02x\n", $time, par_d, par_d[7:0], par_d[15:8]);
            $fwrite(fd_byte, "%0t,%02x\n", $time, par_d[7:0]);
            $fwrite(fd_byte, "%0t,%02x\n", $time, par_d[15:8]);
            word_count = word_count + 1;
            byte_count = byte_count + 2;
        end
    end

`ifdef DEBUG_BOARD
    always @(posedge dut.ides_pclk) begin
        if (dut.warmup_done && debug_pclk_count < 96) begin
            $display("PCLK %0d t=%0t enc_reset=%0d start=%0d cap_wr_r=%0d cap_active=%0d cap_frame=%0d block_seq=%0d free=%0d flush=%0d desc_wr=%0d desc_empty=%0d enc_state=%0d par_valid=%0d",
                debug_pclk_count,
                $time,
                dut.encoder_reset,
                dut.encoder.start_capture_r,
                dut.encoder.cap_write_r,
                dut.capture_active,
                dut.encoder.cap_frame,
                dut.encoder.block_seq,
                dut.encoder.free_count,
                dut.encoder.flush_valid,
                dut.encoder.desc_fifo_wr_en_r,
                dut.encoder.desc_fifo_empty,
                dut.encoder.enc_state,
                par_valid);
            debug_pclk_count = debug_pclk_count + 1;
        end
    end
`endif

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/board_test_lq144/tb_la_capture_board_test_lq144.vcd");
        $dumpvars(0, tb_la_capture_board_test_lq144);
`endif

        fd_byte = $fopen("reports/sim/board_test_lq144/board_test_parallel8.csv", "w");
        fd_word = $fopen("reports/sim/board_test_lq144/board_test_parallel16.csv", "w");
        $fwrite(fd_byte, "time_ps,byte_hex\n");
        $fwrite(fd_word, "time_ps,word_hex,lane0_hex,lane1_hex\n");

        repeat (10) @(posedge osc_20m);
        reset_n = 1'b1;
        wait (status_lock == 1'b1);
        repeat (4) @(posedge osc_20m);
        reset_n = 1'b0;
        repeat (4) @(posedge osc_20m);
        reset_n = 1'b1;

        while (byte_count < 1400 && timeout_cycles < 200000) begin
            @(posedge osc_20m);
            timeout_cycles = timeout_cycles + 1;
        end

        logging_enabled = 1'b0;
        $fclose(fd_byte);
        $fclose(fd_word);
        if (byte_count < 800) begin
            $display("FAIL tb_la_capture_board_test_lq144 byte_count=%0d word_count=%0d", byte_count, word_count);
            $display("DBG lock=%0d reset=%0d ides_pclk=%0d enc_clk=%0d warmup=%0d enc_reset=%0d cap_en=%0d start=%0d cap_wr_r=%0d cap_active=%0d cap_frame=%0d block_seq=%0d free=%0d wr_slot=%0d desc_wr=%0d desc_empty=%0d desc_full=%0d enc_state=%0d overflow=%0d done_enc=%0d done_cap=%0d/%0d/%0d scan_unit=%0d raw_ch_count=%0d raw_issue_count=%0d raw_emit_remaining=%0d pack_half=%0d pack_empty=%0d pack_pending=%0d",
                status_lock,
                dut.reset,
                dut.ides_pclk,
                dut.enc_clk,
                dut.warmup_done,
                dut.encoder_reset,
                dut.encoder.enable,
                dut.encoder.start_capture_r,
                dut.encoder.cap_write_r,
                dut.capture_active,
                dut.encoder.cap_frame,
                dut.encoder.block_seq,
                dut.encoder.free_count,
                dut.encoder.wr_slot,
                dut.encoder.desc_fifo_wr_en_r,
                dut.encoder.desc_fifo_empty,
                dut.encoder.desc_fifo_full,
                dut.encoder.enc_state,
                status_overflow,
                dut.encoder.done_toggle_enc,
                dut.encoder.done_toggle_cap1,
                dut.encoder.done_toggle_cap2,
                dut.encoder.done_toggle_cap3,
                dut.encoder.scan_unit_idx,
                dut.encoder.raw_ch_count,
                dut.encoder.raw_issue_count,
                dut.encoder.raw_emit_remaining,
                dut.encoder.pack_half_valid,
                dut.encoder.pack_fifo_empty,
                dut.encoder.pack_rd_pending);
            $finish(1);
        end

        $display("PASS tb_la_capture_board_test_lq144 byte_count=%0d word_count=%0d overflow=%0d", byte_count, word_count, status_overflow);
        $finish;
    end
endmodule

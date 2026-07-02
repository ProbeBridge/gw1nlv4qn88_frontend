`timescale 1ns/1ps

`ifndef TB_FORCE_RAW
`define TB_FORCE_RAW 0
`endif

`ifndef TB_CAPTURE_BLOCKS
`define TB_CAPTURE_BLOCKS 1
`endif

module tb_la_capture_1g4b_parlio_fifo_lq144;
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
    integer fd_byte;
    integer byte_count = 0;
    integer timeout_cycles = 0;
    reg logging_enabled = 1'b1;
    localparam integer CAPTURE_BLOCKS = `TB_CAPTURE_BLOCKS;
    localparam integer FORCE_RAW = `TB_FORCE_RAW;

    la_capture_1g4b_parlio_fifo_lq144 #(
        .COUNTER_START(16'h0000),
        .CAPTURE_BLOCKS(CAPTURE_BLOCKS),
        .FORCE_RAW(FORCE_RAW)
    ) dut (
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
        .status_input_xor(status_input_xor)
    );

    always #10 osc_50m = ~osc_50m;

    always @(posedge dut.ides_pclk) begin
        la_din_p <= la_din_p + 16'h0101;
        la_ref_n <= ~la_din_p;
    end

    always @(posedge par_clk) begin
        #1;
        if (logging_enabled && par_valid) begin
            $fwrite(fd_byte, "%0t,%02x\n", $time, par_d);
            byte_count = byte_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/1g4b_parlio_fifo_lq144/tb_la_capture_1g4b_parlio_fifo_lq144.vcd");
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
        $dumpvars(0, dut.enc_clk);
        $dumpvars(0, dut.enc_valid);
        $dumpvars(0, dut.enc_data);
        $dumpvars(0, dut.sample_base);
        $dumpvars(0, dut.capture_enable_d);
        $dumpvars(0, dut.capture_start_count);
        $dumpvars(0, dut.capture_active);
        $dumpvars(0, dut.encoder_busy);
        $dumpvars(0, dut.tx_fifo_level);
        $dumpvars(0, dut.tx_busy);
        $dumpvars(0, dut.tx8.state);
        $dumpvars(0, dut.tx8.fifo_rd_valid);
        $dumpvars(0, dut.tx8.fifo_rd_data);
        $dumpvars(0, dut.encoder.enc_state);
        $dumpvars(0, dut.encoder.enc_mode_rle);
        $dumpvars(0, dut.encoder.block_seq);
`endif

        fd_byte = $fopen("reports/sim/1g4b_parlio_fifo_lq144/parlio_fifo_parallel8.csv", "w");
        $fwrite(fd_byte, "time_ps,byte_hex\n");

        repeat (10) @(posedge osc_50m);
        reset_n = 1'b1;
        wait (status_lock == 1'b1);
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b1;

        while (!((dut.block_seq == CAPTURE_BLOCKS) && !dut.capture_active && !dut.encoder_busy &&
                 !dut.tx_busy && (dut.tx_fifo_level == 0) && (byte_count > 0)) &&
               timeout_cycles < 20000) begin
            @(posedge osc_50m);
            timeout_cycles = timeout_cycles + 1;
        end

        repeat (20) @(posedge osc_50m);

        logging_enabled = 1'b0;
        $fclose(fd_byte);
        if (byte_count < 10) begin
            $display("FAIL tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=%0d", byte_count);
            $finish(1);
        end

        $display("PASS tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=%0d overflow=%0d", byte_count, status_overflow);
        $finish;
    end

    initial begin
        #1000000;
        $display("FAIL tb_la_capture_1g4b_parlio_fifo_lq144 watchdog byte_count=%0d lock=%0d overflow=%0d tx_level=%0d",
            byte_count, status_lock, status_overflow, dut.tx_fifo_level);
        $finish(1);
    end
endmodule

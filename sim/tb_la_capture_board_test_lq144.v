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

    initial begin
        $dumpfile("reports/sim/board_test_lq144/tb_la_capture_board_test_lq144.vcd");
        $dumpvars(0, tb_la_capture_board_test_lq144);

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
            $finish(1);
        end

        $display("PASS tb_la_capture_board_test_lq144 byte_count=%0d word_count=%0d overflow=%0d", byte_count, word_count, status_overflow);
        $finish;
    end
endmodule

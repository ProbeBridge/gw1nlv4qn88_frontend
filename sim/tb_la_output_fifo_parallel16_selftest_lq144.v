`timescale 1ns/1ps

module tb_la_output_fifo_parallel16_selftest_lq144;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg test_mode = 1'b0;

    wire par_clk;
    wire par_valid;
    wire [15:0] par_d;
    wire status_lock;
    wire status_overflow;
    wire status_input_xor;

    integer valid_count = 0;
    reg [15:0] expected_word = 16'd0;
    reg checking = 1'b0;
    integer timeout = 0;

    la_output_fifo_parallel16_selftest_lq144 dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .test_mode(test_mode),
        .par_clk(par_clk),
        .par_valid(par_valid),
        .par_d(par_d),
        .status_lock(status_lock),
        .status_overflow(status_overflow),
        .status_input_xor(status_input_xor)
    );

    always #10 osc_50m = ~osc_50m;

    always @(posedge par_clk) begin
        if (!reset_n || !status_lock) begin
            valid_count <= 0;
            expected_word <= 16'd0;
            checking <= 1'b0;
        end else if (par_valid) begin
            if (!checking) begin
                expected_word <= par_d + 16'd1;
                checking <= 1'b1;
            end else begin
                if (par_d !== expected_word) begin
                    $display("FAIL output word got=0x%04x expected=0x%04x count=%0d",
                        par_d, expected_word, valid_count);
                    $finish(1);
                end
                expected_word <= expected_word + 16'd1;
            end
            valid_count <= valid_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/output_fifo_parallel16/tb_la_output_fifo_parallel16_selftest_lq144.vcd");
        $dumpvars(0, tb_la_output_fifo_parallel16_selftest_lq144);
`endif

        reset_n = 1'b1;
        wait (status_lock == 1'b1);
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (4) @(posedge osc_50m);
        reset_n = 1'b1;

        timeout = 0;
        while ((valid_count < 128) && (timeout < 3000)) begin
            @(posedge par_clk);
            timeout = timeout + 1;
        end

        if (timeout >= 3000) begin
            $display("FAIL timeout valid_count=%0d lock=%0d overflow=%0d",
                valid_count, status_lock, status_overflow);
            $finish(1);
        end

        if (status_overflow) begin
            $display("FAIL unexpected overflow");
            $finish(1);
        end

        $display("PASS tb_la_output_fifo_parallel16_selftest_lq144 words=%0d last=0x%04x",
            valid_count, par_d);
        $finish;
    end
endmodule

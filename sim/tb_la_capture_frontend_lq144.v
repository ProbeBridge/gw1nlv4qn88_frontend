`timescale 1ns/1ps

module tb_la_capture_frontend_lq144;
    reg  [15:0] la_din;
    reg         fclk;
    reg         reset;
    reg         calib;
    wire        pclk_out;
    wire        capture_valid;
    wire [15:0] capture_word;

    integer frame;
    integer bit_idx;
    integer ch;
    integer errors;

    reg [127:0] expected_sample_major;
    reg [127:0] expected_channel_major;
    reg [127:0] prev_channel_major;
    reg [15:0]  expected_capture_word;

    la_capture_frontend_lq144 dut (
        .la_din(la_din),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .pclk_out(pclk_out),
        .capture_valid(capture_valid),
        .capture_word(capture_word)
    );

    function [7:0] channel_byte;
        input integer f;
        input integer c;
        begin
            channel_byte = (8'hA5 ^ ((f * 8'h1D) & 8'hFF) ^ ((c * 8'h31) & 8'hFF));
        end
    endfunction

    function [15:0] sample_word;
        input integer f;
        input integer b;
        integer i;
        reg [7:0] byte_value;
        begin
            sample_word = 16'd0;
            for (i = 0; i < 16; i = i + 1) begin
                byte_value = channel_byte(f, i);
                sample_word[i] = byte_value[b];
            end
        end
    endfunction

    task build_expected_frame;
        input integer f;
        integer i;
        begin
            expected_sample_major = 128'd0;
            expected_channel_major = 128'd0;
            for (i = 0; i < 8; i = i + 1) begin
                expected_sample_major[i * 16 +: 16] = sample_word(f, i);
            end
            for (i = 0; i < 16; i = i + 1) begin
                expected_channel_major[i * 8 +: 8] = channel_byte(f, i);
            end
        end
    endtask

    task build_expected_capture_word;
        integer i;
        begin
            expected_capture_word = 16'd0;
            for (i = 0; i < 16; i = i + 1) begin
                expected_capture_word[i] = ^prev_channel_major[i * 8 +: 8];
            end
        end
    endtask

    task drive_capture_edge;
        input [15:0] value;
        begin
            la_din = value;
            #0.8;
            fclk = ~fclk;
            #1.7;
        end
    endtask

    task check_frame;
        input integer f;
        begin
            #0.1;
            if (dut.sample_major !== expected_sample_major) begin
                $display("FAIL frame=%0d sample_major expected=%032x got=%032x",
                         f, expected_sample_major, dut.sample_major);
                errors = errors + 1;
            end

            if (dut.channel_major !== expected_channel_major) begin
                $display("FAIL frame=%0d channel_major expected=%032x got=%032x",
                         f, expected_channel_major, dut.channel_major);
                errors = errors + 1;
            end

            if (!capture_valid) begin
                $display("FAIL frame=%0d capture_valid was not asserted", f);
                errors = errors + 1;
            end

            if (f > 0) begin
                build_expected_capture_word();
                if (capture_word !== expected_capture_word) begin
                    $display("FAIL frame=%0d capture_word expected=%04x got=%04x",
                             f, expected_capture_word, capture_word);
                    errors = errors + 1;
                end
            end

            prev_channel_major = expected_channel_major;
        end
    endtask

    initial begin
        $dumpfile("wave/la_capture_frontend_lq144/la_capture_frontend_lq144_pass.vcd");
        $dumpvars(0, tb_la_capture_frontend_lq144);

        la_din = 16'd0;
        fclk = 1'b0;
        reset = 1'b1;
        calib = 1'b0;
        errors = 0;
        prev_channel_major = 128'd0;

        repeat (4) begin
            drive_capture_edge(16'd0);
        end

        reset = 1'b0;

        for (frame = 0; frame < 64; frame = frame + 1) begin
            build_expected_frame(frame);
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                drive_capture_edge(sample_word(frame, bit_idx));
            end
            check_frame(frame);
        end

        if (errors == 0) begin
            $display("PASS la_capture_frontend_lq144 frames=%0d", frame);
        end else begin
            $display("FAIL la_capture_frontend_lq144 errors=%0d", errors);
        end
        $finish;
    end
endmodule

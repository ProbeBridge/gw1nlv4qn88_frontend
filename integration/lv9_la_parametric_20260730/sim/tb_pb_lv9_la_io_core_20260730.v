`timescale 1ns / 1ps

module TLVDS_IBUF (
    output wire O,
    input  wire I,
    input  wire IB
);
    assign O = I & ~IB;
endmodule

module IDES8 #(
    parameter GSREN = "true",
    parameter LSREN = "true"
) (
    output wire Q0,
    output wire Q1,
    output wire Q2,
    output wire Q3,
    output wire Q4,
    output wire Q5,
    output wire Q6,
    output wire Q7,
    input  wire D,
    input  wire FCLK,
    input  wire PCLK,
    input  wire CALIB,
    input  wire RESET
);
    reg [7:0] sample_shift;
    reg [7:0] output_word;
    reg [2:0] sample_index;

    assign Q0 = output_word[0];
    assign Q1 = output_word[1];
    assign Q2 = output_word[2];
    assign Q3 = output_word[3];
    assign Q4 = output_word[4];
    assign Q5 = output_word[5];
    assign Q6 = output_word[6];
    assign Q7 = output_word[7];

    always @(posedge FCLK or negedge FCLK or posedge RESET) begin
        if (RESET) begin
            sample_shift <= 8'd0;
            output_word <= 8'd0;
            sample_index <= 3'd0;
        end else begin
            sample_shift[sample_index] <= D;
            if (sample_index == 3'd7) begin
                output_word <= {D, sample_shift[6:0]};
                sample_index <= 3'd0;
            end else begin
                sample_index <= sample_index + 3'd1;
            end
        end
    end

    wire unused = PCLK ^ CALIB;
endmodule

module tb_pb_lv9_la_io_core_20260730;
    reg sample_fclk = 1'b0;
    reg sample_pclk = 1'b0;
    reg reset = 1'b0;
    reg calib = 1'b0;
    reg [15:0] la_din_p = 16'd0;
    reg [15:0] la_ref_n = 16'd0;

    wire [63:0] channel_major_8;
    wire [95:0] channel_major_12;
    wire [127:0] channel_major_16;
    wire [15:0] checksum_8;
    wire [15:0] checksum_12;
    wire [15:0] checksum_16;
    wire [15:0] activity_8;
    wire [15:0] activity_12;
    wire [15:0] activity_16;

    pb_lv9_la_io_core_20260730 #(
        .NUM_CHANNELS(8)
    ) dut_8 (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(reset),
        .calib(calib),
        .la_din_p(la_din_p[7:0]),
        .la_ref_n(la_ref_n[7:0]),
        .channel_major(channel_major_8),
        .sample_checksum(checksum_8),
        .sample_activity(activity_8)
    );

    pb_lv9_la_io_core_20260730 #(
        .NUM_CHANNELS(12)
    ) dut_12 (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(reset),
        .calib(calib),
        .la_din_p(la_din_p[11:0]),
        .la_ref_n(la_ref_n[11:0]),
        .channel_major(channel_major_12),
        .sample_checksum(checksum_12),
        .sample_activity(activity_12)
    );

    pb_lv9_la_io_core_20260730 #(
        .NUM_CHANNELS(16)
    ) dut_16 (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(reset),
        .calib(calib),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(channel_major_16),
        .sample_checksum(checksum_16),
        .sample_activity(activity_16)
    );

    reg [127:0] expected_channel_major;
    reg [127:0] expected_capture_stage;
    reg [15:0] expected_checksum_8;
    reg [15:0] expected_checksum_12;
    reg [15:0] expected_checksum_16;
    reg [15:0] expected_previous_8;
    reg [15:0] expected_previous_12;
    reg [15:0] expected_previous_16;
    reg [15:0] expected_parity_stage_8;
    reg [15:0] expected_parity_stage_12;
    reg [15:0] expected_parity_stage_16;
    reg [15:0] expected_activity_8;
    reg [15:0] expected_activity_12;
    reg [15:0] expected_activity_16;
    integer checked_words;

    function [15:0] make_sample;
        input integer word_index;
        input integer sample_index_arg;
        integer channel_index;
        begin
            make_sample = 16'd0;
            for (channel_index = 0;
                 channel_index < 16;
                 channel_index = channel_index + 1) begin
                make_sample[channel_index] =
                    (((word_index * 11) +
                      (sample_index_arg * 5) +
                      (channel_index * 3)) % 7) < 3;
            end
        end
    endfunction

    function [15:0] make_reference;
        input integer word_index;
        input integer sample_index_arg;
        begin
            if (word_index == 0)
                make_reference = 16'd0;
            else
                make_reference =
                    (16'h8421 << (sample_index_arg % 4)) |
                    (16'h8421 >> (4 - (sample_index_arg % 4)));
        end
    endfunction

    function [15:0] fold_expected;
        input [127:0] data;
        input integer valid_bits;
        integer channel_index;
        integer sample_index_arg;
        begin
            fold_expected = 16'd0;
            for (channel_index = 0;
                 channel_index < (valid_bits / 8);
                 channel_index = channel_index + 1)
                for (sample_index_arg = 0;
                     sample_index_arg < 8;
                     sample_index_arg = sample_index_arg + 1)
                    fold_expected[channel_index] =
                        fold_expected[channel_index] ^
                        data[(channel_index * 8) + sample_index_arg];
        end
    endfunction

    task check_equal;
        input [127:0] actual;
        input [127:0] expected;
        input integer valid_bits;
        input integer channels;
        begin
            if ((actual & ({128{1'b1}} >> (128 - valid_bits))) !==
                (expected & ({128{1'b1}} >> (128 - valid_bits)))) begin
                $display("FAIL channel-major NUM_CHANNELS=%0d actual=%h expected=%h",
                         channels, actual, expected);
                $fatal(1);
            end
        end
    endtask

    task capture_and_check_word;
        input integer word_index;
        integer sample_index_arg;
        integer channel_index;
        reg [15:0] effective_sample;
        reg [15:0] fold_8;
        reg [15:0] fold_12;
        reg [15:0] fold_16;
        reg [15:0] capture_fold_8;
        reg [15:0] capture_fold_12;
        reg [15:0] capture_fold_16;
        begin
            expected_channel_major = 128'd0;
            for (sample_index_arg = 0;
                 sample_index_arg < 8;
                 sample_index_arg = sample_index_arg + 1) begin
                la_din_p = make_sample(word_index, sample_index_arg);
                la_ref_n = make_reference(word_index, sample_index_arg);
                effective_sample = la_din_p & ~la_ref_n;
                for (channel_index = 0;
                     channel_index < 16;
                     channel_index = channel_index + 1) begin
                    expected_channel_major[(channel_index * 8) +
                                           sample_index_arg] =
                        effective_sample[channel_index];
                end
                #1 sample_fclk = ~sample_fclk;
                #1;
            end

            capture_fold_8 = fold_expected(expected_capture_stage, 64);
            capture_fold_12 = fold_expected(expected_capture_stage, 96);
            capture_fold_16 = fold_expected(expected_capture_stage, 128);
            fold_8 = expected_parity_stage_8;
            fold_12 = expected_parity_stage_12;
            fold_16 = expected_parity_stage_16;

            expected_checksum_8 =
                {expected_checksum_8[14:0], expected_checksum_8[15]} ^
                fold_8;
            expected_checksum_12 =
                {expected_checksum_12[14:0], expected_checksum_12[15]} ^
                fold_12;
            expected_checksum_16 =
                {expected_checksum_16[14:0], expected_checksum_16[15]} ^
                fold_16;

            expected_activity_8 =
                expected_activity_8 ^ (fold_8 ^ expected_previous_8);
            expected_activity_12 =
                expected_activity_12 ^ (fold_12 ^ expected_previous_12);
            expected_activity_16 =
                expected_activity_16 ^ (fold_16 ^ expected_previous_16);
            expected_previous_8 = fold_8;
            expected_previous_12 = fold_12;
            expected_previous_16 = fold_16;

            #1 sample_pclk = 1'b1;
            #1;
            check_equal({64'd0, channel_major_8},
                        expected_channel_major, 64, 8);
            check_equal({32'd0, channel_major_12},
                        expected_channel_major, 96, 12);
            check_equal(channel_major_16,
                        expected_channel_major, 128, 16);
            if ((checksum_8 !== expected_checksum_8) ||
                (checksum_12 !== expected_checksum_12) ||
                (checksum_16 !== expected_checksum_16)) begin
                $display("FAIL checksum word=%0d got=%h/%h/%h expected=%h/%h/%h",
                         word_index, checksum_8, checksum_12, checksum_16,
                         expected_checksum_8, expected_checksum_12,
                         expected_checksum_16);
                $fatal(1);
            end
            if ((activity_8 !== expected_activity_8) ||
                (activity_12 !== expected_activity_12) ||
                (activity_16 !== expected_activity_16)) begin
                $display("FAIL activity word=%0d got=%h/%h/%h expected=%h/%h/%h",
                         word_index, activity_8, activity_12, activity_16,
                         expected_activity_8, expected_activity_12,
                         expected_activity_16);
                $fatal(1);
            end
            sample_pclk = 1'b0;
            expected_capture_stage = expected_channel_major;
            expected_parity_stage_8 = capture_fold_8;
            expected_parity_stage_12 = capture_fold_12;
            expected_parity_stage_16 = capture_fold_16;
            checked_words = checked_words + 1;
        end
    endtask

    initial begin
        expected_checksum_8 = 16'h1d0f;
        expected_checksum_12 = 16'h1d0f;
        expected_checksum_16 = 16'h1d0f;
        expected_previous_8 = 16'd0;
        expected_previous_12 = 16'd0;
        expected_previous_16 = 16'd0;
        expected_parity_stage_8 = 16'd0;
        expected_parity_stage_12 = 16'd0;
        expected_parity_stage_16 = 16'd0;
        expected_activity_8 = 16'd0;
        expected_activity_12 = 16'd0;
        expected_activity_16 = 16'd0;
        expected_capture_stage = 128'd0;
        checked_words = 0;

        #0.2 reset = 1'b1;
        #1 reset = 1'b0;

        capture_and_check_word(0);
        capture_and_check_word(0);
        capture_and_check_word(1);

        if (checked_words != 3)
            $fatal(1, "FAIL checked_words=%0d", checked_words);

        $display("PASS tb_pb_lv9_la_io_core_20260730 words=%0d checksum=%h/%h/%h activity=%0d/%0d/%0d",
                 checked_words, checksum_8, checksum_12, checksum_16,
                 activity_8, activity_12, activity_16);
        $finish;
    end
endmodule

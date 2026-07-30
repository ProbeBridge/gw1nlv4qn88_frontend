`timescale 1ns / 1ps

module tb_pb_dsi_b8_aligner_1to16_20260730;
    localparam integer WORD_COUNT = 6;

    reg word_clk = 1'b0;
    reg reset_n = 1'b0;
    reg enable = 1'b0;
    reg [15:0] raw_data0 = 16'd0;
    reg [15:0] raw_data1 = 16'd0;
    wire [15:0] data_out0;
    wire [15:0] data_out1;
    wire locked;

    reg [15:0] words0 [0:WORD_COUNT-1];
    reg [15:0] words1 [0:WORD_COUNT-1];
    integer errors = 0;
    integer observed = 0;
    integer case_active = 0;
    integer case_index = 0;
    integer drive_index;
    reg [15:0] current0;
    reg [15:0] current1;
    reg [15:0] previous_word0;
    reg [15:0] previous_word1;

    always #5 word_clk = ~word_clk;

    pb_dsi_b8_aligner_2lane_1to16_20260730 dut (
        .word_clk(word_clk),
        .reset_n(reset_n),
        .enable(enable),
        .raw_data0(raw_data0),
        .raw_data1(raw_data1),
        .data_out0(data_out0),
        .data_out1(data_out1),
        .locked(locked)
    );

    always @(negedge word_clk) begin
        if (case_active != 0 && locked && observed < WORD_COUNT) begin
            if (data_out0 !== words0[observed] ||
                data_out1 !== words1[observed]) begin
                $display(
                    "ERROR case=%0d word=%0d got=%04x/%04x expected=%04x/%04x",
                    case_index, observed, data_out0, data_out1,
                    words0[observed], words1[observed]
                );
                errors = errors + 1;
            end
            observed = observed + 1;
        end
    end

    function [15:0] shifted_word;
        input [15:0] current_word;
        input [15:0] previous_word;
        input integer shift;
        begin
            if (shift == 0) begin
                shifted_word = current_word;
            end else begin
                shifted_word =
                    (current_word << shift) |
                    (previous_word >> (16 - shift));
            end
        end
    endfunction

    task run_case;
        input integer shift0;
        input integer shift1;
        input integer lane1_word_skew;
        begin
            case_active = 0;
            enable = 1'b0;
            raw_data0 = 16'd0;
            raw_data1 = 16'd0;
            repeat (3) @(negedge word_clk);
            previous_word0 = 16'd0;
            previous_word1 = 16'd0;
            observed = 0;
            case_index = case_index + 1;
            enable = 1'b1;
            case_active = 1;

            for (drive_index = 0;
                 drive_index < WORD_COUNT + lane1_word_skew + 10;
                 drive_index = drive_index + 1) begin
                if (drive_index < WORD_COUNT) begin
                    current0 = words0[drive_index];
                end else begin
                    current0 = 16'h6d5a + drive_index;
                end
                if (drive_index >= lane1_word_skew &&
                    drive_index - lane1_word_skew < WORD_COUNT) begin
                    current1 = words1[drive_index - lane1_word_skew];
                end else if (drive_index < lane1_word_skew) begin
                    current1 = 16'h0000;
                end else begin
                    current1 = 16'h4b39 + drive_index;
                end

                @(negedge word_clk);
                raw_data0 = shifted_word(
                    current0, previous_word0, shift0
                );
                raw_data1 = shifted_word(
                    current1, previous_word1, shift1
                );
                previous_word0 = current0;
                previous_word1 = current1;
            end

            repeat (6) @(negedge word_clk);
            case_active = 0;
            if (observed != WORD_COUNT) begin
                $display(
                    "ERROR case=%0d observed=%0d expected=%0d locked=%0d",
                    case_index, observed, WORD_COUNT, locked
                );
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        words0[0] = 16'h10b8;
        words0[1] = 16'h3231;
        words0[2] = 16'h5453;
        words0[3] = 16'h7675;
        words0[4] = 16'h9897;
        words0[5] = 16'hbab9;
        words1[0] = 16'h20b8;
        words1[1] = 16'h4241;
        words1[2] = 16'h6463;
        words1[3] = 16'h8685;
        words1[4] = 16'ha8a7;
        words1[5] = 16'hcac9;

        repeat (4) @(negedge word_clk);
        reset_n = 1'b1;
        run_case(0, 0, 0);
        run_case(3, 5, 0);
        run_case(7, 1, 1);

        if (errors == 0) begin
            $display(
                "PASS tb_pb_dsi_b8_aligner_1to16_20260730 cases=%0d",
                case_index
            );
        end else begin
            $display(
                "FAIL tb_pb_dsi_b8_aligner_1to16_20260730 errors=%0d",
                errors
            );
        end
        $finish;
    end
endmodule

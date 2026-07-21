`timescale 1ns / 1ps

module tb_pb_dsi_b8_aligner_2lane_20260721;
    reg byte_clk = 1'b0;
    reg reset_n = 1'b0;
    reg enable = 1'b0;
    reg [7:0] raw_data0 = 8'd0;
    reg [7:0] raw_data1 = 8'd0;
    wire [7:0] data_out0;
    wire [7:0] data_out1;
    wire locked;

    integer errors = 0;
    integer case_index;
    integer offset0_index;
    integer offset1_index;
    integer byte_skew_index;

    localparam integer STREAM_BYTES = 24;
    localparam integer RAW_CHUNKS = 40;

    pb_dsi_b8_aligner_2lane_20260721 dut (
        .byte_clk(byte_clk),
        .reset_n(reset_n),
        .enable(enable),
        .raw_data0(raw_data0),
        .raw_data1(raw_data1),
        .data_out0(data_out0),
        .data_out1(data_out1),
        .locked(locked)
    );

    always #4 byte_clk = ~byte_clk;

    function [7:0] expected0;
        input integer index;
        begin
            if (index == 0 || index == 6 || index == 16)
                expected0 = 8'hb8;
            else
                expected0 = 8'h20 + index;
        end
    endfunction

    function [7:0] expected1;
        input integer index;
        begin
            if (index == 0 || index == 11 || index == 16)
                expected1 = 8'hb8;
            else
                expected1 = 8'h60 + index;
        end
    endfunction

    task run_shift_case;
        input integer offset0;
        input integer offset1;
        input integer byte_skew;
        reg [319:0] stream0;
        reg [319:0] stream1;
        integer byte_index;
        integer chunk_index;
        integer output_index;
        integer start0;
        integer start1;
        integer saw_locked;
        begin
            enable = 1'b0;
            raw_data0 = 8'd0;
            raw_data1 = 8'd0;
            repeat (2) @(posedge byte_clk);

            stream0 = 320'd0;
            stream1 = 320'd0;
            start0 = 24 + offset0;
            start1 = 24 + offset1 + byte_skew * 8;
            for (byte_index = 0; byte_index < STREAM_BYTES;
                 byte_index = byte_index + 1) begin
                stream0[start0 + byte_index * 8 +: 8] =
                    expected0(byte_index);
                stream1[start1 + byte_index * 8 +: 8] =
                    expected1(byte_index);
            end

            enable = 1'b1;
            output_index = 0;
            saw_locked = 0;
            for (chunk_index = 0; chunk_index < RAW_CHUNKS;
                 chunk_index = chunk_index + 1) begin
                @(negedge byte_clk);
                raw_data0 = stream0 >> (chunk_index * 8);
                raw_data1 = stream1 >> (chunk_index * 8);
                @(posedge byte_clk);
                #1;
                if (saw_locked && !locked) begin
                    $display("ERROR offsets=%0d/%0d skew=%0d lock dropped",
                             offset0, offset1, byte_skew);
                    errors = errors + 1;
                end
                if (locked)
                    saw_locked = 1;
                if (locked && output_index < STREAM_BYTES) begin
                    if (data_out0 !== expected0(output_index) ||
                        data_out1 !== expected1(output_index)) begin
                        $display("ERROR offsets=%0d/%0d skew=%0d index=%0d got=%02x/%02x expected=%02x/%02x",
                                 offset0, offset1, byte_skew, output_index,
                                 data_out0, data_out1,
                                 expected0(output_index),
                                 expected1(output_index));
                        errors = errors + 1;
                    end
                    output_index = output_index + 1;
                end
            end
            if (output_index != STREAM_BYTES) begin
                $display("ERROR offsets=%0d/%0d skew=%0d produced %0d bytes",
                         offset0, offset1, byte_skew, output_index);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        repeat (3) @(posedge byte_clk);
        reset_n = 1'b1;
        case_index = 0;
        for (byte_skew_index = -1; byte_skew_index <= 1;
             byte_skew_index = byte_skew_index + 1) begin
            for (offset0_index = 0; offset0_index < 8;
                 offset0_index = offset0_index + 1) begin
                for (offset1_index = 0; offset1_index < 8;
                     offset1_index = offset1_index + 1) begin
                    run_shift_case(offset0_index, offset1_index,
                                   byte_skew_index);
                    case_index = case_index + 1;
                end
            end
        end
        if (errors == 0) begin
            $display("PASS tb_pb_dsi_b8_aligner_2lane_20260721 cases=%0d",
                     case_index);
        end else begin
            $display("FAIL tb_pb_dsi_b8_aligner_2lane_20260721 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

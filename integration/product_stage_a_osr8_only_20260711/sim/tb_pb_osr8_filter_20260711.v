`timescale 1ns / 1ps

module tb_pb_osr8_filter_20260711;
    reg [7:0] sample_byte = 8'h00;
    reg hold_bit = 1'b0;
    wire filtered_bit;
    wire tie;

    pb_osr8_filter_20260711 dut (
        .sample_byte(sample_byte),
        .hold_bit(hold_bit),
        .filtered_bit(filtered_bit),
        .tie(tie)
    );

    task expect_filter;
        input [7:0] value;
        input hold;
        input exp_bit;
        input exp_tie;
        begin
            sample_byte = value;
            hold_bit = hold;
            #1;
            if ((filtered_bit !== exp_bit) || (tie !== exp_tie)) begin
                $fatal(1, "FAIL filter sample=0x%02x hold=%0d bit=%0d tie=%0d expected bit=%0d tie=%0d",
                       value, hold, filtered_bit, tie, exp_bit, exp_tie);
            end
        end
    endtask

    initial begin
        expect_filter(8'h00, 1'b0, 1'b0, 1'b0);
        expect_filter(8'h07, 1'b1, 1'b0, 1'b0);
        expect_filter(8'h1f, 1'b0, 1'b1, 1'b0);
        expect_filter(8'hff, 1'b0, 1'b1, 1'b0);
        expect_filter(8'h0f, 1'b0, 1'b0, 1'b1);
        expect_filter(8'h0f, 1'b1, 1'b1, 1'b1);
        $display("PASS tb_pb_osr8_filter_20260711");
        $finish;
    end
endmodule

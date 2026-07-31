`timescale 1ns / 1ps

module tb_pb_lv9_encoder_clock_62m5_20260731;
    reg clk_125m = 1'b0;
    reg reset_async = 1'b1;
    wire clk_62m5;
    always #4 clk_125m = ~clk_125m;

    pb_lv9_encoder_clock_62m5_20260731 u_dut (
        .clk_125m(clk_125m),
        .reset_async(reset_async),
        .clk_62m5(clk_62m5)
    );

    integer input_rises = 0;
    integer output_rises = 0;
    always @(posedge clk_125m)
        if (!reset_async)
            input_rises = input_rises + 1;
    always @(posedge clk_62m5)
        output_rises = output_rises + 1;

    initial begin
        repeat (4) @(posedge clk_125m);
        @(negedge clk_125m);
        reset_async = 1'b0;
        repeat (16) @(posedge clk_125m);
        #1;
        if (input_rises != 16 || output_rises != 8) begin
            $display(
                "FAIL encoder clock input=%0d output=%0d expected=16/8",
                input_rises, output_rises);
            $fatal(1);
        end

        @(negedge clk_125m);
        reset_async = 1'b1;
        #1;
        if (clk_62m5 !== 1'b0) begin
            $display(
                "FAIL encoder clock async reset output=%b",
                clk_62m5);
            $fatal(1);
        end

        $display(
            "PASS tb_pb_lv9_encoder_clock_62m5_20260731 input=%0d output=%0d",
            input_rises, output_rises);
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_lv9_status_level_cdc_20260731;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg [7:0] async_levels = 8'd0;
    wire [7:0] sync_levels;
    always #10 clk = ~clk;

    pb_lv9_status_level_cdc_20260731 #(
        .WIDTH(8)
    ) u_dut (
        .clk(clk),
        .reset(reset),
        .async_levels(async_levels),
        .sync_levels(sync_levels)
    );

    task expect_levels;
        input [7:0] expected;
        begin
            #1;
            if (sync_levels !== expected) begin
                $display(
                    "FAIL status CDC got=%h expected=%h time=%0t",
                    sync_levels, expected, $time);
                $fatal(1);
            end
        end
    endtask

    integer bit_index;
    reg [7:0] expected_levels;
    initial begin
        repeat (3) @(posedge clk);
        reset = 1'b0;
        @(posedge clk);
        expect_levels(8'h00);

        expected_levels = 8'h00;
        for (bit_index = 0; bit_index < 8;
             bit_index = bit_index + 1) begin
            @(negedge clk);
            async_levels[bit_index] = 1'b1;
            @(posedge clk);
            expect_levels(expected_levels);
            @(posedge clk);
            expected_levels[bit_index] = 1'b1;
            expect_levels(expected_levels);
        end

        @(negedge clk);
        async_levels = 8'h00;
        @(posedge clk);
        expect_levels(8'hff);
        @(posedge clk);
        expect_levels(8'h00);

        // Assertion of reset is asynchronous in the destination domain.
        #3 reset = 1'b1;
        #1;
        expect_levels(8'h00);
        reset = 1'b0;

        $display("PASS tb_pb_lv9_status_level_cdc_20260731");
        $finish;
    end
endmodule

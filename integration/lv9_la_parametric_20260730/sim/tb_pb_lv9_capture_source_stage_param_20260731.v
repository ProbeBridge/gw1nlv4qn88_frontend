`timescale 1ns / 1ps

module tb_pb_lv9_capture_source_stage_param_20260731 #(
    parameter integer NUM_CHANNELS = 8
);
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg source_select = 1'b1;
    reg synthetic_valid = 1'b0;
    reg [NUM_CHANNELS*8-1:0] synthetic_channel_major;
    reg external_valid = 1'b0;
    reg [NUM_CHANNELS*8-1:0] external_channel_major;
    wire output_valid;
    wire output_source;
    wire [NUM_CHANNELS*8-1:0] output_channel_major;

    always #5 clk = ~clk;

    pb_lv9_capture_source_stage_param_20260731 #(
        .NUM_CHANNELS(NUM_CHANNELS)
    ) dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .source_select(source_select),
        .synthetic_valid(synthetic_valid),
        .synthetic_channel_major(synthetic_channel_major),
        .external_valid(external_valid),
        .external_channel_major(external_channel_major),
        .output_valid(output_valid),
        .output_source(output_source),
        .output_channel_major(output_channel_major)
    );

    task check_output;
        input expected_valid;
        input expected_source;
        input [NUM_CHANNELS*8-1:0] expected_data;
        input [255:0] label;
        begin
            @(posedge clk);
            #1;
            if (output_valid !== expected_valid ||
                output_source !== expected_source ||
                (expected_valid &&
                 output_channel_major !== expected_data)) begin
                $display(
                    "FAIL source-stage N=%0d %0s valid=%b/%b source=%b/%b data=%h/%h",
                    NUM_CHANNELS, label,
                    output_valid, expected_valid,
                    output_source, expected_source,
                    output_channel_major, expected_data
                );
                $fatal(1);
            end
        end
    endtask

    initial begin
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha1}};
        external_channel_major =
            {NUM_CHANNELS{8'h51}};

        repeat (3) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;
        synthetic_valid = 1'b1;
        external_valid = 1'b1;

        check_output(1'b1, 1'b1,
                     {NUM_CHANNELS{8'ha1}}, "synthetic first");

        @(negedge clk);
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha2}};
        external_channel_major =
            {NUM_CHANNELS{8'h52}};
        check_output(1'b1, 1'b1,
                     {NUM_CHANNELS{8'ha2}}, "synthetic stream");

        // A live source switch is explicitly represented by one invalid beat.
        @(negedge clk);
        source_select = 1'b0;
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha3}};
        external_channel_major =
            {NUM_CHANNELS{8'h53}};
        check_output(1'b0, 1'b1,
                     {NUM_CHANNELS{8'ha3}}, "switch bubble");

        @(negedge clk);
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha4}};
        external_channel_major =
            {NUM_CHANNELS{8'h54}};
        check_output(1'b1, 1'b0,
                     {NUM_CHANNELS{8'h54}}, "external aligned");

        // Clear flushes valid but keeps the replicated selector tracking.
        @(negedge clk);
        clear = 1'b1;
        source_select = 1'b1;
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha5}};
        check_output(1'b0, 1'b0,
                     {NUM_CHANNELS{8'h54}}, "clear and switch");

        @(negedge clk);
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha6}};
        check_output(1'b0, 1'b1,
                     {NUM_CHANNELS{8'ha6}}, "clear tracks source");

        @(negedge clk);
        clear = 1'b0;
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha7}};
        check_output(1'b1, 1'b1,
                     {NUM_CHANNELS{8'ha7}}, "restart aligned");

        @(negedge clk);
        synthetic_valid = 1'b0;
        synthetic_channel_major =
            {NUM_CHANNELS{8'ha8}};
        check_output(1'b0, 1'b1,
                     {NUM_CHANNELS{8'ha8}}, "selected invalid");

        $display(
            "PASS capture-source-stage N=%0d switch_bubble=1 clear_restart=1",
            NUM_CHANNELS
        );
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_lv9_sample_trigger_param_20260730;
    localparam [2:0] MODE_DISABLED = 3'd0;
    localparam [2:0] MODE_LEVEL    = 3'd1;
    localparam [2:0] MODE_EDGE     = 3'd2;
    localparam [2:0] MODE_RISE     = 3'd3;
    localparam [2:0] MODE_FALL     = 3'd4;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;

    reg valid8 = 1'b0;
    reg [63:0] samples8 = 64'd0;
    reg [2:0] mode8 = MODE_DISABLED;
    reg [15:0] mask8 = 16'd0;
    reg [15:0] value8 = 16'd0;
    wire hit8;
    wire [2:0] index8;
    wire hit8_trim;
    wire [2:0] index8_trim;

    reg valid12 = 1'b0;
    reg [95:0] samples12 = 96'd0;
    reg [2:0] mode12 = MODE_DISABLED;
    reg [15:0] mask12 = 16'd0;
    reg [15:0] value12 = 16'd0;
    wire hit12;
    wire [2:0] index12;

    reg valid16 = 1'b0;
    reg [127:0] samples16 = 128'd0;
    reg [2:0] mode16 = MODE_DISABLED;
    reg [15:0] mask16 = 16'd0;
    reg [15:0] value16 = 16'd0;
    wire hit16;
    wire [2:0] index16;

    integer tests = 0;
    integer failures = 0;

    always #5 clk = ~clk;

    pb_lv9_sample_trigger_param_20260730 #(
        .NUM_CHANNELS(8)
    ) dut8 (
        .clk(clk), .reset(reset), .clear(clear),
        .beat_valid(valid8), .channel_major(samples8),
        .trigger_mode(mode8), .trigger_mask(mask8),
        .trigger_value(value8), .trigger_hit(hit8),
        .trigger_sample_index(index8)
    );

    pb_lv9_sample_trigger_param_20260730 #(
        .NUM_CHANNELS(8),
        .ENABLE_ANY_EDGE(0),
        .ENABLE_RISE(0),
        .ENABLE_FALL(0)
    ) dut8_trim (
        .clk(clk), .reset(reset), .clear(clear),
        .beat_valid(valid8), .channel_major(samples8),
        .trigger_mode(mode8), .trigger_mask(mask8),
        .trigger_value(value8), .trigger_hit(hit8_trim),
        .trigger_sample_index(index8_trim)
    );

    pb_lv9_sample_trigger_param_20260730 #(
        .NUM_CHANNELS(12)
    ) dut12 (
        .clk(clk), .reset(reset), .clear(clear),
        .beat_valid(valid12), .channel_major(samples12),
        .trigger_mode(mode12), .trigger_mask(mask12),
        .trigger_value(value12), .trigger_hit(hit12),
        .trigger_sample_index(index12)
    );

    pb_lv9_sample_trigger_param_20260730 #(
        .NUM_CHANNELS(16)
    ) dut16 (
        .clk(clk), .reset(reset), .clear(clear),
        .beat_valid(valid16), .channel_major(samples16),
        .trigger_mode(mode16), .trigger_mask(mask16),
        .trigger_value(value16), .trigger_hit(hit16),
        .trigger_sample_index(index16)
    );

    task check8;
        input expected_hit;
        input [2:0] expected_index;
        begin
            tests = tests + 1;
            if ((hit8 !== expected_hit) ||
                (expected_hit && (index8 !== expected_index))) begin
                $display("FAIL 8ch hit=%b index=%0d expected=%b/%0d",
                         hit8, index8, expected_hit, expected_index);
                failures = failures + 1;
            end
        end
    endtask

    task check12;
        input expected_hit;
        input [2:0] expected_index;
        begin
            tests = tests + 1;
            if ((hit12 !== expected_hit) ||
                (expected_hit && (index12 !== expected_index))) begin
                $display("FAIL 12ch hit=%b index=%0d expected=%b/%0d",
                         hit12, index12, expected_hit, expected_index);
                failures = failures + 1;
            end
        end
    endtask

    task check16;
        input expected_hit;
        input [2:0] expected_index;
        begin
            tests = tests + 1;
            if ((hit16 !== expected_hit) ||
                (expected_hit && (index16 !== expected_index))) begin
                $display("FAIL 16ch hit=%b index=%0d expected=%b/%0d",
                         hit16, index16, expected_hit, expected_index);
                failures = failures + 1;
            end
        end
    endtask

    task accept8;
        begin
            valid8 = 1'b1;
            @(posedge clk);
            #1;
            valid8 = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    task accept12;
        begin
            valid12 = 1'b1;
            @(posedge clk);
            #1;
            valid12 = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    task accept16;
        begin
            valid16 = 1'b1;
            @(posedge clk);
            #1;
            valid16 = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    task clear_all;
        begin
            clear = 1'b1;
            @(posedge clk);
            #1;
            clear = 1'b0;
            valid8 = 1'b0;
            valid12 = 1'b0;
            valid16 = 1'b0;
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1 reset = 1'b0;

        // 8ch sparse level compare. Samples 3 and 6 match channels 0=1,
        // 7=0, and the priority encoder must return sample 3.
        clear_all();
        mode8 = MODE_LEVEL;
        mask8 = 16'h0081;
        value8 = 16'h0001;
        samples8 = 64'd0;
        samples8[0 * 8 + 3] = 1'b1;
        samples8[0 * 8 + 6] = 1'b1;
        samples8[7 * 8 + 0] = 1'b1;
        samples8[7 * 8 + 1] = 1'b1;
        samples8[7 * 8 + 2] = 1'b1;
        samples8[7 * 8 + 4] = 1'b1;
        samples8[7 * 8 + 5] = 1'b1;
        samples8[7 * 8 + 7] = 1'b1;
        accept8();
        check8(1'b1, 3'd3);

        // Disabled and zero-mask configurations never trigger.
        mode8 = MODE_DISABLED;
        accept8();
        check8(1'b0, 3'd0);
        mode8 = MODE_LEVEL;
        mask8 = 16'd0;
        samples8 = {64{1'b1}};
        accept8();
        check8(1'b0, 3'd0);

        // High ABI mask bits are physically absent in an 8ch build.
        mask8 = 16'h1000;
        value8 = 16'h1000;
        accept8();
        check8(1'b0, 3'd0);
        mask8 = 16'h1001;
        value8 = 16'h1001;
        samples8 = 64'd0;
        samples8[0 * 8 + 4] = 1'b1;
        accept8();
        check8(1'b1, 3'd4);

        // Trimmed product still supports level but removes edge modes.
        tests = tests + 1;
        if ((hit8_trim !== 1'b1) || (index8_trim !== 3'd4)) begin
            $display("FAIL trimmed level mode");
            failures = failures + 1;
        end
        mode8 = MODE_EDGE;
        samples8 = 64'd0;
        samples8[0 * 8 + 0] = 1'b1;
        accept8();
        check8(1'b1, 3'd0);
        tests = tests + 1;
        if (hit8_trim !== 1'b0) begin
            $display("FAIL trimmed edge mode was not removed");
            failures = failures + 1;
        end

        // 12ch rising edge across a beat boundary. The first beat ends with
        // mismatch, while sample zero of the next beat matches channels 2/11.
        clear_all();
        mode12 = MODE_RISE;
        mask12 = 16'h0804;
        value12 = 16'h0804;
        samples12 = 96'd0;
        accept12();
        check12(1'b0, 3'd0);

        // With no valid history, a matching sample zero is not a synthetic
        // rise. Internal transitions in that same beat remain detectable.
        clear_all();
        mode12 = MODE_RISE;
        mask12 = 16'h0004;
        value12 = 16'h0004;
        samples12 = {96{1'b1}};
        accept12();
        check12(1'b0, 3'd0);
        samples12 = 96'd0;
        accept12();
        check12(1'b0, 3'd0);
        samples12[2 * 8 + 0] = 1'b1;
        accept12();
        check12(1'b1, 3'd0);

        // A mask/value update invalidates only the cross-beat comparison.
        mask12 = 16'h0008;
        value12 = 16'h0008;
        samples12 = 96'd0;
        samples12[3 * 8 + 0] = 1'b1;
        accept12();
        check12(1'b0, 3'd0);
        samples12[3 * 8 + 0] = 1'b0;
        samples12[3 * 8 + 1] = 1'b1;
        accept12();
        check12(1'b1, 3'd1);

        clear_all();
        mode12 = MODE_RISE;
        mask12 = 16'h0804;
        value12 = 16'h0804;
        samples12 = 96'd0;
        accept12();
        check12(1'b0, 3'd0);
        samples12[2 * 8 + 0] = 1'b1;
        samples12[11 * 8 + 0] = 1'b1;
        samples12[2 * 8 + 1] = 1'b1;
        samples12[11 * 8 + 1] = 1'b1;
        accept12();
        check12(1'b1, 3'd0);

        // Hold beat_valid low: no output pulse and no history update.
        @(posedge clk);
        #1;
        check12(1'b0, 3'd0);

        // 16ch checks every point in a beat. A rise occurs at sample 2 and a
        // fall at sample 5; any-edge mode must report the earlier transition.
        clear_all();
        mode16 = MODE_EDGE;
        mask16 = 16'h8401;
        value16 = 16'h8001;
        samples16 = 128'd0;
        samples16[0 * 8 + 2] = 1'b1;
        samples16[15 * 8 + 2] = 1'b1;
        samples16[0 * 8 + 3] = 1'b1;
        samples16[15 * 8 + 3] = 1'b1;
        samples16[0 * 8 + 4] = 1'b1;
        samples16[15 * 8 + 4] = 1'b1;
        accept16();
        check16(1'b1, 3'd2);

        // Fall detection crosses the next boundary because the prior beat
        // ended mismatching. First establish a matching final sample.
        clear_all();
        mode16 = MODE_LEVEL;
        samples16 = 128'd0;
        samples16[0 * 8 + 7] = 1'b1;
        samples16[15 * 8 + 7] = 1'b1;
        accept16();
        check16(1'b1, 3'd7);
        mode16 = MODE_FALL;
        samples16 = 128'd0;
        accept16();
        check16(1'b1, 3'd0);

        // Consecutive valid beats exercise the fixed pipeline latency. Beat A
        // is reported while B is accepted, B while C is accepted, and the
        // final beat C must still be reported after beat_valid goes low.
        clear_all();
        mode8 = MODE_LEVEL;
        mask8 = 16'h0001;
        value8 = 16'h0001;
        samples8 = 64'd0;
        samples8[0 * 8 + 5] = 1'b1;
        valid8 = 1'b1;
        @(posedge clk);
        #1;
        check8(1'b0, 3'd0);

        samples8 = 64'd0;
        @(posedge clk);
        #1;
        check8(1'b1, 3'd5);

        samples8[0 * 8 + 7] = 1'b1;
        @(posedge clk);
        #1;
        check8(1'b0, 3'd0);

        valid8 = 1'b0;
        @(posedge clk);
        #1;
        check8(1'b1, 3'd7);

        @(posedge clk);
        #1;
        check8(1'b0, 3'd0);

        // Continuous edge-mode traffic must compare against the immediately
        // preceding accepted beat while the next match vector is in flight.
        clear_all();
        mode12 = MODE_RISE;
        mask12 = 16'h0804;
        value12 = 16'h0804;
        samples12 = 96'd0;
        valid12 = 1'b1;
        @(posedge clk);
        #1;
        check12(1'b0, 3'd0);

        samples12[2 * 8 +: 8] = 8'hff;
        samples12[11 * 8 +: 8] = 8'hff;
        @(posedge clk);
        #1;
        check12(1'b0, 3'd0);

        samples12 = 96'd0;
        @(posedge clk);
        #1;
        check12(1'b1, 3'd0);

        valid12 = 1'b0;
        @(posedge clk);
        #1;
        check12(1'b0, 3'd0);

        if (failures == 0)
            $display("PASS tb_pb_lv9_sample_trigger_param_20260730 tests=%0d",
                     tests);
        else
            $display("FAIL tb_pb_lv9_sample_trigger_param_20260730 failures=%0d tests=%0d",
                     failures, tests);
        $finish;
    end
endmodule

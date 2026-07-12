`timescale 1ns / 1ps

module tb_pb_sample_trigger_8ch_20260712;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg [63:0] channel_major = 64'd0;
    reg input_block_done = 1'b0;
    reg trigger_enable = 1'b0;
    reg [1:0] trigger_mode = 2'd0;
    reg [15:0] trigger_mask = 16'h0001;
    reg [15:0] trigger_value = 16'h0000;
    reg [1:0] pre_blocks = 2'd0;
    reg [1:0] post_blocks = 2'd0;

    wire armed;
    wire fired;
    wire complete;
    wire [15:0] trigger_block_id;
    wire [9:0] trigger_sample_offset;

    integer tests = 0;
    integer block_number;
    integer beat_number;
    integer total_beat;

    always #5 clk = ~clk;

    pb_sample_trigger_8ch_20260712 dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .capture_enable(capture_enable),
        .source_valid(source_valid),
        .channel_major(channel_major),
        .input_block_done(input_block_done),
        .trigger_enable(trigger_enable),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .pre_blocks(pre_blocks),
        .post_blocks(post_blocks),
        .armed(armed),
        .fired(fired),
        .complete(complete),
        .trigger_block_id(trigger_block_id),
        .trigger_sample_offset(trigger_sample_offset)
    );

    function [63:0] counter16_beat;
        input integer sample_base;
        integer sample_index;
        integer channel_index;
        integer sample_value;
        begin
            counter16_beat = 64'd0;
            for (sample_index = 0; sample_index < 8;
                 sample_index = sample_index + 1) begin
                sample_value = (sample_base + sample_index) & 16'hffff;
                for (channel_index = 0; channel_index < 8;
                     channel_index = channel_index + 1) begin
                    counter16_beat[channel_index * 8 + sample_index] =
                        (sample_value >> channel_index) & 1;
                end
            end
        end
    endfunction

    task drive_beat;
        input [63:0] beat_data;
        input last_beat;
        begin
            @(negedge clk);
            channel_major = beat_data;
            source_valid = 1'b1;
            input_block_done = last_beat;
            @(posedge clk);
            #1;
        end
    endtask

    task flush_block_done;
        begin
            @(negedge clk);
            source_valid = 1'b0;
            input_block_done = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            input_block_done = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    task pulse_clear;
        begin
            @(negedge clk);
            clear = 1'b1;
            source_valid = 1'b0;
            input_block_done = 1'b0;
            @(posedge clk);
            @(negedge clk);
            clear = 1'b0;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        reset = 1'b0;
        capture_enable = 1'b1;
        trigger_enable = 1'b1;

        // Counter16 level match is ignored until two complete pre-trigger
        // blocks exist. Block 2 sample 0 fires; block 3 is the one post block.
        trigger_mode = 2'd0;
        trigger_mask = 16'h00ff;
        trigger_value = 16'h0000;
        pre_blocks = 2'd2;
        post_blocks = 2'd1;
        for (total_beat = 0; total_beat < 4 * 128;
             total_beat = total_beat + 1) begin
            drive_beat(counter16_beat(total_beat * 8),
                       (total_beat != 0) && ((total_beat % 128) == 0));
        end
        flush_block_done();
        if (!fired || !complete || trigger_block_id != 16'd2 ||
            trigger_sample_offset != 10'd0) begin
            $fatal(1, "FAIL counter trigger fired=%0b complete=%0b block=%0d offset=%0d",
                   fired, complete, trigger_block_id, trigger_sample_offset);
        end
        tests = tests + 1;

        // Rising edge into value=1 at sample 4 of the first beat.
        pulse_clear();
        trigger_mode = 2'd1;
        trigger_mask = 16'h0001;
        trigger_value = 16'h0001;
        pre_blocks = 2'd0;
        post_blocks = 2'd0;
        @(posedge clk);
        drive_beat({56'd0, 8'b11110000}, 1'b0);
        flush_block_done();
        if (!fired || !complete || trigger_block_id != 16'd0 ||
            trigger_sample_offset != 10'd4) begin
            $fatal(1, "FAIL rising trigger block=%0d offset=%0d",
                   trigger_block_id, trigger_sample_offset);
        end
        tests = tests + 1;

        // Start matched, then leave value=1 at sample 4 of the next beat.
        pulse_clear();
        trigger_mode = 2'd2;
        drive_beat({56'd0, 8'hff}, 1'b0);
        drive_beat({56'd0, 8'b00001111}, 1'b0);
        flush_block_done();
        if (!fired || !complete || trigger_block_id != 16'd0 ||
            trigger_sample_offset != 10'd12) begin
            $fatal(1, "FAIL falling trigger block=%0d offset=%0d",
                   trigger_block_id, trigger_sample_offset);
        end
        tests = tests + 1;

        // Prefill readiness must not disappear when the 16-bit block ID
        // wraps. The separate two-bit prefill counter saturates at three.
        pulse_clear();
        trigger_mode = 2'd0;
        trigger_mask = 16'h0001;
        trigger_value = 16'h0001;
        pre_blocks = 2'd2;
        post_blocks = 2'd0;
        source_valid = 1'b0;
        for (block_number = 0; block_number < 65538;
             block_number = block_number + 1) begin
            @(negedge clk);
            input_block_done = 1'b1;
            @(posedge clk);
            #1;
            if ((block_number >= 1) && !armed) begin
                $fatal(1, "FAIL prefill disarmed at block pulse=%0d id=%0d",
                       block_number, dut.completed_blocks);
            end
        end
        @(negedge clk);
        input_block_done = 1'b0;
        tests = tests + 1;

        source_valid = 1'b0;
        input_block_done = 1'b0;
        $display("PASS tb_pb_sample_trigger_8ch_20260712 tests=%0d", tests);
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "FAIL trigger simulation timeout");
    end
endmodule

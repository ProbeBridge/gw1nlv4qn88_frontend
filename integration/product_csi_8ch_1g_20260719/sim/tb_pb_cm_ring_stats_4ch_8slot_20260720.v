`timescale 1ns / 1ps

module tb_pb_cm_ring_stats_4ch_8slot_20260720;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg cap_clear = 1'b0;
    reg fast_clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg [31:0] channel_major = 32'd0;
    reg [3:0] byte_changed = 4'd0;
    reg fast_rd_en = 1'b0;
    reg [9:0] fast_rd_addr = 10'd0;

    wire input_block_done;
    wire block_commit;
    wire [2:0] capture_slot;
    wire sample_accept;
    wire capacity_stop;
    wire error;
    wire [35:0] fast_rd_data;
    wire fast_rd_valid;

    integer done_count = 0;
    integer commit_count = 0;
    integer slot_index;
    integer channel_index;
    integer word_index;
    integer timeout;

    always #5 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    always @(posedge cap_clk) begin
        if (!reset && input_block_done)
            done_count = done_count + 1;
        if (!reset && block_commit)
            commit_count = commit_count + 1;
    end

    pb_cm_ring_stats_4ch_8slot_20260720 u_dut (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable(capture_enable),
        .slot_available(1'b1),
        .next_block_permit(1'b1),
        .channel_enable(4'hf),
        .channel_any_enabled(1'b1),
        .source_valid(source_valid),
        .channel_major(channel_major),
        .byte_changed(byte_changed),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .capture_slot(capture_slot),
        .sample_accept(sample_accept),
        .capacity_stop(capacity_stop),
        .error(error),
        .fast_rd_en(fast_rd_en),
        .fast_rd_addr(fast_rd_addr),
        .fast_rd_data(fast_rd_data),
        .fast_rd_valid(fast_rd_valid)
    );

    function [7:0] channel_value;
        input integer slot_value;
        input integer channel_value_index;
        begin
            channel_value = 8'h40 + (slot_value * 4) +
                            channel_value_index;
        end
    endfunction

    task send_block;
        input integer slot_value;
        integer beat;
        begin
            for (beat = 0; beat < 128; beat = beat + 1) begin
                @(negedge cap_clk);
                source_valid = 1'b1;
                channel_major = {
                    channel_value(slot_value, 3),
                    channel_value(slot_value, 2),
                    channel_value(slot_value, 1),
                    channel_value(slot_value, 0)};
                byte_changed = 4'd0;
            end
            @(negedge cap_clk);
            source_valid = 1'b0;
            channel_major = 32'd0;
        end
    endtask

    task read_and_check;
        input integer slot_value;
        input integer channel_value_index;
        input integer word_value;
        reg [7:0] expected_byte;
        reg [31:0] expected_data;
        reg [9:0] expected_addr;
        begin
            expected_byte = channel_value(slot_value,
                                          channel_value_index);
            expected_data = {4{expected_byte}};
            expected_addr = {slot_value[2:0],
                             channel_value_index[1:0],
                             word_value[4:0]};
            @(negedge fast_clk);
            fast_rd_en = 1'b1;
            fast_rd_addr = expected_addr;
            @(posedge fast_clk);
            #1;
            if (!fast_rd_valid)
                $fatal(1, "FAIL missing read valid addr=%0d", expected_addr);
            if (fast_rd_data[31:0] !== expected_data)
                $fatal(1,
                    "FAIL data addr=%0d slot=%0d ch=%0d word=%0d got=%08x expected=%08x",
                    expected_addr, slot_value, channel_value_index,
                    word_value, fast_rd_data[31:0], expected_data);
            if (fast_rd_data[35:32] !== 4'd0)
                $fatal(1, "FAIL sideband addr=%0d got=%x expected=0",
                       expected_addr, fast_rd_data[35:32]);
            @(negedge fast_clk);
            fast_rd_en = 1'b0;
        end
    endtask

    initial begin
        repeat (6) @(posedge cap_clk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (slot_index = 0; slot_index < 8;
             slot_index = slot_index + 1)
            send_block(slot_index);

        begin : wait_for_commits
            for (timeout = 0; timeout < 100; timeout = timeout + 1) begin
                @(posedge cap_clk);
                if (commit_count == 8)
                    disable wait_for_commits;
            end
            $fatal(1, "FAIL commit timeout done=%0d commit=%0d",
                   done_count, commit_count);
        end

        if (done_count != 8 || capture_slot != 3'd0)
            $fatal(1, "FAIL ownership done=%0d slot=%0d",
                   done_count, capture_slot);
        if (capacity_stop || error)
            $fatal(1, "FAIL status capacity_stop=%b error=%b",
                   capacity_stop, error);

        for (slot_index = 0; slot_index < 8;
             slot_index = slot_index + 1)
            for (channel_index = 0; channel_index < 4;
                 channel_index = channel_index + 1)
                for (word_index = 0; word_index < 32;
                     word_index = word_index + 1)
                    read_and_check(slot_index, channel_index, word_index);

        $display("PASS tb_pb_cm_ring_stats_4ch_8slot_20260720 addresses=1024 boundary=511/512");
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_lv9_phase_bsram_ring_4ch_8slot_20260731;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg cap_reset = 1'b1;
    reg fast_reset = 1'b1;
    reg cap_clear = 1'b0;
    reg fast_clear = 1'b0;
    reg capture_enable = 1'b0;
    reg slot_available = 1'b1;
    reg next_block_permit = 1'b1;
    reg [3:0] channel_enable = 4'hf;
    reg source_valid = 1'b0;
    reg [31:0] sample_major_group = 32'd0;
    reg [3:0] byte_changed = 4'd0;

    wire input_block_done;
    wire block_commit;
    wire [2:0] block_commit_slot;
    wire [2:0] capture_slot;
    wire sample_accept;
    wire capacity_stop;
    wire error;

    reg raw_rd_en = 1'b0;
    reg [2:0] raw_rd_slot = 3'd0;
    reg [1:0] raw_rd_channel = 2'd0;
    reg [4:0] raw_rd_word = 5'd0;
    wire raw_rd_ready;
    wire [31:0] raw_rd_data;
    wire raw_rd_valid;

    reg stats_rd_en = 1'b0;
    reg [2:0] stats_rd_slot = 3'd0;
    wire stats_rd_ready;
    wire [23:0] stats_rd_data;
    wire stats_rd_valid;

    integer done_total = 0;
    integer commit_total = 0;
    integer accepted_total = 0;
    integer block_number;
    integer slot_number;
    integer channel_number;
    integer word_number;
    integer commit_before_abort;
    reg [2:0] last_commit_slot = 3'd0;
    reg check_initial_commit_order = 1'b1;

    always #5 cap_clk = ~cap_clk;
    always #7 fast_clk = ~fast_clk;

    pb_lv9_phase_bsram_ring_4ch_8slot_20260731 #(
        .KEEP_SCHEDULER_CHECKS(1)
    ) u_dut (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(fast_reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable(capture_enable),
        .slot_available(slot_available),
        .next_block_permit(next_block_permit),
        .channel_enable(channel_enable),
        .source_valid(source_valid),
        .sample_major_group(sample_major_group),
        .byte_changed(byte_changed),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .block_commit_slot(block_commit_slot),
        .capture_slot(capture_slot),
        .sample_accept(sample_accept),
        .capacity_stop(capacity_stop),
        .error(error),
        .raw_rd_en(raw_rd_en),
        .raw_rd_slot(raw_rd_slot),
        .raw_rd_channel(raw_rd_channel),
        .raw_rd_word(raw_rd_word),
        .raw_rd_ready(raw_rd_ready),
        .raw_rd_data(raw_rd_data),
        .raw_rd_valid(raw_rd_valid),
        .stats_rd_en(stats_rd_en),
        .stats_rd_slot(stats_rd_slot),
        .stats_rd_ready(stats_rd_ready),
        .stats_rd_data(stats_rd_data),
        .stats_rd_valid(stats_rd_valid)
    );

    function [7:0] oracle_byte;
        input integer test_block;
        input integer test_channel;
        input integer test_beat;
        integer value;
        begin
            case (test_block % 6)
                0: value = test_block * 29 + test_channel * 41;
                1: value = test_block * 29 + test_channel * 41 +
                           (test_beat >> 4);
                2: value = test_block * 29 + test_channel * 41 +
                           (test_beat >> 2);
                3: value = test_block * 29 + test_channel * 41 +
                           test_beat;
                4: value = test_block * 29 + test_channel * 41 +
                           ((test_beat / 11) & 1);
                default: value = test_block * 29 +
                                 test_channel * 41 +
                                 ((test_beat * 17) ^
                                  (test_beat >> 1));
            endcase
            oracle_byte = value[7:0];
        end
    endfunction

    function [5:0] oracle_run_minus_1;
        input integer test_block;
        input integer test_channel;
        integer test_beat;
        integer count;
        reg [7:0] previous_value;
        reg [7:0] current_value;
        begin
            count = 0;
            previous_value = oracle_byte(test_block,
                                         test_channel, 0);
            for (test_beat = 1; test_beat < 128;
                 test_beat = test_beat + 1) begin
                current_value = oracle_byte(test_block,
                                            test_channel,
                                            test_beat);
                if (current_value != previous_value && count < 63)
                    count = count + 1;
                previous_value = current_value;
            end
            oracle_run_minus_1 = count[5:0];
        end
    endfunction

    function [23:0] oracle_stats;
        input integer test_block;
        begin
            oracle_stats = {
                oracle_run_minus_1(test_block, 3),
                oracle_run_minus_1(test_block, 2),
                oracle_run_minus_1(test_block, 1),
                oracle_run_minus_1(test_block, 0)
            };
        end
    endfunction

    task automatic drive_idle_cycles;
        input integer cycle_count;
        integer cycle_index;
        begin
            for (cycle_index = 0; cycle_index < cycle_count;
                 cycle_index = cycle_index + 1) begin
                @(negedge cap_clk);
                source_valid = 1'b0;
                sample_major_group = 32'd0;
                byte_changed = 4'd0;
                @(posedge cap_clk);
                #1;
                if (sample_accept)
                    $fatal(1, "FAIL idle cycle was accepted");
            end
        end
    endtask

    task automatic send_block;
        input integer test_block;
        input integer insert_gaps;
        integer test_beat;
        integer test_channel;
        integer gap_count;
        integer gap_index;
        reg [7:0] current_value;
        reg [7:0] previous_value;
        begin
            for (test_beat = 0; test_beat < 128;
                 test_beat = test_beat + 1) begin
                if (insert_gaps != 0 &&
                    ((test_block * 13 + test_beat * 7) % 19) == 5)
                    gap_count = 1 + ((test_block + test_beat) & 1);
                else
                    gap_count = 0;

                for (gap_index = 0; gap_index < gap_count;
                     gap_index = gap_index + 1)
                    drive_idle_cycles(1);

                @(negedge cap_clk);
                source_valid = 1'b1;
                for (test_channel = 0; test_channel < 4;
                     test_channel = test_channel + 1) begin
                    current_value = oracle_byte(test_block,
                                                test_channel,
                                                test_beat);
                    sample_major_group[test_channel*8 +: 8] =
                        current_value;
                    if (test_beat == 0) begin
                        byte_changed[test_channel] = 1'b0;
                    end else begin
                        previous_value = oracle_byte(test_block,
                                                     test_channel,
                                                     test_beat - 1);
                        byte_changed[test_channel] =
                            current_value != previous_value;
                    end
                end
                @(posedge cap_clk);
                #1;
                if (!sample_accept)
                    $fatal(1,
                        "FAIL block=%0d beat=%0d not accepted",
                        test_block, test_beat);
            end
        end
    endtask

    task automatic wait_for_commits;
        input integer target_count;
        integer timeout;
        begin : wait_loop
            for (timeout = 0; timeout < 1000;
                 timeout = timeout + 1) begin
                @(posedge cap_clk);
                #2;
                if (commit_total >= target_count)
                    disable wait_loop;
            end
            $fatal(1, "FAIL commit timeout target=%0d got=%0d",
                   target_count, commit_total);
        end
    endtask

    task automatic read_raw_and_check;
        input integer test_slot;
        input integer test_channel;
        input integer test_word;
        input integer expected_block;
        reg [31:0] expected_word;
        begin
            expected_word[7:0] = oracle_byte(expected_block,
                                             test_channel,
                                             test_word * 4);
            expected_word[15:8] = oracle_byte(expected_block,
                                              test_channel,
                                              test_word * 4 + 1);
            expected_word[23:16] = oracle_byte(expected_block,
                                               test_channel,
                                               test_word * 4 + 2);
            expected_word[31:24] = oracle_byte(expected_block,
                                               test_channel,
                                               test_word * 4 + 3);
            @(negedge fast_clk);
            stats_rd_en = 1'b0;
            raw_rd_slot = test_slot[2:0];
            raw_rd_channel = test_channel[1:0];
            raw_rd_word = test_word[4:0];
            raw_rd_en = 1'b1;
            #1;
            if (!raw_rd_ready)
                $fatal(1, "FAIL raw port unexpectedly not ready");
            @(posedge fast_clk);
            #1;
            if (!raw_rd_valid)
                $fatal(1,
                    "FAIL missing raw valid slot=%0d ch=%0d word=%0d",
                    test_slot, test_channel, test_word);
            if (raw_rd_data !== expected_word)
                $fatal(1,
                    "FAIL raw slot=%0d ch=%0d word=%0d got=%08x expected=%08x block=%0d",
                    test_slot, test_channel, test_word,
                    raw_rd_data, expected_word, expected_block);
            @(negedge fast_clk);
            raw_rd_en = 1'b0;
        end
    endtask

    task automatic read_stats_and_check;
        input integer test_slot;
        input integer expected_block;
        reg [23:0] expected_stats;
        begin
            expected_stats = oracle_stats(expected_block);
            @(negedge fast_clk);
            raw_rd_en = 1'b0;
            stats_rd_slot = test_slot[2:0];
            stats_rd_en = 1'b1;
            #1;
            if (!stats_rd_ready)
                $fatal(1, "FAIL stats port unexpectedly not ready");
            @(posedge fast_clk);
            #1;
            if (!stats_rd_valid)
                $fatal(1, "FAIL missing stats valid slot=%0d",
                       test_slot);
            if (stats_rd_data !== expected_stats)
                $fatal(1,
                    "FAIL stats slot=%0d got=%06x expected=%06x block=%0d",
                    test_slot, stats_rd_data,
                    expected_stats, expected_block);
            @(negedge fast_clk);
            stats_rd_en = 1'b0;
        end
    endtask

    task automatic check_slot_raw;
        input integer test_slot;
        input integer expected_block;
        integer test_channel;
        integer test_word;
        begin
            for (test_channel = 0; test_channel < 4;
                 test_channel = test_channel + 1)
                for (test_word = 0; test_word < 32;
                     test_word = test_word + 1)
                    read_raw_and_check(test_slot, test_channel,
                                       test_word, expected_block);
        end
    endtask

    task automatic check_stats_priority;
        input integer test_slot;
        input integer expected_block;
        reg [23:0] expected_stats;
        reg [31:0] expected_raw;
        begin
            expected_stats = oracle_stats(expected_block);
            expected_raw[7:0] = oracle_byte(expected_block, 2, 12);
            expected_raw[15:8] = oracle_byte(expected_block, 2, 13);
            expected_raw[23:16] = oracle_byte(expected_block, 2, 14);
            expected_raw[31:24] = oracle_byte(expected_block, 2, 15);
            @(negedge fast_clk);
            raw_rd_slot = test_slot[2:0];
            raw_rd_channel = 2'd2;
            raw_rd_word = 5'd3;
            raw_rd_en = 1'b1;
            stats_rd_slot = test_slot[2:0];
            stats_rd_en = 1'b1;
            #1;
            if (!raw_rd_ready || !stats_rd_ready)
                $fatal(1, "FAIL independent raw/stats ready");
            @(posedge fast_clk);
            #1;
            if (!raw_rd_valid || !stats_rd_valid)
                $fatal(1, "FAIL independent raw/stats valid");
            if (raw_rd_data !== expected_raw)
                $fatal(1, "FAIL concurrent raw data");
            if (stats_rd_data !== expected_stats)
                $fatal(1, "FAIL concurrent stats data");
            @(negedge fast_clk);
            raw_rd_en = 1'b0;
            stats_rd_en = 1'b0;
        end
    endtask

    always @(posedge cap_clk) begin
        #1;
        if (!cap_reset) begin
            if (sample_accept)
                accepted_total = accepted_total + 1;
            if (input_block_done)
                done_total = done_total + 1;
            if (block_commit) begin
                if (check_initial_commit_order &&
                    block_commit_slot !== (commit_total & 7))
                    $fatal(1,
                        "FAIL commit order count=%0d slot=%0d",
                        commit_total, block_commit_slot);
                last_commit_slot = block_commit_slot;
                commit_total = commit_total + 1;
            end
        end
    end

    initial begin
        repeat (6) @(posedge cap_clk);
        cap_reset = 1'b0;
        fast_reset = 1'b0;
        capture_enable = 1'b1;

        // Two blocks are presented on every cap_clk without a gap, including
        // the boundary between block 0 beat 127 and block 1 beat 0.
        send_block(0, 0);
        send_block(1, 0);
        drive_idle_cycles(1);
        wait_for_commits(2);
        if (accepted_total != 256)
            $fatal(1, "FAIL continuous acceptance count=%0d",
                   accepted_total);

        // Read a committed slot while later slots are being captured.  The
        // capture thread also injects deterministic random-looking gaps.
        fork
            begin : capture_remaining_blocks
                for (block_number = 2; block_number < 10;
                     block_number = block_number + 1)
                    send_block(block_number, 1);
                drive_idle_cycles(1);
            end
            begin : concurrent_reader
                check_slot_raw(0, 0);
                read_stats_and_check(0, 0);
            end
        join

        wait_for_commits(10);
        check_initial_commit_order = 1'b0;
        if (done_total != 10 || commit_total != 10 ||
            capture_slot != 3'd2)
            $fatal(1,
                "FAIL primary counts done=%0d commit=%0d slot=%0d",
                done_total, commit_total, capture_slot);
        if (capacity_stop || error)
            $fatal(1, "FAIL primary status stop=%b error=%b",
                   capacity_stop, error);

        // Ten blocks exercise all eight slots and wrap slots 0 and 1.
        for (slot_number = 0; slot_number < 8;
             slot_number = slot_number + 1) begin
            if (slot_number < 2)
                block_number = slot_number + 8;
            else
                block_number = slot_number;
            check_slot_raw(slot_number, block_number);
            read_stats_and_check(slot_number, block_number);
        end
        check_stats_priority(7, 7);

        // Finish a block, then clear before the following cap_clk can write
        // its pending statistics.  Slot 2 statistics must remain block 2's.
        send_block(100, 0);
        commit_before_abort = commit_total;
        @(negedge cap_clk);
        source_valid = 1'b0;
        cap_clear = 1'b1;
        fast_clear = 1'b1;
        repeat (2) @(posedge cap_clk);
        @(negedge cap_clk);
        cap_clear = 1'b0;
        fast_clear = 1'b0;
        repeat (4) @(posedge cap_clk);
        #2;
        if (commit_total != commit_before_abort)
            $fatal(1, "FAIL clear allowed stale stats commit");
        if (capture_slot != 3'd0 || capacity_stop || error)
            $fatal(1,
                "FAIL clear state slot=%0d stop=%b error=%b",
                capture_slot, capacity_stop, error);
        read_stats_and_check(2, 2);

        // A fresh post-clear block owns slot 0 and proves all pending state
        // was discarded rather than leaking into the next session.
        send_block(101, 1);
        drive_idle_cycles(1);
        wait_for_commits(commit_before_abort + 1);
        if (last_commit_slot != 3'd0)
            $fatal(1, "FAIL post-clear commit slot=%0d",
                   last_commit_slot);
        check_slot_raw(0, 101);
        read_stats_and_check(0, 101);

        if (capacity_stop || error)
            $fatal(1, "FAIL final status stop=%b error=%b",
                   capacity_stop, error);
        $display("PASS phase-BSRAM ring: 4x512x32 continuous=2blocks random-gap=8blocks wrap=10blocks concurrent-read clear-pending raw/stats-oracle");
        $finish;
    end
endmodule

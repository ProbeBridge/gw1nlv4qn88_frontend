`timescale 1ns / 1ps

module tb_pb_cm_ring_stats_16ch_shared_20260712;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg cap_clear = 1'b0;
    reg fast_clear = 1'b0;
    reg capture_enable = 1'b0;
    reg slot_available = 1'b1;
    reg next_block_permit = 1'b1;
    reg [15:0] channel_enable = 16'hffff;
    reg source_valid = 1'b0;
    reg [127:0] channel_major = 128'd0;
    reg [127:0] previous_channel_major = 128'd0;
    reg [3:0] fast_rd_en = 4'd0;
    reg [8:0] fast_rd_addr = 9'd0;

    wire input_block_done;
    wire block_commit;
    wire [1:0] capture_slot;
    wire capacity_stop;
    wire error;
    wire [143:0] fast_rd_data;
    wire [3:0] fast_rd_valid;

    integer input_done_count = 0;
    integer commit_count = 0;
    integer tests = 0;

    wire [15:0] byte_changed;
    genvar changed_ch;
    generate
        for (changed_ch = 0; changed_ch < 16;
             changed_ch = changed_ch + 1) begin : gen_changed
            assign byte_changed[changed_ch] =
                channel_major[changed_ch * 8 +: 8] !=
                previous_channel_major[changed_ch * 8 +: 8];
        end
    endgenerate

    always #5 cap_clk = ~cap_clk;
    always #6.25 fast_clk = ~fast_clk;

    pb_cm_ring_stats_16ch_shared_20260712 u_ring (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .reset(reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable(capture_enable),
        .slot_available(slot_available),
        .next_block_permit(next_block_permit),
        .channel_enable(channel_enable),
        .channel_any_enabled(|channel_enable),
        .source_valid(source_valid),
        .channel_major(channel_major),
        .byte_changed(byte_changed),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .capture_slot(capture_slot),
        .capacity_stop(capacity_stop),
        .error(error),
        .fast_rd_en(fast_rd_en),
        .fast_rd_addr(fast_rd_addr),
        .fast_rd_data(fast_rd_data),
        .fast_rd_valid(fast_rd_valid)
    );

    always @(posedge cap_clk) begin
        if (reset || cap_clear) begin
            input_done_count <= 0;
            commit_count <= 0;
            previous_channel_major <= 128'd0;
        end else begin
            if (source_valid)
                previous_channel_major <= channel_major;
            if (input_block_done)
                input_done_count <= input_done_count + 1;
            if (block_commit)
                commit_count <= commit_count + 1;
        end
    end

    function [7:0] exact_runs_byte;
        input integer run_count;
        input integer byte_index;
        integer run_index;
        begin
            run_index = (byte_index * run_count) / 128;
            exact_runs_byte = 8'h20 + run_index[7:0];
        end
    endfunction

    function [7:0] stimulus_byte;
        input integer block_index;
        input integer byte_index;
        input integer channel_index;
        integer value;
        begin
            case (block_index)
                0: begin
                    if (channel_index == 0)
                        stimulus_byte = exact_runs_byte(30, byte_index);
                    else if (channel_index == 1)
                        stimulus_byte = exact_runs_byte(63, byte_index);
                    else if (channel_index == 2)
                        stimulus_byte = exact_runs_byte(33, byte_index);
                    else if (channel_index == 15)
                        stimulus_byte = exact_runs_byte(64, byte_index);
                    else
                        stimulus_byte = exact_runs_byte(128, byte_index);
                end
                1: stimulus_byte = 8'h80 + channel_index[7:0];
                2: stimulus_byte = (channel_index * 11) ^
                                   ((byte_index / 16) & 1);
                default: begin
                    value = byte_index * 29 + channel_index * 7 +
                            block_index * 31;
                    stimulus_byte = value[7:0];
                end
            endcase
        end
    endfunction

    function [5:0] expected_stats;
        input integer block_index;
        input integer channel_index;
        input [15:0] enabled_mask;
        begin
            if (!enabled_mask[channel_index])
                expected_stats = 6'h3f;
            else begin
                case (block_index)
                    0: begin
                        if (channel_index == 0)
                            expected_stats = 6'd29;
                        else if (channel_index == 1)
                            expected_stats = 6'd62;
                        else if (channel_index == 2)
                            expected_stats = 6'd32;
                        else
                            expected_stats = 6'h3f;
                    end
                    1: expected_stats = 6'd0;
                    2: expected_stats = 6'd7;
                    default: expected_stats = 6'h3f;
                endcase
            end
        end
    endfunction

    function [5:0] expected_base_run_m1;
        input integer block_index;
        input integer channel_index;
        input [15:0] enabled_mask;
        integer byte_index;
        integer run_m1;
        reg [7:0] previous_byte;
        reg [7:0] current_byte;
        begin
            if (!enabled_mask[channel_index]) begin
                expected_base_run_m1 = 6'h3f;
            end else begin
                run_m1 = 0;
                previous_byte = stimulus_byte(block_index, 0,
                                              channel_index);
                for (byte_index = 1; byte_index < 124;
                     byte_index = byte_index + 1) begin
                    current_byte = stimulus_byte(block_index, byte_index,
                                                 channel_index);
                    if ((current_byte != previous_byte) &&
                        (run_m1 != 63))
                        run_m1 = run_m1 + 1;
                    previous_byte = current_byte;
                end
                expected_base_run_m1 = run_m1;
            end
        end
    endfunction

    function [3:0] expected_meta;
        input integer block_index;
        input integer channel_index;
        input integer word_index;
        input [15:0] enabled_mask;
        reg [5:0] base_run_m1;
        reg [5:0] final_run_m1;
        begin
            base_run_m1 = expected_base_run_m1(
                block_index, channel_index, enabled_mask);
            final_run_m1 = expected_stats(
                block_index, channel_index, enabled_mask);
            if (word_index == 30)
                expected_meta = base_run_m1[3:0];
            else if (word_index == 31)
                expected_meta = {1'b0, (final_run_m1 == 6'h3f),
                                 final_run_m1[5:4]};
            else
                expected_meta = 4'd0;
        end
    endfunction

    function [31:0] expected_word;
        input integer block_index;
        input integer channel_index;
        input integer word_index;
        begin
            expected_word = {
                stimulus_byte(block_index, word_index * 4 + 3,
                              channel_index),
                stimulus_byte(block_index, word_index * 4 + 2,
                              channel_index),
                stimulus_byte(block_index, word_index * 4 + 1,
                              channel_index),
                stimulus_byte(block_index, word_index * 4,
                              channel_index)
            };
        end
    endfunction

    task apply_reset;
        begin
            capture_enable = 1'b0;
            source_valid = 1'b0;
            channel_major = 128'd0;
            fast_rd_en = 4'd0;
            reset = 1'b1;
            repeat (5) @(posedge cap_clk);
            reset = 1'b0;
            repeat (3) @(posedge cap_clk);
        end
    endtask

    task read_raw_word;
        input integer slot_index;
        input integer channel_index;
        input integer word_index;
        output reg [35:0] actual;
        integer bank_index;
        begin
            bank_index = channel_index / 4;
            @(negedge fast_clk);
            fast_rd_addr = (slot_index << 7) |
                           ((channel_index & 3) << 5) | word_index;
            fast_rd_en = 4'b0001 << bank_index;
            @(posedge fast_clk);
            #1;
            if (!fast_rd_valid[bank_index])
                $fatal(1, "FAIL shared ring missing read valid bank=%0d addr=%03x",
                       bank_index, fast_rd_addr);
            case (bank_index)
                0: actual = fast_rd_data[35:0];
                1: actual = fast_rd_data[71:36];
                2: actual = fast_rd_data[107:72];
                default: actual = fast_rd_data[143:108];
            endcase
            @(negedge fast_clk);
            fast_rd_en = 4'd0;
        end
    endtask

    task apply_clear;
        begin
            capture_enable = 1'b0;
            source_valid = 1'b0;
            cap_clear = 1'b1;
            fast_clear = 1'b1;
            repeat (3) @(posedge cap_clk);
            cap_clear = 1'b0;
            fast_clear = 1'b0;
            repeat (2) @(posedge cap_clk);
        end
    endtask

    task clear_during_pending_drain;
        integer byte_index;
        integer channel_index;
        begin
            capture_enable = 1'b1;
            source_valid = 1'b0;
            for (byte_index = 0; byte_index < 4;
                 byte_index = byte_index + 1) begin
                @(negedge cap_clk);
                for (channel_index = 0; channel_index < 16;
                     channel_index = channel_index + 1) begin
                    channel_major[channel_index * 8 +: 8] =
                        stimulus_byte(3, byte_index, channel_index);
                end
                source_valid = 1'b1;
            end
            @(posedge cap_clk);
            @(negedge cap_clk);
            capture_enable = 1'b0;
            source_valid = 1'b0;
            if (!u_ring.pending_valid || u_ring.pending_phase != 2'd1)
                $fatal(1, "FAIL shared ring clear setup pending_valid=%0b phase=%0d",
                       u_ring.pending_valid, u_ring.pending_phase);

            cap_clear = 1'b1;
            fast_clear = 1'b1;
            @(posedge cap_clk);
            @(negedge cap_clk);
            cap_clear = 1'b0;
            fast_clear = 1'b0;
            repeat (4) @(posedge cap_clk);

            if (input_done_count != 0 || commit_count != 0 ||
                capture_slot != 2'd0 || u_ring.block_active ||
                u_ring.pending_valid || u_ring.ram_write_valid_q ||
                block_commit || capacity_stop || error)
                $fatal(1, "FAIL shared ring single-cycle clear done=%0d commit=%0d slot=%0d pending=%0b ram_valid=%0b block_commit=%0b",
                       input_done_count, commit_count, capture_slot,
                       u_ring.pending_valid, u_ring.ram_write_valid_q,
                       block_commit);
        end
    endtask

    task drive_block;
        input integer block_index;
        input integer insert_stalls;
        integer byte_index;
        integer channel_index;
        begin
            capture_enable = 1'b1;
            for (byte_index = 0; byte_index < 128;
                 byte_index = byte_index + 1) begin
                if (insert_stalls && ((byte_index % 19) == 7)) begin
                    @(negedge cap_clk);
                    source_valid = 1'b0;
                    repeat (2) @(negedge cap_clk);
                end
                @(negedge cap_clk);
                for (channel_index = 0; channel_index < 16;
                     channel_index = channel_index + 1) begin
                    channel_major[channel_index * 8 +: 8] =
                        stimulus_byte(block_index, byte_index,
                                      channel_index);
                end
                source_valid = 1'b1;
            end
        end
    endtask

    task wait_for_commits;
        input integer expected_count;
        integer timeout_count;
        begin : wait_block
            for (timeout_count = 0; timeout_count < 2000;
                 timeout_count = timeout_count + 1) begin
                @(negedge cap_clk);
                if (commit_count == expected_count)
                    disable wait_block;
            end
            $fatal(1, "FAIL shared ring commit timeout got=%0d expected=%0d",
                   commit_count, expected_count);
        end
    endtask

    task check_word;
        input integer slot_index;
        input integer block_index;
        input integer channel_index;
        input integer word_index;
        input [15:0] enabled_mask;
        reg [35:0] actual;
        reg [35:0] expected;
        begin
            read_raw_word(slot_index, channel_index, word_index, actual);
            expected = {
                expected_meta(block_index, channel_index, word_index,
                              enabled_mask),
                expected_word(block_index, channel_index, word_index)
            };
            if ((enabled_mask[channel_index] && (actual !== expected)) ||
                (!enabled_mask[channel_index] &&
                 (actual[31:0] !== expected[31:0])))
                $fatal(1, "FAIL shared ring slot=%0d ch=%0d word=%0d actual=%09x expected=%09x",
                       slot_index, channel_index, word_index, actual,
                       expected);
        end
    endtask

    task check_reconstructed_run;
        input integer slot_index;
        input integer block_index;
        input integer channel_index;
        input [15:0] enabled_mask;
        integer byte_index;
        integer last_delta;
        reg [35:0] word30;
        reg [35:0] word31;
        reg [3:0] reconstructed_low;
        reg [5:0] reconstructed_run_m1;
        reg [5:0] expected_run_m1;
        reg [7:0] previous_byte;
        reg [7:0] current_byte;
        begin
            read_raw_word(slot_index, channel_index, 30, word30);
            read_raw_word(slot_index, channel_index, 31, word31);

            if (word31[35] !== 1'b0)
                $fatal(1, "FAIL shared ring reserved statistics bit slot=%0d ch=%0d",
                       slot_index, channel_index);

            last_delta = 0;
            previous_byte = word30[31:24];
            for (byte_index = 0; byte_index < 4;
                 byte_index = byte_index + 1) begin
                case (byte_index)
                    0: current_byte = word31[7:0];
                    1: current_byte = word31[15:8];
                    2: current_byte = word31[23:16];
                    default: current_byte = word31[31:24];
                endcase
                if (current_byte != previous_byte)
                    last_delta = last_delta + 1;
                previous_byte = current_byte;
            end
            reconstructed_low = word30[35:32] + last_delta;
            reconstructed_run_m1 = {word31[33:32], reconstructed_low};
            if (word31[34])
                reconstructed_run_m1 = 6'h3f;

            expected_run_m1 = expected_stats(block_index, channel_index,
                                             enabled_mask);
            if (reconstructed_run_m1 !== expected_run_m1)
                $fatal(1, "FAIL shared ring reconstructed stats slot=%0d ch=%0d actual=%0d expected=%0d",
                       slot_index, channel_index, reconstructed_run_m1,
                       expected_run_m1);
        end
    endtask

    task check_block;
        input integer slot_index;
        input integer block_index;
        input [15:0] enabled_mask;
        integer channel_index;
        integer word_index;
        begin
            for (channel_index = 0; channel_index < 16;
                 channel_index = channel_index + 1) begin
                for (word_index = 0; word_index < 32;
                     word_index = word_index + 1) begin
                    check_word(slot_index, block_index, channel_index,
                               word_index, enabled_mask);
                end
            end
        end
    endtask

    initial begin
        #500000;
        $fatal(1, "FAIL shared ring simulation timeout");
    end

    initial begin
        apply_reset();

        channel_enable = 16'hffff;
        drive_block(0, 0);
        drive_block(1, 0);
        drive_block(2, 1);
        drive_block(3, 0);
        @(negedge cap_clk);
        capture_enable = 1'b0;
        source_valid = 1'b0;
        wait_for_commits(4);

        if (input_done_count != 4 || capture_slot != 2'd0 ||
            capacity_stop || error)
            $fatal(1, "FAIL shared ring block accounting done=%0d commit=%0d slot=%0d stop=%0b error=%0b",
                   input_done_count, commit_count, capture_slot,
                   capacity_stop, error);
        tests = tests + 1;
        $display("PASS shared ring continuous blocks, stalls, and slot 3->0 wrap");

        check_block(0, 0, 16'hffff);
        check_block(1, 1, 16'hffff);
        check_block(2, 2, 16'hffff);
        check_block(3, 3, 16'hffff);
        tests = tests + 1;
        $display("PASS shared ring all banks/local channels CM address and byte order");

        // Block 1 starts immediately after block 0 and its first byte differs
        // on every channel. Its one-run result proves that neither the prior
        // count nor the cross-block byte transition enters the new block.
        check_reconstructed_run(1, 1, 0, 16'hffff);
        check_reconstructed_run(1, 1, 1, 16'hffff);
        check_reconstructed_run(1, 1, 15, 16'hffff);
        tests = tests + 1;
        $display("PASS shared ring continuous-block counter restart at zero");

        check_reconstructed_run(0, 0, 0, 16'hffff);
        check_reconstructed_run(0, 0, 1, 16'hffff);
        check_reconstructed_run(0, 0, 2, 16'hffff);
        check_reconstructed_run(0, 0, 15, 16'hffff);
        tests = tests + 1;
        $display("PASS shared ring word30/31 reconstruction: 30/33/63-run RLE and 64-run RAW");

        apply_clear();
        channel_enable = 16'hffff;
        clear_during_pending_drain();
        drive_block(1, 0);
        @(negedge cap_clk);
        capture_enable = 1'b0;
        source_valid = 1'b0;
        wait_for_commits(1);
        check_block(0, 1, 16'hffff);
        tests = tests + 1;
        $display("PASS shared ring single-cycle clear drops pending commit and restarts slot 0");

        apply_clear();
        channel_enable = 16'h0000;
        capture_enable = 1'b1;
        source_valid = 1'b1;
        repeat (40) @(posedge cap_clk);
        @(negedge cap_clk);
        capture_enable = 1'b0;
        source_valid = 1'b0;
        repeat (5) @(posedge cap_clk);
        if (input_done_count != 0 || commit_count != 0 ||
            capture_slot != 2'd0 || u_ring.block_active ||
            u_ring.pending_valid || capacity_stop || error)
            $fatal(1, "FAIL shared ring zero-channel guard done=%0d commit=%0d slot=%0d",
                   input_done_count, commit_count, capture_slot);
        tests = tests + 1;
        $display("PASS shared ring zero-channel start guard");

        channel_enable = 16'h7fff;
        drive_block(1, 1);
        @(negedge cap_clk);
        capture_enable = 1'b0;
        source_valid = 1'b0;
        wait_for_commits(1);
        check_block(0, 1, 16'h7fff);
        tests = tests + 1;
        $display("PASS shared ring disabled-channel raw data; statistics ignored by contract");

        if (error || capacity_stop)
            $fatal(1, "FAIL shared ring final status stop=%0b error=%0b",
                   capacity_stop, error);

        $display("PASS tb_pb_cm_ring_stats_16ch_shared_20260712 tests=%0d",
                 tests);
        $finish;
    end
endmodule

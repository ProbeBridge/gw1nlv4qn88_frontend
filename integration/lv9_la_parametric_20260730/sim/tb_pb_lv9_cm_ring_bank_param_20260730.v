`timescale 1ns / 1ps

module tb_pb_lv9_cm_ring_bank_param_20260730 #(
    parameter integer NUM_CHANNELS = 8
);
    localparam integer GROUPS = NUM_CHANNELS / 4;

    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg cap_clear = 1'b0;
    reg fast_clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg [NUM_CHANNELS*8-1:0] channel_major = {NUM_CHANNELS*8{1'b0}};
    reg [NUM_CHANNELS-1:0] byte_changed = {NUM_CHANNELS{1'b0}};
    reg [GROUPS-1:0] fast_rd_en = {GROUPS{1'b0}};
    reg [GROUPS*10-1:0] fast_rd_addr = {GROUPS*10{1'b0}};
    reg [1:0] fast_rd_group_sel = 2'd0;

    wire [GROUPS-1:0] input_block_done;
    wire [GROUPS-1:0] block_commit;
    wire [GROUPS*3-1:0] capture_slot;
    wire [GROUPS-1:0] sample_accept;
    wire [GROUPS-1:0] capacity_stop;
    wire [GROUPS-1:0] error;
    wire [GROUPS*36-1:0] fast_rd_data;
    wire [GROUPS-1:0] fast_rd_valid;
    wire [35:0] fast_rd_selected_data;
    wire fast_rd_selected_valid;

    wire [GROUPS-1:0] ref_input_block_done;
    wire [GROUPS-1:0] ref_block_commit;
    wire [GROUPS*3-1:0] ref_capture_slot;
    wire [GROUPS-1:0] ref_sample_accept;
    wire [GROUPS-1:0] ref_capacity_stop;
    wire [GROUPS-1:0] ref_error;
    wire [GROUPS*36-1:0] ref_fast_rd_data;
    wire [GROUPS-1:0] ref_fast_rd_valid;

    integer done_count [0:GROUPS-1];
    integer commit_count [0:GROUPS-1];
    integer group_index;
    integer channel_index;
    integer word_index;
    integer slot_index;
    integer timeout;

    always #5 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    pb_lv9_cm_ring_bank_param_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS)
    ) u_dut (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable(capture_enable),
        .slot_available({GROUPS{1'b1}}),
        .next_block_permit({GROUPS{1'b1}}),
        .channel_enable({NUM_CHANNELS{1'b1}}),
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
        .fast_rd_valid(fast_rd_valid),
        .fast_rd_group_sel(fast_rd_group_sel),
        .fast_rd_selected_data(fast_rd_selected_data),
        .fast_rd_selected_valid(fast_rd_selected_valid)
    );

    genvar ref_group;
    generate
        for (ref_group = 0; ref_group < GROUPS;
             ref_group = ref_group + 1) begin : gen_reference
            pb_cm_ring_stats_4ch_8slot_20260720 u_reference (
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
                .channel_major(channel_major[ref_group*32 +: 32]),
                .byte_changed(byte_changed[ref_group*4 +: 4]),
                .input_block_done(ref_input_block_done[ref_group]),
                .block_commit(ref_block_commit[ref_group]),
                .capture_slot(ref_capture_slot[ref_group*3 +: 3]),
                .sample_accept(ref_sample_accept[ref_group]),
                .capacity_stop(ref_capacity_stop[ref_group]),
                .error(ref_error[ref_group]),
                .fast_rd_en(fast_rd_en[ref_group]),
                .fast_rd_addr(fast_rd_addr[ref_group*10 +: 10]),
                .fast_rd_data(ref_fast_rd_data[ref_group*36 +: 36]),
                .fast_rd_valid(ref_fast_rd_valid[ref_group])
            );
        end
    endgenerate

    function integer run_count_for_channel;
        input integer global_channel;
        begin
            case (global_channel % 4)
                0: run_count_for_channel = 30;
                1: run_count_for_channel = 63;
                2: run_count_for_channel = 64;
                default: run_count_for_channel = 80;
            endcase
        end
    endfunction

    function [7:0] sample_byte;
        input integer block_number;
        input integer global_channel;
        input integer beat_number;
        integer value;
        begin
            value = block_number * 17 + global_channel * 7 + beat_number;
            sample_byte = value[7:0];
        end
    endfunction

    function [3:0] expected_sideband;
        input integer global_channel;
        input integer word_number;
        integer run_m1;
        begin
            run_m1 = run_count_for_channel(global_channel) - 1;
            if (run_m1 > 63)
                run_m1 = 63;
            if (word_number == 30)
                expected_sideband = run_m1[3:0];
            else if (word_number == 31)
                expected_sideband = {
                    1'b0,
                    (run_count_for_channel(global_channel) >= 64),
                    run_m1[5:4]};
            else
                expected_sideband = 4'd0;
        end
    endfunction

    task send_block;
        input integer block_number;
        integer beat_number;
        integer global_channel;
        begin
            for (beat_number = 0; beat_number < 128;
                 beat_number = beat_number + 1) begin
                if ((beat_number % 17) == 8) begin
                    @(negedge cap_clk);
                    source_valid = 1'b0;
                    channel_major = {NUM_CHANNELS*8{1'b0}};
                    byte_changed = {NUM_CHANNELS{1'b0}};
                end
                @(negedge cap_clk);
                source_valid = 1'b1;
                for (global_channel = 0;
                     global_channel < NUM_CHANNELS;
                     global_channel = global_channel + 1) begin
                    channel_major[global_channel*8 +: 8] =
                        sample_byte(block_number, global_channel,
                                    beat_number);
                    byte_changed[global_channel] =
                        beat_number > 0 &&
                        beat_number <
                            run_count_for_channel(global_channel);
                end
            end
            @(negedge cap_clk);
            source_valid = 1'b0;
            channel_major = {NUM_CHANNELS*8{1'b0}};
            byte_changed = {NUM_CHANNELS{1'b0}};
        end
    endtask

    task read_parallel_and_check;
        input integer slot_number;
        input integer local_channel;
        input integer word_number;
        integer expected_block;
        integer checked_group;
        integer global_channel;
        reg [31:0] expected_word;
        reg [35:0] expected_entry;
        reg [9:0] read_address;
        begin
            expected_block = (slot_number < 2) ?
                             slot_number + 8 : slot_number;
            read_address = {slot_number[2:0],
                            local_channel[1:0],
                            word_number[4:0]};
            @(negedge fast_clk);
            for (checked_group = 0; checked_group < GROUPS;
                 checked_group = checked_group + 1) begin
                fast_rd_en[checked_group] = 1'b1;
                fast_rd_addr[checked_group*10 +: 10] =
                    read_address;
            end
            @(posedge fast_clk);
            @(posedge fast_clk);
            #1;
            for (checked_group = 0; checked_group < GROUPS;
                 checked_group = checked_group + 1) begin
                global_channel = checked_group * 4 + local_channel;
                expected_word[7:0] =
                    sample_byte(expected_block, global_channel,
                                word_number * 4);
                expected_word[15:8] =
                    sample_byte(expected_block, global_channel,
                                word_number * 4 + 1);
                expected_word[23:16] =
                    sample_byte(expected_block, global_channel,
                                word_number * 4 + 2);
                expected_word[31:24] =
                    sample_byte(expected_block, global_channel,
                                word_number * 4 + 3);
                expected_entry = {
                    expected_sideband(global_channel, word_number),
                    expected_word};
                if (!fast_rd_valid[checked_group])
                    $fatal(1,
                        "FAIL N=%0d group=%0d missing read valid",
                        NUM_CHANNELS, checked_group);
                if (fast_rd_data[checked_group*36 +: 36] !==
                    expected_entry)
                    $fatal(1,
                        "FAIL N=%0d group=%0d slot=%0d ch=%0d word=%0d got=%09x expected=%09x",
                        NUM_CHANNELS, checked_group, slot_number,
                        local_channel, word_number,
                        fast_rd_data[checked_group*36 +: 36],
                        expected_entry);
                if (fast_rd_data[checked_group*36 +: 36] !==
                    ref_fast_rd_data[checked_group*36 +: 36])
                    $fatal(1,
                        "FAIL A/B N=%0d group=%0d address=%0d",
                        NUM_CHANNELS, checked_group, read_address);
                fast_rd_group_sel = checked_group[1:0];
                #1;
                if (!fast_rd_selected_valid ||
                    fast_rd_selected_data !== expected_entry)
                    $fatal(1,
                        "FAIL selected view N=%0d group=%0d",
                        NUM_CHANNELS, checked_group);
            end
            @(negedge fast_clk);
            fast_rd_en = {GROUPS{1'b0}};
        end
    endtask

    always @(posedge cap_clk) begin
        #1;
        if (!reset) begin
            // The pipelined bundle writer intentionally commits one cycle
            // later than the legacy reference; ownership/data semantics are
            // checked by commit counts and the exhaustive readback below.
            if (input_block_done !== ref_input_block_done ||
                capture_slot !== ref_capture_slot ||
                sample_accept !== ref_sample_accept ||
                capacity_stop !== ref_capacity_stop ||
                error !== ref_error)
                $fatal(1, "FAIL A/B control mismatch N=%0d",
                       NUM_CHANNELS);
            for (group_index = 0; group_index < GROUPS;
                 group_index = group_index + 1) begin
                if (input_block_done[group_index])
                    done_count[group_index] =
                        done_count[group_index] + 1;
                if (block_commit[group_index])
                    commit_count[group_index] =
                        commit_count[group_index] + 1;
            end
        end
    end

    initial begin
        for (group_index = 0; group_index < GROUPS;
             group_index = group_index + 1) begin
            done_count[group_index] = 0;
            commit_count[group_index] = 0;
        end

        repeat (6) @(posedge cap_clk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (slot_index = 0; slot_index < 10;
             slot_index = slot_index + 1)
            send_block(slot_index);

        begin : wait_for_commits
            for (timeout = 0; timeout < 100; timeout = timeout + 1) begin
                @(posedge cap_clk);
                if (commit_count[0] == 10)
                    disable wait_for_commits;
            end
            $fatal(1, "FAIL N=%0d commit timeout", NUM_CHANNELS);
        end

        for (group_index = 0; group_index < GROUPS;
             group_index = group_index + 1) begin
            if (done_count[group_index] != 10 ||
                commit_count[group_index] != 10 ||
                capture_slot[group_index*3 +: 3] != 3'd2)
                $fatal(1,
                    "FAIL N=%0d group=%0d done=%0d commit=%0d slot=%0d",
                    NUM_CHANNELS, group_index,
                    done_count[group_index],
                    commit_count[group_index],
                    capture_slot[group_index*3 +: 3]);
        end
        if (|capacity_stop || |error)
            $fatal(1, "FAIL N=%0d status stop=%b error=%b",
                   NUM_CHANNELS, capacity_stop, error);

        for (slot_index = 0; slot_index < 8;
             slot_index = slot_index + 1)
            for (channel_index = 0; channel_index < 4;
                 channel_index = channel_index + 1)
                for (word_index = 0; word_index < 32;
                     word_index = word_index + 1)
                    read_parallel_and_check(slot_index,
                                            channel_index,
                                            word_index);

        $display("PASS N=%0d groups=%0d BSRAM=%0d slot_wrap=10blocks stats_runs=30/63/64/80",
                 NUM_CHANNELS, GROUPS, GROUPS * 2);
        $finish;
    end
endmodule

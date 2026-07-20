`timescale 1ns / 1ps

// End-to-end C4 raw-ring/statistics/encoder regression.
//
// The source clock is the product 20 MHz sample PCLK and the encoder clock is
// the external-board-clock-derived 50 MHz domain. Sixteen 1024-sample blocks
// are submitted without a source gap, so block commits are exactly 320 fast
// clocks apart and both 4-bit Gray ownership pointers wrap to zero.
module tb_pb_c4_ring_encoder_e2e_20260720;
    localparam integer MODE_RLE1       = 0;
    localparam integer MODE_RLE30      = 1;
    localparam integer MODE_RLE63      = 2;
    localparam integer MODE_RAW64      = 3;
    localparam integer MODE_RAW128     = 4;
    localparam integer MODE_CARRY17    = 5;
    localparam integer MODE_CARRY33    = 6;
    localparam integer MODE_RLE30_FRONT = 7;
    localparam integer MODE_RLE30_BACK  = 8;
    localparam integer MODE_RLE63_FRONT = 9;
    localparam integer MODE_RLE63_BACK  = 10;
    localparam integer BLOCK_COUNT = 16;

    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg cap_reset = 1'b1;
    reg fast_reset = 1'b1;
    reg cap_clear = 1'b0;
    reg fast_clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg [31:0] channel_major = 32'd0;
    reg [3:0] byte_changed = 4'd0;

    always #25 cap_clk = ~cap_clk;
    always #10 fast_clk = ~fast_clk;

    wire slot_available_cap;
    wire next_block_permit_cap;
    wire producer_capacity_stop;
    wire [3:0] producer_gray_cap;
    wire [3:0] producer_level_cap;
    reg ring_slot_available_q = 1'b1;
    reg ring_next_block_permit_q = 1'b1;

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            ring_slot_available_q <= 1'b1;
            ring_next_block_permit_q <= 1'b1;
        end else if (cap_clear) begin
            ring_slot_available_q <= 1'b1;
            ring_next_block_permit_q <= 1'b1;
        end else begin
            ring_slot_available_q <= slot_available_cap;
            ring_next_block_permit_q <= next_block_permit_cap;
        end
    end

    wire input_block_done;
    wire block_commit;
    wire [2:0] capture_slot;
    wire sample_accept;
    wire ring_capacity_stop;
    wire ring_error;
    wire ring_rd_en;
    wire [9:0] ring_rd_addr;
    wire [35:0] ring_rd_data;
    wire ring_rd_valid;

    pb_cm_ring_stats_4ch_8slot_20260720 u_ring (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(fast_reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable(capture_enable),
        .slot_available(ring_slot_available_q),
        .next_block_permit(ring_next_block_permit_q),
        .channel_enable(4'hf),
        .channel_any_enabled(1'b1),
        .source_valid(source_valid),
        .channel_major(channel_major),
        .byte_changed(byte_changed),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .capture_slot(capture_slot),
        .sample_accept(sample_accept),
        .capacity_stop(ring_capacity_stop),
        .error(ring_error),
        .fast_rd_en(ring_rd_en),
        .fast_rd_addr(ring_rd_addr),
        .fast_rd_data(ring_rd_data),
        .fast_rd_valid(ring_rd_valid)
    );

    wire frame_valid;
    wire [31:0] frame_data;
    wire encoder_capacity_stop;
    wire encoder_error;
    wire [3:0] consumer_gray_fast;
    wire [3:0] consumer_level_fast;
    wire [31:0] frame_word_count;
    wire [15:0] frame_count;
    wire [15:0] release_count;
    wire [15:0] raw_channel_count;
    wire [15:0] rle_channel_count;

    pb_stats_replay_encoder_c4_20260720 #(
        .TRIGGER_TAG_ENABLE(0)
    ) u_encoder (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(fast_reset),
        .cap_clear(cap_clear),
        .fast_clear(fast_clear),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(1'b0),
        .pretrigger_keep_fast(2'd0),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .slot_available_cap(slot_available_cap),
        .next_block_permit_cap(next_block_permit_cap),
        .producer_capacity_stop(producer_capacity_stop),
        .producer_gray_cap(producer_gray_cap),
        .producer_level_cap(producer_level_cap),
        .channel_enable_fast(4'hf),
        .source_synthetic_fast(1'b0),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(12'hfff),
        .frame_ready(1'b1),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .capacity_stop(encoder_capacity_stop),
        .error(encoder_error),
        .consumer_gray_fast(consumer_gray_fast),
        .consumer_level_fast(consumer_level_fast),
        .frame_word_count(frame_word_count),
        .frame_count(frame_count),
        .release_count(release_count),
        .raw_channel_count(raw_channel_count),
        .rle_channel_count(rle_channel_count)
    );

    reg [31:0] expected_words [0:4095];
    integer expected_word_block [0:4095];
    integer expected_word_offset [0:4095];
    integer expected_word_count = 0;
    integer observed_word_count = 0;
    integer expected_raw_channels = 0;
    integer expected_rle_channels = 0;
    integer build_block_id = 0;
    integer build_word_offset = 0;
    integer fast_cycle = 0;
    integer ring_read_count = 0;
    integer done_count = 0;
    integer commit_count = 0;
    integer max_producer_level = 0;
    integer max_consumer_level = 0;
    integer last_done_time = -1;
    integer last_commit_time = -1;
    reg saw_low_ring_bank = 1'b0;
    reg saw_high_ring_bank = 1'b0;
    reg saw_slot3_to4 = 1'b0;
    reg saw_slot7_to0 = 1'b0;
    reg last_ring_slot_valid = 1'b0;
    reg [2:0] last_ring_slot = 3'd0;
    reg [10:0] mode_coverage = 11'd0;

    function integer mode_for;
        input integer block_id;
        input integer channel;
        begin
            case (block_id)
                0: begin
                    case (channel)
                        0: mode_for = MODE_RLE1;
                        1: mode_for = MODE_RLE30;
                        2: mode_for = MODE_RLE63;
                        default: mode_for = MODE_RAW64;
                    endcase
                end
                1: begin
                    case (channel)
                        0: mode_for = MODE_RAW128;
                        1: mode_for = MODE_CARRY17;
                        2: mode_for = MODE_CARRY33;
                        default: mode_for = MODE_RLE30_FRONT;
                    endcase
                end
                2: begin
                    case (channel)
                        0: mode_for = MODE_RLE30_BACK;
                        1: mode_for = MODE_RLE63_FRONT;
                        2: mode_for = MODE_RLE63_BACK;
                        default: mode_for = MODE_RLE1;
                    endcase
                end
                3, 8: mode_for = MODE_RLE63_FRONT;
                4, 13: mode_for = MODE_RAW128;
                5: mode_for = MODE_CARRY17;
                6: mode_for = MODE_RLE63_BACK;
                9: mode_for = MODE_RAW64;
                10: mode_for = MODE_RLE30;
                11: mode_for = MODE_CARRY33;
                default: mode_for = (block_id * 5 + channel * 3) % 11;
            endcase
        end
    endfunction

    function [7:0] pattern_byte;
        input integer block_id;
        input integer channel;
        input integer byte_index;
        integer mode;
        integer run_index;
        integer base_value;
        begin
            mode = mode_for(block_id, channel);
            base_value = 8'h11 + block_id * 13 + channel * 47;
            case (mode)
                MODE_RLE1: run_index = 0;
                MODE_RLE30: run_index = (byte_index * 30) / 128;
                MODE_RLE63: run_index = (byte_index * 63) / 128;
                MODE_RAW64: run_index = (byte_index < 64) ?
                                            byte_index : 63;
                MODE_RAW128: run_index = byte_index;
                MODE_CARRY17: begin
                    if (byte_index < 16)
                        run_index = byte_index;
                    else if (byte_index < 124)
                        run_index = 15;
                    else
                        run_index = 16;
                end
                MODE_CARRY33: begin
                    if (byte_index < 32)
                        run_index = byte_index;
                    else if (byte_index < 124)
                        run_index = 31;
                    else
                        run_index = 32;
                end
                MODE_RLE30_FRONT: run_index = (byte_index < 30) ?
                                                    byte_index : 29;
                MODE_RLE30_BACK: run_index = (byte_index < 98) ?
                                                   0 : byte_index - 98;
                MODE_RLE63_FRONT: run_index = (byte_index < 63) ?
                                                    byte_index : 62;
                default: run_index = (byte_index < 65) ?
                                                0 : byte_index - 65;
            endcase
            pattern_byte = base_value + run_index;
        end
    endfunction

    task append_expected;
        input [31:0] word_value;
        begin
            expected_words[expected_word_count] = word_value;
            expected_word_block[expected_word_count] = build_block_id;
            expected_word_offset[expected_word_count] = build_word_offset;
            expected_word_count = expected_word_count + 1;
            build_word_offset = build_word_offset + 1;
        end
    endtask

    task build_expected_frame;
        input integer block_id;
        integer channel;
        integer byte_index;
        integer word_index;
        integer run_count [0:3];
        integer run_length;
        integer frame_words_expected;
        integer payload_bytes_expected;
        reg channel_raw [0:3];
        reg [7:0] channel_size [0:3];
        reg [3:0] rle_mask_expected;
        reg [7:0] run_value;
        reg [7:0] next_value;
        reg [7:0] run_length_m1;
        reg [15:0] token;
        reg [31:0] token_word;
        reg half_valid;
        begin
            build_block_id = block_id;
            build_word_offset = 0;
            frame_words_expected = 3;
            payload_bytes_expected = 0;
            rle_mask_expected = 4'd0;

            for (channel = 0; channel < 4; channel = channel + 1) begin
                mode_coverage[mode_for(block_id, channel)] = 1'b1;
                run_count[channel] = 1;
                for (byte_index = 1; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    if (pattern_byte(block_id, channel, byte_index) !=
                        pattern_byte(block_id, channel, byte_index - 1))
                        run_count[channel] = run_count[channel] + 1;
                end
                channel_raw[channel] = run_count[channel] >= 64;
                if (channel_raw[channel]) begin
                    channel_size[channel] = 8'd128;
                    expected_raw_channels = expected_raw_channels + 1;
                end else begin
                    channel_size[channel] = run_count[channel] * 2;
                    rle_mask_expected[channel] = 1'b1;
                    expected_rle_channels = expected_rle_channels + 1;
                end
                payload_bytes_expected = payload_bytes_expected +
                                         channel_size[channel];
                frame_words_expected = frame_words_expected +
                                       ((channel_size[channel] + 3) / 4);
            end

            append_expected({8'hf7, 1'b0, 1'b0, 2'b00, 4'hf,
                             block_id[15:0]});
            append_expected({8'he3, rle_mask_expected, block_id[1:0],
                             frame_words_expected[7:0],
                             payload_bytes_expected[9:0]});
            append_expected({channel_size[3], channel_size[2],
                             channel_size[1], channel_size[0]});

            for (channel = 0; channel < 4; channel = channel + 1) begin
                if (channel_raw[channel]) begin
                    for (word_index = 0; word_index < 32;
                         word_index = word_index + 1) begin
                        append_expected({
                            pattern_byte(block_id, channel,
                                         word_index * 4 + 3),
                            pattern_byte(block_id, channel,
                                         word_index * 4 + 2),
                            pattern_byte(block_id, channel,
                                         word_index * 4 + 1),
                            pattern_byte(block_id, channel,
                                         word_index * 4)});
                    end
                end else begin
                    run_value = pattern_byte(block_id, channel, 0);
                    run_length = 1;
                    token_word = 32'd0;
                    half_valid = 1'b0;
                    for (byte_index = 1; byte_index < 128;
                         byte_index = byte_index + 1) begin
                        next_value = pattern_byte(block_id, channel,
                                                  byte_index);
                        if (next_value == run_value) begin
                            run_length = run_length + 1;
                        end else begin
                            run_length_m1 = run_length - 1;
                            token = {run_value, run_length_m1};
                            if (!half_valid) begin
                                token_word = {16'd0, token};
                                half_valid = 1'b1;
                            end else begin
                                token_word[31:16] = token;
                                append_expected(token_word);
                                token_word = 32'd0;
                                half_valid = 1'b0;
                            end
                            run_value = next_value;
                            run_length = 1;
                        end
                    end
                    run_length_m1 = run_length - 1;
                    token = {run_value, run_length_m1};
                    if (!half_valid) begin
                        token_word = {16'd0, token};
                        half_valid = 1'b1;
                    end else begin
                        token_word[31:16] = token;
                        append_expected(token_word);
                        token_word = 32'd0;
                        half_valid = 1'b0;
                    end
                    if (half_valid)
                        append_expected(token_word);
                end
            end

            if (build_word_offset != frame_words_expected)
                $fatal(1,
                    "FAIL oracle block=%0d words=%0d expected=%0d",
                    block_id, build_word_offset, frame_words_expected);
        end
    endtask

    task drive_continuous_blocks;
        integer block_id;
        integer beat;
        begin
            capture_enable = 1'b1;
            for (block_id = 0; block_id < BLOCK_COUNT;
                 block_id = block_id + 1) begin
                for (beat = 0; beat < 128; beat = beat + 1) begin
                    @(negedge cap_clk);
                    source_valid = 1'b1;
                    channel_major = {
                        pattern_byte(block_id, 3, beat),
                        pattern_byte(block_id, 2, beat),
                        pattern_byte(block_id, 1, beat),
                        pattern_byte(block_id, 0, beat)};
                    if (beat == 0) begin
                        byte_changed = 4'd0;
                    end else begin
                        byte_changed[0] =
                            pattern_byte(block_id, 0, beat) !=
                            pattern_byte(block_id, 0, beat - 1);
                        byte_changed[1] =
                            pattern_byte(block_id, 1, beat) !=
                            pattern_byte(block_id, 1, beat - 1);
                        byte_changed[2] =
                            pattern_byte(block_id, 2, beat) !=
                            pattern_byte(block_id, 2, beat - 1);
                        byte_changed[3] =
                            pattern_byte(block_id, 3, beat) !=
                            pattern_byte(block_id, 3, beat - 1);
                    end
                end
            end
            @(negedge cap_clk);
            source_valid = 1'b0;
            capture_enable = 1'b0;
            channel_major = 32'd0;
            byte_changed = 4'd0;
        end
    endtask

    always @(posedge cap_clk) begin
        if (!cap_reset) begin
            if (producer_level_cap > max_producer_level)
                max_producer_level = producer_level_cap;
            if (input_block_done) begin
                done_count = done_count + 1;
                if (last_done_time >= 0 &&
                    ($time - last_done_time) != 6400)
                    $fatal(1,
                        "FAIL source block interval=%0d ns expected=6400",
                        $time - last_done_time);
                last_done_time = $time;
            end
            if (block_commit) begin
                commit_count = commit_count + 1;
                if (last_commit_time >= 0 &&
                    ($time - last_commit_time) != 6400)
                    $fatal(1,
                        "FAIL commit interval=%0d ns expected=6400",
                        $time - last_commit_time);
                last_commit_time = $time;
            end
        end
    end

    always @(posedge fast_clk) begin
        fast_cycle = fast_cycle + 1;
        if (!fast_reset) begin
            if (consumer_level_fast > max_consumer_level)
                max_consumer_level = consumer_level_fast;
            if (ring_rd_en) begin
                ring_read_count = ring_read_count + 1;
                if (last_ring_slot_valid && last_ring_slot == 3'd3 &&
                    ring_rd_addr[9:7] == 3'd4)
                    saw_slot3_to4 = 1'b1;
                if (last_ring_slot_valid && last_ring_slot == 3'd7 &&
                    ring_rd_addr[9:7] == 3'd0)
                    saw_slot7_to0 = 1'b1;
                last_ring_slot = ring_rd_addr[9:7];
                last_ring_slot_valid = 1'b1;
                if (ring_rd_addr[9])
                    saw_high_ring_bank = 1'b1;
                else
                    saw_low_ring_bank = 1'b1;
            end
            if (frame_valid) begin
                if (observed_word_count >= expected_word_count)
                    $fatal(1, "FAIL unexpected output word=%08x",
                           frame_data);
                if (frame_data !== expected_words[observed_word_count])
                    $fatal(1,
                        "FAIL E3 block=%0d offset=%0d got=%08x expected=%08x global=%0d",
                        expected_word_block[observed_word_count],
                        expected_word_offset[observed_word_count],
                        frame_data, expected_words[observed_word_count],
                        observed_word_count);
                observed_word_count = observed_word_count + 1;
            end
        end
    end

    integer block_index;
    integer timeout;
    initial begin
        for (block_index = 0; block_index < BLOCK_COUNT;
             block_index = block_index + 1)
            build_expected_frame(block_index);

        repeat (8) @(posedge fast_clk);
        @(negedge fast_clk);
        fast_reset = 1'b0;
        repeat (4) @(posedge cap_clk);
        @(negedge cap_clk);
        cap_reset = 1'b0;
        repeat (5) @(posedge cap_clk);

        drive_continuous_blocks();

        begin : wait_for_all_frames
            for (timeout = 0; timeout < 4000; timeout = timeout + 1) begin
                @(posedge fast_clk);
                if (release_count == BLOCK_COUNT &&
                    observed_word_count == expected_word_count)
                    disable wait_for_all_frames;
            end
            $fatal(1,
                "FAIL stream timeout release=%0d words=%0d/%0d state=%0d",
                release_count, observed_word_count, expected_word_count,
                u_encoder.state);
        end

        repeat (8) @(posedge cap_clk);
        repeat (4) @(posedge fast_clk);

        if (done_count != BLOCK_COUNT || commit_count != BLOCK_COUNT)
            $fatal(1, "FAIL block counts done=%0d commit=%0d expected=%0d",
                   done_count, commit_count, BLOCK_COUNT);
        if (frame_count != BLOCK_COUNT || release_count != BLOCK_COUNT)
            $fatal(1,
                "FAIL frame counts frame=%0d release=%0d expected=%0d",
                frame_count, release_count, BLOCK_COUNT);
        if (observed_word_count != expected_word_count ||
            frame_word_count != expected_word_count)
            $fatal(1,
                "FAIL word counts observed=%0d encoder=%0d expected=%0d",
                observed_word_count, frame_word_count,
                expected_word_count);
        if (ring_read_count != BLOCK_COUNT * 136)
            $fatal(1, "FAIL ring reads=%0d expected=%0d",
                   ring_read_count, BLOCK_COUNT * 136);
        if (raw_channel_count != expected_raw_channels)
            $fatal(1, "FAIL raw channel count=%0d expected=%0d",
                   raw_channel_count, expected_raw_channels);
        if (producer_gray_cap != 4'd0 || consumer_gray_fast != 4'd0)
            $fatal(1, "FAIL Gray wrap producer=%x consumer=%x",
                   producer_gray_cap, consumer_gray_fast);
        if (producer_level_cap != 4'd0 || consumer_level_fast != 4'd0)
            $fatal(1, "FAIL final levels producer=%0d consumer=%0d",
                   producer_level_cap, consumer_level_fast);
        if (!saw_low_ring_bank || !saw_high_ring_bank)
            $fatal(1, "FAIL ring bank coverage low=%0b high=%0b",
                   saw_low_ring_bank, saw_high_ring_bank);
        if (!saw_slot3_to4 || !saw_slot7_to0)
            $fatal(1, "FAIL slot boundary coverage 3->4=%0b 7->0=%0b",
                   saw_slot3_to4, saw_slot7_to0);
        if (mode_coverage != 11'h7ff)
            $fatal(1, "FAIL pattern coverage=%03x expected=7ff",
                   mode_coverage);
        if (producer_capacity_stop || ring_capacity_stop ||
            encoder_capacity_stop || ring_error || encoder_error)
            $fatal(1,
                "FAIL status producer_stop=%0b ring_stop=%0b encoder_stop=%0b ring_error=%0b encoder_error=%0b",
                producer_capacity_stop, ring_capacity_stop,
                encoder_capacity_stop, ring_error, encoder_error);

        $display("PASS tb_pb_c4_ring_encoder_e2e_20260720 blocks=%0d words=%0d reads=%0d raw=%0d rle=%0d rle_counter=%0d max_level=%0d/%0d",
                 BLOCK_COUNT, expected_word_count, ring_read_count,
                 expected_raw_channels, expected_rle_channels,
                 rle_channel_count, max_producer_level,
                 max_consumer_level);
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "FAIL C4 ring/encoder E2E global timeout");
    end
endmodule

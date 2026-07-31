`timescale 1ns / 1ps

// End-to-end oracle for capture -> raw block ring -> single encoder -> FIFO.
module tb_pb_lv9_capture_encoder_fifo_param_20260731 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer SERVICE_PROFILE = 0,
    parameter integer BACKLOG_PROFILE = 0,
    parameter integer ADMISSION_PROFILE = 0,
    parameter integer LONG_PROFILE = 0
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam integer USE_PHASE_RING = (NUM_CHANNELS == 8);
    localparam integer RLE_PROFILE =
        SERVICE_PROFILE || BACKLOG_PROFILE ||
        ADMISSION_PROFILE || LONG_PROFILE;
    localparam integer ACTIVE_GROUPS =
        LONG_PROFILE ? GROUPS : (RLE_PROFILE ? 1 : GROUPS);
    localparam integer BLOCKS =
        LONG_PROFILE ? 256 :
        (SERVICE_PROFILE ? 3 :
        (BACKLOG_PROFILE ? 4 : (ADMISSION_PROFILE ? 2 : 10)));
    localparam integer FRAME_WORDS = RLE_PROFILE ? 131 : 93;
    localparam integer PAYLOAD_BYTES = RLE_PROFILE ? 504 : 358;
    localparam integer EXPECTED_FRAMES = BLOCKS * ACTIVE_GROUPS;
    localparam integer EXPECTED_GROUP_DONES = BLOCKS * GROUPS;
    localparam integer EXPECTED_WORDS =
        EXPECTED_FRAMES * FRAME_WORDS;
    localparam integer SERVICE_CYCLE_TARGET = 320;
    localparam [3:0] VALID_GROUP_MASK =
        4'hf >> (4-GROUPS);
    localparam [15:0] VALID_CHANNEL_MASK =
        (RLE_PROFILE && !LONG_PROFILE) ? 16'h000f :
        (16'hffff >> (16-NUM_CHANNELS));

    initial begin
        if ((SERVICE_PROFILE + BACKLOG_PROFILE +
             ADMISSION_PROFILE + LONG_PROFILE) > 1)
            $fatal(1, "FAIL E2E profiles are mutually exclusive");
    end

    reg cap_clk = 1'b0;
    reg enc_clk = 1'b0;
    reg frame_clk = 1'b0;
    localparam integer CAP_HALF_NS =
        BACKLOG_PROFILE ? 5 : 25;
    // Product defaults: 20 MHz capture, 62.5 MHz encoder, 125 MHz CSI drain.
    always #(CAP_HALF_NS) cap_clk = ~cap_clk;
    initial begin
        #2;
        forever #8 enc_clk = ~enc_clk;
    end
    initial begin
        #1;
        forever #4 frame_clk = ~frame_clk;
    end

    reg cap_reset = 1'b1;
    reg enc_reset = 1'b1;
    reg frame_reset = 1'b1;
    reg clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg source_select = 1'b0;
    reg [NUM_CHANNELS-1:0] channel_enable =
        VALID_CHANNEL_MASK[NUM_CHANNELS-1:0];
    reg [NUM_CHANNELS*8-1:0] channel_major =
        {NUM_CHANNELS*8{1'b0}};
    reg [2:0] trigger_mode = 3'd0;
    reg [15:0] trigger_mask = 16'h0001;
    reg [15:0] trigger_value = 16'h0001;

    wire cap_sample_accept;
    wire cap_block_start_pulse;
    wire [2:0] cap_started_slot;
    wire cap_block_commit_pulse;
    wire [15:0] cap_committed_block_id;
    wire [2:0] cap_committed_slot;
    wire cap_committed_trigger;
    wire cap_slot_release_pulse;
    wire [2:0] cap_released_slot;
    wire [7:0] cap_slot_busy;
    wire cap_capacity_stop;
    wire cap_error;

    reg frame_read_ready = 1'b0;
    wire frame_read_valid;
    wire [31:0] frame_read_data;
    wire frame_fifo_full;
    wire frame_fifo_empty;
    wire [12:0] frame_fifo_level;
    wire [12:0] frame_fifo_free_words;
    wire [12:0] frame_fifo_read_level;
    wire frame_fifo_overflow;
    wire frame_fifo_underflow;

    wire backend_desc_valid;
    wire backend_desc_ready;
    wire [15:0] backend_block_id;
    wire [15:0] backend_channel_mask;
    wire backend_trigger;
    wire backend_source;
    wire [3:0] backend_group_mask;
    wire [2:0] backend_slot;
    wire backend_owner_active;
    wire [3:0] backend_group_pending_mask;
    wire backend_group_done_valid;
    wire [3:0] backend_group_done_mask;
    wire backend_release_pulse;
    wire backend_frame_valid;
    wire backend_frame_ready;
    wire [31:0] backend_frame_data;
    wire backend_busy;
    wire backend_capacity_stop;
    wire backend_error;
    wire [15:0] backend_group_done_count;
    wire [31:0] backend_frame_word_count;
    wire [15:0] backend_frame_count;
    wire [15:0] backend_error_count;
    wire integration_error;
    wire [15:0] integration_error_count;

    pb_lv9_capture_encoder_fifo_param_20260731 #(
        .NUM_CHANNELS(NUM_CHANNELS)
    ) u_dut (
        .cap_clk(cap_clk),
        .enc_clk(enc_clk),
        .frame_clk(frame_clk),
        .cap_reset(cap_reset),
        .enc_reset(enc_reset),
        .frame_reset(frame_reset),
        .cap_clear(clear),
        .enc_clear(clear),
        .frame_clear(clear),
        .capture_enable(capture_enable),
        .source_valid(source_valid),
        .source_select(source_select),
        .channel_enable(channel_enable),
        .channel_major(channel_major),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .cap_sample_accept(cap_sample_accept),
        .cap_block_start_pulse(cap_block_start_pulse),
        .cap_started_slot(cap_started_slot),
        .cap_block_commit_pulse(cap_block_commit_pulse),
        .cap_committed_block_id(cap_committed_block_id),
        .cap_committed_slot(cap_committed_slot),
        .cap_committed_trigger(cap_committed_trigger),
        .cap_slot_release_pulse(cap_slot_release_pulse),
        .cap_released_slot(cap_released_slot),
        .cap_slot_busy(cap_slot_busy),
        .cap_capacity_stop(cap_capacity_stop),
        .cap_error(cap_error),
        .frame_read_ready(frame_read_ready),
        .frame_read_valid(frame_read_valid),
        .frame_read_data(frame_read_data),
        .frame_fifo_full(frame_fifo_full),
        .frame_fifo_empty(frame_fifo_empty),
        .frame_fifo_level(frame_fifo_level),
        .frame_fifo_free_words(frame_fifo_free_words),
        .frame_fifo_read_level(frame_fifo_read_level),
        .frame_fifo_overflow(frame_fifo_overflow),
        .frame_fifo_underflow(frame_fifo_underflow),
        .backend_desc_valid(backend_desc_valid),
        .backend_desc_ready(backend_desc_ready),
        .backend_block_id(backend_block_id),
        .backend_channel_mask(backend_channel_mask),
        .backend_trigger(backend_trigger),
        .backend_source(backend_source),
        .backend_group_mask(backend_group_mask),
        .backend_slot(backend_slot),
        .backend_owner_active(backend_owner_active),
        .backend_group_pending_mask(backend_group_pending_mask),
        .backend_group_done_valid(backend_group_done_valid),
        .backend_group_done_mask(backend_group_done_mask),
        .backend_release_pulse(backend_release_pulse),
        .backend_frame_valid(backend_frame_valid),
        .backend_frame_ready(backend_frame_ready),
        .backend_frame_data(backend_frame_data),
        .backend_busy(backend_busy),
        .backend_capacity_stop(backend_capacity_stop),
        .backend_error(backend_error),
        .backend_group_done_count(backend_group_done_count),
        .backend_frame_word_count(backend_frame_word_count),
        .backend_frame_count(backend_frame_count),
        .backend_error_count(backend_error_count),
        .integration_error(integration_error),
        .integration_error_count(integration_error_count)
    );

    function [7:0] sample_byte;
        input integer block_number;
        input integer global_channel;
        input integer beat_number;
        integer run_value;
        begin
            if (LONG_PROFILE) begin
                run_value =
                    (beat_number < 66) ? 0 : (beat_number - 65);
                sample_byte =
                    block_number * 17 +
                    global_channel * 37 + run_value;
            end else if (RLE_PROFILE) begin
                case (block_number)
                    // 63 runs concentrated at the front of the block.
                    0: run_value =
                        (beat_number <= 62) ? beat_number : 62;
                    // 63 runs concentrated at the back. Bytes 126 and 127
                    // both change, so the final pair produces three tokens.
                    1: run_value =
                        (beat_number < 66) ? 0 :
                        (beat_number - 65);
                    // 61 front runs followed by two final-byte changes.
                    default: begin
                        if (beat_number <= 60)
                            run_value = beat_number;
                        else if (beat_number < 126)
                            run_value = 60;
                        else
                            run_value = beat_number - 65;
                    end
                endcase
                sample_byte =
                    block_number * 17 +
                    global_channel * 37 + run_value;
            end else begin
                case (global_channel & 3)
                    0: run_value = beat_number / 4;
                    1: run_value = beat_number / 2;
                    2: run_value = beat_number;
                    default: run_value = beat_number / 7;
                endcase
                sample_byte =
                    block_number * 17 +
                    global_channel * 23 + run_value;
            end
        end
    endfunction

    function [5:0] run_m1_through;
        input integer block_number;
        input integer global_channel;
        input integer last_beat;
        integer beat_number;
        integer changes;
        reg [7:0] prior_byte;
        reg [7:0] this_byte;
        begin
            changes = 0;
            prior_byte =
                sample_byte(block_number, global_channel, 0);
            for (beat_number = 1; beat_number <= last_beat;
                 beat_number = beat_number + 1) begin
                this_byte = sample_byte(
                    block_number, global_channel, beat_number);
                if (this_byte != prior_byte && changes < 63)
                    changes = changes + 1;
                prior_byte = this_byte;
            end
            run_m1_through = changes[5:0];
        end
    endfunction

    function [3:0] expected_sideband;
        input integer block_number;
        input integer global_channel;
        input integer word_number;
        reg [5:0] partial_run_m1;
        reg [5:0] final_run_m1;
        begin
            partial_run_m1 =
                run_m1_through(block_number, global_channel, 123);
            final_run_m1 =
                run_m1_through(block_number, global_channel, 127);
            if (word_number == 30)
                expected_sideband = partial_run_m1[3:0];
            else if (word_number == 31)
                expected_sideband = {
                    1'b0,
                    final_run_m1 == 6'h3f,
                    final_run_m1[5:4]
                };
            else
                expected_sideband = 4'd0;
        end
    endfunction

    function [35:0] expected_ring_entry;
        input integer block_number;
        input integer group_number;
        input [9:0] address;
        integer local_channel;
        integer global_channel;
        integer word_number;
        reg [31:0] word_data;
        begin
            local_channel = address[6:5];
            global_channel = group_number * 4 + local_channel;
            word_number = address[4:0];
            word_data[7:0] = sample_byte(
                block_number, global_channel, word_number * 4);
            word_data[15:8] = sample_byte(
                block_number, global_channel, word_number * 4 + 1);
            word_data[23:16] = sample_byte(
                block_number, global_channel, word_number * 4 + 2);
            word_data[31:24] = sample_byte(
                block_number, global_channel, word_number * 4 + 3);
            expected_ring_entry = {
                expected_sideband(
                    block_number, global_channel, word_number),
                word_data
            };
        end
    endfunction

    integer failures = 0;
    task fail;
        input [8*200-1:0] message;
        begin
            failures = failures + 1;
            $display("FAIL capture_encoder_fifo N=%0d t=%0t %0s",
                     NUM_CHANNELS, $time, message);
        end
    endtask

    function integer popcount4;
        input [3:0] value;
        integer bit_number;
        begin
            popcount4 = 0;
            for (bit_number = 0; bit_number < 4;
                 bit_number = bit_number + 1)
                popcount4 = popcount4 + value[bit_number];
        end
    endfunction

    function integer popcount8;
        input [7:0] value;
        integer bit_number;
        begin
            popcount8 = 0;
            for (bit_number = 0; bit_number < 8;
                 bit_number = bit_number + 1)
                popcount8 = popcount8 + value[bit_number];
        end
    endfunction

    integer slot_owner [0:7];
    integer block_group_done [0:BLOCKS-1];
    integer block_frames_checked [0:BLOCKS-1];
    reg [7:0] model_busy = 8'd0;
    reg [7:0] expected_busy_temp;
    integer cap_starts = 0;
    integer cap_commits = 0;
    integer cap_releases = 0;
    integer source_gap_cycles = 0;
    integer cap_slot_index;
    integer owned_slots_now = 0;
    integer descriptor_depth_now = 0;
    integer max_owned_slots = 0;
    integer max_descriptor_depth = 0;

    always @(posedge cap_clk) begin
        #1;
        if (cap_reset || clear) begin
            model_busy = 8'd0;
            max_owned_slots = 0;
            max_descriptor_depth = 0;
            for (cap_slot_index = 0; cap_slot_index < 8;
                 cap_slot_index = cap_slot_index + 1)
                slot_owner[cap_slot_index] = -1;
        end else begin
            expected_busy_temp = model_busy;

            // Release precedes a possible same-cycle reoccupation.
            if (cap_slot_release_pulse) begin
                if (cap_released_slot !== cap_releases[2:0])
                    fail("capture release slot sequence mismatch");
                if (!expected_busy_temp[cap_released_slot])
                    fail("capture released an unowned slot");
                if (slot_owner[cap_released_slot] != cap_releases)
                    fail("capture release owner mismatch");
                if (cap_releases >= BLOCKS)
                    fail("capture released more blocks than supplied");
                else if (block_group_done[cap_releases] != GROUPS)
                    fail("capture released slot before every group completed");
                expected_busy_temp[cap_released_slot] = 1'b0;
                slot_owner[cap_released_slot] = -1;
                cap_releases = cap_releases + 1;
            end

            if (cap_block_start_pulse) begin
                if (cap_starts >= BLOCKS)
                    fail("capture started more blocks than supplied");
                if (cap_started_slot !== cap_starts[2:0])
                    fail("capture start slot sequence mismatch");
                if (expected_busy_temp[cap_started_slot])
                    fail("capture started in an owned slot");
                expected_busy_temp[cap_started_slot] = 1'b1;
                slot_owner[cap_started_slot] = cap_starts;
                cap_starts = cap_starts + 1;
            end

            model_busy = expected_busy_temp;
            if (cap_slot_busy !== model_busy)
                fail("capture slot_busy disagrees with scoreboard");
            if (BACKLOG_PROFILE || LONG_PROFILE) begin
                owned_slots_now = popcount8(cap_slot_busy);
                descriptor_depth_now =
                    (u_dut.u_capture_ring.u_descriptor_cdc.wr_bin_cap -
                     u_dut.u_capture_ring.u_descriptor_cdc.rd_bin_cap_sync) &
                    15;
                if (owned_slots_now > max_owned_slots)
                    max_owned_slots = owned_slots_now;
                if (descriptor_depth_now > max_descriptor_depth)
                    max_descriptor_depth = descriptor_depth_now;
            end

            if (cap_block_commit_pulse) begin
                if (cap_commits >= BLOCKS)
                    fail("capture committed more blocks than supplied");
                if (cap_committed_block_id !== cap_commits[15:0])
                    fail("capture commit block id mismatch");
                if (cap_committed_slot !== cap_commits[2:0])
                    fail("capture commit full slot mismatch");
                if (cap_committed_trigger !==
                    (LONG_PROFILE ? 1'b0 : cap_commits[0]))
                    fail("capture trigger metadata mismatch");
                cap_commits = cap_commits + 1;
            end

            if (cap_error)
                fail("capture asserted cap_error");
            if (cap_capacity_stop)
                fail("capture asserted capacity_stop");
        end
    end

    reg [31:0] frame_buffer [0:255];
    reg [7:0] decoded_bytes [0:127];
    integer collect_word_index = 0;
    integer collect_frame_words = 0;
    integer parsed_frames = 0;

    task check_collected_frame;
        integer expected_block;
        integer expected_group;
        integer local_channel;
        integer global_channel;
        integer payload_word;
        integer word_number;
        integer byte_number;
        integer token_index;
        integer decoded_count;
        integer repeat_index;
        integer actual_run_length;
        integer expected_runs;
        integer run_length;
        reg [31:0] expected_raw_word;
        reg [15:0] actual_token;
        reg [15:0] expected_token;
        reg [7:0] run_value;
        reg [7:0] next_value;
        reg [7:0] expected_len_m1;
        begin
            expected_block = parsed_frames / ACTIVE_GROUPS;
            expected_group = parsed_frames % ACTIVE_GROUPS;
            if (expected_block >= BLOCKS) begin
                fail("FIFO produced more frames than expected");
            end else begin
                if (frame_buffer[0][31:24] !== 8'hf7)
                    fail("F7 frame marker mismatch");
                if (frame_buffer[0][23] !==
                    (LONG_PROFILE ? 1'b0 : expected_block[0]))
                    fail("F7 trigger bit mismatch");
                if (frame_buffer[0][22] !== expected_block[0])
                    fail("F7 source bit mismatch");
                if (frame_buffer[0][21:20] !== expected_group[1:0])
                    fail("F7 group order mismatch");
                if (frame_buffer[0][19:16] !== 4'hf)
                    fail("F7 local channel mask mismatch");
                if (frame_buffer[0][15:0] !== expected_block[15:0])
                    fail("F7 block id mismatch");

                if (frame_buffer[1][31:24] !== 8'he3)
                    fail("E3 frame marker mismatch");
                if (frame_buffer[1][23:20] !==
                    (RLE_PROFILE ? 4'b1111 : 4'b1001))
                    fail("E3 RLE mask mismatch");
                if (frame_buffer[1][19:18] !== expected_block[1:0])
                    fail("E3 slot low two bits mismatch");
                if (frame_buffer[1][17:10] !== FRAME_WORDS[7:0])
                    fail("E3 frame_words mismatch");
                if (frame_buffer[1][9:0] !== PAYLOAD_BYTES[9:0])
                    fail("E3 payload_bytes mismatch");
                if (frame_buffer[2] !==
                    (RLE_PROFILE ? 32'h7e7e_7e7e :
                                       32'h2680_8040))
                    fail("per-channel encoded size header mismatch");

                payload_word = 3;
                for (local_channel = 0; local_channel < 4;
                     local_channel = local_channel + 1) begin
                    global_channel =
                        expected_group * 4 + local_channel;
                    if (!RLE_PROFILE &&
                        (local_channel == 1 ||
                         local_channel == 2)) begin
                        for (word_number = 0; word_number < 32;
                             word_number = word_number + 1) begin
                            expected_raw_word[7:0] = sample_byte(
                                expected_block, global_channel,
                                word_number * 4);
                            expected_raw_word[15:8] = sample_byte(
                                expected_block, global_channel,
                                word_number * 4 + 1);
                            expected_raw_word[23:16] = sample_byte(
                                expected_block, global_channel,
                                word_number * 4 + 2);
                            expected_raw_word[31:24] = sample_byte(
                                expected_block, global_channel,
                                word_number * 4 + 3);
                            if (frame_buffer[
                                    payload_word + word_number
                                ] !== expected_raw_word)
                                fail("RAW payload word mismatch");
                        end
                        payload_word = payload_word + 32;
                    end else begin
                        token_index = 0;
                        decoded_count = 0;
                        run_value = sample_byte(
                            expected_block, global_channel, 0);
                        run_length = 1;
                        for (byte_number = 1; byte_number < 128;
                             byte_number = byte_number + 1) begin
                            next_value = sample_byte(
                                expected_block, global_channel,
                                byte_number);
                            if (next_value == run_value) begin
                                run_length = run_length + 1;
                            end else begin
                                expected_len_m1 = run_length - 1;
                                expected_token = {
                                    run_value, expected_len_m1
                                };
                                if (token_index[0])
                                    actual_token =
                                        frame_buffer[
                                            payload_word +
                                            token_index / 2
                                        ][31:16];
                                else
                                    actual_token =
                                        frame_buffer[
                                            payload_word +
                                            token_index / 2
                                        ][15:0];
                                if (actual_token !== expected_token) begin
                                    if (failures == 0)
                                        $display(
                                            "FIRST_RLE_MISMATCH block=%0d group=%0d channel=%0d token=%0d actual=%04x expected=%04x hdr0=%08x hdr1=%08x",
                                            expected_block, expected_group,
                                            local_channel, token_index,
                                            actual_token, expected_token,
                                            frame_buffer[0],
                                            frame_buffer[1]);
                                    fail("RLE token mismatch");
                                end
                                actual_run_length =
                                    actual_token[7:0] + 1;
                                for (repeat_index = 0;
                                     repeat_index < actual_run_length;
                                     repeat_index = repeat_index + 1) begin
                                    if (decoded_count < 128)
                                        decoded_bytes[decoded_count] =
                                            actual_token[15:8];
                                    decoded_count = decoded_count + 1;
                                end
                                token_index = token_index + 1;
                                run_value = next_value;
                                run_length = 1;
                            end
                        end

                        expected_len_m1 = run_length - 1;
                        expected_token = {
                            run_value, expected_len_m1
                        };
                        if (token_index[0])
                            actual_token =
                                frame_buffer[
                                    payload_word + token_index / 2
                                ][31:16];
                        else
                            actual_token =
                                frame_buffer[
                                    payload_word + token_index / 2
                                ][15:0];
                        if (actual_token !== expected_token)
                            fail("final RLE token mismatch");
                        actual_run_length = actual_token[7:0] + 1;
                        for (repeat_index = 0;
                             repeat_index < actual_run_length;
                             repeat_index = repeat_index + 1) begin
                            if (decoded_count < 128)
                                decoded_bytes[decoded_count] =
                                    actual_token[15:8];
                            decoded_count = decoded_count + 1;
                        end
                        token_index = token_index + 1;

                        expected_runs = RLE_PROFILE ? 63 :
                            ((local_channel == 0) ? 32 : 19);
                        if (token_index != expected_runs)
                            fail("RLE run count mismatch");
                        if (decoded_count != 128)
                            fail("RLE did not decode to 128 bytes");
                        for (byte_number = 0; byte_number < 128;
                             byte_number = byte_number + 1)
                            if (decoded_bytes[byte_number] !==
                                sample_byte(
                                    expected_block, global_channel,
                                    byte_number))
                                fail("RLE decoded byte mismatch");
                        if (token_index[0] &&
                            frame_buffer[
                                payload_word + token_index / 2
                            ][31:16] !== 16'd0)
                            fail("odd RLE token padding was not zero");
                        payload_word =
                            payload_word + (token_index + 1) / 2;
                    end
                end

                if (payload_word != FRAME_WORDS)
                    fail("frame payload word accounting mismatch");
                block_frames_checked[expected_block] =
                    block_frames_checked[expected_block] + 1;
                parsed_frames = parsed_frames + 1;
            end
        end
    endtask

    integer fifo_read_words = 0;
    integer fifo_read_requests = 0;
    reg read_request_accept_q = 1'b0;
    always @(posedge frame_clk) begin
        if (frame_reset || clear) begin
            collect_word_index = 0;
            collect_frame_words = 0;
            parsed_frames = 0;
            fifo_read_words = 0;
            fifo_read_requests = 0;
            read_request_accept_q = 1'b0;
        end else begin
            read_request_accept_q =
                frame_read_ready && !frame_fifo_empty;
            if (read_request_accept_q)
                fifo_read_requests = fifo_read_requests + 1;
            // read_valid is the registered response to an earlier read_en;
            // it is not a stallable ready/valid output.
            if (frame_read_valid) begin
                fifo_read_words = fifo_read_words + 1;
                if (!ADMISSION_PROFILE) begin
                    frame_buffer[collect_word_index] =
                        frame_read_data;
                    if (collect_word_index == 0 &&
                        frame_read_data[31:24] !== 8'hf7)
                        fail("FIFO frame did not start with F7");
                    if (collect_word_index == 1) begin
                        if (frame_read_data[31:24] !== 8'he3)
                            fail("FIFO second word was not E3");
                        collect_frame_words =
                            frame_read_data[17:10];
                        if (frame_read_data[17:10] < 3 ||
                            frame_read_data[17:10] > 255)
                            fail("FIFO frame_words was out of range");
                    end

                    if (collect_word_index >= 2 &&
                        collect_word_index + 1 ==
                        collect_frame_words) begin
                        check_collected_frame();
                        collect_word_index = 0;
                        collect_frame_words = 0;
                    end else begin
                        collect_word_index =
                            collect_word_index + 1;
                    end
                end
            end
        end
    end

    integer descriptors = 0;
    integer encoder_group_dones = 0;
    integer backend_releases = 0;
    integer backend_frame_writes = 0;
    integer expected_group;
    integer expected_block;
    integer max_fifo_level = 0;
    integer random_stall_cycles = 0;
    integer full_seen = 0;
    integer enc_cycle = 0;
    integer service_start_cycle [0:BLOCKS-1];
    integer service_elapsed_cycles = 0;
    integer service_max_cycles = 0;
    integer service_measurements = 0;
    integer group_service_start_cycle [0:EXPECTED_GROUP_DONES-1];
    integer group_service_elapsed_cycles = 0;
    integer group_service_max_cycles = 0;
    integer group_service_measurements = 0;
    integer group_service_index = 0;

    always @(posedge enc_clk) begin
        if (enc_reset || clear) begin
            descriptors = 0;
            encoder_group_dones = 0;
            backend_releases = 0;
            backend_frame_writes = 0;
            max_fifo_level = 0;
            full_seen = 0;
            enc_cycle = 0;
            service_elapsed_cycles = 0;
            service_max_cycles = 0;
            service_measurements = 0;
            group_service_elapsed_cycles = 0;
            group_service_max_cycles = 0;
            group_service_measurements = 0;
        end else begin
            enc_cycle = enc_cycle + 1;
            if (backend_desc_valid && backend_desc_ready) begin
                if (descriptors >= BLOCKS)
                    fail("backend accepted too many descriptors");
                if (backend_block_id !== descriptors[15:0])
                    fail("descriptor block order mismatch");
                if (backend_channel_mask !== VALID_CHANNEL_MASK)
                    fail("descriptor channel mask mismatch");
                if (backend_trigger !==
                    (LONG_PROFILE ? 1'b0 : descriptors[0]))
                    fail("descriptor trigger mismatch");
                if (backend_source !== descriptors[0])
                    fail("descriptor source mismatch");
                if (backend_group_mask !== VALID_GROUP_MASK)
                    fail("descriptor group mask mismatch");
                if (backend_slot !== descriptors[2:0])
                    fail("descriptor full slot mismatch");
                if (SERVICE_PROFILE && descriptors < BLOCKS)
                    service_start_cycle[descriptors] = enc_cycle;
                if (BACKLOG_PROFILE && descriptors < BLOCKS)
                    group_service_start_cycle[
                        descriptors * GROUPS
                    ] = enc_cycle;
                descriptors = descriptors + 1;
            end

            if (backend_frame_valid && backend_frame_ready)
                backend_frame_writes =
                    backend_frame_writes + 1;
            if (backend_frame_valid && !backend_frame_ready)
                fail("backend frame write was backpressured");

            if (backend_group_done_valid) begin
                expected_block = encoder_group_dones / GROUPS;
                expected_group = encoder_group_dones % GROUPS;
                if (expected_block >= BLOCKS)
                    fail("backend completed too many groups");
                if (backend_group_done_mask !==
                    (4'b0001 << expected_group))
                    fail("backend group completion order mismatch");
                if (popcount4(backend_group_done_mask) != 1)
                    fail("backend group completion was not one-hot");
                if (!backend_owner_active)
                    fail("group completion occurred without an owner");
                if (!(backend_group_pending_mask &
                      backend_group_done_mask))
                    fail("completed group was not pending");
                if (backend_block_id !== expected_block[15:0])
                    fail("group completion block id mismatch");
                if (backend_slot !== expected_block[2:0])
                    fail("group completion full slot mismatch");
                if (SERVICE_PROFILE && expected_group == 0 &&
                    expected_block < BLOCKS) begin
                    if (service_start_cycle[expected_block] < 0)
                        fail("group completion lacked service start");
                    service_elapsed_cycles =
                        enc_cycle -
                        service_start_cycle[expected_block];
                    if (service_elapsed_cycles >
                        service_max_cycles)
                        service_max_cycles =
                            service_elapsed_cycles;
                    service_measurements =
                        service_measurements + 1;
                    case (expected_block)
                        0: $display(
                            "SERVICE_REAL_RING N=%0d layout=front63 cycles=%0d target<=%0d",
                            NUM_CHANNELS,
                            service_elapsed_cycles,
                            SERVICE_CYCLE_TARGET);
                        1: $display(
                            "SERVICE_REAL_RING N=%0d layout=back63_final3 cycles=%0d target<=%0d",
                            NUM_CHANNELS,
                            service_elapsed_cycles,
                            SERVICE_CYCLE_TARGET);
                        default: $display(
                            "SERVICE_REAL_RING N=%0d layout=front61_final3 cycles=%0d target<=%0d",
                            NUM_CHANNELS,
                            service_elapsed_cycles,
                            SERVICE_CYCLE_TARGET);
                    endcase
                    if (service_elapsed_cycles >
                        SERVICE_CYCLE_TARGET)
                        fail("real-ring encoder service exceeded 320 cycles");
                end
                if (BACKLOG_PROFILE && expected_block < BLOCKS) begin
                    group_service_index =
                        expected_block * GROUPS + expected_group;
                    if (group_service_start_cycle[
                            group_service_index
                        ] < 0)
                        fail("backlog group completion lacked service start");
                    group_service_elapsed_cycles =
                        enc_cycle -
                        group_service_start_cycle[group_service_index];
                    if (group_service_elapsed_cycles >
                        group_service_max_cycles)
                        group_service_max_cycles =
                            group_service_elapsed_cycles;
                    group_service_measurements =
                        group_service_measurements + 1;
                    $display(
                        "BACKLOG_GROUP_SERVICE N=%0d block=%0d group=%0d cycles=%0d target<=%0d",
                        NUM_CHANNELS, expected_block, expected_group,
                        group_service_elapsed_cycles,
                        SERVICE_CYCLE_TARGET);
                    if (group_service_elapsed_cycles >
                        SERVICE_CYCLE_TARGET)
                        fail("backlog group service exceeded 320 cycles");
                    if (expected_group + 1 < GROUPS)
                        group_service_start_cycle[
                            group_service_index + 1
                        ] = enc_cycle;
                end
                if (expected_block < BLOCKS)
                    block_group_done[expected_block] =
                        block_group_done[expected_block] + 1;
                encoder_group_dones =
                    encoder_group_dones + 1;
            end

            if (backend_release_pulse) begin
                if (backend_releases >= BLOCKS)
                    fail("backend released too many descriptors");
                if (backend_slot !== backend_releases[2:0])
                    fail("backend release full slot mismatch");
                if (backend_block_id !== backend_releases[15:0])
                    fail("backend release block id mismatch");
                if (backend_releases < BLOCKS &&
                    block_group_done[backend_releases] != GROUPS)
                    fail("backend released before all groups completed");
                if (backend_busy)
                    fail("backend remained busy at descriptor release");
                if (backend_owner_active)
                    fail("descriptor owner remained active at release");
                if (backend_group_pending_mask != 4'd0)
                    fail("pending groups remained at release");
                backend_releases = backend_releases + 1;
            end

            if (frame_fifo_level > max_fifo_level)
                max_fifo_level = frame_fifo_level;
            if (frame_fifo_full) begin
                full_seen = full_seen + 1;
                if (!ADMISSION_PROFILE)
                    fail("frame FIFO became full");
            end
            if (frame_fifo_level + frame_fifo_free_words != 13'd4096)
                fail("frame FIFO level/free accounting mismatch");
            if (backend_capacity_stop && !ADMISSION_PROFILE)
                fail("backend asserted capacity_stop");
            if (backend_error)
                fail("backend asserted error");
            if (integration_error)
                fail("integration wrapper asserted error");

            #1;
            if (backend_group_done_count !==
                encoder_group_dones[15:0])
                fail("wrapper group_done counter mismatch");
            if (backend_frame_count !==
                encoder_group_dones[15:0])
                fail("wrapper frame counter mismatch");
            if (backend_frame_word_count !==
                backend_frame_writes[31:0])
                fail("wrapper frame word counter mismatch");
            if (backend_error_count != 16'd0)
                fail("wrapper backend error counter was nonzero");
            if (integration_error_count != 16'd0)
                fail("wrapper integration error counter was nonzero");
        end
    end

    reg [GROUPS-1:0] sampled_ring_en;
    reg [GROUPS*36-1:0] sampled_ring_expected;
    reg [GROUPS-1:0] ring_request_q =
        {GROUPS{1'b0}};
    reg [GROUPS*36-1:0] ring_expected_q =
        {GROUPS*36{1'b0}};
    reg [GROUPS-1:0] sampled_stats_en;
    reg [GROUPS*24-1:0] sampled_stats_expected;
    integer ring_group;
    integer ring_requests = 0;
    integer ring_responses = 0;
    integer stats_requests = 0;
    integer stats_responses = 0;
    integer registered_ring_transitions = 0;
    always @(posedge enc_clk) begin
        if (enc_reset || clear) begin
            ring_requests = 0;
            ring_responses = 0;
            stats_requests = 0;
            stats_responses = 0;
            registered_ring_transitions = 0;
            ring_request_q = {GROUPS{1'b0}};
            ring_expected_q = {GROUPS*36{1'b0}};
        end else begin
            // The BSRAM read is captured at this edge. A second register
            // publishes data/valid at the following edge.
            sampled_ring_en = u_dut.backend_ring_rd_en;
            sampled_ring_expected = {GROUPS*36{1'b0}};
            sampled_stats_en = u_dut.backend_ring_stat_rd_en;
            sampled_stats_expected = {GROUPS*24{1'b0}};
            for (ring_group = 0; ring_group < GROUPS;
                 ring_group = ring_group + 1) begin
                if (sampled_ring_en[ring_group] &&
                    sampled_stats_en[ring_group])
                    fail("raw and stats ring requests overlapped");
                if (sampled_ring_en[ring_group] &&
                    !u_dut.backend_ring_rd_ready[ring_group])
                    fail("raw ring request was not accepted");
                if (sampled_stats_en[ring_group] &&
                    !u_dut.backend_ring_stat_rd_ready[ring_group])
                    fail("stats ring request was not accepted");
                if (sampled_ring_en[ring_group]) begin
                    sampled_ring_expected[
                        ring_group*36 +: 36
                    ] = expected_ring_entry(
                        backend_block_id,
                        ring_group,
                        u_dut.backend_ring_rd_addr[
                            ring_group*10 +: 10
                        ]);
                    ring_requests = ring_requests + 1;
                end
                if (sampled_stats_en[ring_group]) begin
                    if (u_dut.backend_ring_stat_rd_slot[
                            ring_group*3 +: 3
                        ] !== backend_slot)
                        fail("stats ring slot mismatch");
                    sampled_stats_expected[
                        ring_group*24 +: 24
                    ] = {
                        run_m1_through(
                            backend_block_id, ring_group*4 + 3, 127),
                        run_m1_through(
                            backend_block_id, ring_group*4 + 2, 127),
                        run_m1_through(
                            backend_block_id, ring_group*4 + 1, 127),
                        run_m1_through(
                            backend_block_id, ring_group*4, 127)
                    };
                    stats_requests = stats_requests + 1;
                end
            end

            #1;
            if (USE_PHASE_RING) begin
                if (u_dut.backend_ring_rd_valid !== sampled_ring_en)
                    fail("phase ring response-valid latency mismatch");
                if (sampled_ring_en !== ring_request_q)
                    registered_ring_transitions =
                        registered_ring_transitions + 1;
                if (u_dut.backend_ring_stat_rd_valid !==
                    sampled_stats_en)
                    fail("phase stats response-valid latency mismatch");
            end else begin
                if (u_dut.backend_ring_rd_valid !== ring_request_q)
                    fail("ring registered response-valid latency mismatch");
                if (sampled_ring_en !== ring_request_q &&
                    u_dut.backend_ring_rd_valid === ring_request_q)
                    registered_ring_transitions =
                        registered_ring_transitions + 1;
                if (u_dut.backend_ring_stat_rd_valid !==
                    {GROUPS{1'b0}})
                    fail("legacy ring produced a stats response");
            end
            for (ring_group = 0; ring_group < GROUPS;
                 ring_group = ring_group + 1) begin
                if (u_dut.backend_ring_rd_valid[ring_group]) begin
                    ring_responses = ring_responses + 1;
                    if (USE_PHASE_RING) begin
                        if (u_dut.backend_ring_rd_data[
                                ring_group*36 +: 32
                            ] !== sampled_ring_expected[
                                ring_group*36 +: 32
                            ] || u_dut.backend_ring_rd_data[
                                ring_group*36 + 32 +: 4
                            ] !== 4'd0)
                            fail("phase ring response data mismatch");
                    end else if (u_dut.backend_ring_rd_data[
                                ring_group*36 +: 36
                            ] !== ring_expected_q[
                                ring_group*36 +: 36
                            ])
                            fail("ring registered response data mismatch");
                end
                if (u_dut.backend_ring_stat_rd_valid[ring_group]) begin
                    stats_responses = stats_responses + 1;
                    if (u_dut.backend_ring_stat_rd_data[
                            ring_group*24 +: 24
                        ] !== sampled_stats_expected[
                            ring_group*24 +: 24
                        ])
                        fail("phase stats response data mismatch");
                end
            end
            ring_request_q = sampled_ring_en;
            ring_expected_q = sampled_ring_expected;
        end
    end

    reg [31:0] ready_lfsr = 32'h1ace_beef;
    integer long_stall_remaining = 0;
    integer long_stall_cycles = 0;
    reg long_stall_started = 1'b0;
    reg force_drain = 1'b0;
    reg admission_read_enable = 1'b0;
    integer read_chunk_remaining = 0;
    always @(negedge frame_clk) begin
        if (frame_reset || clear) begin
            frame_read_ready = 1'b0;
            ready_lfsr = 32'h1ace_beef;
            long_stall_remaining = 0;
            long_stall_cycles = 0;
            long_stall_started = 1'b0;
            random_stall_cycles = 0;
            read_chunk_remaining = 0;
        end else if (ADMISSION_PROFILE) begin
            frame_read_ready =
                admission_read_enable && !frame_fifo_empty;
        end else begin
            if (read_request_accept_q &&
                read_chunk_remaining > 0)
                read_chunk_remaining =
                    read_chunk_remaining - 1;
            if (read_chunk_remaining == 0) begin
                if (frame_fifo_read_level >= 13'd480)
                    read_chunk_remaining = 480;
                else if (force_drain &&
                         fifo_read_requests < EXPECTED_WORDS)
                    read_chunk_remaining =
                        EXPECTED_WORDS - fifo_read_requests;
            end

            ready_lfsr = {
                ready_lfsr[30:0],
                ready_lfsr[31] ^ ready_lfsr[21] ^
                ready_lfsr[1] ^ ready_lfsr[0]
            };
            if (!long_stall_started &&
                fifo_read_requests >= 8 &&
                read_chunk_remaining != 0) begin
                long_stall_started = 1'b1;
                long_stall_remaining = 180;
                frame_read_ready = 1'b0;
            end else if (long_stall_remaining > 0) begin
                long_stall_remaining =
                    long_stall_remaining - 1;
                long_stall_cycles = long_stall_cycles + 1;
                frame_read_ready = 1'b0;
            end else begin
                frame_read_ready =
                    read_chunk_remaining != 0 &&
                    !frame_fifo_empty &&
                    (ready_lfsr[0] | ready_lfsr[3]);
                if (!frame_read_ready && frame_read_valid)
                    random_stall_cycles =
                        random_stall_cycles + 1;
            end
        end
    end

    integer drive_block;
    integer drive_beat;
    integer drive_channel;
    integer wait_cycles;
    integer block_index;
    reg sampled_accept;

    task drive_gap;
        begin
            @(negedge cap_clk);
            source_valid = 1'b0;
            @(posedge cap_clk);
            sampled_accept = cap_sample_accept;
            #1;
            if (sampled_accept)
                fail("source_valid gap was accepted");
            source_gap_cycles = source_gap_cycles + 1;
        end
    endtask

    task drive_capture_block;
        input integer block_number;
        begin
            source_select = block_number[0];
            trigger_mode = block_number[0] ? 3'd1 : 3'd0;

            for (drive_beat = 0; drive_beat < 128;
                 drive_beat = drive_beat + 1) begin
                if (!LONG_PROFILE &&
                    (drive_beat == 11 ||
                     drive_beat == 67 ||
                     drive_beat == 103))
                    drive_gap();

                @(negedge cap_clk);
                source_valid = 1'b1;
                for (drive_channel = 0;
                     drive_channel < NUM_CHANNELS;
                     drive_channel = drive_channel + 1)
                    channel_major[
                        drive_channel*8 +: 8
                    ] = sample_byte(
                        block_number, drive_channel, drive_beat);
                @(posedge cap_clk);
                sampled_accept = cap_sample_accept;
                #1;
                if (!sampled_accept)
                    fail("valid source beat was not accepted");
            end

            @(negedge cap_clk);
            source_valid = 1'b0;
            channel_major = {NUM_CHANNELS*8{1'b0}};
        end
    endtask

    task prefill_frame_fifo;
        input integer target_level;
        integer prefill_timeout;
        begin
            if (backend_busy || backend_frame_valid)
                fail("backend was active before FIFO prefill");
            @(negedge enc_clk);
            force u_dut.u_frame_fifo.write_en = 1'b1;
            force u_dut.u_frame_fifo.write_data = 32'had00_0000;
            prefill_timeout = 0;
            while (u_dut.u_frame_fifo.wr_bin < target_level &&
                   prefill_timeout < 5000) begin
                @(posedge enc_clk);
                #1;
                prefill_timeout = prefill_timeout + 1;
            end
            @(negedge enc_clk);
            release u_dut.u_frame_fifo.write_en;
            release u_dut.u_frame_fifo.write_data;
            repeat (2) begin
                @(posedge enc_clk);
                #1;
            end
            if (prefill_timeout >= 5000)
                fail("FIFO prefill timeout");
            if (frame_fifo_level != target_level)
                fail("FIFO prefill level mismatch");
        end
    endtask

    task run_admission_profile;
        integer admission_timeout;
        integer accepted_word_base;
        integer rejected_word_base;
        integer rejected_level;
        integer drained_words;
        integer request_base;
        integer read_word_base;
        begin
            admission_read_enable = 1'b0;
            capture_enable = 1'b0;
            prefill_frame_fifo(4096 - FRAME_WORDS - 3);
            if (frame_fifo_free_words != FRAME_WORDS + 3)
                fail("admission accept boundary was not physical free=134");

            accepted_word_base = backend_frame_word_count;
            @(negedge cap_clk);
            capture_enable = 1'b1;
            drive_capture_block(0);

            admission_timeout = 0;
            while (backend_releases < 1 &&
                   admission_timeout < 5000) begin
                @(posedge enc_clk);
                admission_timeout = admission_timeout + 1;
            end
            #1;
            if (admission_timeout >= 5000)
                fail("free=131 descriptor did not release");
            if (backend_capacity_stop)
                fail("free=131 frame was rejected");
            if (backend_frame_word_count - accepted_word_base !=
                FRAME_WORDS)
                fail("free=131 frame write count mismatch");
            if (frame_fifo_full || frame_fifo_level != 4093 ||
                frame_fifo_free_words != 3)
                fail("free=134 frame did not preserve FIFO CDC margin");

            drained_words = 0;
            request_base = fifo_read_requests;
            read_word_base = fifo_read_words;
            admission_read_enable = 1'b1;
            while (fifo_read_requests - request_base < 130) begin
                @(posedge frame_clk);
                #1;
            end
            admission_read_enable = 1'b0;
            while (fifo_read_words - read_word_base < 130) begin
                @(posedge frame_clk);
                #1;
            end
            drained_words = fifo_read_words - read_word_base;
            admission_timeout = 0;
            while (frame_fifo_free_words != 133 &&
                   admission_timeout < 64) begin
                @(posedge enc_clk);
                #1;
                admission_timeout = admission_timeout + 1;
            end
            if (frame_fifo_level != 3963 ||
                frame_fifo_free_words != 133) begin
                $display(
                    "ADMISSION_REJECT_BOUNDARY level=%0d free=%0d wr_bin=%0d rd_bin_wr=%0d rd_bin=%0d",
                    frame_fifo_level, frame_fifo_free_words,
                    u_dut.u_frame_fifo.wr_bin,
                    u_dut.u_frame_fifo.rd_bin_wr_q,
                    u_dut.u_frame_fifo.rd_bin);
                fail("admission reject boundary was not physical free=133");
            end

            rejected_word_base = backend_frame_word_count;
            rejected_level = frame_fifo_level;
            drive_capture_block(1);

            admission_timeout = 0;
            while (!backend_capacity_stop &&
                   admission_timeout < 5000) begin
                @(posedge enc_clk);
                admission_timeout = admission_timeout + 1;
            end
            repeat (8) @(posedge enc_clk);
            #1;
            if (admission_timeout >= 5000)
                fail("free=130 frame did not assert capacity_stop");
            if (backend_frame_word_count != rejected_word_base)
                fail("free=130 frame emitted a partial header");
            if (frame_fifo_level != rejected_level ||
                frame_fifo_free_words != 133)
                fail("physical free=133 rejection changed FIFO occupancy");
            if (backend_frame_valid)
                fail("free=130 rejection left frame_valid asserted");
            if (backend_releases != 1 ||
                encoder_group_dones != GROUPS)
                fail("free=130 descriptor completed unexpectedly");
            if (!backend_owner_active || !backend_busy)
                fail("rejected descriptor ownership was not retained");
            if (backend_error || integration_error ||
                backend_error_count != 0 ||
                integration_error_count != 0)
                fail("admission profile raised a protocol error");

            if (failures != 0) begin
                $display(
                    "FAIL capture_encoder_fifo_admission N=%0d total_failures=%0d",
                    NUM_CHANNELS, failures);
                $fatal(1);
            end
            $display(
                "PASS capture_encoder_fifo_admission N=%0d accept_physical_free=134 accept_words=%0d reject_physical_free=133 reject_words=0 fifo_level=%0d",
                NUM_CHANNELS, FRAME_WORDS, frame_fifo_level);
            $finish;
        end
    endtask

    initial begin
`ifdef DUMP_WAVE
        $dumpfile(
            "tb_pb_lv9_capture_encoder_fifo_param_20260731.vcd");
        $dumpvars(
            0, tb_pb_lv9_capture_encoder_fifo_param_20260731);
`endif
        for (block_index = 0; block_index < BLOCKS;
             block_index = block_index + 1) begin
            block_group_done[block_index] = 0;
            block_frames_checked[block_index] = 0;
            service_start_cycle[block_index] = -1;
        end
        for (block_index = 0; block_index < EXPECTED_GROUP_DONES;
             block_index = block_index + 1)
            group_service_start_cycle[block_index] = -1;
        for (block_index = 0; block_index < 8;
             block_index = block_index + 1)
            slot_owner[block_index] = -1;

        repeat (8) @(posedge cap_clk);
        @(negedge cap_clk);
        cap_reset = 1'b0;
        @(negedge enc_clk);
        enc_reset = 1'b0;
        @(negedge frame_clk);
        frame_reset = 1'b0;
        repeat (5) @(posedge cap_clk);

        if (ADMISSION_PROFILE)
            run_admission_profile();

        @(negedge cap_clk);
        capture_enable = 1'b1;
        for (drive_block = 0; drive_block < BLOCKS;
             drive_block = drive_block + 1) begin
            source_select = drive_block[0];
            trigger_mode = LONG_PROFILE ? 3'd0 :
                (drive_block[0] ? 3'd1 : 3'd0);

            for (drive_beat = 0; drive_beat < 128;
                 drive_beat = drive_beat + 1) begin
                if (!LONG_PROFILE &&
                    (drive_beat == 11 ||
                     drive_beat == 67 ||
                     drive_beat == 103))
                    drive_gap();

                @(negedge cap_clk);
                source_valid = 1'b1;
                for (drive_channel = 0;
                     drive_channel < NUM_CHANNELS;
                     drive_channel = drive_channel + 1)
                    channel_major[
                        drive_channel*8 +: 8
                    ] = sample_byte(
                        drive_block, drive_channel, drive_beat);
                @(posedge cap_clk);
                sampled_accept = cap_sample_accept;
                #1;
                if (!sampled_accept)
                    fail("valid source beat was not accepted");
            end

            if (LONG_PROFILE) begin
                // The next block's beat zero follows on the next cap_clk
                // edge with no source_valid bubble.
            end else begin
                @(negedge cap_clk);
                source_valid = 1'b0;
                channel_major = {NUM_CHANNELS*8{1'b0}};
            end

            if (BACKLOG_PROFILE) begin
                // Keep per-block metadata stable through the commit pulse,
                // but do not wait for encoder ownership to release.
                wait_cycles = 0;
                while (cap_commits < drive_block + 1 &&
                       wait_cycles < 2000) begin
                    @(posedge cap_clk);
                    wait_cycles = wait_cycles + 1;
                end
                if (wait_cycles >= 2000)
                    fail("capture commit timeout");
            end else if (!LONG_PROFILE) begin
                // Serializing at release prevents the normal eight-slot
                // capacity limit from obscuring this data-path oracle.
                wait_cycles = 0;
                while (cap_releases < drive_block + 1 &&
                       wait_cycles < 20000) begin
                    @(posedge cap_clk);
                    wait_cycles = wait_cycles + 1;
                end
                if (wait_cycles >= 20000)
                    fail("capture release timeout");
            end
        end

        @(negedge cap_clk);
        capture_enable = 1'b0;
        source_valid = 1'b0;
        force_drain = 1'b1;

        wait_cycles = 0;
        while ((parsed_frames < EXPECTED_FRAMES ||
                !frame_fifo_empty ||
                backend_busy ||
                backend_owner_active) &&
               wait_cycles < 100000) begin
            @(posedge enc_clk);
            wait_cycles = wait_cycles + 1;
        end
        repeat (8) @(posedge enc_clk);

        if (wait_cycles >= 100000)
            fail("final FIFO/backend drain timeout");
        if (cap_starts != BLOCKS)
            fail("capture start count mismatch");
        if (cap_commits != BLOCKS)
            fail("capture commit count mismatch");
        if (cap_releases != BLOCKS)
            fail("capture release count mismatch");
        if (descriptors != BLOCKS)
            fail("descriptor count mismatch");
        if (encoder_group_dones != EXPECTED_GROUP_DONES)
            fail("group completion count mismatch");
        if (backend_releases != BLOCKS)
            fail("backend release count mismatch");
        if (parsed_frames != EXPECTED_FRAMES)
            fail("parsed frame count mismatch");
        if (backend_frame_writes != EXPECTED_WORDS)
            fail("backend frame word total mismatch");
        if (fifo_read_words != EXPECTED_WORDS)
            fail("FIFO read word total mismatch");
        if (backend_group_done_count != EXPECTED_GROUP_DONES)
            fail("final wrapper group_done count mismatch");
        if (backend_frame_count != EXPECTED_GROUP_DONES)
            fail("final wrapper frame count mismatch");
        if (backend_frame_word_count != EXPECTED_WORDS)
            fail("final wrapper frame word count mismatch");
        if (collect_word_index != 0 ||
            collect_frame_words != 0)
            fail("partial FIFO frame remained");
        if (!frame_fifo_empty ||
            frame_fifo_level != 0 ||
            frame_fifo_free_words != 4096)
            fail("frame FIFO did not drain");
        if (model_busy != 8'd0 || cap_slot_busy != 8'd0)
            fail("capture slot ownership did not drain");
        if (backend_busy || backend_owner_active ||
            backend_group_pending_mask != 4'd0)
            fail("backend ownership did not drain");
        if (cap_error || cap_capacity_stop ||
            backend_error || backend_capacity_stop ||
            integration_error)
            fail("final error/status output was nonzero");
        if (backend_error_count != 0 ||
            integration_error_count != 0)
            fail("final error counter was nonzero");
        if (!LONG_PROFILE && source_gap_cycles < BLOCKS * 3)
            fail("source_valid gap coverage was not reached");
        if (LONG_PROFILE && source_gap_cycles != 0) begin
            $display("LONG_SOURCE_GAPS count=%0d", source_gap_cycles);
            fail("long profile inserted a source_valid gap");
        end
        if (!long_stall_started || long_stall_cycles < 180)
            fail("long FIFO read stall coverage was not reached");
        if (random_stall_cycles == 0)
            fail("random FIFO backpressure coverage was not reached");
        if (max_fifo_level == 0 || max_fifo_level >= 4096 ||
            full_seen != 0)
            fail("FIFO occupancy coverage/accounting failed");
        if (ring_requests == 0 ||
            ring_requests != ring_responses)
            fail("ring request/response accounting mismatch");
        if (registered_ring_transitions == 0)
            fail("registered ring response latency was not covered");
        if (USE_PHASE_RING) begin
            if (stats_requests != EXPECTED_FRAMES ||
                stats_responses != EXPECTED_FRAMES)
                fail("phase stats request/response accounting mismatch");
        end else if (stats_requests != 0 || stats_responses != 0) begin
            fail("legacy ring unexpectedly used direct stats");
        end

        for (block_index = 0; block_index < BLOCKS;
             block_index = block_index + 1) begin
            if (block_group_done[block_index] != GROUPS)
                fail("per-block group completion count mismatch");
            if (block_frames_checked[block_index] != ACTIVE_GROUPS)
                fail("per-block parsed frame count mismatch");
        end

        if (SERVICE_PROFILE) begin
            if (service_measurements != EXPECTED_FRAMES)
                fail("real-ring service measurement count mismatch");
            if (service_max_cycles <= SERVICE_CYCLE_TARGET)
                $display(
                    "PASS capture_encoder_fifo_service N=%0d max_cycles=%0d target<=%0d",
                    NUM_CHANNELS, service_max_cycles,
                    SERVICE_CYCLE_TARGET);
            else
                $display(
                    "FAIL capture_encoder_fifo_service N=%0d max_cycles=%0d target<=%0d",
                    NUM_CHANNELS, service_max_cycles,
                    SERVICE_CYCLE_TARGET);
        end
        if (BACKLOG_PROFILE) begin
            if (max_owned_slots < 2)
                fail("backlog did not own at least two ring slots");
            if (max_descriptor_depth < 2)
                fail("descriptor CDC depth did not reach two");
            if (group_service_measurements != EXPECTED_GROUP_DONES)
                fail("backlog group service measurement count mismatch");
            if (group_service_max_cycles <= SERVICE_CYCLE_TARGET)
                $display(
                    "PASS capture_encoder_fifo_backlog N=%0d blocks=%0d max_owned=%0d max_desc_depth=%0d group_measurements=%0d max_cycles=%0d target<=%0d",
                    NUM_CHANNELS, BLOCKS, max_owned_slots,
                    max_descriptor_depth, group_service_measurements,
                    group_service_max_cycles, SERVICE_CYCLE_TARGET);
            else
                $display(
                    "FAIL capture_encoder_fifo_backlog N=%0d max_cycles=%0d target<=%0d",
                    NUM_CHANNELS, group_service_max_cycles,
                    SERVICE_CYCLE_TARGET);
        end
        if (LONG_PROFILE)
            $display(
                "PASS capture_encoder_fifo_long N=%0d blocks=%0d groups=%0d frames=%0d words=%0d max_owned=%0d max_fifo=%0d",
                NUM_CHANNELS, BLOCKS, GROUPS, parsed_frames,
                fifo_read_words, max_owned_slots, max_fifo_level);

        if (failures != 0) begin
            $display(
                "FAIL capture_encoder_fifo N=%0d total_failures=%0d",
                NUM_CHANNELS, failures);
            $fatal(1);
        end

        $display(
            "PASS capture_encoder_fifo N=%0d groups=%0d blocks=%0d frames=%0d words=%0d max_fifo=%0d raw_reads=%0d stats_reads=%0d long_stall=%0d",
            NUM_CHANNELS, ACTIVE_GROUPS, BLOCKS, EXPECTED_FRAMES,
            EXPECTED_WORDS, max_fifo_level, ring_responses,
            stats_responses,
            long_stall_cycles);
        $finish;
    end

    initial begin
        #20000000;
        $fatal(
            1, "FAIL capture_encoder_fifo N=%0d watchdog timeout",
            NUM_CHANNELS);
    end
endmodule

`timescale 1ns / 1ps

// Cycle-budget characterization for the four-channel encoder profile.
// A source block arrives every 320 encoder clocks at 160 MS/s/ch and 50 MHz.
module tb_pb_c4_encoder_minibundle_pipe_20260720;
    localparam integer MODE_RAW = 0;
    localparam integer MODE_RLE63 = 1;
    localparam integer MODE_RLE1 = 2;
    localparam integer MODE_RLE63_FRONT = 3;
    localparam integer MODE_RLE63_BACK = 4;
    localparam integer MODE_RLE30 = 5;
    localparam integer MODE_RLE30_FRONT = 6;
    localparam integer MODE_RLE30_BACK = 7;
    localparam integer MODE_DYNAMIC = 8;

    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg input_block_done = 1'b0;
    reg block_commit = 1'b0;

    wire ring_rd_en;
    wire [9:0] ring_rd_addr;
    reg [35:0] ring_rd_data = 36'd0;
    reg ring_rd_valid = 1'b0;
    reg [35:0] ring_mem [0:1023];

    wire frame_valid;
    wire [31:0] frame_data;
    reg frame_ready = 1'b1;
    reg [11:0] frame_free_words = 12'd4095;
    wire capacity_stop;
    wire encoder_error;
    wire [15:0] release_count;

    integer fast_cycle = 0;
    integer start_cycle = 0;
    integer ring_reads = 0;
    integer fifo_writes = 0;
    integer i;
    integer channel_mode [0:3];
    integer dynamic_runs = 1;
    reg [7:0] dynamic_bytes [0:127];
    reg dynamic_boundary [0:127];
    reg verbose = 1'b1;
    reg [31:0] output_words [0:599];
    integer output_cycles [0:599];
    integer output_count = 0;
    integer sweep_runs;
    integer sweep_layout;
    integer mix0;
    integer mix1;
    integer mix2;
    integer mix3;
    integer mix_mode [0:3];
    reg [4:0] previous_state = 5'd0;
    integer expected_bundle_count;

    always #13 cap_clk = ~cap_clk;
    always #10 fast_clk = ~fast_clk;

    function [7:0] pattern_byte;
        input integer mode;
        input integer byte_index;
        integer run_index;
        begin
            case (mode)
                MODE_RAW: pattern_byte = byte_index[0] ? 8'haa : 8'h55;
                MODE_RLE63: begin
                    run_index = (byte_index * 63) / 128;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE63_FRONT: begin
                    run_index = (byte_index < 63) ? byte_index : 62;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE63_BACK: begin
                    run_index = (byte_index < 65) ? 0 : byte_index - 65;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30: begin
                    run_index = (byte_index * 30) / 128;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30_FRONT: begin
                    run_index = (byte_index < 30) ? byte_index : 29;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30_BACK: begin
                    run_index = (byte_index < 98) ? 0 : byte_index - 98;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_DYNAMIC: pattern_byte = dynamic_bytes[byte_index];
                default: pattern_byte = 8'h5a;
            endcase
        end
    endfunction

    function [5:0] pattern_meta;
        input integer mode;
        begin
            case (mode)
                MODE_RAW: pattern_meta = 6'h3f;
                MODE_RLE63,
                MODE_RLE63_FRONT,
                MODE_RLE63_BACK: pattern_meta = 6'd62;
                MODE_RLE30,
                MODE_RLE30_FRONT,
                MODE_RLE30_BACK: pattern_meta = 6'd29;
                MODE_DYNAMIC: pattern_meta = (dynamic_runs >= 64) ?
                    6'h3f : dynamic_runs - 1;
                default: pattern_meta = 6'd0;
            endcase
        end
    endfunction

    function integer pattern_runs;
        input integer mode;
        begin
            case (mode)
                MODE_RAW: pattern_runs = 128;
                MODE_RLE63,
                MODE_RLE63_FRONT,
                MODE_RLE63_BACK: pattern_runs = 63;
                MODE_RLE30,
                MODE_RLE30_FRONT,
                MODE_RLE30_BACK: pattern_runs = 30;
                MODE_DYNAMIC: pattern_runs = dynamic_runs;
                default: pattern_runs = 1;
            endcase
        end
    endfunction

    function pattern_is_raw;
        input integer mode;
        begin
            pattern_is_raw = (mode == MODE_RAW) ||
                             ((mode == MODE_DYNAMIC) &&
                              (dynamic_runs >= 64));
        end
    endfunction

    task build_dynamic_pattern;
        input integer run_count;
        input integer layout;
        integer byte_index;
        integer boundary_index;
        integer run_index;
        integer position;
        begin
            dynamic_runs = run_count;
            for (byte_index = 0; byte_index < 128;
                 byte_index = byte_index + 1) begin
                dynamic_boundary[byte_index] = 1'b0;
                dynamic_bytes[byte_index] = 8'h20;
            end
            if (layout == 0) begin
                for (byte_index = 0; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    run_index = (byte_index * run_count) / 128;
                    dynamic_bytes[byte_index] = 8'h20 + run_index[7:0];
                end
            end else if (layout == 1) begin
                for (byte_index = 0; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    run_index = (byte_index < run_count) ?
                                byte_index : run_count - 1;
                    dynamic_bytes[byte_index] = 8'h20 + run_index[7:0];
                end
            end else if (layout == 2) begin
                for (byte_index = 0; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    if (byte_index < (129 - run_count))
                        run_index = 0;
                    else
                        run_index = byte_index - (128 - run_count);
                    dynamic_bytes[byte_index] = 8'h20 + run_index[7:0];
                end
            end else begin
                // 37 is coprime to 127, so this permutation places each
                // possible boundary exactly once and stresses word crossings.
                for (boundary_index = 0; boundary_index < run_count - 1;
                     boundary_index = boundary_index + 1) begin
                    position = ((boundary_index * 37) % 127) + 1;
                    dynamic_boundary[position] = 1'b1;
                end
                run_index = 0;
                for (byte_index = 0; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    if (dynamic_boundary[byte_index])
                        run_index = run_index + 1;
                    dynamic_bytes[byte_index] = 8'h20 + run_index[7:0];
                end
            end
        end
    endtask

    function [3:0] pattern_sideband;
        input integer mode;
        input integer word_index;
        reg [5:0] meta;
        integer final_delta;
        integer base;
        begin
            meta = pattern_meta(mode);
            final_delta =
                (pattern_byte(mode, 123) != pattern_byte(mode, 124)) +
                (pattern_byte(mode, 124) != pattern_byte(mode, 125)) +
                (pattern_byte(mode, 125) != pattern_byte(mode, 126)) +
                (pattern_byte(mode, 126) != pattern_byte(mode, 127));
            base = meta - final_delta;
            if (word_index == 30)
                pattern_sideband = (meta == 6'h3f) ? 4'd0 : base[3:0];
            else if (word_index == 31)
                pattern_sideband = (meta == 6'h3f) ?
                    4'b0100 : {2'b00, meta[5:4]};
            else
                pattern_sideband = 4'd0;
        end
    endfunction

    task fill_ring;
        input integer mode;
        integer ch;
        integer word_index;
        begin
            for (i = 0; i < 1024; i = i + 1)
                ring_mem[i] = 36'd0;
            for (ch = 0; ch < 4; ch = ch + 1) begin
                for (word_index = 0; word_index < 32;
                     word_index = word_index + 1) begin
                    ring_mem[ch * 32 + word_index] = {
                        pattern_sideband(channel_mode[ch], word_index),
                        pattern_byte(channel_mode[ch], word_index * 4 + 3),
                        pattern_byte(channel_mode[ch], word_index * 4 + 2),
                        pattern_byte(channel_mode[ch], word_index * 4 + 1),
                        pattern_byte(channel_mode[ch], word_index * 4)
                    };
                end
            end
        end
    endtask

    task reset_dut;
        begin
            capture_enable = 1'b0;
            input_block_done = 1'b0;
            block_commit = 1'b0;
            reset = 1'b1;
            frame_ready = 1'b1;
            frame_free_words = 12'd4095;
            repeat (6) @(posedge fast_clk);
            reset = 1'b0;
            repeat (5) @(posedge fast_clk);
            ring_reads = 0;
            fifo_writes = 0;
            start_cycle = 0;
            previous_state = 5'd0;
            output_count = 0;
        end
    endtask

    task check_frame;
        integer ch;
        integer byte_index;
        integer word_index;
        integer payload_word;
        integer token_index;
        integer run_length;
        integer expected_runs;
        integer expected_words;
        integer expected_payload_bytes;
        integer expected_frame_words;
        reg [3:0] expected_rle_mask;
        reg [7:0] expected_size [0:3];
        reg [7:0] run_value;
        reg [7:0] next_value;
        reg [15:0] expected_token;
        reg [15:0] actual_token;
        reg [7:0] expected_len_m1;
        reg [31:0] expected_raw_word;
        begin
            expected_rle_mask = 4'd0;
            expected_payload_bytes = 0;
            expected_frame_words = 3;
            for (ch = 0; ch < 4; ch = ch + 1) begin
                expected_runs = pattern_runs(channel_mode[ch]);
                if (pattern_is_raw(channel_mode[ch])) begin
                    expected_size[ch] = 8'd128;
                end else begin
                    expected_rle_mask[ch] = 1'b1;
                    expected_size[ch] = expected_runs * 2;
                end
                expected_payload_bytes = expected_payload_bytes +
                                         expected_size[ch];
                expected_frame_words = expected_frame_words +
                                       ((expected_size[ch] + 3) / 4);
            end

            if (output_count != expected_frame_words)
                $fatal(1, "FAIL frame words got=%0d expected=%0d",
                       output_count, expected_frame_words);
            if (output_words[0][31:24] != 8'hf7 ||
                output_words[0][23] != 1'b0 ||
                output_words[0][22] != 1'b0 ||
                output_words[0][21:20] != 2'b00 ||
                output_words[0][19:16] != 4'hf ||
                output_words[0][15:0] != 16'd0)
                $fatal(1, "FAIL W0=%08x", output_words[0]);
            if (output_words[1][31:24] != 8'he3 ||
                output_words[1][23:20] != expected_rle_mask ||
                output_words[1][19:18] != 2'd0 ||
                output_words[1][17:10] != expected_frame_words[7:0] ||
                output_words[1][9:0] != expected_payload_bytes[9:0])
                $fatal(1, "FAIL W1=%08x mask=%x words=%0d bytes=%0d",
                       output_words[1], expected_rle_mask,
                       expected_frame_words, expected_payload_bytes);
            if (output_words[2] != {expected_size[3], expected_size[2],
                                    expected_size[1], expected_size[0]})
                $fatal(1, "FAIL W2=%08x sizes=%0d/%0d/%0d/%0d",
                       output_words[2], expected_size[0], expected_size[1],
                       expected_size[2], expected_size[3]);

            payload_word = 3;
            for (ch = 0; ch < 4; ch = ch + 1) begin
                if (pattern_is_raw(channel_mode[ch])) begin
                    for (word_index = 0; word_index < 32;
                         word_index = word_index + 1) begin
                        expected_raw_word = {
                            pattern_byte(channel_mode[ch],
                                         word_index * 4 + 3),
                            pattern_byte(channel_mode[ch],
                                         word_index * 4 + 2),
                            pattern_byte(channel_mode[ch],
                                         word_index * 4 + 1),
                            pattern_byte(channel_mode[ch],
                                         word_index * 4)};
                        if (output_words[payload_word + word_index] !=
                            expected_raw_word)
                            $fatal(1, "FAIL RAW ch=%0d word=%0d got=%08x expected=%08x",
                                   ch, word_index,
                                   output_words[payload_word + word_index],
                                   expected_raw_word);
                        if (word_index != 0 &&
                            output_cycles[payload_word + word_index] !=
                            output_cycles[payload_word + word_index - 1] + 1)
                            $fatal(1, "FAIL RAW gap ch=%0d word=%0d cycle=%0d prev=%0d",
                                   ch, word_index,
                                   output_cycles[payload_word + word_index],
                                   output_cycles[payload_word + word_index - 1]);
                    end
                    payload_word = payload_word + 32;
                end else begin
                    token_index = 0;
                    run_value = pattern_byte(channel_mode[ch], 0);
                    run_length = 1;
                    for (byte_index = 1; byte_index < 128;
                         byte_index = byte_index + 1) begin
                        next_value = pattern_byte(channel_mode[ch],
                                                  byte_index);
                        if (next_value == run_value) begin
                            run_length = run_length + 1;
                        end else begin
                            expected_len_m1 = run_length - 1;
                            expected_token = {run_value, expected_len_m1};
                            if (token_index[0])
                                actual_token =
                                    output_words[payload_word +
                                                 token_index / 2][31:16];
                            else
                                actual_token =
                                    output_words[payload_word +
                                                 token_index / 2][15:0];
                            if (actual_token != expected_token)
                                $fatal(1, "FAIL RLE ch=%0d token=%0d got=%04x expected=%04x",
                                       ch, token_index, actual_token,
                                       expected_token);
                            token_index = token_index + 1;
                            run_value = next_value;
                            run_length = 1;
                        end
                    end
                    expected_len_m1 = run_length - 1;
                    expected_token = {run_value, expected_len_m1};
                    if (token_index[0])
                        actual_token = output_words[payload_word +
                                                    token_index / 2][31:16];
                    else
                        actual_token = output_words[payload_word +
                                                    token_index / 2][15:0];
                    if (actual_token != expected_token)
                        $fatal(1, "FAIL RLE final ch=%0d token=%0d got=%04x expected=%04x",
                               ch, token_index, actual_token, expected_token);
                    token_index = token_index + 1;
                    expected_runs = pattern_runs(channel_mode[ch]);
                    if (token_index != expected_runs)
                        $fatal(1, "FAIL RLE runs ch=%0d got=%0d expected=%0d",
                               ch, token_index, expected_runs);
                    if (token_index[0] &&
                        output_words[payload_word + token_index / 2][31:16]
                        != 16'd0)
                        $fatal(1, "FAIL RLE pad ch=%0d word=%08x",
                               ch, output_words[payload_word +
                                                token_index / 2]);
                    payload_word = payload_word + ((token_index + 1) / 2);
                end
            end
            if (payload_word != output_count)
                $fatal(1, "FAIL payload end=%0d output=%0d",
                       payload_word, output_count);
        end
    endtask

    task publish_slot;
        begin
            @(negedge cap_clk);
            capture_enable = 1'b1;
            input_block_done = 1'b1;
            @(negedge cap_clk);
            input_block_done = 1'b0;
            block_commit = 1'b1;
            @(negedge cap_clk);
            block_commit = 1'b0;
        end
    endtask

    task run_case;
        input integer mode;
        input [8*12-1:0] name;
        integer timeout;
        integer elapsed;
        begin : wait_for_release
            channel_mode[0] = mode;
            channel_mode[1] = mode;
            channel_mode[2] = mode;
            channel_mode[3] = mode;
            reset_dut();
            fill_ring(mode);
            publish_slot();
            for (timeout = 0; timeout < 2000; timeout = timeout + 1) begin
                @(posedge fast_clk);
                if (release_count == 16'd1) begin
                    elapsed = fast_cycle - start_cycle;
                    if (encoder_error || capacity_stop)
                        $fatal(1, "FAIL %0s error=%0b stop=%0b",
                               name, encoder_error, capacity_stop);
                    check_frame();
                    if (elapsed >= 320)
                        $fatal(1, "FAIL %0s service cycles=%0d target<320",
                               name, elapsed);
                    if (verbose)
                        $display("BUDGET mode=%0s cycles=%0d ring_reads=%0d fifo_writes=%0d idle=%0d",
                                 name, elapsed, ring_reads, fifo_writes,
                                 320 - elapsed);
                    disable wait_for_release;
                end
            end
            $fatal(1, "FAIL %0s timeout state=%0d", name, u_dut.state);
        end
    endtask

    task run_mixed_case;
        input integer mode0;
        input integer mode1;
        input integer mode2;
        input integer mode3;
        input [8*12-1:0] name;
        integer timeout;
        integer elapsed;
        begin : wait_for_mixed_release
            channel_mode[0] = mode0;
            channel_mode[1] = mode1;
            channel_mode[2] = mode2;
            channel_mode[3] = mode3;
            reset_dut();
            fill_ring(0);
            publish_slot();
            for (timeout = 0; timeout < 2000; timeout = timeout + 1) begin
                @(posedge fast_clk);
                if (release_count == 16'd1) begin
                    elapsed = fast_cycle - start_cycle;
                    if (encoder_error || capacity_stop)
                        $fatal(1, "FAIL %0s error=%0b stop=%0b",
                               name, encoder_error, capacity_stop);
                    check_frame();
                    if (elapsed >= 320)
                        $fatal(1, "FAIL %0s service cycles=%0d target<320",
                               name, elapsed);
                    if (verbose)
                        $display("BUDGET mode=%0s cycles=%0d ring_reads=%0d fifo_writes=%0d idle=%0d",
                                 name, elapsed, ring_reads, fifo_writes,
                                 320 - elapsed);
                    disable wait_for_mixed_release;
                end
            end
            $fatal(1, "FAIL %0s timeout state=%0d", name, u_dut.state);
        end
    endtask

    task run_admission_cases;
        integer timeout;
        reg [31:0] held_header;
        begin
            channel_mode[0] = MODE_RAW;
            channel_mode[1] = MODE_RAW;
            channel_mode[2] = MODE_RAW;
            channel_mode[3] = MODE_RAW;
            reset_dut();
            fill_ring(MODE_RAW);
            frame_free_words = 12'd130;
            publish_slot();
            begin : wait_for_capacity_stop
                for (timeout = 0; timeout < 100; timeout = timeout + 1) begin
                    @(posedge fast_clk);
                    if (capacity_stop)
                        disable wait_for_capacity_stop;
                end
                $fatal(1, "FAIL admission did not stop");
            end
            repeat (10) @(posedge fast_clk);
            if (output_count != 0 || frame_valid || release_count != 0)
                $fatal(1, "FAIL partial frame on admission reject words=%0d valid=%0b release=%0d",
                       output_count, frame_valid, release_count);

            channel_mode[0] = MODE_RLE63_FRONT;
            channel_mode[1] = MODE_RLE63_FRONT;
            channel_mode[2] = MODE_RLE63_FRONT;
            channel_mode[3] = MODE_RLE63_FRONT;
            reset_dut();
            fill_ring(MODE_RLE63_FRONT);
            frame_ready = 1'b0;
            publish_slot();
            begin : wait_for_held_header
                for (timeout = 0; timeout < 100; timeout = timeout + 1) begin
                    @(posedge fast_clk);
                    if (frame_valid)
                        disable wait_for_held_header;
                end
                $fatal(1, "FAIL ready stall did not reach HDR0");
            end
            held_header = frame_data;
            repeat (12) begin
                @(posedge fast_clk);
                if (!frame_valid || frame_data != held_header ||
                    output_count != 0 || ring_reads != 8)
                    $fatal(1, "FAIL held HDR0 valid=%0b data=%08x/%08x words=%0d reads=%0d",
                           frame_valid, frame_data, held_header,
                           output_count, ring_reads);
            end
            @(negedge fast_clk);
            frame_ready = 1'b1;
            begin : wait_for_stalled_release
                for (timeout = 0; timeout < 1000; timeout = timeout + 1) begin
                    @(posedge fast_clk);
                    if (release_count == 16'd1) begin
                        check_frame();
                        disable wait_for_stalled_release;
                    end
                end
                $fatal(1, "FAIL ready-stalled frame timeout");
            end
            if (encoder_error || capacity_stop)
                $fatal(1, "FAIL admission status error=%0b stop=%0b",
                       encoder_error, capacity_stop);
            $display("PASS atomic admission and pre-payload ready stall");
        end
    endtask

    always @(posedge fast_clk) begin
        fast_cycle = fast_cycle + 1;
        ring_rd_valid <= ring_rd_en;
        if (ring_rd_en)
            ring_rd_data <= ring_mem[ring_rd_addr];

        if (!reset) begin
            if (ring_rd_en)
                ring_reads = ring_reads + 1;
            if (frame_valid && frame_ready) begin
                output_words[output_count] = frame_data;
                output_cycles[output_count] = fast_cycle;
                output_count = output_count + 1;
                fifo_writes = fifo_writes + 1;
            end
            if (u_dut.state == 5'd1 && previous_state == 5'd0)
                start_cycle = fast_cycle;
            previous_state = u_dut.state;
        end
    end

    pb_stats_replay_encoder_c4_20260720 u_dut (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(1'b0),
        .pretrigger_keep_fast(2'd0),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .slot_available_cap(),
        .next_block_permit_cap(),
        .producer_capacity_stop(),
        .producer_gray_cap(),
        .producer_level_cap(),
        .channel_enable_fast(4'hf),
        .source_synthetic_fast(1'b0),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .capacity_stop(capacity_stop),
        .error(encoder_error),
        .consumer_gray_fast(),
        .consumer_level_fast(),
        .frame_word_count(),
        .frame_count(),
        .release_count(release_count),
        .raw_channel_count(),
        .rle_channel_count()
    );

    initial begin
        run_case(MODE_RAW, "all_raw");
        run_case(MODE_RLE30, "all_rle30");
        run_case(MODE_RLE30_BACK, "rle30_back");
        run_case(MODE_RLE30_FRONT, "rle30_front");
        run_case(MODE_RLE63, "all_rle63");
        run_case(MODE_RLE63_BACK, "rle63_back");
        run_case(MODE_RLE63_FRONT, "rle63_front");
        run_case(MODE_RLE1, "all_rle1");
        run_mixed_case(MODE_RLE1, MODE_RLE30_FRONT, MODE_RAW,
                       MODE_RLE63_BACK, "mixed");
        verbose = 1'b0;
        for (sweep_layout = 0; sweep_layout < 4;
             sweep_layout = sweep_layout + 1) begin
            for (sweep_runs = 1; sweep_runs <= 63;
                 sweep_runs = sweep_runs + 1) begin
                build_dynamic_pattern(sweep_runs, sweep_layout);
                run_case(MODE_DYNAMIC, "dynamic");
            end
        end
        build_dynamic_pattern(64, 3);
        run_case(MODE_DYNAMIC, "raw64");
        build_dynamic_pattern(128, 3);
        run_case(MODE_DYNAMIC, "raw128");
        mix_mode[0] = MODE_RLE1;
        mix_mode[1] = MODE_RLE30_FRONT;
        mix_mode[2] = MODE_RLE63_BACK;
        mix_mode[3] = MODE_RAW;
        for (mix0 = 0; mix0 < 4; mix0 = mix0 + 1)
            for (mix1 = 0; mix1 < 4; mix1 = mix1 + 1)
                for (mix2 = 0; mix2 < 4; mix2 = mix2 + 1)
                    for (mix3 = 0; mix3 < 4; mix3 = mix3 + 1)
                        run_mixed_case(mix_mode[mix0], mix_mode[mix1],
                                       mix_mode[mix2], mix_mode[mix3],
                                       "mix_sweep");
        verbose = 1'b1;
        $display("PASS dynamic sweep runs=1..63 layouts=4 plus RAW64/128");
        $display("PASS mix sweep 4^4 combinations");
        run_admission_cases();
        $display("PASS tb_pb_c4_encoder_minibundle_pipe_20260720");
        $finish;
    end

    initial begin
        #10000000;
        $fatal(1, "FAIL C4 encoder budget timeout");
    end
endmodule

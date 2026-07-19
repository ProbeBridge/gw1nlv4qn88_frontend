`timescale 1ns / 1ps

module tb_pb_stats_replay_encoder_word_pipeline_20260712;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [3:0] group_input_done = 4'd0;
    reg [3:0] group_commit = 4'd0;
    reg [15:0] channel_enable = 16'h0001;
    reg [11:0] frame_free_words = 12'd2048;
    reg frame_ready = 1'b1;
    reg stall_enable = 1'b0;

    reg [35:0] original_ring_mem [0:511];
    reg [35:0] pipeline_ring_mem [0:511];

    wire [3:0] original_rd_en;
    wire [8:0] original_rd_addr;
    reg [35:0] original_rd_data = 36'd0;
    reg original_rd_valid = 1'b0;
    wire original_frame_valid;
    wire [31:0] original_frame_data;
    wire original_capacity_stop;
    wire original_error;
    wire [15:0] original_release_count;
    wire [15:0] original_raw_count;
    wire [15:0] original_rle_count;
    wire original_slot_available;
    wire original_next_permit;
    wire original_producer_stop;
    wire [2:0] original_producer_gray;
    wire [2:0] original_producer_level;
    wire [2:0] original_consumer_gray;
    wire [2:0] original_consumer_level;
    wire [31:0] original_word_count;
    wire [15:0] original_frame_count;

    wire [3:0] pipeline_rd_en;
    wire [8:0] pipeline_rd_addr;
    reg [35:0] pipeline_rd_data = 36'd0;
    reg pipeline_rd_valid = 1'b0;
    wire pipeline_frame_valid;
    wire [31:0] pipeline_frame_data;
    wire pipeline_capacity_stop;
    wire pipeline_error;
    wire [15:0] pipeline_release_count;
    wire [15:0] pipeline_raw_count;
    wire [15:0] pipeline_rle_count;
    wire pipeline_slot_available;
    wire pipeline_next_permit;
    wire pipeline_producer_stop;
    wire [2:0] pipeline_producer_gray;
    wire [2:0] pipeline_producer_level;
    wire [2:0] pipeline_consumer_gray;
    wire [2:0] pipeline_consumer_level;
    wire [31:0] pipeline_word_count;
    wire [15:0] pipeline_frame_count;

    reg [31:0] original_words [0:63];
    reg [31:0] pipeline_words [0:63];
    reg [31:0] golden_words [0:63];
    integer original_count = 0;
    integer pipeline_count = 0;
    integer current_case = 0;
    integer fast_cycle = 0;
    integer pipeline_raw_start = 0;
    integer pipeline_raw_span = 0;
    integer pipeline_rle_issue_count = 0;
    integer pipeline_rle_issue_first = 0;
    integer pipeline_rle_issue_last = 0;
    integer pipeline_frame_start = 0;
    integer pipeline_frame_span = 0;
    integer pipeline_full_bundle_swap_count = 0;
    reg [4:0] pipeline_state_prev = 5'd0;
    integer pipeline_state_cycles [0:31];
    integer state_index;
    integer tests_passed = 0;

    always #4 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    always @(negedge fast_clk) begin
        if (stall_enable)
            frame_ready <= ((fast_cycle % 5) != 1) &&
                           ((fast_cycle % 5) != 2);
        else
            frame_ready <= 1'b1;

        if (reset) begin
            pipeline_state_prev = u_pipeline.state;
        end else begin
            if ((u_pipeline.state == 5'd1) &&
                (pipeline_state_prev == 5'd0))
                pipeline_frame_start = fast_cycle;
            if ((u_pipeline.state == 5'd0) &&
                ((pipeline_state_prev == 5'd18) ||
                 (pipeline_state_prev == 5'd16)) &&
                (pipeline_frame_start != 0))
                pipeline_frame_span = fast_cycle - pipeline_frame_start;
            pipeline_state_prev = u_pipeline.state;
        end
    end

    always @(posedge fast_clk) begin
        fast_cycle = fast_cycle + 1;

        if (!reset && (current_case == 4))
            pipeline_state_cycles[u_pipeline.state] =
                pipeline_state_cycles[u_pipeline.state] + 1;

        original_rd_valid <= original_rd_en[0];
        if (original_rd_en[0])
            original_rd_data <= original_ring_mem[original_rd_addr];

        pipeline_rd_valid <= pipeline_rd_en[0];
        if (pipeline_rd_en[0])
            pipeline_rd_data <= pipeline_ring_mem[pipeline_rd_addr];

        if (!reset && (current_case == 115) &&
            (u_pipeline.state == 5'd13) && pipeline_rd_en[0]) begin
            if (pipeline_rle_issue_count == 0)
                pipeline_rle_issue_first = fast_cycle;
            pipeline_rle_issue_last = fast_cycle;
            pipeline_rle_issue_count = pipeline_rle_issue_count + 1;
        end

        if (!reset && (current_case == 216) &&
            (u_pipeline.bundle_count_q == 3'd4) &&
            u_pipeline.rle_bundle_enqueue &&
            u_pipeline.rle_bundle_dequeue)
            pipeline_full_bundle_swap_count =
                pipeline_full_bundle_swap_count + 1;

        if (!reset && original_frame_valid && frame_ready) begin
            if (original_count >= 64)
                $fatal(1, "FAIL original output overflow");
            original_words[original_count] = original_frame_data;
            original_count = original_count + 1;
        end

        if (!reset && pipeline_frame_valid && frame_ready) begin
            if (pipeline_count >= 64)
                $fatal(1, "FAIL pipeline output overflow");
            pipeline_words[pipeline_count] = pipeline_frame_data;
            if (current_case == 16 && pipeline_count == 3)
                pipeline_raw_start = fast_cycle;
            if (current_case == 16 && pipeline_count == 34)
                pipeline_raw_span = fast_cycle - pipeline_raw_start + 1;
            pipeline_count = pipeline_count + 1;
        end
    end

    pb_stats_replay_encoder_20260712 u_original (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .active_group_mask_cap(4'b0001),
        .group_input_block_done(group_input_done),
        .group_block_commit(group_commit),
        .slot_available_cap(original_slot_available),
        .next_block_permit_cap(original_next_permit),
        .producer_capacity_stop(original_producer_stop),
        .producer_gray_cap(original_producer_gray),
        .producer_level_cap(original_producer_level),
        .channel_enable_fast(channel_enable),
        .source_synthetic_fast(1'b1),
        .ring_rd_data({108'd0, original_rd_data}),
        .ring_rd_valid({3'b000, original_rd_valid}),
        .ring_rd_en(original_rd_en),
        .ring_rd_addr(original_rd_addr),
        .frame_free_words(frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(original_frame_valid),
        .frame_data(original_frame_data),
        .capacity_stop(original_capacity_stop),
        .error(original_error),
        .consumer_gray_fast(original_consumer_gray),
        .consumer_level_fast(original_consumer_level),
        .frame_word_count(original_word_count),
        .frame_count(original_frame_count),
        .release_count(original_release_count),
        .raw_channel_count(original_raw_count),
        .rle_channel_count(original_rle_count)
    );

    pb_stats_replay_encoder_word_pipeline_20260712 u_pipeline (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(1'b0),
        .pretrigger_keep_fast(2'd0),
        .active_group_mask_cap(4'b0001),
        .group_input_block_done(group_input_done),
        .group_block_commit(group_commit),
        .slot_available_cap(pipeline_slot_available),
        .next_block_permit_cap(pipeline_next_permit),
        .producer_capacity_stop(pipeline_producer_stop),
        .producer_gray_cap(pipeline_producer_gray),
        .producer_level_cap(pipeline_producer_level),
        .channel_enable_fast(channel_enable),
        .source_synthetic_fast(1'b1),
        .ring_rd_data({108'd0, pipeline_rd_data}),
        .ring_rd_valid({3'b000, pipeline_rd_valid}),
        .ring_rd_en(pipeline_rd_en),
        .ring_rd_addr(pipeline_rd_addr),
        .frame_free_words(frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(pipeline_frame_valid),
        .frame_data(pipeline_frame_data),
        .capacity_stop(pipeline_capacity_stop),
        .error(pipeline_error),
        .consumer_gray_fast(pipeline_consumer_gray),
        .consumer_level_fast(pipeline_consumer_level),
        .frame_word_count(pipeline_word_count),
        .frame_count(pipeline_frame_count),
        .release_count(pipeline_release_count),
        .raw_channel_count(pipeline_raw_count),
        .rle_channel_count(pipeline_rle_count)
    );

    function [7:0] boundary_byte;
        input integer run_count;
        input integer byte_index;
        integer run_index;
        begin
            if (run_count == 15) begin
                if (byte_index == 0)
                    run_index = 0;
                else if (byte_index <= 108)
                    run_index = 1 + ((byte_index - 1) / 12);
                else if (byte_index <= 123)
                    run_index = 10;
                else
                    // Four distinct final bytes close the prior run and
                    // force the final response's maximum five-token bundle.
                    run_index = 11 + (byte_index - 124);
            end else begin
                if (byte_index == 0)
                    run_index = 0;
                else if (byte_index == 127)
                    run_index = 15;
                else
                    run_index = 1 + ((byte_index - 1) / 9);
            end
            boundary_byte = 8'h40 + run_index[7:0];
        end
    endfunction

    function [7:0] case_byte;
        input integer kind;
        input integer channel_index;
        input integer byte_index;
        begin
            case (kind)
                1: case_byte = 8'h5a;
                15: case_byte = boundary_byte(15, byte_index);
                115: case_byte = (byte_index < 14) ?
                    (8'h60 + byte_index[7:0]) : 8'h6e;
                16: case_byte = boundary_byte(16, byte_index);
                30, 63, 64: case_byte =
                    8'h20 + ((byte_index * kind) / 128);
                216: begin
                    if (byte_index < 6)
                        case_byte = 8'h20 + byte_index[7:0];
                    else if (byte_index < 8)
                        case_byte = 8'h25;
                    else if (byte_index < 24)
                        case_byte = 8'h26 + ((byte_index - 8) / 4);
                    else
                        case_byte = 8'h29;
                end
                default: begin
                    case (channel_index)
                        0: case_byte = 8'haa;
                        1: case_byte = 8'hcc;
                        2: case_byte = 8'hf0;
                        default: case_byte = byte_index[0] ? 8'hff : 8'h00;
                    endcase
                end
            endcase
        end
    endfunction

    function [3:0] case_meta;
        input integer kind;
        input integer channel_index;
        begin
            case (kind)
                1: case_meta = (channel_index == 0) ? 4'd0 : 4'hf;
                15: case_meta = (channel_index == 0) ? 4'd14 : 4'hf;
                115: case_meta = (channel_index == 0) ? 4'd14 : 4'hf;
                16: case_meta = 4'hf;
                17: case_meta = (channel_index == 1) ? 4'd0 : 4'hf;
                30, 63, 64: case_meta = 4'hf;
                216: case_meta = (channel_index == 0) ? 4'd9 : 4'hf;
                default: case_meta = (channel_index < 3) ? 4'd0 : 4'hf;
            endcase
        end
    endfunction

    function [5:0] case_meta6;
        input integer kind;
        input integer channel_index;
        begin
            case (kind)
                1: case_meta6 = (channel_index == 0) ? 6'd0 : 6'h3f;
                15: case_meta6 = (channel_index == 0) ? 6'd14 : 6'h3f;
                115: case_meta6 = (channel_index == 0) ? 6'd14 : 6'h3f;
                16: case_meta6 = 6'h3f;
                17: case_meta6 = (channel_index == 1) ? 6'd0 : 6'h3f;
                30: case_meta6 = (channel_index == 0) ? 6'd29 : 6'h3f;
                63: case_meta6 = (channel_index == 0) ? 6'd62 : 6'h3f;
                64: case_meta6 = 6'h3f;
                216: case_meta6 = (channel_index == 0) ? 6'd9 : 6'h3f;
                default: case_meta6 =
                    (channel_index < 3) ? 6'd0 : 6'h3f;
            endcase
        end
    endfunction

    function [3:0] pipeline_sideband;
        input integer kind;
        input integer channel_index;
        input integer word_index;
        reg [5:0] meta_value;
        integer last_delta;
        integer base_value;
        begin
            meta_value = case_meta6(kind, channel_index);
            last_delta =
                (case_byte(kind, channel_index, 123) !=
                 case_byte(kind, channel_index, 124)) +
                (case_byte(kind, channel_index, 124) !=
                 case_byte(kind, channel_index, 125)) +
                (case_byte(kind, channel_index, 125) !=
                 case_byte(kind, channel_index, 126)) +
                (case_byte(kind, channel_index, 126) !=
                 case_byte(kind, channel_index, 127));
            base_value = meta_value - last_delta;
            if (word_index == 30) begin
                pipeline_sideband = (meta_value == 6'h3f) ?
                    4'd0 : base_value[3:0];
            end else if (word_index == 31) begin
                pipeline_sideband = (meta_value == 6'h3f) ?
                    4'b0100 : {2'b00, meta_value[5:4]};
            end else begin
                pipeline_sideband = 4'd0;
            end
        end
    endfunction

    task fill_ring_case;
        input integer kind;
        integer addr;
        integer ch;
        integer w;
        reg [31:0] data_word;
        begin
            for (addr = 0; addr < 512; addr = addr + 1)
                begin
                    original_ring_mem[addr] = 36'd0;
                    pipeline_ring_mem[addr] = 36'd0;
                end
            for (ch = 0; ch < 4; ch = ch + 1) begin
                for (w = 0; w < 32; w = w + 1) begin
                    data_word = {
                        case_byte(kind, ch, w * 4 + 3),
                        case_byte(kind, ch, w * 4 + 2),
                        case_byte(kind, ch, w * 4 + 1),
                        case_byte(kind, ch, w * 4 + 0)
                    };
                    original_ring_mem[ch * 32 + w] = {
                        (w == 31) ? case_meta(kind, ch) : 4'd0,
                        data_word
                    };
                    pipeline_ring_mem[ch * 32 + w] = {
                        pipeline_sideband(kind, ch, w), data_word};
                end
            end
        end
    endtask

    task apply_reset;
        begin
            capture_enable = 1'b0;
            group_input_done = 4'd0;
            group_commit = 4'd0;
            reset = 1'b1;
            repeat (6) @(posedge fast_clk);
            original_count = 0;
            pipeline_count = 0;
            pipeline_raw_start = 0;
            pipeline_raw_span = 0;
            pipeline_rle_issue_count = 0;
            pipeline_rle_issue_first = 0;
            pipeline_rle_issue_last = 0;
            pipeline_frame_start = 0;
            pipeline_frame_span = 0;
            pipeline_full_bundle_swap_count = 0;
            pipeline_state_prev = 5'd0;
            for (state_index = 0; state_index < 32;
                 state_index = state_index + 1)
                pipeline_state_cycles[state_index] = 0;
            original_rd_valid = 1'b0;
            pipeline_rd_valid = 1'b0;
            reset = 1'b0;
            repeat (4) @(posedge fast_clk);
        end
    endtask

    task run_full_bundle_swap_case;
        begin
            current_case = 216;
            channel_enable = 16'h0001;
            frame_free_words = 12'd2048;
            stall_enable = 1'b0;
            apply_reset();
            fill_ring_case(216);
            publish_slot_zero();
            wait_for_both_frames(8);
            capture_enable = 1'b0;
            compare_frames(8, 4'h1, 10'd20);
            if (pipeline_full_bundle_swap_count == 0)
                $fatal(1, "FAIL fixed-tail FIFO did not exercise full simultaneous dequeue/enqueue");
            $display("PASS fixed-tail FIFO full dequeue+enqueue swaps=%0d",
                     pipeline_full_bundle_swap_count);
        end
    endtask

    task publish_slot_zero;
        begin
            @(negedge cap_clk);
            capture_enable = 1'b1;
            group_input_done = 4'b0001;
            @(negedge cap_clk);
            group_input_done = 4'd0;
            group_commit = 4'b0001;
            @(negedge cap_clk);
            group_commit = 4'd0;
        end
    endtask

    task wait_for_both_frames;
        input integer expected_words;
        integer i;
        begin : wait_both_block
            for (i = 0; i < 20000; i = i + 1) begin
                @(posedge fast_clk);
                if (original_release_count == 16'd1 &&
                    pipeline_release_count == 16'd1) begin
                    repeat (4) @(posedge fast_clk);
                    if (original_count != expected_words ||
                        pipeline_count != expected_words) begin
                        $fatal(1, "FAIL case=%0d count original=%0d pipeline=%0d expected=%0d",
                               current_case, original_count, pipeline_count,
                               expected_words);
                    end
                    disable wait_both_block;
                end
            end
            $fatal(1, "FAIL case=%0d timeout original_state=%0d pipeline_state=%0d counts=%0d/%0d errors=%0b/%0b",
                   current_case, u_original.state, u_pipeline.state,
                   original_count, pipeline_count, original_error,
                   pipeline_error);
        end
    endtask

    task compare_frames;
        input integer expected_words;
        input [3:0] expected_rle;
        input [9:0] expected_payload;
        integer i;
        begin
            if (original_error || pipeline_error || original_capacity_stop ||
                pipeline_capacity_stop || original_producer_stop ||
                pipeline_producer_stop) begin
                $fatal(1, "FAIL case=%0d status orig_err=%0b pipeline_err=%0b orig_stop=%0b pipeline_stop=%0b",
                       current_case, original_error, pipeline_error,
                       original_capacity_stop | original_producer_stop,
                       pipeline_capacity_stop | pipeline_producer_stop);
            end
            for (i = 0; i < expected_words; i = i + 1) begin
                if (pipeline_words[i] !== original_words[i]) begin
                    $fatal(1, "FAIL case=%0d word=%0d original=%08x pipeline=%08x",
                           current_case, i, original_words[i],
                           pipeline_words[i]);
                end
            end
            if (pipeline_words[1][23:20] != expected_rle ||
                pipeline_words[1][17:10] != expected_words ||
                pipeline_words[1][9:0] != expected_payload) begin
                $fatal(1, "FAIL case=%0d E3=%08x expected words=%0d rle=%x payload=%0d",
                       current_case, pipeline_words[1], expected_words,
                       expected_rle, expected_payload);
            end
            tests_passed = tests_passed + 1;
            $display("PASS pipeline matches original case=%0d words=%0d rle=%x payload=%0d",
                     current_case, expected_words, expected_rle,
                     expected_payload);
        end
    endtask

    task run_compare_case;
        input integer kind;
        input [15:0] enabled;
        input integer expected_words;
        input [3:0] expected_rle;
        input [9:0] expected_payload;
        begin
            current_case = kind;
            channel_enable = enabled;
            frame_free_words = 12'd2048;
            stall_enable = 1'b0;
            apply_reset();
            fill_ring_case(kind);
            publish_slot_zero();
            wait_for_both_frames(expected_words);
            capture_enable = 1'b0;
            compare_frames(expected_words, expected_rle, expected_payload);
        end
    endtask

    task build_pipeline_golden;
        input integer kind;
        input integer expected_words;
        input [3:0] expected_rle;
        input [9:0] expected_payload;
        integer i;
        integer byte_index;
        integer run_length;
        integer out_index;
        integer low_valid;
        reg [7:0] previous_byte;
        reg [7:0] current_byte;
        reg [7:0] length_minus1;
        reg [15:0] token_value;
        reg [31:0] word_value;
        begin
            for (i = 0; i < 64; i = i + 1)
                golden_words[i] = 32'd0;
            golden_words[0] = {
                8'hf7, 1'b0, 1'b1, 2'd0, 4'h1, 16'd0};
            golden_words[1] = {
                8'he3, expected_rle, 2'd0,
                expected_words[7:0], expected_payload};
            golden_words[2] = {24'd0, expected_payload[7:0]};
            out_index = 3;

            if (expected_rle[0]) begin
                previous_byte = case_byte(kind, 0, 0);
                run_length = 1;
                low_valid = 0;
                word_value = 32'd0;
                for (byte_index = 1; byte_index < 128;
                     byte_index = byte_index + 1) begin
                    current_byte = case_byte(kind, 0, byte_index);
                    if (current_byte == previous_byte) begin
                        run_length = run_length + 1;
                    end else begin
                        length_minus1 = run_length - 1;
                        token_value = {previous_byte, length_minus1};
                        if (!low_valid) begin
                            word_value = {16'd0, token_value};
                            low_valid = 1;
                        end else begin
                            word_value[31:16] = token_value;
                            golden_words[out_index] = word_value;
                            out_index = out_index + 1;
                            low_valid = 0;
                        end
                        previous_byte = current_byte;
                        run_length = 1;
                    end
                end
                length_minus1 = run_length - 1;
                token_value = {previous_byte, length_minus1};
                if (!low_valid) begin
                    word_value = {16'd0, token_value};
                    low_valid = 1;
                end else begin
                    word_value[31:16] = token_value;
                    golden_words[out_index] = word_value;
                    out_index = out_index + 1;
                    low_valid = 0;
                end
                if (low_valid) begin
                    golden_words[out_index] = word_value;
                    out_index = out_index + 1;
                end
            end else begin
                for (i = 0; i < 32; i = i + 1) begin
                    golden_words[out_index] =
                        pipeline_ring_mem[i][31:0];
                    out_index = out_index + 1;
                end
            end

            if (out_index != expected_words)
                $fatal(1, "FAIL golden builder case=%0d words=%0d expected=%0d",
                       kind, out_index, expected_words);
        end
    endtask

    task run_pipeline_boundary_case;
        input integer kind;
        input integer expected_words;
        input [3:0] expected_rle;
        input [9:0] expected_payload;
        integer i;
        integer wait_cycle;
        begin : pipeline_boundary_block
            current_case = kind;
            channel_enable = 16'h0001;
            frame_free_words = 12'd2048;
            stall_enable = 1'b0;
            apply_reset();
            fill_ring_case(kind);
            publish_slot_zero();
            for (wait_cycle = 0; wait_cycle < 20000;
                 wait_cycle = wait_cycle + 1) begin
                @(posedge fast_clk);
                if (pipeline_release_count == 16'd1) begin
                    repeat (4) @(posedge fast_clk);
                    capture_enable = 1'b0;
                    if (pipeline_count != expected_words ||
                        pipeline_error || pipeline_capacity_stop ||
                        pipeline_producer_stop)
                        $fatal(1, "FAIL dual-sideband case=%0d words=%0d expected=%0d error=%0b stop=%0b",
                               kind, pipeline_count, expected_words,
                               pipeline_error,
                               pipeline_capacity_stop |
                               pipeline_producer_stop);
                    build_pipeline_golden(kind, expected_words,
                                          expected_rle,
                                          expected_payload);
                    for (i = 0; i < expected_words; i = i + 1) begin
                        if (pipeline_words[i] !== golden_words[i])
                            $fatal(1, "FAIL dual-sideband case=%0d word=%0d expected=%08x got=%08x",
                                   kind, i, golden_words[i],
                                   pipeline_words[i]);
                    end
                    tests_passed = tests_passed + 1;
                    $display("PASS dual-sideband runs=%0d words=%0d rle=%x payload=%0d",
                             kind, expected_words, expected_rle,
                             expected_payload);
                    disable pipeline_boundary_block;
                end
            end
            $fatal(1, "FAIL dual-sideband case=%0d timeout state=%0d",
                   kind, u_pipeline.state);
        end
    endtask

    task run_atomic_space_reject;
        integer i;
        begin : atomic_space_block
            current_case = 116;
            channel_enable = 16'h0001;
            frame_free_words = 12'd34;
            stall_enable = 1'b0;
            apply_reset();
            fill_ring_case(16);
            publish_slot_zero();
            for (i = 0; i < 3000; i = i + 1) begin
                @(posedge fast_clk);
                if (pipeline_capacity_stop) begin
                    if (pipeline_count != 0 || pipeline_frame_valid ||
                        pipeline_error) begin
                        $fatal(1, "FAIL pipeline atomic reject words=%0d valid=%0b error=%0b",
                               pipeline_count, pipeline_frame_valid,
                               pipeline_error);
                    end
                    capture_enable = 1'b0;
                    tests_passed = tests_passed + 1;
                    $display("PASS pipeline atomic free-space reject required=35 free=34 output_words=0");
                    disable atomic_space_block;
                end
            end
            $fatal(1, "FAIL pipeline atomic reject timeout state=%0d",
                   u_pipeline.state);
        end
    endtask

    task run_rle_stall_case;
        begin
            current_case = 215;
            channel_enable = 16'h0001;
            frame_free_words = 12'd2048;
            stall_enable = 1'b1;
            apply_reset();
            fill_ring_case(15);
            publish_slot_zero();
            wait_for_both_frames(11);
            stall_enable = 1'b0;
            frame_ready = 1'b1;
            capture_enable = 1'b0;
            compare_frames(11, 4'h1, 10'd30);
            $display("PASS word-pipeline RLE frame_ready stalls preserve all bytes/tokens");
        end
    endtask

    initial begin
        #2000000;
        $fatal(1, "FAIL pipeline comparison simulation timeout");
    end

    initial begin
        run_compare_case(1, 16'h0001, 4, 4'h1, 10'd2);
        run_compare_case(15, 16'h0001, 11, 4'h1, 10'd30);
        run_compare_case(115, 16'h0001, 11, 4'h1, 10'd30);
        if (pipeline_rle_issue_count != 32 ||
            ((pipeline_rle_issue_last - pipeline_rle_issue_first + 1) > 48)) begin
            $fatal(1, "FAIL pipeline boundary-burst request count=%0d span=%0d",
                   pipeline_rle_issue_count,
                   pipeline_rle_issue_last - pipeline_rle_issue_first + 1);
        end
        $display("PASS pipeline boundary-burst RLE requests=32 span=%0d cycles frame_span=%0d",
                 pipeline_rle_issue_last - pipeline_rle_issue_first + 1,
                 pipeline_frame_span);
        run_compare_case(16, 16'h0001, 35, 4'h0, 10'd128);
        if (pipeline_raw_span != 32) begin
            $fatal(1, "FAIL pipeline RAW burst span=%0d expected=32",
                   pipeline_raw_span);
        end
        $display("PASS pipeline RAW burst words=32 cycles=32 equivalent=2666.66Mbps@83.333MHz");
        run_compare_case(17, 16'h0003, 36, 4'h2, 10'd130);
        run_compare_case(4, 16'h000f, 38, 4'h7, 10'd134);
        if ((pipeline_frame_span <= 0) || (pipeline_frame_span > 170)) begin
            $fatal(1, "FAIL pipeline mixed-4ch frame span=%0d exceeds 2Gbps@83.333MHz limit=170 cycles",
                   pipeline_frame_span);
        end
        $display("PASS pipeline mixed-4ch frame span=%0d cycles source-equivalent=%0dMbps@83.333MHz",
                  pipeline_frame_span, 341333 / pipeline_frame_span);
        $display("INFO mixed state cycles group=%0d meta_req=%0d meta_wait=%0d calc=%0d space=%0d hdr=%0d/%0d/%0d select=%0d raw_init/run=%0d/%0d rle_init/run/drain=%0d/%0d/%0d done/frame/group/slot=%0d/%0d/%0d/%0d",
                 pipeline_state_cycles[1], pipeline_state_cycles[2],
                 pipeline_state_cycles[3], pipeline_state_cycles[4],
                 pipeline_state_cycles[5], pipeline_state_cycles[6],
                 pipeline_state_cycles[7], pipeline_state_cycles[8],
                 pipeline_state_cycles[9], pipeline_state_cycles[10],
                 pipeline_state_cycles[11], pipeline_state_cycles[12],
                 pipeline_state_cycles[13], pipeline_state_cycles[14],
                  pipeline_state_cycles[15], pipeline_state_cycles[16],
                  pipeline_state_cycles[17], pipeline_state_cycles[18]);
        run_pipeline_boundary_case(30, 18, 4'h1, 10'd60);
        run_pipeline_boundary_case(63, 35, 4'h1, 10'd126);
        run_pipeline_boundary_case(64, 35, 4'h0, 10'd128);
        run_full_bundle_swap_case();
        run_atomic_space_reject();
        run_rle_stall_case();

        if (tests_passed != 12)
            $fatal(1, "FAIL expected 12 word-pipeline tests got=%0d", tests_passed);
        $display("PASS tb_pb_stats_replay_encoder_word_pipeline_20260712 tests=%0d",
                 tests_passed);
        $finish;
    end
endmodule

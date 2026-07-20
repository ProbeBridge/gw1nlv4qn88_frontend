`timescale 1ns / 1ps

module tb_pb_c4_encoder_minibundle_pipe_slots_20260720;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg input_block_done = 1'b0;
    reg block_commit = 1'b0;
    reg [2:0] next_capture_slot = 3'd0;
    reg block_triggered = 1'b0;
    wire [7:0] slot_trigger_fast;
    reg [11:0] frame_free_words = 12'd2048;
    reg frame_ready = 1'b1;

    wire ring_rd_en;
    wire [9:0] ring_rd_addr;
    reg [35:0] ring_rd_data = 36'd0;
    reg ring_rd_valid = 1'b0;
    reg [35:0] mem0 [0:1023];

    wire frame_valid;
    wire [31:0] frame_data;
    wire capacity_stop;
    wire error;
    wire producer_stop;
    wire [15:0] release_count;
    wire [15:0] frame_count;
    reg [31:0] output_words [0:1399];
    integer output_count = 0;
    integer header_count;
    integer triggered_headers;
    integer plain_headers;
    integer seen_group0;
    integer expected_block_id;
    integer i;
    reg seen_addr_bank0 = 1'b0;
    reg seen_addr_bank1 = 1'b0;

    always #5 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    pb_trigger_slot_tags_8_20260720 u_trigger_tags (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(1'b0),
        .input_block_done(input_block_done),
        .next_capture_slot(next_capture_slot),
        .block_triggered(block_triggered),
        .slot_trigger_fast(slot_trigger_fast)
    );

    always @(posedge fast_clk) begin
        if (reset) begin
            seen_addr_bank0 <= 1'b0;
            seen_addr_bank1 <= 1'b0;
        end else if (ring_rd_en) begin
            if (ring_rd_addr[9])
                seen_addr_bank1 <= 1'b1;
            else
                seen_addr_bank0 <= 1'b1;
        end
        ring_rd_valid <= ring_rd_en;
        if (ring_rd_en)
            ring_rd_data <= mem0[ring_rd_addr];
        if (!reset && frame_valid && frame_ready) begin
            output_words[output_count] = frame_data;
            output_count = output_count + 1;
        end
    end

    pb_stats_replay_encoder_c4_20260720 #(
        .TRIGGER_TAG_ENABLE(1)
    ) u_encoder (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(slot_trigger_fast[release_count[2:0]]),
        .pretrigger_keep_fast(2'd0),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .slot_available_cap(),
        .next_block_permit_cap(),
        .producer_capacity_stop(producer_stop),
        .producer_gray_cap(),
        .producer_level_cap(),
        .channel_enable_fast(4'hf),
        .source_synthetic_fast(1'b1),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .capacity_stop(capacity_stop),
        .error(error),
        .consumer_gray_fast(),
        .consumer_level_fast(),
        .frame_word_count(),
        .frame_count(frame_count),
        .release_count(release_count),
        .raw_channel_count(),
        .rle_channel_count()
    );

    task publish_block;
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

    task wait_release;
        input [15:0] expected;
        integer timeout;
        begin : wait_release_block
            for (timeout = 0; timeout < 10000; timeout = timeout + 1) begin
                @(posedge fast_clk);
                if (release_count == expected) begin
                    repeat (3) @(posedge fast_clk);
                    disable wait_release_block;
                end
            end
            $fatal(1, "FAIL timeout expected release=%0d state=%0d",
                   expected, u_encoder.state);
        end
    endtask

    task publish_tagged_block;
        input integer block_id;
        input expected_tag;
        integer slot_index;
        begin
            slot_index = block_id & 7;
            next_capture_slot = (slot_index + 1) & 7;
            block_triggered = expected_tag;
            publish_block();
            block_triggered = 1'b0;
        end
    endtask

    initial begin
        for (i = 0; i < 1024; i = i + 1) begin
            mem0[i] = {4'd0, 32'h11111111};
            // Sideband bit 2 on each channel's word31 is the saturated RAW
            // marker. This makes every four-channel group the 524-byte
            // worst-case record while preserving the trigger-tag checks.
            if ((i % 32) == 31)
                mem0[i][35:32] = 4'b0100;
        end

        repeat (6) @(posedge fast_clk);
        reset = 1'b0;
        repeat (4) @(posedge fast_clk);

        // Queue seven producer-owned slots before the first release, then
        // publish slots 7 and 0 while the consumer is active. This exercises
        // CDC settling, concurrent ownership movement, both physical banks,
        // the completed-slot 0->7 underflow and slot-0 reuse after wrap.
        for (i = 0; i < 7; i = i + 1)
            publish_tagged_block(i, (i == 0) || (i == 4));
        wait_release(3);
        publish_tagged_block(7, 1'b1);
        publish_tagged_block(8, 1'b0);
        wait_release(9);

        if (error || capacity_stop || producer_stop)
            $fatal(1, "FAIL encoder status error=%b stop=%b/%b",
                   error, capacity_stop, producer_stop);
        if (frame_count != 16'd9 || release_count != 16'd9)
            $fatal(1, "FAIL frame/release count=%0d/%0d expected=9/9",
                   frame_count, release_count);
        if (output_count != 1179)
            $fatal(1, "FAIL output_count=%0d expected=1179", output_count);
        if (!seen_addr_bank0 || !seen_addr_bank1)
            $fatal(1, "FAIL physical ring-bank coverage low=%b high=%b",
                   seen_addr_bank0, seen_addr_bank1);

        header_count = 0;
        triggered_headers = 0;
        plain_headers = 0;
        seen_group0 = 0;
        for (i = 0; i < output_count; i = i + 1) begin
            if (output_words[i][31:24] == 8'hf7) begin
                header_count = header_count + 1;
                expected_block_id = output_words[i][15:0];
                if (i + 1 >= output_count ||
                    output_words[i + 1][31:24] != 8'he3)
                    $fatal(1, "FAIL block%0d missing W1", expected_block_id);
                if (output_words[i + 1][19:18] !=
                    output_words[i][1:0])
                    $fatal(1, "FAIL block%0d W1 slot=%0d expected=%0d",
                           expected_block_id, output_words[i + 1][19:18],
                           output_words[i][1:0]);
                if (expected_block_id == 0 || expected_block_id == 4 ||
                    expected_block_id == 7) begin
                    if (!output_words[i][23])
                        $fatal(1, "FAIL block%0d missing trigger tag",
                               expected_block_id);
                    triggered_headers = triggered_headers + 1;
                    if (output_words[i][21:20] == 2'd0)
                        seen_group0 = 1;
                    if (output_words[i][21:20] != 2'd0)
                        $fatal(1, "FAIL inactive group emitted=%0d",
                               output_words[i][21:20]);
                end else begin
                    if (output_words[i][23])
                        $fatal(1, "FAIL block%0d stale trigger tag",
                               expected_block_id);
                    plain_headers = plain_headers + 1;
                end
            end
        end
        if (header_count != 9 || triggered_headers != 3 ||
            plain_headers != 6 || !seen_group0)
            $fatal(1, "FAIL headers=%0d triggered=%0d plain=%0d group0=%0d",
                   header_count, triggered_headers, plain_headers,
                   seen_group0);

        $display("PASS tb_pb_c4_encoder_minibundle_pipe_slots_20260720 headers=%0d words=%0d",
                 header_count, output_count);
        $finish;
    end
endmodule

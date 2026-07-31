`timescale 1ns / 1ps

// System-level flow test:
// 8-channel CM samples -> raw ring -> encoder -> async frame FIFO ->
// 32-to-16 adapter -> CSI-2 packetizer.
module tb_pb_lv9_full_pipeline_csi_8ch_20260731;
    localparam integer NUM_CHANNELS = 8;
    localparam integer BLOCKS = 15;
    localparam integer SAMPLES_PER_BLOCK = 128;
    localparam integer TOTAL_SAMPLES = BLOCKS * SAMPLES_PER_BLOCK;
    localparam integer LINES_PER_FRAME = 8;
    localparam integer LINE_WORDS32 = 480;
    localparam integer CSI_WORDS32 =
        LINES_PER_FRAME * LINE_WORDS32;

    reg cap_clk = 1'b0;
    reg enc_clk = 1'b0;
    reg byteclk = 1'b0;
    always #25 cap_clk = ~cap_clk;
    initial begin
        #2;
        forever #8 enc_clk = ~enc_clk;
    end
    initial begin
        #1;
        forever #4 byteclk = ~byteclk;
    end

    reg cap_reset = 1'b1;
    reg enc_reset = 1'b1;
    reg frame_reset = 1'b1;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg [NUM_CHANNELS*8-1:0] channel_major = 64'd0;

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

    wire fifo_rd_en;
    wire fifo_rd_valid;
    wire [31:0] fifo_rd_data;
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
        .NUM_CHANNELS(NUM_CHANNELS),
        .PREQUALIFIED_INGRESS(1),
        .STATIC_TRIGGER_CONFIG(1)
    ) u_capture_encoder_fifo (
        .cap_clk(cap_clk),
        .enc_clk(enc_clk),
        .frame_clk(byteclk),
        .cap_reset(cap_reset),
        .enc_reset(enc_reset),
        .frame_reset(frame_reset),
        .cap_clear(1'b0),
        .enc_clear(1'b0),
        .frame_clear(1'b0),
        .capture_enable(capture_enable),
        .source_valid(source_valid),
        .source_select(1'b0),
        .channel_enable(8'hff),
        .channel_major(channel_major),
        .trigger_mode(3'd0),
        .trigger_mask(16'd0),
        .trigger_value(16'd0),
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
        .frame_read_ready(fifo_rd_en),
        .frame_read_valid(fifo_rd_valid),
        .frame_read_data(fifo_rd_data),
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

    wire payload_line_start;
    wire payload_ready;
    wire [15:0] payload_word;
    wire payload_valid;
    wire adapter_line_waiting;
    wire adapter_line_active;
    wire adapter_line_done;
    wire adapter_underflow;
    wire adapter_protocol_error;
    wire [9:0] payload_beats_sent;
    wire [8:0] fifo_words_requested;

    pb_lv9_frame_fifo_to_csi16_20260731 #(
        .LINE_BYTES(1920)
    ) u_fifo_adapter (
        .byteclk(byteclk),
        .reset(frame_reset),
        .clear(1'b0),
        .payload_line_start(payload_line_start),
        .payload_ready(payload_ready),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .fifo_rd_level(frame_fifo_read_level),
        .fifo_rd_empty(frame_fifo_empty),
        .fifo_rd_en(fifo_rd_en),
        .fifo_rd_data(fifo_rd_data),
        .fifo_rd_valid(fifo_rd_valid),
        .line_waiting(adapter_line_waiting),
        .line_active(adapter_line_active),
        .line_done(adapter_line_done),
        .underflow_seen(adapter_underflow),
        .protocol_error_seen(adapter_protocol_error),
        .payload_beats_sent(payload_beats_sent),
        .fifo_words_requested(fifo_words_requested)
    );

    wire packet_busy;
    wire packet_frame_done;
    wire packet_start;
    wire packet_underflow;
    wire [15:0] packet_frame_number;
    wire [9:0] packet_line_number;
    wire [4:0] packet_state;
    wire packet_hs_clk_en;
    wire packet_hs_data_en;
    wire [7:0] packet_hs_clk_data;
    wire [7:0] packet_hs_data0;
    wire [7:0] packet_hs_data1;
    wire [1:0] packet_lp_clk;
    wire [1:0] packet_lp_data;

    pb_lv9_csi_stream_start_ctrl_20260731 u_start_ctrl (
        .byteclk(byteclk),
        .reset_n(!frame_reset),
        .core_busy(packet_busy),
        .core_frame_done(packet_frame_done),
        .fifo_rd_level(frame_fifo_read_level),
        .core_start(packet_start)
    );

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(1920),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(2),
        .HS_PREP_CYCLES(2),
        .HS_ZERO_CYCLES(3),
        .CLK_PREP_CYCLES(2),
        .CLK_ZERO_CYCLES(3),
        .HS_TRAIL_CYCLES(2),
        .HS_EXIT_CYCLES(2)
    ) u_packetizer (
        .byteclk(byteclk),
        .reset_n(!frame_reset),
        .start(packet_start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(payload_ready),
        .payload_line_start(payload_line_start),
        .payload_underflow(packet_underflow),
        .busy(packet_busy),
        .frame_done(packet_frame_done),
        .frame_number(packet_frame_number),
        .line_number(packet_line_number),
        .state_dbg(packet_state),
        .hs_clk_en(packet_hs_clk_en),
        .hs_data_en(packet_hs_data_en),
        .hs_clk_data(packet_hs_clk_data),
        .hs_data0(packet_hs_data0),
        .hs_data1(packet_hs_data1),
        .lp_clk_out(packet_lp_clk),
        .lp_data_out(packet_lp_data)
    );

    function [7:0] sample_byte;
        input integer sample_index;
        input integer channel_index;
        begin
            // Every adjacent byte differs, forcing RAW for every channel.
            sample_byte =
                sample_index[7:0] ^
                (channel_index * 8'h25) ^
                (sample_index >> 8);
        end
    endfunction

    integer accepted_samples = 0;
    integer committed_blocks = 0;
    integer released_blocks = 0;
    integer expected_write_count = 0;
    integer consumed_word_count = 0;
    integer payload_transfer_count = 0;
    integer line_start_count = 0;
    integer line_done_count = 0;
    integer frame_done_count = 0;
    integer channel_index;
    integer failures = 0;
    reg payload_high_half = 1'b0;
    reg [31:0] expected_words [0:4095];

    task fail;
        input [8*200-1:0] message;
        begin
            failures = failures + 1;
            $display("FAIL full_pipeline_csi t=%0t %0s", $time, message);
        end
    endtask

    always @(negedge cap_clk) begin
        if (capture_enable) begin
            for (channel_index = 0;
                 channel_index < NUM_CHANNELS;
                 channel_index = channel_index + 1)
                channel_major[channel_index*8 +: 8] =
                    sample_byte(accepted_samples, channel_index);
        end
    end

    always @(posedge cap_clk) begin
        if (!cap_reset && cap_sample_accept) begin
            accepted_samples = accepted_samples + 1;
            if (accepted_samples == TOTAL_SAMPLES) begin
                capture_enable <= 1'b0;
                source_valid <= 1'b0;
            end
        end
        if (!cap_reset && cap_block_commit_pulse)
            committed_blocks = committed_blocks + 1;
        if (!cap_reset && cap_slot_release_pulse)
            released_blocks = released_blocks + 1;
    end

    always @(posedge enc_clk) begin
        if (!enc_reset && backend_frame_valid &&
            backend_frame_ready) begin
            if (expected_write_count >= 4096)
                fail("expected-word queue overflow");
            else begin
                expected_words[expected_write_count] =
                    backend_frame_data;
                expected_write_count = expected_write_count + 1;
            end
        end
    end

    always @(posedge byteclk) begin
        if (!frame_reset) begin
            if (payload_line_start)
                line_start_count = line_start_count + 1;
            if (adapter_line_done)
                line_done_count = line_done_count + 1;
            if (packet_frame_done)
                frame_done_count = frame_done_count + 1;

            if (payload_valid && payload_ready) begin
                if (consumed_word_count >= expected_write_count) begin
                    fail("CSI consumed data before encoder produced it");
                end else if (!payload_high_half) begin
                    if (payload_word !==
                        expected_words[consumed_word_count][15:0])
                        fail("low half differs from encoder FIFO stream");
                end else begin
                    if (payload_word !==
                        expected_words[consumed_word_count][31:16])
                        fail("high half differs from encoder FIFO stream");
                    consumed_word_count = consumed_word_count + 1;
                end
                payload_high_half = !payload_high_half;
                payload_transfer_count =
                    payload_transfer_count + 1;
            end
        end
    end

    initial begin
        repeat (8) @(posedge cap_clk);
        cap_reset = 1'b0;
        repeat (8) @(posedge enc_clk);
        enc_reset = 1'b0;
        repeat (8) @(posedge byteclk);
        frame_reset = 1'b0;
        repeat (4) @(negedge cap_clk);
        capture_enable = 1'b1;
        source_valid = 1'b1;

        fork : timeout_guard
            begin
                wait (frame_done_count == 1 &&
                      backend_frame_count == BLOCKS * 2);
                disable timeout_guard;
            end
            begin
                #2000000;
                fail("timeout waiting for complete CSI frame");
                disable timeout_guard;
            end
        join

        repeat (20) @(posedge byteclk);

        if (accepted_samples != TOTAL_SAMPLES)
            fail("accepted sample count mismatch");
        if (committed_blocks != BLOCKS)
            fail("committed block count mismatch");
        if (released_blocks != BLOCKS)
            fail("released block count mismatch");
        if (backend_frame_count != BLOCKS * 2)
            fail("encoded group-frame count mismatch");
        if (payload_transfer_count != CSI_WORDS32 * 2)
            fail("CSI payload beat count mismatch");
        if (consumed_word_count != CSI_WORDS32)
            fail("CSI consumed word count mismatch");
        if (line_start_count != LINES_PER_FRAME ||
            line_done_count != LINES_PER_FRAME)
            fail("CSI line count mismatch");
        if (frame_done_count != 1)
            fail("CSI frame count mismatch");
        if (payload_high_half)
            fail("CSI payload ended on a half word");
        if (cap_capacity_stop || cap_error ||
            backend_capacity_stop || backend_error ||
            integration_error || frame_fifo_overflow ||
            frame_fifo_underflow || adapter_underflow ||
            adapter_protocol_error || packet_underflow)
            fail("sticky pipeline error asserted");
        if (backend_error_count != 0 ||
            integration_error_count != 0)
            fail("pipeline error counter is nonzero");

        if (failures != 0)
            $fatal(1, "FAIL full_pipeline_csi failures=%0d",
                   failures);

        $display(
            "PASS full_pipeline_csi samples=%0d blocks=%0d frames=%0d encoded_words=%0d csi_words=%0d lines=%0d fifo_left=%0d",
            accepted_samples, committed_blocks,
            backend_frame_count, expected_write_count,
            consumed_word_count, line_done_count,
            frame_fifo_read_level);
        $finish;
    end

    wire unused_status =
        cap_block_start_pulse ^ (^cap_started_slot) ^
        (^cap_committed_block_id) ^ (^cap_committed_slot) ^
        cap_committed_trigger ^ (^cap_released_slot) ^
        (^cap_slot_busy) ^ frame_fifo_full ^
        (^frame_fifo_level) ^ (^frame_fifo_free_words) ^
        backend_desc_valid ^ backend_desc_ready ^
        (^backend_block_id) ^ (^backend_channel_mask) ^
        backend_trigger ^ backend_source ^
        (^backend_group_mask) ^ (^backend_slot) ^
        backend_owner_active ^ (^backend_group_pending_mask) ^
        backend_group_done_valid ^ (^backend_group_done_mask) ^
        backend_release_pulse ^ backend_busy ^
        (^backend_group_done_count) ^
        (^backend_frame_word_count) ^
        (^payload_beats_sent) ^ (^fifo_words_requested) ^
        adapter_line_waiting ^ adapter_line_active ^
        packet_start ^ (^packet_frame_number) ^
        (^packet_line_number) ^ (^packet_state) ^
        packet_hs_clk_en ^ packet_hs_data_en ^
        (^packet_hs_clk_data) ^ (^packet_hs_data0) ^
        (^packet_hs_data1) ^ (^packet_lp_clk) ^
        (^packet_lp_data);
endmodule

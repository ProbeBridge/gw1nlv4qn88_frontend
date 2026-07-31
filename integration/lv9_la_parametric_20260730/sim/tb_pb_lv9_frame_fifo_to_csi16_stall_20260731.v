`timescale 1ns / 1ps

module tb_pb_lv9_frame_fifo_to_csi16_stall_20260731;
    localparam integer LINE_BYTES = 64;
    localparam integer LINE_WORDS32 = LINE_BYTES / 4;
    localparam integer LINE_BEATS16 = LINE_BYTES / 2;
    localparam integer LINE_COUNT = 64;
    localparam [31:0] DATA_BASE = 32'h8c000000;

    reg byteclk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    always #4 byteclk = ~byteclk;

    reg payload_line_start = 1'b0;
    reg payload_ready = 1'b0;
    wire [15:0] payload_word;
    wire payload_valid;

    reg [12:0] fifo_rd_level = LINE_WORDS32;
    reg fifo_rd_empty = 1'b0;
    wire fifo_rd_en;
    reg [31:0] fifo_rd_data = 32'd0;
    reg fifo_rd_valid = 1'b0;

    wire line_waiting;
    wire line_active;
    wire line_done;
    wire underflow_seen;
    wire protocol_error_seen;
    wire [9:0] payload_beats_sent;
    wire [8:0] fifo_words_requested;

    pb_lv9_frame_fifo_to_csi16_20260731 #(
        .LINE_BYTES(LINE_BYTES)
    ) u_dut (
        .byteclk(byteclk),
        .reset(reset),
        .clear(clear),
        .payload_line_start(payload_line_start),
        .payload_ready(payload_ready),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .fifo_rd_level(fifo_rd_level),
        .fifo_rd_empty(fifo_rd_empty),
        .fifo_rd_en(fifo_rd_en),
        .fifo_rd_data(fifo_rd_data),
        .fifo_rd_valid(fifo_rd_valid),
        .line_waiting(line_waiting),
        .line_active(line_active),
        .line_done(line_done),
        .underflow_seen(underflow_seen),
        .protocol_error_seen(protocol_error_seen),
        .payload_beats_sent(payload_beats_sent),
        .fifo_words_requested(fifo_words_requested)
    );

    reg [31:0] lfsr = 32'h1a2b3c4d;
    integer source_word_index = 0;
    integer sink_word_index = 0;
    integer sink_half = 0;
    integer line_done_count = 0;
    integer line_read_count = 0;
    integer line_beat_count = 0;
    integer timeout_count;
    integer line_index;
    integer forced_stall_remaining = 0;
    reg forced_stall0_done = 1'b0;
    reg forced_stall1_done = 1'b0;
    reg hold_active = 1'b0;
    reg [15:0] held_payload = 16'd0;
    reg [31:0] expected_word;
    reg [15:0] expected_payload;

    // Model a registered FIFO response. Data and valid are stable for the
    // complete half-cycle before the adapter samples them.
    always @(negedge byteclk) begin
        if (reset || clear) begin
            fifo_rd_valid <= 1'b0;
            fifo_rd_data <= 32'd0;
        end else begin
            fifo_rd_valid <= fifo_rd_en;
            if (fifo_rd_en) begin
                fifo_rd_data <= DATA_BASE + source_word_index;
                source_word_index = source_word_index + 1;
                line_read_count = line_read_count + 1;
            end
        end
    end

    // Roughly 75% ready, with deterministic stalls on both low and high
    // halves. The first two lines also include explicit long stalls.
    always @(negedge byteclk) begin
        if (reset || clear) begin
            lfsr <= 32'h1a2b3c4d;
            payload_ready <= 1'b0;
            forced_stall_remaining = 0;
            forced_stall0_done = 1'b0;
            forced_stall1_done = 1'b0;
        end else begin
            lfsr <= {lfsr[30:0],
                     lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            if (forced_stall_remaining != 0) begin
                payload_ready <= 1'b0;
                forced_stall_remaining =
                    forced_stall_remaining - 1;
            end else if (line_index == 0 && line_beat_count == 5 &&
                         !forced_stall0_done) begin
                forced_stall0_done = 1'b1;
                forced_stall_remaining = 5;
                payload_ready <= 1'b0;
            end else if (line_index == 1 &&
                         line_beat_count == 18 &&
                         !forced_stall1_done) begin
                forced_stall1_done = 1'b1;
                forced_stall_remaining = 7;
                payload_ready <= 1'b0;
            end else begin
                payload_ready <= lfsr[0] | lfsr[5];
            end
        end
    end

    always @(posedge byteclk) begin
        if (!reset && !clear) begin
            if (hold_active) begin
                if (!payload_valid || payload_word !== held_payload) begin
                    $display(
                        "FAIL stall stability valid=%b got=%h expected=%h",
                        payload_valid, payload_word, held_payload);
                    $fatal(1);
                end
            end

            hold_active = payload_valid && !payload_ready;
            if (payload_valid && !payload_ready)
                held_payload = payload_word;

            if (payload_valid && payload_ready) begin
                expected_word = DATA_BASE + sink_word_index;
                expected_payload = sink_half ?
                                   expected_word[31:16] :
                                   expected_word[15:0];
                if (payload_word !== expected_payload) begin
                    $display(
                        "FAIL stall data word=%0d half=%0d got=%h expected=%h",
                        sink_word_index, sink_half,
                        payload_word, expected_payload);
                    $fatal(1);
                end
                line_beat_count = line_beat_count + 1;
                if (sink_half) begin
                    sink_half = 0;
                    sink_word_index = sink_word_index + 1;
                end else begin
                    sink_half = 1;
                end
            end

            if (line_done)
                line_done_count = line_done_count + 1;

            if (underflow_seen || protocol_error_seen) begin
                $display(
                    "FAIL stall status underflow=%b protocol=%b",
                    underflow_seen, protocol_error_seen);
                $fatal(1);
            end
        end
    end

    task start_line;
        begin
            @(negedge byteclk);
            payload_line_start = 1'b1;
            @(negedge byteclk);
            payload_line_start = 1'b0;
        end
    endtask

    initial begin
        repeat (8) @(posedge byteclk);
        reset = 1'b0;
        repeat (4) @(posedge byteclk);

        for (line_index = 0; line_index < LINE_COUNT;
             line_index = line_index + 1) begin
            line_read_count = 0;
            line_beat_count = 0;
            start_line();
            timeout_count = 0;
            while (line_done_count <= line_index &&
                   timeout_count < 2000) begin
                @(posedge byteclk);
                timeout_count = timeout_count + 1;
            end
            repeat (3) @(posedge byteclk);
            if (line_done_count != line_index + 1 ||
                line_read_count != LINE_WORDS32 ||
                line_beat_count != LINE_BEATS16 ||
                fifo_words_requested != LINE_WORDS32 ||
                payload_beats_sent != LINE_BEATS16) begin
                $display(
                    "FAIL stall line=%0d done=%0d reads=%0d beats=%0d requested=%0d sent=%0d",
                    line_index, line_done_count, line_read_count,
                    line_beat_count, fifo_words_requested,
                    payload_beats_sent);
                $fatal(1);
            end
        end

        if (source_word_index != LINE_COUNT * LINE_WORDS32 ||
            sink_word_index != LINE_COUNT * LINE_WORDS32 ||
            sink_half != 0) begin
            $display(
                "FAIL stall totals source=%0d sink=%0d half=%0d",
                source_word_index, sink_word_index, sink_half);
            $fatal(1);
        end

        $display(
            "PASS tb_pb_lv9_frame_fifo_to_csi16_stall_20260731 lines=%0d words=%0d beats=%0d",
            LINE_COUNT, sink_word_index,
            LINE_COUNT * LINE_BEATS16);
        $finish;
    end
endmodule

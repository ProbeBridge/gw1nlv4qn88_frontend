`timescale 1ns / 1ps

// Converts the 32-bit asynchronous FIFO read port into the two-byte payload
// handshake used by the two-lane CSI packetizer. Every line consumes exactly
// 480 FIFO words and transmits each word low half before high half.
module pb_lv9_frame_fifo_to_csi16_20260731 #(
    parameter integer LINE_BYTES = 1920
) (
    input  wire         byteclk,
    input  wire         reset,
    input  wire         clear,

    input  wire         payload_line_start,
    input  wire         payload_ready,
    output wire [15:0]  payload_word,
    output wire         payload_valid,

    input  wire [12:0]  fifo_rd_level,
    input  wire         fifo_rd_empty,
    output wire         fifo_rd_en,
    input  wire [31:0]  fifo_rd_data,
    input  wire         fifo_rd_valid,

    output reg          line_waiting,
    output reg          line_active,
    output reg          line_done,
    output reg          underflow_seen,
    output reg          protocol_error_seen,
    output wire [9:0]   payload_beats_sent,
    output reg  [8:0]   fifo_words_requested
);
    localparam integer LINE_WORDS32 = LINE_BYTES / 4;
    localparam integer LINE_WORDS16 = LINE_BYTES / 2;
    localparam [12:0] LINE_WORDS32_U13 = LINE_WORDS32;
    localparam [8:0] LINE_WORDS32_U9 = LINE_WORDS32;

    reg [31:0] current_word;
    reg [31:0] next_word;
    reg current_valid;
    reg next_valid;
    reg [1:0] prefetch_remaining;
    reg refill_enable;
    reg fifo_rd_en_q;
    reg fifo_response_hold_valid;
    reg [31:0] fifo_response_data_q;
    reg [15:0] payload_word_q;
    reg payload_valid_q;
    reg payload_last_q;
    reg [9:0] payload_beats_sent_q;
    reg half_select;
    reg [8:0] source_words_issued;
    reg advance_pending;
    reg advance_bypass;
    (* syn_preserve = 1 *) reg refill_event_q;
    reg read_window_q;
    reg stream_started;
    reg line_level_ready_q;

    wire output_take = payload_valid_q && payload_ready;
    wire output_load = !payload_valid_q || payload_ready;
    wire source_valid = advance_bypass ? next_valid : current_valid;
    wire [31:0] source_word = advance_bypass ? next_word :
                                                current_word;
    wire source_load = output_load && source_valid;
    // advance_pending is only set by an upper-half load, which also clears
    // half_select. Consequently an upper-half load always consumes the
    // registered current word, independent of the one-cycle bypass mux.
    wire source_pop = output_load && half_select && current_valid;
    wire refill_request = refill_event_q && refill_enable;
    wire prefetch_request =
        prefetch_remaining > {1'b0, fifo_rd_en_q};
    wire schedule_request = read_window_q && !fifo_rd_empty &&
                            (prefetch_request || refill_request);
    wire response_take = fifo_response_hold_valid &&
                         (!current_valid || !next_valid ||
                          advance_pending);
    wire line_start_busy = line_active || current_valid ||
                           next_valid || payload_valid_q;
    wire local_reset = reset || clear;

    assign fifo_rd_en = fifo_rd_en_q;
    assign payload_valid = payload_valid_q;
    assign payload_word = payload_word_q;
    assign payload_beats_sent = payload_beats_sent_q;

    initial begin
        if ((LINE_BYTES % 4) != 0)
            $error("LINE_BYTES must be divisible by four");
        if (LINE_WORDS32 > 511 || LINE_WORDS16 > 1023)
            $error("LINE_BYTES exceeds adapter counter widths");
    end

    always @(posedge byteclk or posedge local_reset) begin
        if (local_reset) begin
            current_word <= 32'd0;
            next_word <= 32'd0;
            current_valid <= 1'b0;
            next_valid <= 1'b0;
            prefetch_remaining <= 2'd0;
            refill_enable <= 1'b0;
            fifo_rd_en_q <= 1'b0;
            fifo_response_hold_valid <= 1'b0;
            payload_word_q <= 16'd0;
            payload_valid_q <= 1'b0;
            payload_last_q <= 1'b0;
            payload_beats_sent_q <= 10'd0;
            half_select <= 1'b0;
            source_words_issued <= 9'd0;
            advance_pending <= 1'b0;
            advance_bypass <= 1'b0;
            refill_event_q <= 1'b0;
            read_window_q <= 1'b0;
            stream_started <= 1'b0;
            line_level_ready_q <= 1'b0;
            line_waiting <= 1'b0;
            line_active <= 1'b0;
            line_done <= 1'b0;
            underflow_seen <= 1'b0;
            protocol_error_seen <= 1'b0;
            fifo_words_requested <= 9'd0;
        end else begin
            line_done <= 1'b0;
            fifo_rd_en_q <= schedule_request;
            advance_pending <= source_pop;
            advance_bypass <= source_pop;
            refill_event_q <= source_pop;
            line_level_ready_q <= fifo_rd_level >= LINE_WORDS32_U13;

            // The registered output slot is the adapter/packetizer timing
            // boundary. It holds both data and valid through ready stalls,
            // while a simultaneous take can be replaced without a bubble.
            if (output_load) begin
                if (source_valid) begin
                    payload_word_q <= half_select ?
                                      source_word[31:16] :
                                      source_word[15:0];
                    payload_valid_q <= 1'b1;
                    payload_last_q <= half_select &&
                        (source_words_issued ==
                         LINE_WORDS32_U9 - 9'd1);
                    half_select <= ~half_select;
                end else begin
                    payload_valid_q <= 1'b0;
                    payload_last_q <= 1'b0;
                end
            end

            // advance_pending is the registered upper-half load event.
            // Counting from it preserves the word index seen by the next
            // upper half while removing payload_ready from the counter cone.
            if (advance_pending)
                source_words_issued <= source_words_issued + 9'd1;

            if (payload_line_start) begin
                if (line_waiting || line_start_busy)
                    protocol_error_seen <= 1'b1;
                if (!line_start_busy) begin
                    line_waiting <= 1'b1;
                    payload_valid_q <= 1'b0;
                    payload_last_q <= 1'b0;
                    payload_beats_sent_q <= 10'd0;
                    source_words_issued <= 9'd0;
                    advance_pending <= 1'b0;
                    advance_bypass <= 1'b0;
                    refill_event_q <= 1'b0;
                    read_window_q <= 1'b0;
                    stream_started <= 1'b0;
                    fifo_words_requested <= 9'd0;
                    prefetch_remaining <= 2'd3;
                    refill_enable <= 1'b1;
                    half_select <= 1'b0;
                end
            end

            if (!payload_line_start && line_waiting &&
                line_level_ready_q) begin
                line_waiting <= 1'b0;
                line_active <= 1'b1;
                read_window_q <= 1'b1;
            end

            if (fifo_rd_en_q) begin
                fifo_words_requested <= fifo_words_requested + 9'd1;
                if (prefetch_remaining != 2'd0)
                    prefetch_remaining <= prefetch_remaining - 2'd1;
                if (fifo_words_requested ==
                    LINE_WORDS32_U9 - 9'd1) begin
                    refill_enable <= 1'b0;
                    read_window_q <= 1'b0;
                end
            end

            // Loading an upper half only updates advance_pending and the
            // one-cycle source bypass. Wide queue movement happens here one
            // cycle later, removing payload_ready from the word-data cone.
            case ({response_take, advance_pending})
                2'b10: begin
                    if (!current_valid) begin
                        current_word <= fifo_response_data_q;
                        current_valid <= 1'b1;
                    end else if (!next_valid) begin
                        next_word <= fifo_response_data_q;
                        next_valid <= 1'b1;
                    end else begin
                        protocol_error_seen <= 1'b1;
                    end
                end
                2'b01: begin
                    current_word <= next_word;
                    current_valid <= next_valid;
                    next_valid <= 1'b0;
                end
                2'b11: begin
                    if (next_valid) begin
                        current_word <= next_word;
                        current_valid <= 1'b1;
                        next_word <= fifo_response_data_q;
                        next_valid <= 1'b1;
                    end else begin
                        current_word <= fifo_response_data_q;
                        current_valid <= 1'b1;
                        next_valid <= 1'b0;
                    end
                end
                default: begin end
            endcase

            if (fifo_rd_valid && fifo_response_hold_valid &&
                !response_take)
                protocol_error_seen <= 1'b1;
            case ({fifo_rd_valid, response_take})
                2'b10, 2'b11:
                    fifo_response_hold_valid <= 1'b1;
                2'b01:
                    fifo_response_hold_valid <= 1'b0;
                default: begin end
            endcase

            if (output_take) begin
                stream_started <= 1'b1;
                payload_beats_sent_q <=
                    payload_beats_sent_q + 10'd1;
                if (payload_last_q) begin
                    line_active <= 1'b0;
                    line_done <= 1'b1;
                    stream_started <= 1'b0;
                end
            end

            if (stream_started && payload_ready &&
                !payload_valid_q)
                underflow_seen <= 1'b1;
        end
    end

    // The BSRAM output remains stable between valid responses.
    always @(posedge byteclk)
        fifo_response_data_q <= fifo_rd_data;
endmodule

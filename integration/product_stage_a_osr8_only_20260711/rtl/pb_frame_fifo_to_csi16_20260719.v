`timescale 1ns / 1ps

// Converts a 32-bit asynchronous FIFO read port into the 16-bit payload
// handshake used by the two-lane CSI packetizer. Each admitted transport line
// owns exactly 480 FIFO words and emits low 16 bits before high 16 bits.
module pb_frame_fifo_to_csi16_20260719 #(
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
    localparam [9:0] LINE_WORDS16_U10 = LINE_WORDS16;

    reg [31:0] current_word;
    reg [31:0] next_word;
    reg current_valid;
    reg next_valid;
    reg [1:0] prefetch_remaining;
    reg refill_enable;
    reg fifo_rd_en_q;
    reg fifo_response_valid_q;
    reg fifo_response_hold_valid;
    reg [31:0] fifo_response_data_q;
    reg half_select;
    reg [8:0] words_sent;
    reg pop_word_q;
    reg stream_started;
    reg line_level_ready_q;

    wire transfer = payload_valid && payload_ready;
    wire pop_word = transfer && half_select;
    // Register the BSRAM response as a third elastic word. Three initial
    // prefetches cover the long packet preamble; steady-state replacements
    // are launched when the current word's high half is popped.
    wire refill_request = pop_word && refill_enable;
    wire prefetch_request =
        prefetch_remaining > {1'b0, fifo_rd_en_q};
    wire schedule_request = line_active && !fifo_rd_empty &&
                            (prefetch_request || refill_request);
    wire response_take = fifo_response_hold_valid &&
                         (!current_valid || !next_valid || pop_word);
    wire local_reset = reset || clear;

    assign fifo_rd_en = fifo_rd_en_q;
    assign payload_valid = line_active && current_valid;
    assign payload_word = half_select ? current_word[31:16] :
                                        current_word[15:0];
    assign payload_beats_sent = {words_sent, half_select};

    initial begin
        if ((LINE_BYTES % 4) != 0)
            $error("LINE_BYTES must be divisible by four");
        if (LINE_WORDS32 > 511 || LINE_WORDS16 > 1023)
            $error("LINE_BYTES exceeds adapter counter widths");
    end

    // The synchronized frame clear is used as a local asynchronous reset so
    // it does not become a high-fanout data/CE condition at 125 MHz.
    always @(posedge byteclk or posedge local_reset) begin
        if (local_reset) begin
            current_word <= 32'd0;
            next_word <= 32'd0;
            current_valid <= 1'b0;
            next_valid <= 1'b0;
            prefetch_remaining <= 2'd0;
            refill_enable <= 1'b0;
            fifo_rd_en_q <= 1'b0;
            fifo_response_valid_q <= 1'b0;
            fifo_response_hold_valid <= 1'b0;
            half_select <= 1'b0;
            words_sent <= 9'd0;
            pop_word_q <= 1'b0;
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
            fifo_response_valid_q <= fifo_rd_en_q;
            pop_word_q <= pop_word;
            line_level_ready_q <= fifo_rd_level >= LINE_WORDS32_U13;

            if (pop_word_q)
                words_sent <= words_sent + 9'd1;

            if (payload_line_start) begin
                if (line_waiting || line_active || current_valid || next_valid)
                    protocol_error_seen <= 1'b1;
                else begin
                    line_waiting <= 1'b1;
                    words_sent <= 9'd0;
                    pop_word_q <= 1'b0;
                    stream_started <= 1'b0;
                    fifo_words_requested <= 9'd0;
                    prefetch_remaining <= 2'd3;
                    refill_enable <= 1'b1;
                    half_select <= 1'b0;
                end
            end

            if (line_waiting && line_level_ready_q) begin
                line_waiting <= 1'b0;
                line_active <= 1'b1;
            end

            if (fifo_rd_en_q) begin
                fifo_words_requested <= fifo_words_requested + 9'd1;
                if (prefetch_remaining != 2'd0)
                    prefetch_remaining <= prefetch_remaining - 2'd1;
                if (fifo_words_requested == LINE_WORDS32_U9 - 9'd1)
                    refill_enable <= 1'b0;
            end

            case ({response_take, pop_word})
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

            // A response may replace the elastic word on the same edge that
            // the old one advances into current/next. More than one pending
            // response would violate the three-word reservation contract.
            if (fifo_response_valid_q && fifo_response_hold_valid &&
                !response_take) begin
                protocol_error_seen <= 1'b1;
            end
            case ({fifo_response_valid_q, response_take})
                2'b10, 2'b11: begin
                    fifo_response_hold_valid <= 1'b1;
                end
                2'b01: fifo_response_hold_valid <= 1'b0;
                default: begin end
            endcase

            if (transfer) begin
                stream_started <= 1'b1;
                if (pop_word && !refill_enable && !next_valid &&
                    !fifo_response_hold_valid &&
                    !fifo_response_valid_q && !fifo_rd_en_q) begin
                    line_active <= 1'b0;
                    line_done <= 1'b1;
                    half_select <= 1'b0;
                end else begin
                    half_select <= ~half_select;
                end
            end

            if (line_active && stream_started &&
                payload_ready && !payload_valid)
                underflow_seen <= 1'b1;
        end
    end

    // The BSRAM output is stable between valid responses. Sampling it every
    // cycle removes the data-input mux from the RAM-to-register path; the
    // hold-valid bit remains the sole indicator that the word is meaningful.
    always @(posedge byteclk) begin
        fifo_response_data_q <= fifo_rd_data;
    end
endmodule

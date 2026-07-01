`timescale 1ns/1ps

module la_bpd2_adaptive_encoder16 #(
    parameter integer OUT_FIFO_ADDR_BITS = 4
) (
    input  wire         clk,
    input  wire         reset,

    input  wire         start_frame,
    input  wire         end_frame,
    input  wire         in_valid,
    input  wire [127:0] channel_major,

    input  wire         fixed2_enable,
    input  wire         event_enable,
    input  wire         event_vcd_enable,
    input  wire         bus_counter16_enable,
    input  wire         raw_escape_enable,
    input  wire [15:0]  fixed_mask,
    input  wire [15:0]  frame_groups,
    input  wire [7:0]   realtime_credit_words,

    input  wire         external_valid,
    input  wire         external_realtime_ok,
    input  wire [15:0]  external_cost,
    input  wire [31:0]  external_meta,

    input  wire         out_ready,
    output wire         out_valid,
    output wire [15:0]  out_data,

    output reg          overflow,
    output reg          frame_active,
    output reg          frame_done,
    output reg  [31:0]  in_groups,
    output reg  [31:0]  out_words,

    output reg  [3:0]   final_mode,
    output reg  [15:0]  counter_start,
    output reg  [15:0]  counter_step,
    output reg  [31:0]  counter_samples,
    output reg          counter16_valid_so_far,

    output reg  [15:0]  est_fixed2_groups,
    output reg  [15:0]  est_event_groups,
    output reg  [15:0]  est_aux_groups,
    output reg  [15:0]  est_external_groups,
    output wire [OUT_FIFO_ADDR_BITS:0] output_fifo_level,

    output wire         estimator_decision_valid,
    output wire         estimator_selected_valid,
    output wire [1:0]   estimator_selected_id,
    output wire [3:0]   estimator_selected_mode,
    output wire [15:0]  estimator_selected_cost,
    output wire         estimator_overflow_required,
    output wire [3:0]   estimator_candidate_valid,
    output wire [3:0]   estimator_candidate_realtime_ok
);
    localparam [3:0] MODE_NONE       = 4'h0;
    localparam [3:0] MODE_FIXED2     = 4'h1;
    localparam [3:0] MODE_EVENT      = 4'h2;
    localparam [3:0] MODE_RAW_ESCAPE = 4'h3;
    localparam [3:0] MODE_EVENT_VCD  = 4'h4;
    localparam [3:0] MODE_COUNTER16  = 4'h5;
    localparam [3:0] MODE_OVERFLOW   = 4'he;

    localparam [15:0] TOK_SYNC          = 16'hf0b2;
    localparam [15:0] TOK_BUS_COUNTER16 = 16'hf510;
    localparam [15:0] TOK_ERROR         = 16'hf0ef;
    localparam [15:0] ERR_NO_MODE       = 16'h0001;
    localparam [15:0] ERR_COUNTER16     = 16'h0002;
    localparam [15:0] ERR_STREAM        = 16'h0003;
    localparam [15:0] ERR_RESTART       = 16'h0004;
    localparam integer ERROR_WORDS      = 5;
    localparam integer OUT_FIFO_DEPTH   = (1 << OUT_FIFO_ADDR_BITS);
    localparam [OUT_FIFO_ADDR_BITS:0] OUT_FIFO_DEPTH_LEVEL = (1 << OUT_FIFO_ADDR_BITS);

    reg [127:0] prev_channel_major;
    reg         event_run_pending;
    reg         counter_initialized;
    reg [15:0]  counter_expected_sample;
    reg [15:0]  counter_expected_sample7;
    reg [3:0]   active_mode;

    reg [2:0]  emit_count;
    reg [15:0] emit_word0;
    reg [15:0] emit_word1;
    reg [15:0] emit_word2;
    reg [15:0] emit_word3;
    reg [15:0] emit_word4;
    reg [15:0] emit_word5;

    reg [15:0] out_fifo [0:OUT_FIFO_DEPTH-1];
    reg [OUT_FIFO_ADDR_BITS-1:0] out_fifo_wr_ptr;
    reg [OUT_FIFO_ADDR_BITS-1:0] out_fifo_rd_ptr;
    reg [OUT_FIFO_ADDR_BITS:0] out_fifo_level_r;
    reg        error_pending;
    reg        error_frame_sent;
    reg [15:0] error_reason;
    reg [2:0]  error_emit_index;
    reg        out_fifo_push;
    reg [15:0] out_fifo_push_data;

    wire out_fifo_empty = out_fifo_level_r == {OUT_FIFO_ADDR_BITS+1{1'b0}};
    wire out_fifo_full = out_fifo_level_r == OUT_FIFO_DEPTH_LEVEL;
    wire out_fifo_pop = out_ready && !out_fifo_empty;
    wire counter_emit_valid = emit_count != 3'd0;
    wire error_emit_active = error_pending && !error_frame_sent && !frame_active &&
                             (emit_count == 3'd0) && out_fifo_empty &&
                             !bpd2_out_valid && (bpd2_fifo_level == 4'd0);

    wire start_counter16 = start_frame && bus_counter16_enable;
    wire start_fixed2 = start_frame && !bus_counter16_enable && fixed2_enable;
    wire start_no_mode = start_frame && !bus_counter16_enable && !fixed2_enable;

    wire bpd2_out_valid;
    wire [15:0] bpd2_out_data;
    wire bpd2_overflow;
    wire bpd2_frame_active;
    wire bpd2_frame_done;
    wire [31:0] bpd2_in_groups;
    wire [31:0] bpd2_out_words;
    wire [3:0] bpd2_fifo_level;
    wire bpd2_output_selected = active_mode == MODE_FIXED2;

    wire bpd2_fifo_ready = bpd2_output_selected && !out_fifo_full;
    wire counter_emit_push = counter_emit_valid && !out_fifo_full;
    wire error_emit_push = error_emit_active && !out_fifo_full;

    assign out_valid = !out_fifo_empty;
    assign out_data = out_fifo[out_fifo_rd_ptr];
    assign output_fifo_level = out_fifo_level_r;

    always @* begin
        out_fifo_push = 1'b0;
        out_fifo_push_data = 16'd0;

        if (bpd2_output_selected && bpd2_out_valid && !out_fifo_full) begin
            out_fifo_push = 1'b1;
            out_fifo_push_data = bpd2_out_data;
        end else if (counter_emit_push) begin
            out_fifo_push = 1'b1;
            out_fifo_push_data = emit_word0;
        end else if (error_emit_push) begin
            out_fifo_push = 1'b1;
            case (error_emit_index)
                3'd0: out_fifo_push_data = TOK_SYNC;
                3'd1: out_fifo_push_data = TOK_ERROR;
                3'd2: out_fifo_push_data = error_reason;
                3'd3: out_fifo_push_data = in_groups[15:0];
                default: out_fifo_push_data = in_groups[31:16];
            endcase
        end
    end

    la_bpd2_encoder16 #(
        .FIFO_ADDR_BITS(3),
        .ENABLE_EVENT(0)
    ) bpd2_fixed_encoder (
        .clk(clk),
        .reset(reset),
        .start_frame(start_fixed2),
        .end_frame(end_frame && (active_mode == MODE_FIXED2)),
        .in_valid(in_valid && (active_mode == MODE_FIXED2)),
        .channel_major(channel_major),
        .fixed_mode(1'b1),
        .fixed_mask(fixed_mask),
        .frame_groups(frame_groups),
        .out_ready(bpd2_fifo_ready),
        .out_valid(bpd2_out_valid),
        .out_data(bpd2_out_data),
        .overflow(bpd2_overflow),
        .frame_active(bpd2_frame_active),
        .frame_done(bpd2_frame_done),
        .in_groups(bpd2_in_groups),
        .out_words(bpd2_out_words),
        .fifo_level(bpd2_fifo_level)
    );

    function [15:0] sample_at;
        input [127:0] data;
        input [2:0] bit_index;
        integer ch;
        begin
            sample_at = 16'd0;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                sample_at[ch] = data[ch * 8 + bit_index];
            end
        end
    endfunction

    wire [15:0] sample0 = sample_at(channel_major, 3'd0);
    wire [15:0] sample1 = sample_at(channel_major, 3'd1);
    wire [15:0] sample2 = sample_at(channel_major, 3'd2);
    wire [15:0] sample3 = sample_at(channel_major, 3'd3);
    wire [15:0] sample4 = sample_at(channel_major, 3'd4);
    wire [15:0] sample5 = sample_at(channel_major, 3'd5);
    wire [15:0] sample6 = sample_at(channel_major, 3'd6);
    wire [15:0] sample7 = sample_at(channel_major, 3'd7);

    wire [15:0] repeat_byte_equal;
    genvar repeat_i;
    generate
        for (repeat_i = 0; repeat_i < 16; repeat_i = repeat_i + 1) begin : gen_repeat_byte_equal
            assign repeat_byte_equal[repeat_i] =
                channel_major[repeat_i*8 +: 8] == prev_channel_major[repeat_i*8 +: 8];
        end
    endgenerate
    wire repeat_quad0 = &repeat_byte_equal[3:0];
    wire repeat_quad1 = &repeat_byte_equal[7:4];
    wire repeat_quad2 = &repeat_byte_equal[11:8];
    wire repeat_quad3 = &repeat_byte_equal[15:12];
    wire group_repeats_prev = repeat_quad0 & repeat_quad1 & repeat_quad2 & repeat_quad3;

    wire [15:0] group_step = counter_initialized ? counter_step : (sample1 - sample0);
    wire [15:0] group_expected = counter_initialized ? counter_expected_sample : sample0;
    wire [15:0] group_step_x8 = group_step << 3;
    wire [15:0] group_expected_next = group_expected + group_step_x8;
    wire [15:0] group_expected_sample7_next =
        (counter_initialized ? counter_expected_sample7 : sample7) + group_step_x8;
    wire        group_first_sample_ok = !counter_initialized || (sample0 == counter_expected_sample);
    wire        group_stride_ok = ((sample1 - sample0) == group_step) &&
                                  ((sample2 - sample1) == group_step) &&
                                  ((sample3 - sample2) == group_step) &&
                                  ((sample4 - sample3) == group_step) &&
                                  ((sample5 - sample4) == group_step) &&
                                  ((sample6 - sample5) == group_step) &&
                                  ((sample7 - sample6) == group_step);
    wire        group_counter_ok = bus_counter16_enable && group_first_sample_ok && group_stride_ok;

    wire [15:0] estimator_expected_sample7 = counter_initialized ? counter_expected_sample7 : sample7;

    la_bpd2_candidate_estimator16 estimator (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid && frame_active && !overflow),
        .fixed2_enable(fixed2_enable),
        .event_enable(event_enable),
        .event_vcd_enable(event_vcd_enable),
        .bus_counter16_enable(bus_counter16_enable),
        .raw_escape_enable(raw_escape_enable),
        .event_run_pending(event_run_pending),
        .realtime_credit_words(realtime_credit_words),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(fixed_mask),
        .bus_prev_sample(sample6),
        .bus_curr_sample(sample7),
        .bus_expected_sample(estimator_expected_sample7),
        .external_valid(external_valid),
        .external_realtime_ok(external_realtime_ok),
        .external_cost(external_cost),
        .external_meta(external_meta),
        .decision_valid(estimator_decision_valid),
        .selected_valid(estimator_selected_valid),
        .selected_id(estimator_selected_id),
        .selected_mode(estimator_selected_mode),
        .selected_count(),
        .selected_cost(estimator_selected_cost),
        .selected_meta(),
        .overflow_required(estimator_overflow_required),
        .candidate_valid(estimator_candidate_valid),
        .candidate_realtime_ok(estimator_candidate_realtime_ok),
        .candidate_cost_flat(),
        .candidate_meta_flat(),
        .event_mask()
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            prev_channel_major <= 128'd0;
            event_run_pending <= 1'b0;
            counter_initialized <= 1'b0;
            counter_expected_sample <= 16'd0;
            counter_expected_sample7 <= 16'd0;
            active_mode <= MODE_NONE;
            emit_count <= 3'd0;
            emit_word0 <= 16'd0;
            emit_word1 <= 16'd0;
            emit_word2 <= 16'd0;
            emit_word3 <= 16'd0;
            emit_word4 <= 16'd0;
            emit_word5 <= 16'd0;
            out_fifo_wr_ptr <= {OUT_FIFO_ADDR_BITS{1'b0}};
            out_fifo_rd_ptr <= {OUT_FIFO_ADDR_BITS{1'b0}};
            out_fifo_level_r <= {OUT_FIFO_ADDR_BITS+1{1'b0}};
            error_pending <= 1'b0;
            error_frame_sent <= 1'b0;
            error_reason <= 16'd0;
            error_emit_index <= 3'd0;
            overflow <= 1'b0;
            frame_active <= 1'b0;
            frame_done <= 1'b0;
            in_groups <= 32'd0;
            out_words <= 32'd0;
            final_mode <= MODE_NONE;
            counter_start <= 16'd0;
            counter_step <= 16'd0;
            counter_samples <= 32'd0;
            counter16_valid_so_far <= 1'b0;
            est_fixed2_groups <= 16'd0;
            est_event_groups <= 16'd0;
            est_aux_groups <= 16'd0;
            est_external_groups <= 16'd0;
        end else begin
            frame_done <= 1'b0;

            if (out_fifo_push) begin
                out_fifo[out_fifo_wr_ptr] <= out_fifo_push_data;
                out_fifo_wr_ptr <= out_fifo_wr_ptr + 1'b1;
            end

            if (out_fifo_pop) begin
                out_fifo_rd_ptr <= out_fifo_rd_ptr + 1'b1;
            end

            case ({out_fifo_push, out_fifo_pop})
                2'b10: out_fifo_level_r <= out_fifo_level_r + 1'b1;
                2'b01: out_fifo_level_r <= out_fifo_level_r - 1'b1;
                default: out_fifo_level_r <= out_fifo_level_r;
            endcase

            if (counter_emit_push) begin
                emit_word0 <= emit_word1;
                emit_word1 <= emit_word2;
                emit_word2 <= emit_word3;
                emit_word3 <= emit_word4;
                emit_word4 <= emit_word5;
                emit_word5 <= 16'd0;
                emit_count <= emit_count - 1'b1;
            end

            if (error_emit_push) begin
                if (error_emit_index == (ERROR_WORDS - 1)) begin
                    error_frame_sent <= 1'b1;
                    error_emit_index <= 3'd0;
                    frame_done <= 1'b1;
                end else begin
                    error_emit_index <= error_emit_index + 1'b1;
                end
            end

            if (out_fifo_pop) begin
                out_words <= out_words + 1'b1;
            end

            if (estimator_decision_valid && estimator_selected_valid) begin
                case (estimator_selected_id)
                    2'd0: est_fixed2_groups <= est_fixed2_groups + 1'b1;
                    2'd1: est_event_groups <= est_event_groups + 1'b1;
                    2'd2: est_aux_groups <= est_aux_groups + 1'b1;
                    default: est_external_groups <= est_external_groups + 1'b1;
                endcase
            end

            if (start_frame) begin
                if (!frame_active && (active_mode == MODE_NONE) && (emit_count == 3'd0) &&
                    out_fifo_empty && !overflow) begin
                    prev_channel_major <= 128'd0;
                    event_run_pending <= 1'b0;
                    counter_initialized <= 1'b0;
                    counter_expected_sample <= 16'd0;
                    counter_expected_sample7 <= 16'd0;
                    error_pending <= 1'b0;
                    error_frame_sent <= 1'b0;
                    error_reason <= 16'd0;
                    error_emit_index <= 3'd0;
                    frame_active <= !start_no_mode;
                    frame_done <= 1'b0;
                    in_groups <= 32'd0;
                    out_words <= 32'd0;
                    final_mode <= start_fixed2 ? MODE_FIXED2 : MODE_NONE;
                    active_mode <= start_counter16 ? MODE_COUNTER16 :
                                   (start_fixed2 ? MODE_FIXED2 : MODE_OVERFLOW);
                    counter_start <= 16'd0;
                    counter_step <= 16'd0;
                    counter_samples <= 32'd0;
                    counter16_valid_so_far <= start_counter16;
                    est_fixed2_groups <= 16'd0;
                    est_event_groups <= 16'd0;
                    est_aux_groups <= 16'd0;
                    est_external_groups <= 16'd0;

                    if (start_no_mode) begin
                        overflow <= 1'b1;
                        error_pending <= 1'b1;
                        error_reason <= ERR_NO_MODE;
                        final_mode <= MODE_OVERFLOW;
                    end
                end else begin
                    overflow <= 1'b1;
                    error_pending <= 1'b1;
                    error_reason <= ERR_RESTART;
                    final_mode <= MODE_OVERFLOW;
                    frame_active <= 1'b0;
                    active_mode <= MODE_OVERFLOW;
                end
            end

            if (in_valid && frame_active && !overflow) begin
                prev_channel_major <= channel_major;
                in_groups <= in_groups + 1'b1;
                event_run_pending <= group_repeats_prev;

                if (active_mode == MODE_COUNTER16) begin
                    counter_samples <= counter_samples + 32'd8;

                    if (!counter_initialized) begin
                        counter_initialized <= 1'b1;
                        counter_start <= sample0;
                        counter_step <= group_step;
                        counter_expected_sample <= group_expected_next;
                        counter_expected_sample7 <= group_expected_sample7_next;
                        counter16_valid_so_far <= bus_counter16_enable && group_counter_ok;
                    end else begin
                        counter_expected_sample <= group_expected_next;
                        counter_expected_sample7 <= group_expected_sample7_next;
                        counter16_valid_so_far <= counter16_valid_so_far && group_counter_ok;
                    end
                end
            end

            if (end_frame && frame_active && !overflow && (active_mode == MODE_COUNTER16)) begin
                if (bus_counter16_enable && counter_initialized && counter16_valid_so_far && (emit_count == 3'd0)) begin
                    emit_word0 <= TOK_SYNC;
                    emit_word1 <= TOK_BUS_COUNTER16;
                    emit_word2 <= counter_start;
                    emit_word3 <= counter_step;
                    emit_word4 <= counter_samples[15:0];
                    emit_word5 <= counter_samples[31:16];
                    emit_count <= 3'd6;
                    final_mode <= MODE_COUNTER16;
                    frame_active <= 1'b0;
                    frame_done <= 1'b1;
                end else begin
                    overflow <= 1'b1;
                    error_pending <= 1'b1;
                    error_reason <= ERR_COUNTER16;
                    final_mode <= MODE_OVERFLOW;
                    frame_active <= 1'b0;
                end
            end

            if ((active_mode == MODE_FIXED2) &&
                (bpd2_overflow || (bpd2_out_valid && out_fifo_full))) begin
                overflow <= 1'b1;
                error_pending <= 1'b1;
                error_reason <= ERR_STREAM;
                final_mode <= MODE_OVERFLOW;
                frame_active <= 1'b0;
            end else if ((active_mode == MODE_FIXED2) && bpd2_frame_done) begin
                final_mode <= MODE_FIXED2;
                frame_active <= 1'b0;
                frame_done <= 1'b1;
            end

            if ((active_mode == MODE_COUNTER16) && !frame_active &&
                ((emit_count == 3'd0) || (counter_emit_push && (emit_count == 3'd1)))) begin
                active_mode <= MODE_NONE;
            end else if ((active_mode == MODE_FIXED2) && !frame_active &&
                         !bpd2_out_valid && (bpd2_fifo_level == 4'd0)) begin
                active_mode <= MODE_NONE;
            end
        end
    end
endmodule

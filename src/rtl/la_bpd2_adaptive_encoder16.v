`timescale 1ns/1ps

module la_bpd2_adaptive_encoder16 (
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

    reg [127:0] prev_channel_major;
    reg         event_run_pending;
    reg         counter_initialized;
    reg [15:0]  counter_expected_sample;
    reg [3:0]   active_mode;

    reg [2:0]  emit_count;
    reg [15:0] emit_word0;
    reg [15:0] emit_word1;
    reg [15:0] emit_word2;
    reg [15:0] emit_word3;
    reg [15:0] emit_word4;
    reg [15:0] emit_word5;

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
    wire bpd2_out_ready = out_ready && bpd2_output_selected;

    wire counter_out_valid = emit_count != 3'd0;
    wire counter_emit_pop = out_ready && !bpd2_output_selected && counter_out_valid;

    assign out_valid = bpd2_output_selected ? bpd2_out_valid : counter_out_valid;
    assign out_data = bpd2_output_selected ? bpd2_out_data : emit_word0;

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
        .out_ready(bpd2_out_ready),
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

    reg [15:0] group_step;
    reg [15:0] group_expected;
    reg [15:0] group_expected_next;
    reg [15:0] group_sample;
    reg        group_counter_ok;
    integer    gi;

    always @* begin
        group_step = counter_initialized ? counter_step : (sample1 - sample0);
        group_expected = counter_initialized ? counter_expected_sample : sample0;
        group_counter_ok = bus_counter16_enable;

        for (gi = 0; gi < 8; gi = gi + 1) begin
            case (gi[2:0])
                3'd0: group_sample = sample0;
                3'd1: group_sample = sample1;
                3'd2: group_sample = sample2;
                3'd3: group_sample = sample3;
                3'd4: group_sample = sample4;
                3'd5: group_sample = sample5;
                3'd6: group_sample = sample6;
                default: group_sample = sample7;
            endcase

            if (group_sample != group_expected) begin
                group_counter_ok = 1'b0;
            end
            group_expected = group_expected + group_step;
        end

        group_expected_next = group_expected;
    end

    wire [15:0] estimator_expected_sample7 = (counter_initialized ? counter_expected_sample : sample0) +
                                             (group_step << 2) + (group_step << 1) + group_step;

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
            active_mode <= MODE_NONE;
            emit_count <= 3'd0;
            emit_word0 <= 16'd0;
            emit_word1 <= 16'd0;
            emit_word2 <= 16'd0;
            emit_word3 <= 16'd0;
            emit_word4 <= 16'd0;
            emit_word5 <= 16'd0;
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

            if (counter_emit_pop) begin
                emit_word0 <= emit_word1;
                emit_word1 <= emit_word2;
                emit_word2 <= emit_word3;
                emit_word3 <= emit_word4;
                emit_word4 <= emit_word5;
                emit_word5 <= 16'd0;
                emit_count <= emit_count - 1'b1;
                out_words <= out_words + 1'b1;
            end

            if (bpd2_output_selected && bpd2_out_valid && out_ready) begin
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
                if (!frame_active && (active_mode == MODE_NONE) && (emit_count == 3'd0) && !overflow) begin
                    prev_channel_major <= 128'd0;
                    event_run_pending <= 1'b0;
                    counter_initialized <= 1'b0;
                    counter_expected_sample <= 16'd0;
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
                        final_mode <= MODE_OVERFLOW;
                        frame_done <= 1'b1;
                    end
                end else begin
                    overflow <= 1'b1;
                    final_mode <= MODE_OVERFLOW;
                    frame_active <= 1'b0;
                    active_mode <= MODE_OVERFLOW;
                end
            end

            if (in_valid && frame_active && !overflow) begin
                prev_channel_major <= channel_major;
                in_groups <= in_groups + 1'b1;
                event_run_pending <= channel_major == prev_channel_major;

                if (active_mode == MODE_COUNTER16) begin
                    counter_samples <= counter_samples + 32'd8;

                    if (!counter_initialized) begin
                        counter_initialized <= 1'b1;
                        counter_start <= sample0;
                        counter_step <= group_step;
                        counter_expected_sample <= group_expected_next;
                        counter16_valid_so_far <= bus_counter16_enable && group_counter_ok;
                    end else begin
                        counter_expected_sample <= group_expected_next;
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
                    final_mode <= MODE_OVERFLOW;
                    frame_active <= 1'b0;
                    frame_done <= 1'b1;
                end
            end

            if ((active_mode == MODE_FIXED2) && bpd2_overflow) begin
                overflow <= 1'b1;
                final_mode <= MODE_OVERFLOW;
                frame_active <= 1'b0;
                frame_done <= 1'b1;
            end else if ((active_mode == MODE_FIXED2) && bpd2_frame_done) begin
                final_mode <= MODE_FIXED2;
                frame_active <= 1'b0;
                frame_done <= 1'b1;
            end

            if ((active_mode == MODE_COUNTER16) && !frame_active &&
                ((emit_count == 3'd0) || (counter_emit_pop && (emit_count == 3'd1)))) begin
                active_mode <= MODE_NONE;
            end else if ((active_mode == MODE_FIXED2) && !frame_active &&
                         !bpd2_out_valid && (bpd2_fifo_level == 4'd0)) begin
                active_mode <= MODE_NONE;
            end
        end
    end
endmodule

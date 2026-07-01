`timescale 1ns/1ps

module la_bpd2_encoder16 #(
    parameter integer FIFO_ADDR_BITS = 3,
    parameter integer ENABLE_EVENT = 1
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         start_frame,
    input  wire         end_frame,
    input  wire         in_valid,
    input  wire [127:0] channel_major,
    input  wire         fixed_mode,
    input  wire [15:0]  fixed_mask,
    input  wire [15:0]  frame_groups,
    input  wire         out_ready,
    output wire         out_valid,
    output wire [15:0]  out_data,
    output reg          overflow,
    output reg          frame_active,
    output reg          frame_done,
    output reg  [31:0]  in_groups,
    output reg  [31:0]  out_words,
    output wire [FIFO_ADDR_BITS:0] fifo_level
);
    localparam [15:0] TOK_SYNC     = 16'hf0b2;
    localparam [15:0] TOK_FIXED    = 16'hf101;
    localparam [15:0] TOK_EVENT    = 16'hf201;
    localparam [15:0] TOK_END      = 16'hf0e0;

    localparam [1:0] ST_NONE       = 2'd0;
    localparam [1:0] ST_FIXED_WORD = 2'd1;
    localparam [1:0] ST_EVENT_ONE  = 2'd2;
    localparam [1:0] ST_EVENT_TWO  = 2'd3;

    reg [127:0] prev_bytes;
    reg [15:0] active_mask;
    reg [13:0] run_count;
    reg        pending_byte_valid;
    reg [7:0]  pending_byte;
    reg        pending_end;

    reg        stage_valid;
    reg [1:0]  stage_type;
    reg [13:0] stage_run_count;
    reg [3:0]  stage_ch0;
    reg [3:0]  stage_ch1;
    reg [7:0]  stage_byte0;
    reg [7:0]  stage_byte1;

    reg [2:0]  burst_count;
    reg [15:0] burst_word0;
    reg [15:0] burst_word1;
    reg [15:0] burst_word2;
    reg [15:0] burst_word3;

    reg        emit_valid;
    reg [2:0]  emit_count;
    reg [15:0] emit_word0;
    reg [15:0] emit_word1;
    reg [15:0] emit_word2;
    reg [15:0] emit_word3;

    reg [2:0]  build_count;
    reg [15:0] build_word0;
    reg [15:0] build_word1;
    reg [15:0] build_word2;
    reg [15:0] build_word3;

    wire burst_pop = out_ready && (burst_count != 3'd0);
    wire emit_pop;
    wire emit_slot_available;
    wire fixed_mode_effective = fixed_mode || (ENABLE_EVENT == 0);
    wire emit_stage = stage_valid;
    wire emit_end = !stage_valid && frame_active && !overflow && (end_frame || pending_end);
    wire emit_start = !stage_valid && !emit_end && start_frame && !frame_active && !overflow;

    assign out_valid = burst_count != 3'd0;
    assign out_data = burst_word0;
    assign fifo_level = {{FIFO_ADDR_BITS-2{1'b0}}, burst_count + {2'd0, emit_valid}};

    integer i;

    function [7:0] byte_at;
        input [127:0] data;
        input [3:0] index;
        begin
            byte_at = data[index * 8 +: 8];
        end
    endfunction

    function [4:0] popcount16;
        input [15:0] value;
        integer k;
        begin
            popcount16 = 5'd0;
            for (k = 0; k < 16; k = k + 1) begin
                popcount16 = popcount16 + value[k];
            end
        end
    endfunction

    function [3:0] first_one16;
        input [15:0] value;
        integer k;
        begin
            first_one16 = 4'd0;
            for (k = 15; k >= 0; k = k - 1) begin
                if (value[k]) begin
                    first_one16 = k[3:0];
                end
            end
        end
    endfunction

    function [3:0] second_one16;
        input [15:0] value;
        integer k;
        reg seen_first;
        begin
            second_one16 = 4'd0;
            seen_first = 1'b0;
            for (k = 0; k < 16; k = k + 1) begin
                if (value[k]) begin
                    if (!seen_first) begin
                        seen_first = 1'b1;
                    end else begin
                        second_one16 = k[3:0];
                    end
                end
            end
        end
    endfunction

    reg [15:0] event_mask;
    wire [4:0] event_count = popcount16(event_mask);
    wire [3:0] event_ch0 = first_one16(event_mask);
    wire [3:0] event_ch1 = second_one16(event_mask);
    wire [7:0] event_byte0 = byte_at(channel_major, event_ch0);
    wire [7:0] event_byte1 = byte_at(channel_major, event_ch1);

    wire [4:0] fixed_count = popcount16(active_mask);
    wire [3:0] fixed_ch0 = first_one16(active_mask);
    wire [3:0] fixed_ch1 = second_one16(active_mask);
    wire [7:0] fixed_byte0 = byte_at(channel_major, fixed_ch0);
    wire [7:0] fixed_byte1 = byte_at(channel_major, fixed_ch1);

    always @* begin
        event_mask = 16'd0;
        for (i = 0; i < 16; i = i + 1) begin
            if (channel_major[i * 8 +: 8] != prev_bytes[i * 8 +: 8]) begin
                event_mask[i] = 1'b1;
            end
        end
    end

    always @* begin
        build_count = 3'd0;
        build_word0 = 16'd0;
        build_word1 = 16'd0;
        build_word2 = 16'd0;
        build_word3 = 16'd0;

        if (emit_stage) begin
            case (stage_type)
                ST_FIXED_WORD: begin
                    build_count = 3'd1;
                    build_word0 = {stage_byte1, stage_byte0};
                end

                ST_EVENT_ONE: begin
                    if (stage_run_count != 14'd0) begin
                        build_count = 3'd2;
                        build_word0 = {2'b00, stage_run_count};
                        build_word1 = 16'h4000 | {4'd0, stage_ch0, stage_byte0};
                    end else begin
                        build_count = 3'd1;
                        build_word0 = 16'h4000 | {4'd0, stage_ch0, stage_byte0};
                    end
                end

                ST_EVENT_TWO: begin
                    if (stage_run_count != 14'd0) begin
                        build_count = 3'd3;
                        build_word0 = {2'b00, stage_run_count};
                        build_word1 = 16'h8000 | {8'd0, stage_ch1, stage_ch0};
                        build_word2 = {stage_byte1, stage_byte0};
                    end else begin
                        build_count = 3'd2;
                        build_word0 = 16'h8000 | {8'd0, stage_ch1, stage_ch0};
                        build_word1 = {stage_byte1, stage_byte0};
                    end
                end

                default: begin
                    build_count = 3'd0;
                end
            endcase
        end else if (emit_end) begin
            if (fixed_mode_effective && pending_byte_valid) begin
                build_count = 3'd2;
                build_word0 = {8'd0, pending_byte};
                build_word1 = TOK_END;
            end else if (!fixed_mode_effective && (run_count != 14'd0)) begin
                build_count = 3'd2;
                build_word0 = {2'b00, run_count};
                build_word1 = TOK_END;
            end else begin
                build_count = 3'd1;
                build_word0 = TOK_END;
            end
        end else if (emit_start) begin
            build_count = 3'd4;
            build_word0 = TOK_SYNC;
            build_word1 = fixed_mode_effective ? TOK_FIXED : TOK_EVENT;
            build_word2 = fixed_mode_effective ? fixed_mask : 16'd0;
            build_word3 = frame_groups;
        end
    end

    reg [2:0] base_count;
    reg [15:0] base_word0;
    reg [15:0] base_word1;
    reg [15:0] base_word2;
    reg [15:0] base_word3;
    reg [2:0] next_burst_count;
    reg [15:0] next_burst_word0;
    reg [15:0] next_burst_word1;
    reg [15:0] next_burst_word2;
    reg [15:0] next_burst_word3;
    reg burst_can_accept_emit;
    assign emit_pop = emit_valid && burst_can_accept_emit;
    assign emit_slot_available = !emit_valid || emit_pop;
    wire stage_slot_available = !stage_valid || (emit_stage && emit_slot_available);
    wire input_slot_available = fixed_mode_effective ? 1'b1 : stage_slot_available;

    always @* begin
        if (burst_pop) begin
            base_count = burst_count - 1'b1;
            base_word0 = burst_word1;
            base_word1 = burst_word2;
            base_word2 = burst_word3;
            base_word3 = 16'd0;
        end else begin
            base_count = burst_count;
            base_word0 = burst_word0;
            base_word1 = burst_word1;
            base_word2 = burst_word2;
            base_word3 = burst_word3;
        end

        next_burst_count = base_count;
        next_burst_word0 = base_word0;
        next_burst_word1 = base_word1;
        next_burst_word2 = base_word2;
        next_burst_word3 = base_word3;
        burst_can_accept_emit = ({1'b0, emit_count} <= (4'd4 - {1'b0, base_count}));

        if (burst_can_accept_emit && emit_valid) begin
            next_burst_count = base_count + emit_count;
            case (base_count)
                3'd0: begin
                    next_burst_word0 = emit_word0;
                    next_burst_word1 = emit_word1;
                    next_burst_word2 = emit_word2;
                    next_burst_word3 = emit_word3;
                end
                3'd1: begin
                    next_burst_word1 = emit_word0;
                    next_burst_word2 = emit_word1;
                    next_burst_word3 = emit_word2;
                end
                3'd2: begin
                    next_burst_word2 = emit_word0;
                    next_burst_word3 = emit_word1;
                end
                default: begin
                    next_burst_word3 = emit_word0;
                end
            endcase
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            prev_bytes <= 128'd0;
            active_mask <= 16'd0;
            run_count <= 14'd0;
            pending_byte_valid <= 1'b0;
            pending_byte <= 8'd0;
            pending_end <= 1'b0;
            stage_valid <= 1'b0;
            stage_type <= ST_NONE;
            stage_run_count <= 14'd0;
            stage_ch0 <= 4'd0;
            stage_ch1 <= 4'd0;
            stage_byte0 <= 8'd0;
            stage_byte1 <= 8'd0;
            burst_count <= 3'd0;
            burst_word0 <= 16'd0;
            burst_word1 <= 16'd0;
            burst_word2 <= 16'd0;
            burst_word3 <= 16'd0;
            emit_valid <= 1'b0;
            emit_count <= 3'd0;
            emit_word0 <= 16'd0;
            emit_word1 <= 16'd0;
            emit_word2 <= 16'd0;
            emit_word3 <= 16'd0;
            overflow <= 1'b0;
            frame_active <= 1'b0;
            frame_done <= 1'b0;
            in_groups <= 32'd0;
            out_words <= 32'd0;
        end else begin
            frame_done <= 1'b0;

            if (burst_pop) begin
                out_words <= out_words + 1'b1;
            end

            burst_word0 <= next_burst_word0;
            burst_word1 <= next_burst_word1;
            burst_word2 <= next_burst_word2;
            burst_word3 <= next_burst_word3;
            burst_count <= next_burst_count;

            if (emit_pop) begin
                emit_valid <= 1'b0;
                emit_count <= 3'd0;
            end

            if ((build_count != 3'd0) && !emit_slot_available) begin
                if (in_valid && frame_active && !overflow && !pending_end) begin
                    overflow <= 1'b1;
                    frame_active <= 1'b0;
                    stage_valid <= 1'b0;
                    pending_end <= 1'b0;
                end
            end else begin
                if (build_count != 3'd0) begin
                    emit_valid <= 1'b1;
                    emit_count <= build_count;
                    emit_word0 <= build_word0;
                    emit_word1 <= build_word1;
                    emit_word2 <= build_word2;
                    emit_word3 <= build_word3;
                end

                if (emit_stage && emit_slot_available) begin
                    stage_valid <= 1'b0;
                    stage_type <= ST_NONE;
                end

                if (emit_start && emit_slot_available) begin
                    prev_bytes <= 128'd0;
                    active_mask <= fixed_mask;
                    run_count <= 14'd0;
                    pending_byte_valid <= 1'b0;
                    pending_byte <= 8'd0;
                    pending_end <= 1'b0;
                    frame_active <= 1'b1;
                    in_groups <= 32'd0;
                    out_words <= 32'd0;
                end

                if (end_frame && frame_active && !overflow && stage_valid) begin
                    pending_end <= 1'b1;
                end

                if (emit_end && emit_slot_available) begin
                    run_count <= 14'd0;
                    pending_byte_valid <= 1'b0;
                    pending_end <= 1'b0;
                    frame_active <= 1'b0;
                    frame_done <= 1'b1;
                end

                if (in_valid && frame_active && !overflow && !pending_end && input_slot_available) begin
                    if (fixed_mode_effective) begin
                        if (fixed_count > 5'd2) begin
                            overflow <= 1'b1;
                            frame_active <= 1'b0;
                        end else if (fixed_count == 5'd2) begin
                            stage_valid <= 1'b1;
                            stage_type <= ST_FIXED_WORD;
                            stage_run_count <= 14'd0;
                            stage_ch0 <= fixed_ch0;
                            stage_ch1 <= fixed_ch1;
                            stage_byte0 <= fixed_byte0;
                            stage_byte1 <= fixed_byte1;
                            in_groups <= in_groups + 1'b1;
                        end else if (fixed_count == 5'd1) begin
                            if (pending_byte_valid) begin
                                stage_valid <= 1'b1;
                                stage_type <= ST_FIXED_WORD;
                                stage_run_count <= 14'd0;
                                stage_ch0 <= fixed_ch0;
                                stage_ch1 <= fixed_ch0;
                                stage_byte0 <= pending_byte;
                                stage_byte1 <= fixed_byte0;
                                pending_byte_valid <= 1'b0;
                            end else begin
                                pending_byte_valid <= 1'b1;
                                pending_byte <= fixed_byte0;
                            end
                            in_groups <= in_groups + 1'b1;
                        end else begin
                            in_groups <= in_groups + 1'b1;
                        end
                    end else begin
                        prev_bytes <= channel_major;
                        if (event_count == 5'd0) begin
                            if (run_count != 14'h3fff) begin
                                run_count <= run_count + 1'b1;
                            end
                            in_groups <= in_groups + 1'b1;
                        end else if (event_count == 5'd1) begin
                            stage_valid <= 1'b1;
                            stage_type <= ST_EVENT_ONE;
                            stage_run_count <= run_count;
                            stage_ch0 <= event_ch0;
                            stage_ch1 <= 4'd0;
                            stage_byte0 <= event_byte0;
                            stage_byte1 <= 8'd0;
                            run_count <= 14'd0;
                            in_groups <= in_groups + 1'b1;
                        end else if (event_count == 5'd2) begin
                            stage_valid <= 1'b1;
                            stage_type <= ST_EVENT_TWO;
                            stage_run_count <= run_count;
                            stage_ch0 <= event_ch0;
                            stage_ch1 <= event_ch1;
                            stage_byte0 <= event_byte0;
                            stage_byte1 <= event_byte1;
                            run_count <= 14'd0;
                            in_groups <= in_groups + 1'b1;
                        end else begin
                            overflow <= 1'b1;
                            frame_active <= 1'b0;
                        end
                    end
                end else if (in_valid && frame_active && !overflow && !pending_end && !input_slot_available) begin
                    overflow <= 1'b1;
                    frame_active <= 1'b0;
                end
            end
        end
    end
endmodule

module la_bpd2_fixed2_encoder16 (
    input  wire         clk,
    input  wire         reset,
    input  wire         start_frame,
    input  wire         end_frame,
    input  wire         in_valid,
    input  wire [127:0] channel_major,
    input  wire [3:0]   ch0,
    input  wire [3:0]   ch1,
    input  wire [15:0]  fixed_mask,
    input  wire [15:0]  frame_groups,
    input  wire         out_ready,
    output wire         out_valid,
    output wire [15:0]  out_data,
    output reg          overflow,
    output reg          frame_active,
    output reg          frame_done,
    output reg  [31:0]  in_groups,
    output reg  [31:0]  out_words,
    output wire [3:0]   fifo_level
);
    localparam [15:0] TOK_SYNC  = 16'hf0b2;
    localparam [15:0] TOK_FIXED = 16'hf101;
    localparam [15:0] TOK_END   = 16'hf0e0;

    reg        out_valid_r;
    reg [15:0] out_data_r;
    reg [2:0]  burst_count;
    reg [15:0] burst_word0;
    reg [15:0] burst_word1;
    reg [15:0] burst_word2;
    reg [15:0] burst_word3;

    wire [7:0] byte0 = channel_major[ch0 * 8 +: 8];
    wire [7:0] byte1 = channel_major[ch1 * 8 +: 8];

    assign out_valid = out_valid_r;
    assign out_data = out_data_r;
    assign fifo_level = {1'b0, burst_count} + {3'd0, out_valid_r};

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            out_valid_r <= 1'b0;
            out_data_r <= 16'd0;
            burst_count <= 3'd0;
            burst_word0 <= 16'd0;
            burst_word1 <= 16'd0;
            burst_word2 <= 16'd0;
            burst_word3 <= 16'd0;
            overflow <= 1'b0;
            frame_active <= 1'b0;
            frame_done <= 1'b0;
            in_groups <= 32'd0;
            out_words <= 32'd0;
        end else begin
            frame_done <= 1'b0;

            if (out_valid_r && !out_ready) begin
                overflow <= 1'b1;
                frame_active <= 1'b0;
            end else begin
                if (out_valid_r && out_ready) begin
                    out_words <= out_words + 1'b1;
                end

                out_valid_r <= 1'b0;
                out_data_r <= 16'd0;

                if (burst_count != 3'd0) begin
                    out_valid_r <= 1'b1;
                    out_data_r <= burst_word0;
                    burst_word0 <= burst_word1;
                    burst_word1 <= burst_word2;
                    burst_word2 <= burst_word3;
                    burst_word3 <= 16'd0;
                    burst_count <= burst_count - 1'b1;
                end else if (start_frame && !frame_active && !overflow) begin
                    burst_word0 <= TOK_SYNC;
                    burst_word1 <= TOK_FIXED;
                    burst_word2 <= fixed_mask;
                    burst_word3 <= frame_groups;
                    burst_count <= 3'd4;
                    frame_active <= 1'b1;
                    frame_done <= 1'b0;
                    in_groups <= 32'd0;
                    out_words <= 32'd0;
                end else if (in_valid && frame_active && !overflow) begin
                    out_valid_r <= 1'b1;
                    out_data_r <= {byte1, byte0};
                    in_groups <= in_groups + 1'b1;
                end else if (end_frame && frame_active && !overflow) begin
                    out_valid_r <= 1'b1;
                    out_data_r <= TOK_END;
                    frame_active <= 1'b0;
                    frame_done <= 1'b1;
                end
            end
        end
    end
endmodule

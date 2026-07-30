`timescale 1ns / 1ps

// 1:16 expansion of the validated pb_dsi_b8_aligner_2lane_20260721.
// Each lane acquires the D-PHY B8 sync byte independently in a 32-bit
// two-word window. A two-word elastic queue then removes up to one recovered
// word of lane skew. All acquisition and queue logic remains in the 75 MHz
// recovered word-clock domain.
module pb_dsi_b8_aligner_2lane_1to16_20260730 (
    input  wire        word_clk,
    input  wire        reset_n,
    input  wire        enable,
    input  wire [15:0] raw_data0,
    input  wire [15:0] raw_data1,
    output reg  [15:0] data_out0,
    output reg  [15:0] data_out1,
    output reg         locked
);
    reg [15:0] previous0;
    reg [15:0] previous1;
    reg        have_previous;
    reg [2:0]  shift0;
    reg [2:0]  shift1;
    reg        acquired0;
    reg        acquired1;
    reg        emit_acquired0;
    reg        emit_acquired1;
    reg [31:0] align_window0;
    reg [31:0] align_window1;
    reg [31:0] acquired_window0;
    reg [31:0] acquired_window1;
    reg [15:0] match0_q;
    reg [15:0] match1_q;
    reg [15:0] lane_stream0;
    reg [15:0] lane_stream1;
    reg [15:0] aligned_pending0;
    reg [15:0] aligned_pending1;
    reg        lane_stream_valid0;
    reg        lane_stream_valid1;
    reg [15:0] fifo_head0;
    reg [15:0] fifo_tail0;
    reg [15:0] fifo_head1;
    reg [15:0] fifo_tail1;
    reg [1:0]  fifo_count0;
    reg [1:0]  fifo_count1;

    wire [31:0] window0 = {raw_data0, previous0};
    wire [31:0] window1 = {raw_data1, previous1};

    wire [15:0] match0;
    wire [15:0] match1;
    genvar match_index;
    generate
        for (match_index = 0; match_index < 16;
             match_index = match_index + 1) begin : gen_b8_match
            assign match0[match_index] =
                window0[match_index +: 8] == 8'hb8;
            assign match1[match_index] =
                window1[match_index +: 8] == 8'hb8;
        end
    endgenerate

    // Both byte positions in a recovered 16-bit word have the same bit
    // alignment modulo eight. Collapse the 16 search positions before the
    // validated direct OR encoder.
    wire [7:0] match_mod0 = match0_q[7:0] | match0_q[15:8];
    wire [7:0] match_mod1 = match1_q[7:0] | match1_q[15:8];
    wire found0 = |match_mod0;
    wire found1 = |match_mod1;
    wire [2:0] found_shift0 = {
        |match_mod0[7:4],
        |{match_mod0[7:6], match_mod0[3:2]},
        |{match_mod0[7], match_mod0[5], match_mod0[3], match_mod0[1]}
    };
    wire [2:0] found_shift1 = {
        |match_mod1[7:4],
        |{match_mod1[7:6], match_mod1[3:2]},
        |{match_mod1[7], match_mod1[5], match_mod1[3], match_mod1[1]}
    };

    wire [15:0] aligned_data0 = align_window0[shift0 +: 16];
    wire [15:0] aligned_data1 = align_window1[shift1 +: 16];
    wire [15:0] acquired_data0 =
        acquired_window0[shift0 +: 16];
    wire [15:0] acquired_data1 =
        acquired_window1[shift1 +: 16];
    wire pair_ready = (fifo_count0 != 2'd0) &&
                      (fifo_count1 != 2'd0);

    always @(posedge word_clk or negedge reset_n or negedge enable) begin
        if (!reset_n || !enable) begin
            previous0 <= 16'd0;
            previous1 <= 16'd0;
            have_previous <= 1'b0;
            shift0 <= 3'd0;
            shift1 <= 3'd0;
            acquired0 <= 1'b0;
            acquired1 <= 1'b0;
            emit_acquired0 <= 1'b0;
            emit_acquired1 <= 1'b0;
            align_window0 <= 32'd0;
            align_window1 <= 32'd0;
            acquired_window0 <= 32'd0;
            acquired_window1 <= 32'd0;
            match0_q <= 16'd0;
            match1_q <= 16'd0;
            lane_stream0 <= 16'd0;
            lane_stream1 <= 16'd0;
            aligned_pending0 <= 16'd0;
            aligned_pending1 <= 16'd0;
            lane_stream_valid0 <= 1'b0;
            lane_stream_valid1 <= 1'b0;
            fifo_head0 <= 16'd0;
            fifo_tail0 <= 16'd0;
            fifo_head1 <= 16'd0;
            fifo_tail1 <= 16'd0;
            fifo_count0 <= 2'd0;
            fifo_count1 <= 2'd0;
            data_out0 <= 16'd0;
            data_out1 <= 16'd0;
            locked <= 1'b0;
        end else begin
            previous0 <= raw_data0;
            previous1 <= raw_data1;
            have_previous <= 1'b1;
            align_window0 <= window0;
            align_window1 <= window1;
            match0_q <= match0;
            match1_q <= match1;

            if (!acquired0) begin
                lane_stream_valid0 <= 1'b0;
                if (have_previous && found0) begin
                    shift0 <= found_shift0;
                    acquired0 <= 1'b1;
                    emit_acquired0 <= 1'b1;
                    acquired_window0 <= align_window0;
                end
            end else if (emit_acquired0) begin
                lane_stream0 <= acquired_data0;
                aligned_pending0 <= aligned_data0;
                lane_stream_valid0 <= 1'b1;
                emit_acquired0 <= 1'b0;
            end else begin
                lane_stream0 <= aligned_pending0;
                aligned_pending0 <= aligned_data0;
                lane_stream_valid0 <= 1'b1;
            end

            if (!acquired1) begin
                lane_stream_valid1 <= 1'b0;
                if (have_previous && found1) begin
                    shift1 <= found_shift1;
                    acquired1 <= 1'b1;
                    emit_acquired1 <= 1'b1;
                    acquired_window1 <= align_window1;
                end
            end else if (emit_acquired1) begin
                lane_stream1 <= acquired_data1;
                aligned_pending1 <= aligned_data1;
                lane_stream_valid1 <= 1'b1;
                emit_acquired1 <= 1'b0;
            end else begin
                lane_stream1 <= aligned_pending1;
                aligned_pending1 <= aligned_data1;
                lane_stream_valid1 <= 1'b1;
            end

            case ({lane_stream_valid0, pair_ready})
                2'b10: begin
                    if (fifo_count0 == 2'd0)
                        fifo_head0 <= lane_stream0;
                    else if (fifo_count0 == 2'd1)
                        fifo_tail0 <= lane_stream0;
                    if (fifo_count0 != 2'd2)
                        fifo_count0 <= fifo_count0 + 1'b1;
                end
                2'b01: begin
                    if (fifo_count0 == 2'd2)
                        fifo_head0 <= fifo_tail0;
                    fifo_count0 <= fifo_count0 - 1'b1;
                end
                2'b11: begin
                    if (fifo_count0 == 2'd1) begin
                        fifo_head0 <= lane_stream0;
                    end else begin
                        fifo_head0 <= fifo_tail0;
                        fifo_tail0 <= lane_stream0;
                    end
                end
                default: begin
                end
            endcase

            case ({lane_stream_valid1, pair_ready})
                2'b10: begin
                    if (fifo_count1 == 2'd0)
                        fifo_head1 <= lane_stream1;
                    else if (fifo_count1 == 2'd1)
                        fifo_tail1 <= lane_stream1;
                    if (fifo_count1 != 2'd2)
                        fifo_count1 <= fifo_count1 + 1'b1;
                end
                2'b01: begin
                    if (fifo_count1 == 2'd2)
                        fifo_head1 <= fifo_tail1;
                    fifo_count1 <= fifo_count1 - 1'b1;
                end
                2'b11: begin
                    if (fifo_count1 == 2'd1) begin
                        fifo_head1 <= lane_stream1;
                    end else begin
                        fifo_head1 <= fifo_tail1;
                        fifo_tail1 <= lane_stream1;
                    end
                end
                default: begin
                end
            endcase

            if (pair_ready) begin
                data_out0 <= fifo_head0;
                data_out1 <= fifo_head1;
                locked <= 1'b1;
            end else if (!locked) begin
                data_out0 <= 16'd0;
                data_out1 <= 16'd0;
            end
        end
    end
endmodule

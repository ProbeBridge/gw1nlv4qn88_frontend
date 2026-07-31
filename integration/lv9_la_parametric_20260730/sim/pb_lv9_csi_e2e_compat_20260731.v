`timescale 1ns / 1ps

// Compatibility names let the established CSI FIFO/packetizer oracle run
// unchanged against the LV9 product implementations.
module pb_frame_async_fifo_4096x32_20260719 (
    input wire wr_clk, input wire rd_clk, input wire reset,
    input wire wr_clear, input wire rd_clear,
    input wire write_en, input wire [31:0] write_data,
    output wire wr_full, output wire wr_overflow_seen,
    output wire [12:0] wr_level, output wire [12:0] wr_free_words,
    output wire write_accept, input wire read_en,
    output wire [31:0] read_data, output wire read_valid,
    output wire rd_empty, output wire rd_full,
    output wire [12:0] rd_level, output wire rd_overflow_seen,
    output wire rd_underflow_seen
);
    pb_lv9_frame_async_fifo_4096x32_20260731 u_impl (
        .wr_clk(wr_clk), .rd_clk(rd_clk), .reset(reset),
        .wr_clear(wr_clear), .rd_clear(rd_clear),
        .write_en(write_en), .write_data(write_data),
        .wr_full(wr_full), .wr_overflow_seen(wr_overflow_seen),
        .wr_level(wr_level), .wr_free_words(wr_free_words),
        .write_accept(write_accept), .read_en(read_en),
        .read_data(read_data), .read_valid(read_valid),
        .rd_empty(rd_empty), .rd_full(rd_full),
        .rd_level(rd_level), .rd_overflow_seen(rd_overflow_seen),
        .rd_underflow_seen(rd_underflow_seen)
    );
endmodule

module pb_frame_fifo_to_csi16_20260719 #(
    parameter integer LINE_BYTES = 1920
) (
    input wire byteclk, input wire reset, input wire clear,
    input wire payload_line_start, input wire payload_ready,
    output wire [15:0] payload_word, output wire payload_valid,
    input wire [12:0] fifo_rd_level, input wire fifo_rd_empty,
    output wire fifo_rd_en, input wire [31:0] fifo_rd_data,
    input wire fifo_rd_valid, output wire line_waiting,
    output wire line_active, output wire line_done,
    output wire underflow_seen, output wire protocol_error_seen,
    output wire [9:0] payload_beats_sent,
    output wire [8:0] fifo_words_requested
);
    pb_lv9_frame_fifo_to_csi16_20260731 #(
        .LINE_BYTES(LINE_BYTES)
    ) u_impl (
        .byteclk(byteclk), .reset(reset), .clear(clear),
        .payload_line_start(payload_line_start),
        .payload_ready(payload_ready), .payload_word(payload_word),
        .payload_valid(payload_valid), .fifo_rd_level(fifo_rd_level),
        .fifo_rd_empty(fifo_rd_empty), .fifo_rd_en(fifo_rd_en),
        .fifo_rd_data(fifo_rd_data), .fifo_rd_valid(fifo_rd_valid),
        .line_waiting(line_waiting), .line_active(line_active),
        .line_done(line_done), .underflow_seen(underflow_seen),
        .protocol_error_seen(protocol_error_seen),
        .payload_beats_sent(payload_beats_sent),
        .fifo_words_requested(fifo_words_requested)
    );
endmodule

module pb_csi_stream_start_ctrl_20260719 (
    input wire byteclk, input wire reset_n,
    input wire core_busy, input wire core_frame_done,
    input wire [12:0] fifo_rd_level, output wire core_start
);
    pb_lv9_csi_stream_start_ctrl_20260731 u_impl (
        .byteclk(byteclk), .reset_n(reset_n),
        .core_busy(core_busy), .core_frame_done(core_frame_done),
        .fifo_rd_level(fifo_rd_level), .core_start(core_start)
    );
endmodule

module pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
    parameter integer PAYLOAD_BYTES = 1920,
    parameter integer LINES_PER_FRAME = 8,
    parameter integer LPX_CYCLES = 7,
    parameter integer HS_PREP_CYCLES = 6,
    parameter integer HS_ZERO_CYCLES = 14,
    parameter integer CLK_PREP_CYCLES = 8,
    parameter integer CLK_ZERO_CYCLES = 24,
    parameter integer HS_TRAIL_CYCLES = 8,
    parameter integer HS_EXIT_CYCLES = 13
) (
    input wire byteclk, input wire reset_n, input wire start,
    input wire [7:0] packet_gap_cycles,
    input wire [15:0] payload_word, input wire payload_valid,
    output wire payload_ready, output wire payload_line_start,
    output wire payload_underflow, output wire busy,
    output wire frame_done, output wire [15:0] frame_number,
    output wire [9:0] line_number, output wire [4:0] state_dbg,
    output wire hs_clk_en, output wire hs_data_en,
    output wire [7:0] hs_clk_data, output wire [7:0] hs_data0,
    output wire [7:0] hs_data1, output wire [1:0] lp_clk_out,
    output wire [1:0] lp_data_out
);
    // The legacy oracle inspects these two internal names.
    wire [19:0] state;
    wire [9:0] payload_index;

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(PAYLOAD_BYTES),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(LPX_CYCLES),
        .HS_PREP_CYCLES(HS_PREP_CYCLES),
        .HS_ZERO_CYCLES(HS_ZERO_CYCLES),
        .CLK_PREP_CYCLES(CLK_PREP_CYCLES),
        .CLK_ZERO_CYCLES(CLK_ZERO_CYCLES),
        .HS_TRAIL_CYCLES(HS_TRAIL_CYCLES),
        .HS_EXIT_CYCLES(HS_EXIT_CYCLES)
    ) u_impl (
        .byteclk(byteclk), .reset_n(reset_n), .start(start),
        .packet_gap_cycles(packet_gap_cycles),
        .payload_word(payload_word), .payload_valid(payload_valid),
        .payload_ready(payload_ready),
        .payload_line_start(payload_line_start),
        .payload_underflow(payload_underflow), .busy(busy),
        .frame_done(frame_done), .frame_number(frame_number),
        .line_number(line_number), .state_dbg(state_dbg),
        .hs_clk_en(hs_clk_en), .hs_data_en(hs_data_en),
        .hs_clk_data(hs_clk_data), .hs_data0(hs_data0),
        .hs_data1(hs_data1), .lp_clk_out(lp_clk_out),
        .lp_data_out(lp_data_out)
    );

    assign state = u_impl.state;
    assign payload_index = u_impl.payload_index;
endmodule

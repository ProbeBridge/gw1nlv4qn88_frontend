`timescale 1ns / 1ps

module pb_stage_a_4ch_group_20260711 #(
    parameter [7:0] PATTERN_SEED = 8'h00
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire [1:0]  osr_mode,
    input  wire [3:0]  channel_enable,
    input  wire [15:0] debug_read_addr,

    output wire        lane_valid_toggle0,
    output wire        ring_write_pulse,
    output wire        ring_write_toggle,
    output wire        ring_block_commit_pulse,
    output wire        ring_block_commit_toggle,
    output wire [15:0] ring_write_count,
    output wire [15:0] ring_write_ptr,
    output wire [15:0] ring_block_count,
    output wire [7:0]  ring_overflow_count,
    output wire [7:0]  ring_drop_count,
    output wire [7:0]  ring_status,
    output wire [31:0] ring_last_word,
    output wire [31:0] ring_debug_read_word,
    output wire [7:0]  ring_desc_level,
    output wire [7:0]  ring_desc_overflow_count
);
    localparam [1:0] OSR1_BYPASS = 2'd0;

    reg [7:0] pattern_counter;

    wire lane_reset = reset || clear || !enable;
    wire [7:0] pattern_base = pattern_counter + PATTERN_SEED;
    wire [7:0] sample_ch0 =
        (osr_mode == OSR1_BYPASS) ? pattern_base :
        (pattern_counter[0] ? 8'hff : 8'h00);
    wire [7:0] sample_ch1 =
        (osr_mode == OSR1_BYPASS) ? (pattern_base + 8'h11) :
        8'hf0;
    wire [7:0] sample_ch2 =
        (osr_mode == OSR1_BYPASS) ? (pattern_base + 8'h22) :
        8'h1f;
    wire [7:0] sample_ch3 =
        (osr_mode == OSR1_BYPASS) ? (pattern_base + 8'h33) :
        8'h07;

    wire [3:0] lane_byte_valid;
    wire [7:0] lane_byte_ch0;
    wire [7:0] lane_byte_ch1;
    wire [7:0] lane_byte_ch2;
    wire [7:0] lane_byte_ch3;
    wire [15:0] lane_valid_count0;
    wire [7:0] lane_last_byte0;
    wire lane_mode_active;

    always @(posedge clk) begin
        if (reset || clear || !enable) begin
            pattern_counter <= 8'h00;
        end else begin
            pattern_counter <= pattern_counter + 8'd1;
        end
    end

    pb_osr8_lane4_20260711 u_lane4 (
        .clk(clk),
        .reset(lane_reset),
        .enable(enable),
        .osr_mode(osr_mode),
        .channel_enable(channel_enable),
        .sample_valid(enable),
        .sample_ch0(sample_ch0),
        .sample_ch1(sample_ch1),
        .sample_ch2(sample_ch2),
        .sample_ch3(sample_ch3),
        .byte_valid(lane_byte_valid),
        .byte_ch0(lane_byte_ch0),
        .byte_ch1(lane_byte_ch1),
        .byte_ch2(lane_byte_ch2),
        .byte_ch3(lane_byte_ch3),
        .valid_count0(lane_valid_count0),
        .last_byte0(lane_last_byte0),
        .valid_toggle0(lane_valid_toggle0),
        .mode_active(lane_mode_active)
    );

    pb_raw_ring_4ch_20260711 #(
        .ADDR_WIDTH(8),
        .BLOCK_WORDS(64),
        .DESC_DEPTH_LOG2(4)
    ) u_raw_ring (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .enable(enable),
        .byte_valid(lane_byte_valid),
        .byte_ch0(lane_byte_ch0),
        .byte_ch1(lane_byte_ch1),
        .byte_ch2(lane_byte_ch2),
        .byte_ch3(lane_byte_ch3),
        .debug_read_addr(debug_read_addr),
        .write_pulse(ring_write_pulse),
        .write_toggle(ring_write_toggle),
        .block_commit_pulse(ring_block_commit_pulse),
        .block_commit_toggle(ring_block_commit_toggle),
        .write_count(ring_write_count),
        .write_ptr(ring_write_ptr),
        .block_count(ring_block_count),
        .overflow_count(ring_overflow_count),
        .drop_count(ring_drop_count),
        .status(ring_status),
        .last_word(ring_last_word),
        .debug_read_word(ring_debug_read_word),
        .desc_level(ring_desc_level),
        .desc_overflow_count(ring_desc_overflow_count)
    );

    wire [15:0] unused_lane_valid_count0 = lane_valid_count0;
    wire [7:0] unused_lane_last_byte0 = lane_last_byte0;
    wire unused_lane_mode_active = lane_mode_active;
endmodule

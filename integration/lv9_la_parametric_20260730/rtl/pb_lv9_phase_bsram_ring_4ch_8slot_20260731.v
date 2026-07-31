`timescale 1ns / 1ps

// Four-channel, eight-slot raw ring organized by sample phase.
//
// The capture side writes one 32-bit sample-major group every accepted beat.
// Four 512x32 dual-clock BSRAMs hold beat phases 0..3, so no fabric
// sample-major to channel-major transpose buffer is required.  A raw read
// addresses all four phase memories and selects one byte from each result to
// form a channel-major 32-bit word.
//
// Raw addresses use {1'b0, slot[2:0], word[4:0]}.  A fifth BSRAM holds one
// 24-bit {ch3,ch2,ch1,ch0} run_minus_1 statistics word per slot.  Each six-bit
// count saturates at 63.  Keeping statistics out of phase-1 removes the
// raw/statistics read and write muxes from both clock domains.
module pb_lv9_phase_bsram_ring_4ch_8slot_20260731 #(
    parameter integer KEEP_SCHEDULER_CHECKS = 1
) (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         cap_reset,
    input  wire         fast_reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable,
    input  wire         slot_available,
    input  wire         next_block_permit,
    input  wire [3:0]   channel_enable,
    input  wire         source_valid,
    input  wire [31:0]  sample_major_group,
    input  wire [3:0]   byte_changed,

    output reg          input_block_done,
    output reg          block_commit,
    output reg  [2:0]   block_commit_slot,
    output reg  [2:0]   capture_slot,
    output wire         sample_accept,
    output reg          capacity_stop,
    output reg          error,

    input  wire         raw_rd_en,
    input  wire [2:0]   raw_rd_slot,
    input  wire [1:0]   raw_rd_channel,
    input  wire [4:0]   raw_rd_word,
    output wire         raw_rd_ready,
    output wire [31:0]  raw_rd_data,
    output reg          raw_rd_valid,

    input  wire         stats_rd_en,
    input  wire [2:0]   stats_rd_slot,
    output wire         stats_rd_ready,
    output wire [23:0]  stats_rd_data,
    output reg          stats_rd_valid
);
    (* syn_ramstyle = "block_ram" *)
    reg [31:0] stats_mem [0:511];

    reg         block_active_q;
    reg [6:0]   beat_index_q;
    reg [5:0]   run0_q;
    reg [5:0]   run1_q;
    reg [5:0]   run2_q;
    reg [5:0]   run3_q;
    reg         stats_pending_q;
    reg [2:0]   stats_pending_slot_q;
    reg [23:0]  stats_pending_data_q;
    reg         stats_write_commit_q;
    reg [2:0]   stats_write_slot_q;

    wire channel_any_enabled = |channel_enable;
    wire can_start_block = capture_enable && channel_any_enabled &&
                           slot_available && !capacity_stop;
    wire start_sample = source_valid && !block_active_q &&
                        can_start_block;
    wire continue_sample = source_valid && block_active_q;
    wire write_candidate = start_sample || continue_sample;
    wire accept_sample = write_candidate && !cap_reset && !cap_clear;
    assign sample_accept = accept_sample;

    wire [6:0] capture_beat = block_active_q ? beat_index_q : 7'd0;
    wire [1:0] raw_write_phase = capture_beat[1:0];
    wire [8:0] raw_write_addr = {
        1'b0, capture_slot, capture_beat[6:2]
    };
    wire raw_write_enable = write_candidate;
    wire last_sample = continue_sample && beat_index_q == 7'd127;

    function [5:0] saturating_increment;
        input [5:0] value;
        input       increment;
        begin
            if (increment && value != 6'h3f)
                saturating_increment = value + 6'd1;
            else
                saturating_increment = value;
        end
    endfunction

    wire [5:0] run0_after = saturating_increment(
        run0_q, byte_changed[0]);
    wire [5:0] run1_after = saturating_increment(
        run1_q, byte_changed[1]);
    wire [5:0] run2_after = saturating_increment(
        run2_q, byte_changed[2]);
    wire [5:0] run3_after = saturating_increment(
        run3_q, byte_changed[3]);

    // Reset/clear invalidates ownership rather than RAM contents. Keeping
    // those global controls out of the write-port mux is important at the
    // 100 MHz capture clock; a harmless stale write may occur on the clear
    // edge, but no descriptor can expose it.
    wire stats_write_enable = stats_pending_q;
    wire [8:0] stats_write_addr = {6'd0, stats_pending_slot_q};

    // Memory data is deliberately not reset.  Valid/ownership state prevents
    // stale entries from being exposed after a session clear.
    wire [7:0] phase0_read_byte;
    wire [7:0] phase1_read_byte;
    wire [7:0] phase2_read_byte;
    wire [7:0] phase3_read_byte;

    always @(posedge cap_clk) begin
        if (stats_write_enable)
            stats_mem[stats_write_addr] <= {8'd0, stats_pending_data_q};
    end

    always @(posedge cap_clk or posedge cap_reset or posedge cap_clear) begin
        if (cap_reset || cap_clear) begin
            block_active_q <= 1'b0;
            beat_index_q <= 7'd0;
            run0_q <= 6'd0;
            run1_q <= 6'd0;
            run2_q <= 6'd0;
            run3_q <= 6'd0;
            stats_pending_q <= 1'b0;
            stats_pending_slot_q <= 3'd0;
            stats_pending_data_q <= 24'd0;
            stats_write_commit_q <= 1'b0;
            stats_write_slot_q <= 3'd0;
            input_block_done <= 1'b0;
            block_commit <= 1'b0;
            block_commit_slot <= 3'd0;
            capture_slot <= 3'd0;
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else begin
            input_block_done <= 1'b0;
            block_commit <= stats_write_commit_q;
            stats_write_commit_q <= stats_write_enable;

            if (stats_write_commit_q) begin
                block_commit_slot <= stats_write_slot_q;
            end
            if (stats_write_enable) begin
                stats_pending_q <= 1'b0;
                stats_write_slot_q <= stats_pending_slot_q;
            end

            if (accept_sample) begin
                if (!block_active_q) begin
                    block_active_q <= 1'b1;
                    beat_index_q <= 7'd1;
                    run0_q <= 6'd0;
                    run1_q <= 6'd0;
                    run2_q <= 6'd0;
                    run3_q <= 6'd0;
                end else if (beat_index_q == 7'd127) begin
                    block_active_q <= 1'b0;
                    beat_index_q <= 7'd0;
                    run0_q <= run0_after;
                    run1_q <= run1_after;
                    run2_q <= run2_after;
                    run3_q <= run3_after;
                    stats_pending_q <= 1'b1;
                    stats_pending_slot_q <= capture_slot;
                    stats_pending_data_q <= {
                        run3_after, run2_after,
                        run1_after, run0_after
                    };
                    input_block_done <= 1'b1;
                    capture_slot <= capture_slot + 3'd1;
                end else begin
                    beat_index_q <= beat_index_q + 7'd1;
                    run0_q <= run0_after;
                    run1_q <= run1_after;
                    run2_q <= run2_after;
                    run3_q <= run3_after;
                end
            end

            if (capture_enable && channel_any_enabled &&
                !block_active_q && !slot_available)
                capacity_stop <= 1'b1;
            if (last_sample && !next_block_permit)
                capacity_stop <= 1'b1;

        end
    end

    wire [8:0] raw_read_addr = {
        1'b0, raw_rd_slot, raw_rd_word
    };
    wire [8:0] stats_read_addr = {6'd0, stats_rd_slot};
    assign stats_rd_ready = !fast_reset && !fast_clear;
    assign raw_rd_ready = !fast_reset && !fast_clear;
    wire stats_read_accept = stats_rd_en && stats_rd_ready;
    wire raw_read_accept = raw_rd_en && raw_rd_ready;
    reg [31:0] stats_read_q;

    pb_lv9_sdpb_512x32_2048x8_20260731 u_phase0_mem (
        .wr_clk(cap_clk),
        .wr_en(raw_write_enable && raw_write_phase == 2'd0),
        .wr_addr(raw_write_addr),
        .wr_data(sample_major_group),
        .rd_clk(fast_clk),
        .rd_reset(fast_reset),
        .rd_en(raw_read_accept),
        .rd_word_addr(raw_read_addr),
        .rd_lane(raw_rd_channel),
        .rd_data(phase0_read_byte)
    );

    pb_lv9_sdpb_512x32_2048x8_20260731 u_phase1_mem (
        .wr_clk(cap_clk),
        .wr_en(raw_write_enable && raw_write_phase == 2'd1),
        .wr_addr(raw_write_addr),
        .wr_data(sample_major_group),
        .rd_clk(fast_clk),
        .rd_reset(fast_reset),
        .rd_en(raw_read_accept),
        .rd_word_addr(raw_read_addr),
        .rd_lane(raw_rd_channel),
        .rd_data(phase1_read_byte)
    );

    pb_lv9_sdpb_512x32_2048x8_20260731 u_phase2_mem (
        .wr_clk(cap_clk),
        .wr_en(raw_write_enable && raw_write_phase == 2'd2),
        .wr_addr(raw_write_addr),
        .wr_data(sample_major_group),
        .rd_clk(fast_clk),
        .rd_reset(fast_reset),
        .rd_en(raw_read_accept),
        .rd_word_addr(raw_read_addr),
        .rd_lane(raw_rd_channel),
        .rd_data(phase2_read_byte)
    );

    pb_lv9_sdpb_512x32_2048x8_20260731 u_phase3_mem (
        .wr_clk(cap_clk),
        .wr_en(raw_write_enable && raw_write_phase == 2'd3),
        .wr_addr(raw_write_addr),
        .wr_data(sample_major_group),
        .rd_clk(fast_clk),
        .rd_reset(fast_reset),
        .rd_en(raw_read_accept),
        .rd_word_addr(raw_read_addr),
        .rd_lane(raw_rd_channel),
        .rd_data(phase3_read_byte)
    );

    always @(posedge fast_clk) begin
        if (stats_read_accept)
            stats_read_q <= stats_mem[stats_read_addr];
    end

    always @(posedge fast_clk or posedge fast_reset) begin
        if (fast_reset) begin
            raw_rd_valid <= 1'b0;
            stats_rd_valid <= 1'b0;
        end else if (fast_clear) begin
            raw_rd_valid <= 1'b0;
            stats_rd_valid <= 1'b0;
        end else begin
            raw_rd_valid <= raw_read_accept;
            stats_rd_valid <= stats_read_accept;
        end
    end

    assign raw_rd_data = {
        phase3_read_byte, phase2_read_byte,
        phase1_read_byte, phase0_read_byte
    };
    assign stats_rd_data = stats_read_q[23:0];
endmodule

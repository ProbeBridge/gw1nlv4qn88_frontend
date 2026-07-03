`timescale 1ns/1ps

module la_codec_framework8 (
    input  wire         clk,
    input  wire         reset,
    input  wire         in_valid,
    input  wire [7:0]   enable_mask,
    input  wire [7:0]   realtime_credit_words,
    input  wire [7:0]   encoder_cycle_budget,
    input  wire [127:0] prev_channel_major,
    input  wire [127:0] channel_major,
    input  wire [15:0]  fixed_mask,

    output wire         out_valid,
    output wire [15:0]  out_data,
    output wire         overflow,
    output wire         decision_valid,
    output wire         selected_valid,
    output wire [2:0]   selected_id,
    output wire [3:0]   selected_mode,
    output wire [15:0]  selected_cost,
    output wire [15:0]  selected_cycles,
    output wire [31:0]  selected_meta,
    output wire [7:0]   candidate_valid,
    output wire [7:0]   candidate_realtime_ok,
    output wire [15:0]  event_mask,
    output wire [4:0]   event_count,
    output wire [2:0]   decision_level,
    output wire [15:0]  dispatched_blocks
);
    wire overflow_required;
    wire dispatcher_busy;
    wire dispatcher_fifo_overflow;

    assign overflow = overflow_required || dispatcher_fifo_overflow;

    la_codec_stats_fabric8 stats (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid),
        .enable_mask(enable_mask),
        .realtime_credit_words(realtime_credit_words),
        .encoder_cycle_budget(encoder_cycle_budget),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(fixed_mask),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_cost(selected_cost),
        .selected_cycles(selected_cycles),
        .selected_meta(selected_meta),
        .overflow_required(overflow_required),
        .candidate_valid(candidate_valid),
        .candidate_realtime_ok(candidate_realtime_ok),
        .candidate_cost_flat(),
        .candidate_cycles_flat(),
        .candidate_meta_flat(),
        .event_mask(event_mask),
        .event_count(event_count)
    );

    la_codec_decision_dispatcher8 dispatcher (
        .clk(clk),
        .reset(reset),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_cost(selected_cost),
        .selected_cycles(selected_cycles),
        .selected_meta(selected_meta),
        .overflow_required(overflow_required),
        .out_valid(out_valid),
        .out_data(out_data),
        .busy(dispatcher_busy),
        .decision_level(decision_level),
        .decision_fifo_overflow(dispatcher_fifo_overflow),
        .dispatched_blocks(dispatched_blocks)
    );
endmodule

`timescale 1ns / 1ps

// Eight-channel trigger detector for one IDES8 channel-major beat. Triggering
// is armed only after the requested number of complete pre-trigger blocks has
// entered the ring, so the reported sample always has the requested history.
module pb_sample_trigger_8ch_20260712 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_enable,
    input  wire        source_valid,
    input  wire [63:0] channel_major,
    input  wire        input_block_done,

    input  wire        trigger_enable,
    input  wire [1:0]  trigger_mode,
    input  wire [15:0] trigger_mask,
    input  wire [15:0] trigger_value,
    input  wire [1:0]  pre_blocks,
    input  wire [1:0]  post_blocks,

    output wire        armed,
    output reg         fired,
    output reg         complete,
    output reg  [15:0] trigger_block_id,
    output reg  [9:0]  trigger_sample_offset
);
    reg [15:0] completed_blocks;
    reg [1:0]  prefill_blocks;
    reg [6:0] beat_index;
    reg       previous_match;
    reg       trigger_block_pending;
    reg       post_active;
    reg [1:0] post_remaining;
    reg [7:0] match_vector_q;
    reg       match_valid_q;
    reg       match_capture_q;
    reg       event_any_q;
    reg       event_valid_q;
    reg       event_capture_q;
    reg       event_armed_q;
    reg       event_block_done_q;
    reg [15:0] event_block_id_q;
    reg [9:0] event_sample_offset_q;
    reg [7:0] trigger_mask_local_q;
    reg [7:0] trigger_value_local_q;

    wire [63:0] channel_match;
    genvar channel_index;
    generate
        for (channel_index = 0; channel_index < 8;
             channel_index = channel_index + 1) begin : gen_trigger_match
            assign channel_match[channel_index * 8 +: 8] =
                ~(channel_major[channel_index * 8 +: 8] ^
                  {8{trigger_value_local_q[channel_index]}}) |
                {8{~trigger_mask_local_q[channel_index]}};
        end
    endgenerate

    wire [7:0] match01 = channel_match[7:0] & channel_match[15:8];
    wire [7:0] match23 = channel_match[23:16] & channel_match[31:24];
    wire [7:0] match45 = channel_match[39:32] & channel_match[47:40];
    wire [7:0] match67 = channel_match[55:48] & channel_match[63:56];
    wire [7:0] match_vector = (match01 & match23) & (match45 & match67);

    // The ring registers input_block_done, so delay only the compact match
    // vector to keep block boundaries and sample offsets aligned with it.
    wire [7:0] previous_vector = {match_vector_q[6:0], previous_match};
    wire [7:0] level_events = match_vector_q;
    wire [7:0] rising_events = match_vector_q & ~previous_vector;
    wire [7:0] falling_events = ~match_vector_q & previous_vector;
    wire [7:0] event_vector = (trigger_mode == 2'b01) ? rising_events :
                              (trigger_mode == 2'b10) ? falling_events :
                                                       level_events;

    wire       low_half_any = |event_vector[3:0];
    wire [3:0] selected_half = low_half_any ? event_vector[3:0] :
                                            event_vector[7:4];
    wire       low_pair_any = |selected_half[1:0];
    wire [1:0] selected_pair = low_pair_any ? selected_half[1:0] :
                                            selected_half[3:2];
    wire [2:0] first_event_index = {
        ~low_half_any,
        ~low_pair_any,
        ~selected_pair[0]
    };

    wire prefill_ready = prefill_blocks >= pre_blocks;
    assign armed = trigger_enable && !complete && prefill_ready;
    wire trigger_hit_now = event_armed_q && !fired && event_capture_q &&
                           event_valid_q && event_any_q;
    wire trigger_boundary_now = input_block_done ||
                                (trigger_hit_now && event_block_done_q);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            completed_blocks <= 16'd0;
            prefill_blocks <= 2'd0;
            beat_index <= 7'd0;
            previous_match <= 1'b0;
            trigger_block_pending <= 1'b0;
            post_active <= 1'b0;
            post_remaining <= 2'd0;
            match_vector_q <= 8'd0;
            match_valid_q <= 1'b0;
            match_capture_q <= 1'b0;
            event_any_q <= 1'b0;
            event_valid_q <= 1'b0;
            event_capture_q <= 1'b0;
            event_armed_q <= 1'b0;
            event_block_done_q <= 1'b0;
            event_block_id_q <= 16'd0;
            event_sample_offset_q <= 10'd0;
            trigger_mask_local_q <= 8'h01;
            trigger_value_local_q <= 8'h00;
            fired <= 1'b0;
            complete <= 1'b0;
            trigger_block_id <= 16'd0;
            trigger_sample_offset <= 10'd0;
        end else if (clear) begin
            completed_blocks <= 16'd0;
            prefill_blocks <= 2'd0;
            beat_index <= 7'd0;
            previous_match <= 1'b0;
            trigger_block_pending <= 1'b0;
            post_active <= 1'b0;
            post_remaining <= 2'd0;
            match_vector_q <= 8'd0;
            match_valid_q <= 1'b0;
            match_capture_q <= 1'b0;
            event_any_q <= 1'b0;
            event_valid_q <= 1'b0;
            event_capture_q <= 1'b0;
            event_armed_q <= 1'b0;
            event_block_done_q <= 1'b0;
            event_block_id_q <= 16'd0;
            event_sample_offset_q <= 10'd0;
            trigger_mask_local_q <= trigger_mask[7:0];
            trigger_value_local_q <= trigger_value[7:0];
            fired <= 1'b0;
            complete <= 1'b0;
            trigger_block_id <= 16'd0;
            trigger_sample_offset <= 10'd0;
        end else begin
            match_vector_q <= match_vector;
            match_valid_q <= source_valid;
            match_capture_q <= capture_enable;
            trigger_mask_local_q <= trigger_mask[7:0];
            trigger_value_local_q <= trigger_value[7:0];
            event_any_q <= |event_vector;
            event_valid_q <= match_valid_q;
            event_capture_q <= match_capture_q;
            event_armed_q <= armed;
            event_block_done_q <= input_block_done;
            event_block_id_q <= completed_blocks;
            event_sample_offset_q <= {beat_index, first_event_index};

            if (match_capture_q && match_valid_q) begin
                previous_match <= match_vector_q[7];
                beat_index <= beat_index + 7'd1;
            end

            if (trigger_hit_now) begin
                fired <= 1'b1;
                trigger_block_id <= event_block_id_q;
                trigger_sample_offset <= event_sample_offset_q;
                trigger_block_pending <= 1'b1;
                post_remaining <= post_blocks;
            end

            if (input_block_done) begin
                completed_blocks <= completed_blocks + 16'd1;
                if (prefill_blocks != 2'd3) begin
                    prefill_blocks <= prefill_blocks + 2'd1;
                end
                beat_index <= 7'd0;
            end

            if (trigger_boundary_now) begin
                if (trigger_hit_now || trigger_block_pending) begin
                    trigger_block_pending <= 1'b0;
                    if (trigger_hit_now ? (post_blocks == 2'd0) :
                                          (post_remaining == 2'd0)) begin
                        complete <= 1'b1;
                    end else begin
                        post_active <= 1'b1;
                    end
                end else if (post_active) begin
                    if (post_remaining <= 2'd1) begin
                        post_remaining <= 2'd0;
                        post_active <= 1'b0;
                        complete <= 1'b1;
                    end else begin
                        post_remaining <= post_remaining - 2'd1;
                    end
                end
            end
        end
    end
endmodule

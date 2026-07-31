`timescale 1ns / 1ps

// Basic trigger detector for one channel-major IDES8 beat. The 16-bit
// mask/value interface stays fixed across 8/12/16-channel product builds;
// synthesis removes the unused high-channel comparisons.
module pb_lv9_sample_trigger_param_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer ENABLE_ANY_EDGE = 1,
    parameter integer ENABLE_RISE = 1,
    parameter integer ENABLE_FALL = 1,
    parameter integer STATIC_CONFIG_WHILE_ACTIVE = 0
) (
    input  wire                          clk,
    input  wire                          reset,
    input  wire                          clear,
    input  wire                          beat_valid,
    input  wire [(NUM_CHANNELS * 8)-1:0] channel_major,
    input  wire [2:0]                    trigger_mode,
    input  wire [15:0]                   trigger_mask,
    input  wire [15:0]                   trigger_value,
    output reg                           trigger_hit,
    output reg  [2:0]                    trigger_sample_index
);
    localparam [2:0] MODE_DISABLED = 3'd0;
    localparam [2:0] MODE_LEVEL    = 3'd1;
    localparam [2:0] MODE_EDGE     = 3'd2;
    localparam [2:0] MODE_RISE     = 3'd3;
    localparam [2:0] MODE_FALL     = 3'd4;
    localparam integer GROUPS = NUM_CHANNELS / 4;

    initial begin
        if ((NUM_CHANNELS != 8) &&
            (NUM_CHANNELS != 12) &&
            (NUM_CHANNELS != 16)) begin
            $error("NUM_CHANNELS must be 8, 12, or 16");
        end
    end

    reg [NUM_CHANNELS-1:0] static_mask_q;
    reg [NUM_CHANNELS-1:0] static_value_q;
    wire [NUM_CHANNELS-1:0] local_mask =
        (STATIC_CONFIG_WHILE_ACTIVE != 0) ? static_mask_q :
        trigger_mask[NUM_CHANNELS-1:0];
    wire [NUM_CHANNELS-1:0] local_value =
        (STATIC_CONFIG_WHILE_ACTIVE != 0) ? static_value_q :
        trigger_value[NUM_CHANNELS-1:0];
    wire [GROUPS-1:0] mask_group_any;

    wire [7:0] match_vector_d;
    genvar sample_index;
    genvar mask_group_index;
    genvar match_group_index;
    genvar lane_index;
    generate
        for (mask_group_index = 0; mask_group_index < GROUPS;
             mask_group_index = mask_group_index + 1) begin : gen_mask_group
            assign mask_group_any[mask_group_index] =
                |local_mask[mask_group_index*4 +: 4];
        end
        for (sample_index = 0; sample_index < 8;
             sample_index = sample_index + 1) begin : gen_sample
            wire [GROUPS-1:0] group_matches;
            for (match_group_index = 0; match_group_index < GROUPS;
                 match_group_index = match_group_index + 1)
                    begin : gen_match_group
                wire [3:0] lane_matches;
                for (lane_index = 0; lane_index < 4;
                     lane_index = lane_index + 1) begin : gen_lane
                    localparam integer CHANNEL =
                        match_group_index * 4 + lane_index;
                    assign lane_matches[lane_index] =
                        ~local_mask[CHANNEL] |
                        ~(channel_major[CHANNEL * 8 + sample_index] ^
                          local_value[CHANNEL]);
                end
                assign group_matches[match_group_index] = &lane_matches;
            end
            assign match_vector_d[sample_index] = &group_matches;
        end
    endgenerate
    wire config_has_mask = |mask_group_any;

    // Pipeline contract: a beat sampled with beat_valid at edge N produces
    // trigger_hit/index immediately after edge N+1. The intervening match
    // register keeps the NUM_CHANNELS-wide compare out of the event and
    // priority-encoder timing path.
    reg [7:0] match_vector_q;
    reg       match_valid_q;
    reg       match_level_q;
    reg       match_edge_q;
    reg       match_rise_q;
    reg       match_fall_q;
    reg       match_has_mask_q;
    reg [15:0] match_mask_q;
    reg [15:0] match_value_q;

    reg previous_match_q;
    reg history_valid_q;
    reg boundary_compatible_q;

    // Product control commits trigger configuration before arming capture.
    // Copy it beside the comparison tree while no beat is accepted so the
    // top-level configuration bus is not a long per-sample timing path.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            static_mask_q <= {NUM_CHANNELS{1'b0}};
            static_value_q <= {NUM_CHANNELS{1'b0}};
        end else if ((STATIC_CONFIG_WHILE_ACTIVE != 0) && !beat_valid) begin
            static_mask_q <= trigger_mask[NUM_CHANNELS-1:0];
            static_value_q <= trigger_value[NUM_CHANNELS-1:0];
        end
    end

    // A missing or incompatible prior beat suppresses only the sample-zero
    // boundary event. Transitions inside the current IDES8 beat remain valid.
    wire boundary_previous_match =
        boundary_compatible_q ? previous_match_q : match_vector_q[0];
    wire [7:0] previous_vector =
        {match_vector_q[6:0], boundary_previous_match};
    wire [7:0] level_events = match_vector_q;
    wire [7:0] edge_events = match_vector_q ^ previous_vector;
    wire [7:0] rise_events = match_vector_q & ~previous_vector;
    wire [7:0] fall_events = ~match_vector_q & previous_vector;

    wire [7:0] selected_events =
        ({8{match_level_q}} & level_events) |
        ({8{match_edge_q && (ENABLE_ANY_EDGE != 0)}} & edge_events) |
        ({8{match_rise_q && (ENABLE_RISE != 0)}} & rise_events) |
        ({8{match_fall_q && (ENABLE_FALL != 0)}} & fall_events);
    wire event_any = match_has_mask_q && (|selected_events);
    wire [2:0] first_event_index =
        selected_events[0] ? 3'd0 :
        selected_events[1] ? 3'd1 :
        selected_events[2] ? 3'd2 :
        selected_events[3] ? 3'd3 :
        selected_events[4] ? 3'd4 :
        selected_events[5] ? 3'd5 :
        selected_events[6] ? 3'd6 : 3'd7;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            match_vector_q <= 8'd0;
            match_valid_q <= 1'b0;
            match_level_q <= 1'b0;
            match_edge_q <= 1'b0;
            match_rise_q <= 1'b0;
            match_fall_q <= 1'b0;
            match_has_mask_q <= 1'b0;
            match_mask_q <= 16'd0;
            match_value_q <= 16'd0;
            previous_match_q <= 1'b0;
            history_valid_q <= 1'b0;
            boundary_compatible_q <= 1'b0;
            trigger_hit <= 1'b0;
            trigger_sample_index <= 3'd0;
        end else if (clear) begin
            // match_valid_q/history_valid_q gate every retained payload
            // register below. Leaving those payload values untouched avoids
            // putting the session clear on the compare-vector data mux.
            match_valid_q <= 1'b0;
            history_valid_q <= 1'b0;
            boundary_compatible_q <= 1'b0;
            trigger_hit <= 1'b0;
            trigger_sample_index <= 3'd0;
        end else begin
            match_valid_q <= beat_valid;
            if (beat_valid) begin
                match_vector_q <= match_vector_d;
                match_level_q <= trigger_mode == MODE_LEVEL;
                match_edge_q <= trigger_mode == MODE_EDGE;
                match_rise_q <= trigger_mode == MODE_RISE;
                match_fall_q <= trigger_mode == MODE_FALL;
                match_has_mask_q <= config_has_mask;
                match_mask_q <= trigger_mask;
                match_value_q <= trigger_value;
                // Precompute configuration compatibility for the incoming
                // beat. match_mask/value retain the most recently accepted
                // beat across valid gaps, while match_valid_q identifies the
                // immediately preceding pipeline beat.
                boundary_compatible_q <=
                    (match_valid_q || history_valid_q) &&
                    ((STATIC_CONFIG_WHILE_ACTIVE != 0) ?
                        // Product control commits configuration before its
                        // later arm transaction, so accepted beat history is
                        // already in the same configuration epoch.
                        1'b1 :
                        (match_mask_q == trigger_mask &&
                         match_value_q == trigger_value));
            end

            trigger_hit <= match_valid_q && event_any;
            if (match_valid_q && event_any)
                trigger_sample_index <= first_event_index;

            // Tracking is independent of trigger mode so an armed edge mode
            // sees the real sample immediately preceding the current beat.
            if (match_valid_q) begin
                previous_match_q <= match_vector_q[7];
                history_valid_q <= 1'b1;
            end
        end
    end
endmodule

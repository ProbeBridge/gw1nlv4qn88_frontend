`timescale 1ns / 1ps

// Streaming trigger detector for one four-channel IDES8 beat. The detector
// never gates capture: it only latches one hit for the current raw-ring block
// and raises a sticky fired status. Exact sample location is reconstructed by
// the host from the marked E3 block.
module pb_stream_trigger_8ch_20260720 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        sample_accept,
    input  wire [31:0] channel_major,
    input  wire        input_block_done,

    input  wire        trigger_enable,
    input  wire [1:0]  trigger_mode,
    input  wire [3:0]  trigger_mask,
    input  wire [3:0]  trigger_value,
    input  wire        arm_event,
    input  wire        ack_event,

    output reg         armed,
    output reg         fired,
    output reg         block_triggered
);
    wire [7:0] match_vector;
    genvar sample_index;
    generate
        for (sample_index = 0; sample_index < 8;
             sample_index = sample_index + 1) begin : gen_sample_match
            wire [3:0] sample_bits = {
                channel_major[24 + sample_index],
                channel_major[16 + sample_index],
                channel_major[8 + sample_index],
                channel_major[sample_index]
            };
            assign match_vector[sample_index] =
                (((sample_bits ^ trigger_value) & trigger_mask) == 4'd0);
        end
    endgenerate

    reg previous_match;
    reg arm_pending;
    wire [7:0] previous_vector = {match_vector[6:0], previous_match};
    wire [7:0] level_events = match_vector;
    wire [7:0] rising_events = match_vector & ~previous_vector;
    wire [7:0] falling_events = ~match_vector & previous_vector;
    wire [7:0] event_vector = (trigger_mode == 2'b01) ? rising_events :
                              (trigger_mode == 2'b10) ? falling_events :
                                                       level_events;
    wire config_legal = trigger_enable && (trigger_mode != 2'b11) &&
                        (trigger_mask != 4'd0);
    // ARM becomes active only at the next source-block boundary. The ring can
    // accept samples 0..7 of the new block while input_block_done is still
    // high, so boundary qualification participates directly in trigger_hit.
    wire boundary_arm = input_block_done && config_legal &&
                        (arm_pending || arm_event);
    wire trigger_hit = sample_accept && (armed || boundary_arm) &&
                       (|event_vector);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            previous_match <= 1'b0;
            arm_pending <= 1'b0;
            armed <= 1'b0;
            fired <= 1'b0;
            block_triggered <= 1'b0;
        end else if (clear) begin
            previous_match <= 1'b0;
            arm_pending <= 1'b0;
            armed <= 1'b0;
            fired <= 1'b0;
            block_triggered <= 1'b0;
        end else begin
            // Track the live signal while disarmed so the first post-ARM edge
            // has the correct preceding sample.
            if (sample_accept)
                previous_match <= match_vector[7];

            // input_block_done is still high when the ring can accept sample
            // zero of the following block. Preserve a hit from that new beat;
            // the slot-tag writer samples the old latch on this same edge.
            if (trigger_hit)
                block_triggered <= 1'b1;
            else if (input_block_done)
                block_triggered <= 1'b0;

            // A real sample event wins if ACK arrives on the same edge.
            if (trigger_hit) begin
                arm_pending <= 1'b0;
                armed <= 1'b0;
                fired <= 1'b1;
            end else if (ack_event) begin
                arm_pending <= 1'b0;
                armed <= 1'b0;
                fired <= 1'b0;
            end else if (boundary_arm) begin
                arm_pending <= 1'b0;
                armed <= 1'b1;
            end else if (arm_event) begin
                arm_pending <= config_legal;
                armed <= 1'b0;
                fired <= 1'b0;
            end
        end
    end
endmodule

// Eight raw-ring slot tags. A tag is written after input_block_done, while the
// slot is still producer-owned, and remains unchanged until that slot is
// returned by the encoder. The producer pointer is published only at the later
// block_commit edge, so this two-flop metadata CDC settles before ownership can
// reach the fast-domain consumer.
module pb_trigger_slot_tags_8_20260720 (
    input  wire       cap_clk,
    input  wire       fast_clk,
    input  wire       cap_reset,
    input  wire       fast_reset,
    input  wire       cap_clear,
    input  wire       input_block_done,
    input  wire [2:0] next_capture_slot,
    input  wire       block_triggered,
    output reg  [7:0] slot_trigger_fast
);
    reg [7:0] slot_trigger_cap;
    reg [7:0] slot_trigger_fast_meta;
    wire [2:0] completed_slot = next_capture_slot - 3'd1;

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            slot_trigger_cap <= 8'd0;
        else if (cap_clear)
            slot_trigger_cap <= 8'd0;
        else if (input_block_done)
            slot_trigger_cap[completed_slot] <= block_triggered;
    end

    always @(posedge fast_clk or posedge fast_reset) begin
        if (fast_reset) begin
            slot_trigger_fast_meta <= 8'd0;
            slot_trigger_fast <= 8'd0;
        end else begin
            slot_trigger_fast_meta <= slot_trigger_cap;
            slot_trigger_fast <= slot_trigger_fast_meta;
        end
    end
endmodule

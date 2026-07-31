`timescale 1ns / 1ps

// Capture-ring integration probe for the 8/12/16-channel LV9 architecture.
// Every physical four-channel group captures in lockstep. channel_enable is
// descriptor metadata; the parallel rings still retain all physical lanes so
// no group can advance to a different slot.
module pb_lv9_capture_ring_probe_param_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer KEEP_GROUP_CHECKSUMS = 1,
    parameter integer KEEP_INTEGRITY_CHECKS = 1,
    parameter integer EXTERNAL_ENCODER_BACKEND = 0,
    parameter integer PREQUALIFIED_INGRESS = 0,
    parameter integer STATIC_TRIGGER_CONFIG = 0,
    parameter integer USE_PHASE_BSRAM_RING = 0
) (
    input  wire                          cap_clk,
    input  wire                          enc_clk,
    input  wire                          cap_reset,
    input  wire                          enc_reset,
    input  wire                          cap_clear,
    input  wire                          enc_clear,

    input  wire                          capture_enable,
    input  wire                          source_valid,
    input  wire                          source_select,
    input  wire [NUM_CHANNELS-1:0]       channel_enable,
    input  wire [NUM_CHANNELS*8-1:0]     channel_major,

    input  wire [2:0]                    trigger_mode,
    input  wire [15:0]                   trigger_mask,
    input  wire [15:0]                   trigger_value,

    output wire                          cap_sample_accept,
    output reg                           cap_block_start_pulse,
    output reg  [2:0]                    cap_started_slot,
    output reg                           cap_block_commit_pulse,
    output reg  [15:0]                   cap_committed_block_id,
    output reg  [2:0]                    cap_committed_slot,
    output reg                           cap_committed_trigger,
    output reg                           cap_slot_release_pulse,
    output reg  [2:0]                    cap_released_slot,
    output wire [7:0]                    cap_slot_busy,
    output wire                          cap_capacity_stop,
    output wire                          cap_error,

    output reg                           enc_block_claim_pulse,
    output reg                           enc_scan_done_pulse,
    output wire                          enc_block_release_pulse,
    output reg  [15:0]                   enc_active_block_id,
    output reg  [15:0]                   enc_active_channel_mask,
    output reg                           enc_active_trigger,
    output reg                           enc_active_source,
    output reg  [2:0]                    enc_active_slot,
    output reg  [(NUM_CHANNELS/4)*36-1:0] enc_group_checksums,
    output reg  [35:0]                   enc_scan_checksum,
    output wire                          enc_busy,
    output wire                          enc_empty,
    output wire                          enc_error,

    output wire                          backend_desc_valid,
    input  wire                          backend_desc_ready,
    output wire [15:0]                   backend_block_id,
    output wire [15:0]                   backend_channel_mask,
    output wire                          backend_trigger,
    output wire                          backend_source,
    output wire [3:0]                    backend_group_mask,
    output wire [2:0]                    backend_slot,
    output wire                          backend_owner_active,
    output wire [3:0]                    backend_group_pending_mask,
    input  wire                          backend_group_done_valid,
    input  wire [3:0]                    backend_group_done_mask,
    input  wire [(NUM_CHANNELS/4)-1:0]   backend_ring_rd_en,
    input  wire [(NUM_CHANNELS/4)*10-1:0] backend_ring_rd_addr,
    output wire [(NUM_CHANNELS/4)*36-1:0] backend_ring_rd_data,
    output wire [(NUM_CHANNELS/4)-1:0]   backend_ring_rd_valid,
    output wire [(NUM_CHANNELS/4)-1:0]   backend_ring_rd_ready,
    input  wire [(NUM_CHANNELS/4)-1:0]   backend_ring_stat_rd_en,
    input  wire [(NUM_CHANNELS/4)*3-1:0] backend_ring_stat_rd_slot,
    output wire [(NUM_CHANNELS/4)*24-1:0] backend_ring_stat_rd_data,
    output wire [(NUM_CHANNELS/4)-1:0]   backend_ring_stat_rd_valid,
    output wire [(NUM_CHANNELS/4)-1:0]   backend_ring_stat_rd_ready
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam [3:0] GROUP_MASK = 4'hf >> (4-GROUPS);

    // Separate names keep session-clear ownership explicit. The wide payload
    // registers below no longer use these controls; only the small valid,
    // pointer, metadata, and ownership state is cleared synchronously.
    wire cap_clear_ingress_q = cap_clear;
    wire cap_clear_ring_q = cap_clear;
    wire cap_clear_observe_q = cap_clear;
    wire cap_clear_trigger_q = cap_clear;
    wire cap_clear_metadata_q = cap_clear;
    wire cap_clear_descriptor_q = cap_clear;
    wire cap_clear_owner_q = cap_clear;

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display("ERROR capture ring probe: NUM_CHANNELS must be 8, 12, or 16");
            $finish;
        end
        if (USE_PHASE_BSRAM_RING != 0 &&
            (NUM_CHANNELS != 8 || EXTERNAL_ENCODER_BACKEND == 0)) begin
            $display("ERROR capture ring probe: phase BSRAM ring requires 8 channels and the external encoder backend");
            $finish;
        end
    end
`endif

    wire [15:0] channel_mask_16 = {
        {(16-NUM_CHANNELS){1'b0}}, channel_enable};
    reg [15:0] channel_mask_cfg_q;

    wire [GROUPS-1:0] ring_input_block_done;
    wire [GROUPS-1:0] ring_block_commit;
    wire [GROUPS*3-1:0] ring_capture_slot;
    wire [GROUPS-1:0] ring_sample_accept;
    wire [GROUPS-1:0] ring_capacity_stop;
    wire [GROUPS-1:0] ring_error;
    wire [GROUPS-1:0] ring_fast_rd_en;
    wire [GROUPS*10-1:0] ring_fast_rd_addr;
    wire [GROUPS-1:0] scan_ring_rd_en;
    wire [GROUPS*10-1:0] scan_ring_rd_addr;
    wire [GROUPS*36-1:0] ring_fast_rd_data;
    wire [GROUPS-1:0] ring_fast_rd_valid;
    wire [GROUPS-1:0] ring_fast_rd_ready;
    wire [GROUPS-1:0] ring_stat_rd_en;
    wire [GROUPS*3-1:0] ring_stat_rd_slot;
    wire [GROUPS*24-1:0] ring_stat_rd_data;
    wire [GROUPS-1:0] ring_stat_rd_valid;
    wire [GROUPS-1:0] ring_stat_rd_ready;
    wire [GROUPS*3-1:0] ring_block_commit_slot;
    wire [35:0] unused_selected_data;
    wire unused_selected_valid;

    reg [7:0] slot_busy_q;
    assign cap_slot_busy = slot_busy_q;

    reg [NUM_CHANNELS*8-1:0] ring_channel_major_q;
    reg [NUM_CHANNELS*8-1:0] previous_channel_major_q;
    reg [NUM_CHANNELS-1:0] ring_byte_changed_q;
    reg ring_source_valid_q;
    reg [6:0] input_beat_index_q;
    reg input_block_start_q;
    reg input_block_last_q;
    reg input_start_source_q;
    reg [15:0] input_start_channel_mask_q;
    reg [2:0] capture_slot_q;
    reg [7:0] capture_slot_oh_q;
    reg [2:0] ring_expected_slot_q;
    reg capture_stopped_q;
    reg next_slot_owned_q;
    reg stop_loaded_last_q;
    reg [3:0] release_seen_q;
    reg [3:0] release_count_cap_q;
    reg [7:0] release_slot_oh_q;
    reg release_schedule_q;
    reg release_apply_q;
    wire [4:0] cap_consumer_count;
    wire [3:0] release_reserved =
        release_seen_q +
        {3'd0, release_apply_q} +
        {3'd0, release_schedule_q};
    wire release_issue_next =
        release_reserved != release_count_cap_q;
    wire [2:0] release_slot_cap = release_seen_q[2:0];
    wire [7:0] active_release_mask =
        release_apply_q ? release_slot_oh_q : 8'd0;
    wire [7:0] slot_busy_after_release =
        slot_busy_q & ~active_release_mask;
    wire [7:0] next_slot_oh = {
        capture_slot_oh_q[6:0], capture_slot_oh_q[7]
    };
    wire [2:0] next_slot_index = capture_slot_q + 3'd1;
    wire [2:0] release_slot_index_after_apply =
        release_seen_q[2:0] + {2'd0, release_apply_q};
    wire release_frees_next_slot_now =
        release_apply_q &&
        release_seen_q[2:0] == next_slot_index;
    wire release_frees_next_slot_before_final =
        release_schedule_q &&
        release_slot_index_after_apply == next_slot_index;

    // Ingress is a one-word lookahead stage. A full-ring decision can discard
    // that lookahead after the current block's last beat without feeding the
    // slot scoreboard back into the wide data/change register enables.
    wire input_stage_load = (PREQUALIFIED_INGRESS != 0) ?
        source_valid :
        source_valid && capture_enable && (|channel_enable);
    wire input_stage_valid =
        input_stage_load && !capture_stopped_q;
    wire ring_fire = ring_source_valid_q;
    wire input_stage_is_last =
        input_stage_valid && input_beat_index_q == 7'd127;
    wire next_slot_owned_after_release =
        |(slot_busy_after_release & next_slot_oh);
    wire stop_after_last = stop_loaded_last_q;
    wire input_stage_accept =
        input_stage_valid && !stop_after_last;

    wire [NUM_CHANNELS-1:0] input_byte_changed;
    genvar channel_index;
    generate
        for (channel_index = 0; channel_index < NUM_CHANNELS;
             channel_index = channel_index + 1) begin : gen_byte_change
            assign input_byte_changed[channel_index] =
                channel_major[channel_index*8 +: 8] !=
                previous_channel_major_q[channel_index*8 +: 8];
        end
    endgenerate

    // These are payload/look-behind registers. Their valid/control pipeline
    // is cleared independently, so resetting the data only adds a wide clear
    // mux and global-clear fanout without changing observable behavior.
    always @(posedge cap_clk) begin
        if (input_stage_load) begin
            ring_channel_major_q <= channel_major;
            ring_byte_changed_q <= input_byte_changed;
            previous_channel_major_q <= channel_major;
        end
    end

    // Product integration only changes channel selection while capture is
    // inactive. Keep a local metadata leaf so the static control bus is not
    // part of the per-sample ingress path.
    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            channel_mask_cfg_q <= 16'd0;
        else if (cap_clear_ingress_q)
            channel_mask_cfg_q <= 16'd0;
        else
            channel_mask_cfg_q <= channel_mask_16;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            ring_source_valid_q <= 1'b0;
            input_beat_index_q <= 7'd0;
            input_block_start_q <= 1'b0;
            input_block_last_q <= 1'b0;
            capture_slot_q <= 3'd0;
            capture_slot_oh_q <= 8'b00000001;
            ring_expected_slot_q <= 3'd0;
            capture_stopped_q <= 1'b0;
            next_slot_owned_q <= 1'b0;
            stop_loaded_last_q <= 1'b0;
        end else if (cap_clear_ingress_q) begin
            ring_source_valid_q <= 1'b0;
            input_beat_index_q <= 7'd0;
            input_block_start_q <= 1'b0;
            input_block_last_q <= 1'b0;
            capture_slot_q <= 3'd0;
            capture_slot_oh_q <= 8'b00000001;
            ring_expected_slot_q <= 3'd0;
            capture_stopped_q <= 1'b0;
            next_slot_owned_q <= 1'b0;
            stop_loaded_last_q <= 1'b0;
        end else begin
            ring_source_valid_q <= input_stage_accept;
            input_block_start_q <=
                input_stage_accept && input_beat_index_q == 7'd0;
            input_block_last_q <=
                input_stage_accept && input_beat_index_q == 7'd127;
            ring_expected_slot_q <= capture_slot_q;
            next_slot_owned_q <= next_slot_owned_after_release;
            stop_loaded_last_q <=
                input_stage_is_last &&
                next_slot_owned_q &&
                !release_frees_next_slot_now &&
                !release_frees_next_slot_before_final;
            if (input_stage_accept) begin
                if (input_beat_index_q == 7'd127)
                    input_beat_index_q <= 7'd0;
                else
                    input_beat_index_q <= input_beat_index_q + 7'd1;
            end

            if (input_block_last_q) begin
                capture_slot_q <= capture_slot_q + 3'd1;
                capture_slot_oh_q <= next_slot_oh;
            end
            if (stop_after_last) begin
                capture_stopped_q <= 1'b1;
            end
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            input_start_source_q <= 1'b0;
            input_start_channel_mask_q <= 16'd0;
        end else if (cap_clear_ingress_q) begin
            input_start_source_q <= 1'b0;
            input_start_channel_mask_q <= 16'd0;
        end else if (PREQUALIFIED_INGRESS != 0) begin
            // Product control freezes source and channel selection while
            // capture is active, so these are block metadata leaves rather
            // than part of the per-beat valid/counter cone.
            input_start_source_q <= source_select;
            input_start_channel_mask_q <= channel_mask_cfg_q;
        end else if (input_stage_accept &&
                     input_beat_index_q == 7'd0) begin
            input_start_source_q <= source_select;
            input_start_channel_mask_q <= channel_mask_16;
        end
    end

    assign ring_stat_rd_en = (EXTERNAL_ENCODER_BACKEND != 0) ?
        backend_ring_stat_rd_en : {GROUPS{1'b0}};
    assign ring_stat_rd_slot = (EXTERNAL_ENCODER_BACKEND != 0) ?
        backend_ring_stat_rd_slot : {(GROUPS*3){1'b0}};

    generate
        if (USE_PHASE_BSRAM_RING != 0) begin : gen_phase_ring_bank
            for (channel_index = 0; channel_index < GROUPS;
                 channel_index = channel_index + 1) begin : gen_phase_group
                wire [31:0] phase_raw_data;
                wire [23:0] phase_stats_data;

                pb_lv9_phase_bsram_ring_4ch_8slot_20260731 #(
                    .KEEP_SCHEDULER_CHECKS(KEEP_INTEGRITY_CHECKS)
                ) u_phase_ring (
                    .cap_clk(cap_clk),
                    .fast_clk(enc_clk),
                    .cap_reset(cap_reset),
                    .fast_reset(enc_reset),
                    .cap_clear(cap_clear_ring_q),
                    .fast_clear(enc_clear),
                    .capture_enable(1'b1),
                    .slot_available(1'b1),
                    .next_block_permit(1'b1),
                    .channel_enable(4'hf),
                    .source_valid(ring_fire),
                    .sample_major_group(
                        ring_channel_major_q[channel_index*32 +: 32]),
                    .byte_changed(
                        ring_byte_changed_q[channel_index*4 +: 4]),
                    .input_block_done(
                        ring_input_block_done[channel_index]),
                    .block_commit(ring_block_commit[channel_index]),
                    .block_commit_slot(
                        ring_block_commit_slot[channel_index*3 +: 3]),
                    .capture_slot(
                        ring_capture_slot[channel_index*3 +: 3]),
                    .sample_accept(ring_sample_accept[channel_index]),
                    .capacity_stop(ring_capacity_stop[channel_index]),
                    .error(ring_error[channel_index]),
                    .raw_rd_en(ring_fast_rd_en[channel_index]),
                    .raw_rd_slot(
                        ring_fast_rd_addr[channel_index*10 + 7 +: 3]),
                    .raw_rd_channel(
                        ring_fast_rd_addr[channel_index*10 + 5 +: 2]),
                    .raw_rd_word(
                        ring_fast_rd_addr[channel_index*10 +: 5]),
                    .raw_rd_ready(ring_fast_rd_ready[channel_index]),
                    .raw_rd_data(phase_raw_data),
                    .raw_rd_valid(ring_fast_rd_valid[channel_index]),
                    .stats_rd_en(ring_stat_rd_en[channel_index]),
                    .stats_rd_slot(
                        ring_stat_rd_slot[channel_index*3 +: 3]),
                    .stats_rd_ready(ring_stat_rd_ready[channel_index]),
                    .stats_rd_data(phase_stats_data),
                    .stats_rd_valid(ring_stat_rd_valid[channel_index])
                );

                assign ring_fast_rd_data[channel_index*36 +: 36] =
                    {4'd0, phase_raw_data};
                assign ring_stat_rd_data[channel_index*24 +: 24] =
                    phase_stats_data;
            end
            assign unused_selected_data = 36'd0;
            assign unused_selected_valid = 1'b0;
        end else begin : gen_legacy_ring_bank
            pb_lv9_cm_ring_bank_param_20260730 #(
                .NUM_CHANNELS(NUM_CHANNELS),
                .PREQUALIFIED_SOURCE(1),
                .KEEP_SCHEDULER_CHECKS(KEEP_INTEGRITY_CHECKS),
                .REGISTER_SOURCE(1)
            ) u_ring_bank (
                .cap_clk(cap_clk),
                .fast_clk(enc_clk),
                .cap_reset(cap_reset),
                .fast_reset(enc_reset),
                .cap_clear(cap_clear_ring_q),
                .fast_clear(enc_clear),
                .capture_enable(1'b1),
                .slot_available({GROUPS{1'b1}}),
                .next_block_permit({GROUPS{1'b1}}),
                .channel_enable({NUM_CHANNELS{1'b1}}),
                .source_valid(ring_fire),
                .channel_major(ring_channel_major_q),
                .byte_changed(ring_byte_changed_q),
                .input_block_done(ring_input_block_done),
                .block_commit(ring_block_commit),
                .capture_slot(ring_capture_slot),
                .sample_accept(ring_sample_accept),
                .capacity_stop(ring_capacity_stop),
                .error(ring_error),
                .fast_rd_en(ring_fast_rd_en),
                .fast_rd_addr(ring_fast_rd_addr),
                .fast_rd_data(ring_fast_rd_data),
                .fast_rd_valid(ring_fast_rd_valid),
                .fast_rd_group_sel(2'd0),
                .fast_rd_selected_data(unused_selected_data),
                .fast_rd_selected_valid(unused_selected_valid)
            );
            assign ring_fast_rd_ready = {GROUPS{1'b1}};
            assign ring_stat_rd_data = {(GROUPS*24){1'b0}};
            assign ring_stat_rd_valid = {GROUPS{1'b0}};
            assign ring_stat_rd_ready = {GROUPS{1'b1}};
            for (channel_index = 0; channel_index < GROUPS;
                 channel_index = channel_index + 1) begin : gen_commit_slot
                assign ring_block_commit_slot[
                    channel_index*3 +: 3] =
                    ring_capture_slot[channel_index*3 +: 3] - 3'd1;
            end
        end
    endgenerate

    reg [GROUPS-1:0] ring_accept_obs_q;
    reg ring_fire_obs_q;
    wire all_input_block_done = &ring_input_block_done;
    wire any_input_block_done = |ring_input_block_done;
    wire all_block_commit = &ring_block_commit;
    wire any_block_commit = |ring_block_commit;
    wire block_done_event = ring_input_block_done[0];
    wire block_commit_event = ring_block_commit[0];
    wire accept_mismatch_observed =
        |(ring_accept_obs_q ^ {GROUPS{ring_fire_obs_q}});
    assign cap_sample_accept = input_stage_accept;

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            ring_accept_obs_q <= {GROUPS{1'b0}};
            ring_fire_obs_q <= 1'b0;
        end else if (cap_clear_observe_q) begin
            ring_accept_obs_q <= {GROUPS{1'b0}};
            ring_fire_obs_q <= 1'b0;
        end else begin
            ring_accept_obs_q <= ring_sample_accept;
            ring_fire_obs_q <= ring_fire;
        end
    end

    wire trigger_hit;
    wire [2:0] unused_trigger_sample_index;
    pb_lv9_sample_trigger_param_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .STATIC_CONFIG_WHILE_ACTIVE(STATIC_TRIGGER_CONFIG)
    ) u_trigger (
        .clk(cap_clk),
        .reset(cap_reset),
        .clear(cap_clear_trigger_q),
        .beat_valid(ring_fire),
        .channel_major(ring_channel_major_q),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .trigger_hit(trigger_hit),
        .trigger_sample_index(unused_trigger_sample_index)
    );

    reg block_tracking_q;
    reg block_source_q;
    reg [15:0] block_channel_mask_q;
    reg tracking_start_valid_q;
    reg tracking_start_source_q;
    reg [15:0] tracking_start_channel_mask_q;
    reg [15:0] next_block_id_q;
    reg [1:0] trigger_valid_pipe_q;
    reg [1:0] trigger_start_pipe_q;
    reg [1:0] trigger_last_pipe_q;
    reg trigger_block_accum_q;
    reg trigger_one_shot_seen_q;
    reg trigger_mode_active_q;
    wire trigger_hit_first =
        trigger_hit && !trigger_one_shot_seen_q;
    wire trigger_result_event =
        trigger_valid_pipe_q[1] && trigger_last_pipe_q[1];
    wire trigger_result_value =
        trigger_block_accum_q | trigger_hit_first;

    reg metadata_valid_q;
    reg [15:0] metadata_block_id_q;
    reg [15:0] metadata_channel_mask_q;
    reg metadata_trigger_q;
    reg metadata_trigger_ready_q;
    reg metadata_source_q;
    reg [2:0] metadata_slot_q;

    reg desc_stage_valid_q;
    reg [15:0] desc_stage_block_id_q;
    reg [15:0] desc_stage_channel_mask_q;
    reg desc_stage_trigger_q;
    reg desc_stage_source_q;
    reg [2:0] desc_stage_slot_q;

    reg desc_pending_valid_q;
    reg [15:0] desc_block_id_q;
    reg [15:0] desc_channel_mask_q;
    reg desc_trigger_q;
    reg desc_source_q;
    reg [2:0] desc_slot_q;

    wire cap_desc_ready;
    wire cap_desc_full;
    wire cap_desc_take = desc_pending_valid_q && cap_desc_ready;
    wire desc_stage_to_tx =
        desc_stage_valid_q && !desc_pending_valid_q;
    wire desc_stage_accept =
        !desc_stage_valid_q || desc_stage_to_tx;

    wire enc_desc_valid;
    wire enc_desc_ready;
    wire [15:0] enc_desc_block_id;
    wire [15:0] enc_desc_channel_mask;
    wire enc_desc_trigger;
    wire enc_desc_source;
    wire [3:0] enc_desc_group_mask;
    wire [2:0] enc_desc_slot;
    wire enc_owner_active;
    reg enc_group_done_valid_q;
    reg [3:0] enc_group_done_mask_q;
    wire [3:0] enc_group_pending_mask;
    wire desc_enc_release_pulse;
    wire desc_group_done_valid =
        (EXTERNAL_ENCODER_BACKEND != 0) ?
            backend_group_done_valid : enc_group_done_valid_q;
    wire [3:0] desc_group_done_mask =
        (EXTERNAL_ENCODER_BACKEND != 0) ?
            backend_group_done_mask : enc_group_done_mask_q;

    assign backend_desc_valid = enc_desc_valid;
    assign backend_block_id = enc_desc_block_id;
    assign backend_channel_mask = enc_desc_channel_mask;
    assign backend_trigger = enc_desc_trigger;
    assign backend_source = enc_desc_source;
    assign backend_group_mask = enc_desc_group_mask;
    assign backend_slot = enc_desc_slot;
    assign backend_owner_active = enc_owner_active;
    assign backend_group_pending_mask = enc_group_pending_mask;
    assign backend_ring_rd_data = ring_fast_rd_data;
    assign backend_ring_rd_valid = ring_fast_rd_valid;
    assign backend_ring_rd_ready = ring_fast_rd_ready;
    assign backend_ring_stat_rd_data = ring_stat_rd_data;
    assign backend_ring_stat_rd_valid = ring_stat_rd_valid;
    assign backend_ring_stat_rd_ready = ring_stat_rd_ready;

    wire cap_reset_n = !(cap_reset || cap_clear_descriptor_q);
    wire enc_reset_n = !(enc_reset || enc_clear);
    pb_lv9_block_desc_cdc_20260730 #(
        .DEPTH(8)
    ) u_descriptor_cdc (
        .cap_clk(cap_clk),
        .cap_reset_n(cap_reset_n),
        .cap_desc_valid(desc_pending_valid_q),
        .cap_desc_ready(cap_desc_ready),
        .cap_block_id(desc_block_id_q),
        .cap_channel_mask(desc_channel_mask_q),
        .cap_trigger(desc_trigger_q),
        .cap_source(desc_source_q),
        .cap_group_mask(GROUP_MASK),
        .cap_slot(desc_slot_q),
        .cap_full(cap_desc_full),
        .cap_consumer_count(cap_consumer_count),
        .enc_clk(enc_clk),
        .enc_reset_n(enc_reset_n),
        .enc_desc_valid(enc_desc_valid),
        .enc_desc_ready(enc_desc_ready),
        .enc_block_id(enc_desc_block_id),
        .enc_channel_mask(enc_desc_channel_mask),
        .enc_trigger(enc_desc_trigger),
        .enc_source(enc_desc_source),
        .enc_group_mask(enc_desc_group_mask),
        .enc_slot(enc_desc_slot),
        .enc_owner_active(enc_owner_active),
        .enc_group_done_valid(desc_group_done_valid),
        .enc_group_done_mask(desc_group_done_mask),
        .enc_group_pending_mask(enc_group_pending_mask),
        .enc_release_pulse(desc_enc_release_pulse),
        .enc_empty(enc_empty)
    );
    assign enc_block_release_pulse = desc_enc_release_pulse;

    reg cap_error_q;
    reg accept_mismatch_q;
    reg done_mismatch_q;
    reg commit_mismatch_q;
    reg commit_slot_mismatch_q;
    reg slot_mismatch_q;
    reg ownership_error_q;
    integer cap_group;
    reg cap_slot_mismatch;
    reg cap_commit_slot_mismatch;
    always @* begin
        cap_slot_mismatch = 1'b0;
        cap_commit_slot_mismatch = 1'b0;
        for (cap_group = 0; cap_group < GROUPS;
             cap_group = cap_group + 1) begin
            if (ring_capture_slot[cap_group*3 +: 3] !=
                ((USE_PHASE_BSRAM_RING != 0) ?
                    capture_slot_q : ring_expected_slot_q))
                cap_slot_mismatch = 1'b1;
            if ((USE_PHASE_BSRAM_RING != 0) &&
                ring_block_commit[cap_group] &&
                ring_block_commit_slot[cap_group*3 +: 3] !=
                    metadata_slot_q)
                cap_commit_slot_mismatch = 1'b1;
        end
    end

    wire block_start_event = input_block_start_q;
    wire [2:0] completed_slot = capture_slot_q - 3'd1;

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            block_tracking_q <= 1'b0;
            block_source_q <= 1'b0;
            block_channel_mask_q <= 16'd0;
            tracking_start_valid_q <= 1'b0;
            tracking_start_source_q <= 1'b0;
            tracking_start_channel_mask_q <= 16'd0;
            next_block_id_q <= 16'd0;
            trigger_valid_pipe_q <= 2'b00;
            trigger_start_pipe_q <= 2'b00;
            trigger_last_pipe_q <= 2'b00;
            trigger_block_accum_q <= 1'b0;
            trigger_one_shot_seen_q <= 1'b0;
            trigger_mode_active_q <= 1'b0;
            metadata_valid_q <= 1'b0;
            metadata_block_id_q <= 16'd0;
            metadata_channel_mask_q <= 16'd0;
            metadata_trigger_q <= 1'b0;
            metadata_trigger_ready_q <= 1'b0;
            metadata_source_q <= 1'b0;
            metadata_slot_q <= 3'd0;
            desc_stage_valid_q <= 1'b0;
            desc_stage_block_id_q <= 16'd0;
            desc_stage_channel_mask_q <= 16'd0;
            desc_stage_trigger_q <= 1'b0;
            desc_stage_source_q <= 1'b0;
            desc_stage_slot_q <= 3'd0;
            desc_pending_valid_q <= 1'b0;
            desc_block_id_q <= 16'd0;
            desc_channel_mask_q <= 16'd0;
            desc_trigger_q <= 1'b0;
            desc_source_q <= 1'b0;
            desc_slot_q <= 3'd0;
            cap_block_start_pulse <= 1'b0;
            cap_started_slot <= 3'd0;
            cap_block_commit_pulse <= 1'b0;
            cap_committed_block_id <= 16'd0;
            cap_committed_slot <= 3'd0;
            cap_committed_trigger <= 1'b0;
            cap_error_q <= 1'b0;
            accept_mismatch_q <= 1'b0;
            done_mismatch_q <= 1'b0;
            commit_mismatch_q <= 1'b0;
            commit_slot_mismatch_q <= 1'b0;
            slot_mismatch_q <= 1'b0;
        end else if (cap_clear_metadata_q) begin
            block_tracking_q <= 1'b0;
            block_source_q <= 1'b0;
            block_channel_mask_q <= 16'd0;
            tracking_start_valid_q <= 1'b0;
            tracking_start_source_q <= 1'b0;
            tracking_start_channel_mask_q <= 16'd0;
            next_block_id_q <= 16'd0;
            trigger_valid_pipe_q <= 2'b00;
            trigger_start_pipe_q <= 2'b00;
            trigger_last_pipe_q <= 2'b00;
            trigger_block_accum_q <= 1'b0;
            trigger_one_shot_seen_q <= 1'b0;
            trigger_mode_active_q <= 1'b0;
            metadata_valid_q <= 1'b0;
            metadata_trigger_ready_q <= 1'b0;
            desc_stage_valid_q <= 1'b0;
            desc_pending_valid_q <= 1'b0;
            cap_block_start_pulse <= 1'b0;
            cap_block_commit_pulse <= 1'b0;
            cap_error_q <= 1'b0;
            accept_mismatch_q <= 1'b0;
            done_mismatch_q <= 1'b0;
            commit_mismatch_q <= 1'b0;
            commit_slot_mismatch_q <= 1'b0;
            slot_mismatch_q <= 1'b0;
        end else begin
            accept_mismatch_q <=
                (KEEP_INTEGRITY_CHECKS != 0) &&
                accept_mismatch_observed;
            done_mismatch_q <=
                (KEEP_INTEGRITY_CHECKS != 0) &&
                any_input_block_done && !all_input_block_done;
            commit_mismatch_q <=
                (KEEP_INTEGRITY_CHECKS != 0) &&
                any_block_commit && !all_block_commit;
            commit_slot_mismatch_q <=
                (KEEP_INTEGRITY_CHECKS != 0) &&
                cap_commit_slot_mismatch;
            slot_mismatch_q <=
                (KEEP_INTEGRITY_CHECKS != 0) && cap_slot_mismatch;
            trigger_valid_pipe_q <=
                {trigger_valid_pipe_q[0], ring_fire};
            trigger_start_pipe_q <=
                {trigger_start_pipe_q[0], block_start_event};
            trigger_last_pipe_q <= {
                trigger_last_pipe_q[0],
                input_block_last_q
            };
            trigger_mode_active_q <= trigger_mode != 3'd0;
            if (!trigger_mode_active_q && trigger_mode != 3'd0)
                trigger_one_shot_seen_q <= 1'b0;
            else if (trigger_hit_first)
                trigger_one_shot_seen_q <= 1'b1;
            tracking_start_valid_q <= block_start_event;
            if (block_start_event) begin
                tracking_start_source_q <= input_start_source_q;
                tracking_start_channel_mask_q <=
                    input_start_channel_mask_q;
            end
            cap_block_start_pulse <= 1'b0;
            cap_block_commit_pulse <= 1'b0;

            if (accept_mismatch_q || done_mismatch_q ||
                commit_mismatch_q || commit_slot_mismatch_q ||
                slot_mismatch_q) begin
                cap_error_q <= 1'b1;
            end

            if (trigger_valid_pipe_q[1]) begin
                if (trigger_start_pipe_q[1])
                    trigger_block_accum_q <= trigger_hit_first;
                else if (trigger_hit_first)
                    trigger_block_accum_q <= 1'b1;

                if (trigger_last_pipe_q[1]) begin
                    if (!metadata_valid_q && !block_done_event)
                        cap_error_q <= 1'b1;
                    metadata_trigger_q <= trigger_result_value;
                    metadata_trigger_ready_q <= 1'b1;
                end
            end

            if (block_start_event) begin
                cap_block_start_pulse <= 1'b1;
                cap_started_slot <= capture_slot_q;
            end

            if (tracking_start_valid_q) begin
                block_tracking_q <= 1'b1;
                block_source_q <= tracking_start_source_q;
                block_channel_mask_q <= tracking_start_channel_mask_q;
            end

            if (block_done_event) begin
                if (!block_tracking_q || metadata_valid_q)
                    cap_error_q <= 1'b1;
                metadata_valid_q <= 1'b1;
                metadata_block_id_q <= next_block_id_q;
                metadata_channel_mask_q <= block_channel_mask_q;
                metadata_trigger_q <= trigger_result_event ?
                    trigger_result_value : 1'b0;
                metadata_trigger_ready_q <= trigger_result_event;
                metadata_source_q <= block_source_q;
                metadata_slot_q <= completed_slot;
                next_block_id_q <= next_block_id_q + 16'd1;
                if (!tracking_start_valid_q)
                    block_tracking_q <= 1'b0;
            end

            if (cap_desc_take)
                desc_pending_valid_q <= 1'b0;

            if (desc_stage_to_tx) begin
                desc_stage_valid_q <= 1'b0;
                desc_pending_valid_q <= 1'b1;
                desc_block_id_q <= desc_stage_block_id_q;
                desc_channel_mask_q <= desc_stage_channel_mask_q;
                desc_trigger_q <= desc_stage_trigger_q;
                desc_source_q <= desc_stage_source_q;
                desc_slot_q <= desc_stage_slot_q;
            end

            if (block_commit_event) begin
                if (!metadata_valid_q || !metadata_trigger_ready_q ||
                    !desc_stage_accept)
                    cap_error_q <= 1'b1;
                else begin
                    desc_stage_valid_q <= 1'b1;
                    desc_stage_block_id_q <= metadata_block_id_q;
                    desc_stage_channel_mask_q <= metadata_channel_mask_q;
                    desc_stage_trigger_q <= metadata_trigger_q;
                    desc_stage_source_q <= metadata_source_q;
                    desc_stage_slot_q <= metadata_slot_q;
                    metadata_valid_q <= 1'b0;
                    metadata_trigger_ready_q <= 1'b0;

                    cap_block_commit_pulse <= 1'b1;
                    cap_committed_block_id <= metadata_block_id_q;
                    cap_committed_slot <= metadata_slot_q;
                    cap_committed_trigger <= metadata_trigger_q;
                end
            end
        end
    end

    // Scan all groups in parallel. The BSRAM responses are first registered,
    // keeping the distributed RAM tC2Q out of the checksum XOR stage.
    reg scan_active_q;
    reg [6:0] scan_issue_index_q;
    reg scan_last_issued_q;
    reg [1:0] scan_issue_last_pipe_q;
    reg [3:0] scan_group_mask_q;
    reg [GROUPS*36-1:0] scan_checksum_work_q;
    reg [35:0] scan_fold_work_q;
    reg [GROUPS*36-1:0] scan_response_data_q;
    reg scan_response_valid_q;
    reg scan_response_last_q;
    reg [35:0] scan_response_fold_q;
    reg scan_fold_valid_q;
    reg scan_fold_last_q;
    reg group_done_pending_q;
    reg [3:0] group_done_pending_mask_q;
    reg enc_error_q;

    assign enc_desc_ready = (EXTERNAL_ENCODER_BACKEND != 0) ?
        backend_desc_ready : !scan_active_q;
    wire enc_desc_claim =
        (EXTERNAL_ENCODER_BACKEND == 0) &&
        enc_desc_valid && enc_desc_ready;
    wire scan_issue = scan_active_q && !scan_last_issued_q;
    assign scan_ring_rd_en = {GROUPS{scan_issue}};
    assign ring_fast_rd_en = (EXTERNAL_ENCODER_BACKEND != 0) ?
        backend_ring_rd_en : scan_ring_rd_en;
    assign ring_fast_rd_addr = (EXTERNAL_ENCODER_BACKEND != 0) ?
        backend_ring_rd_addr : scan_ring_rd_addr;

    genvar read_group;
    generate
        for (read_group = 0; read_group < GROUPS;
             read_group = read_group + 1) begin : gen_read_address
            assign scan_ring_rd_addr[read_group*10 +: 10] =
                {enc_active_slot, scan_issue_index_q};
        end
    endgenerate

    wire all_fast_rd_valid = &ring_fast_rd_valid;
    wire any_fast_rd_valid = |ring_fast_rd_valid;
    reg [GROUPS*36-1:0] scan_checksum_next;
    reg [35:0] ring_response_fold;
    integer checksum_group;
    always @* begin
        scan_checksum_next = scan_checksum_work_q;
        ring_response_fold = 36'd0;
        if (scan_response_valid_q)
            for (checksum_group = 0; checksum_group < GROUPS;
                 checksum_group = checksum_group + 1) begin
                scan_checksum_next[checksum_group*36 +: 36] =
                    scan_checksum_work_q[checksum_group*36 +: 36] ^
                    scan_response_data_q[checksum_group*36 +: 36];
                ring_response_fold =
                    ring_response_fold ^
                    scan_response_data_q[checksum_group*36 +: 36];
            end
    end
    wire [35:0] scan_fold_next =
        scan_fold_work_q ^ scan_response_fold_q;

    always @(posedge enc_clk or posedge enc_reset) begin
        if (enc_reset) begin
            scan_active_q <= 1'b0;
            scan_issue_index_q <= 7'd0;
            scan_last_issued_q <= 1'b0;
            scan_issue_last_pipe_q <= 2'b00;
            scan_group_mask_q <= 4'd0;
            scan_checksum_work_q <= {GROUPS*36{1'b0}};
            scan_fold_work_q <= 36'd0;
            scan_response_data_q <= {GROUPS*36{1'b0}};
            scan_response_valid_q <= 1'b0;
            scan_response_last_q <= 1'b0;
            scan_response_fold_q <= 36'd0;
            scan_fold_valid_q <= 1'b0;
            scan_fold_last_q <= 1'b0;
            group_done_pending_q <= 1'b0;
            group_done_pending_mask_q <= 4'd0;
            enc_group_checksums <= {GROUPS*36{1'b0}};
            enc_scan_checksum <= 36'd0;
            enc_block_claim_pulse <= 1'b0;
            enc_scan_done_pulse <= 1'b0;
            enc_group_done_valid_q <= 1'b0;
            enc_group_done_mask_q <= 4'd0;
            enc_active_block_id <= 16'd0;
            enc_active_channel_mask <= 16'd0;
            enc_active_trigger <= 1'b0;
            enc_active_source <= 1'b0;
            enc_active_slot <= 3'd0;
            enc_error_q <= 1'b0;
        end else if (enc_clear) begin
            scan_active_q <= 1'b0;
            scan_issue_index_q <= 7'd0;
            scan_last_issued_q <= 1'b0;
            scan_issue_last_pipe_q <= 2'b00;
            scan_group_mask_q <= 4'd0;
            scan_checksum_work_q <= {GROUPS*36{1'b0}};
            scan_fold_work_q <= 36'd0;
            scan_response_data_q <= {GROUPS*36{1'b0}};
            scan_response_valid_q <= 1'b0;
            scan_response_last_q <= 1'b0;
            scan_response_fold_q <= 36'd0;
            scan_fold_valid_q <= 1'b0;
            scan_fold_last_q <= 1'b0;
            group_done_pending_q <= 1'b0;
            group_done_pending_mask_q <= 4'd0;
            enc_group_checksums <= {GROUPS*36{1'b0}};
            enc_scan_checksum <= 36'd0;
            enc_block_claim_pulse <= 1'b0;
            enc_scan_done_pulse <= 1'b0;
            enc_group_done_valid_q <= 1'b0;
            enc_group_done_mask_q <= 4'd0;
            enc_error_q <= 1'b0;
        end else begin
            enc_block_claim_pulse <= 1'b0;
            enc_scan_done_pulse <= 1'b0;
            enc_group_done_valid_q <= group_done_pending_q;
            enc_group_done_mask_q <= group_done_pending_mask_q;
            group_done_pending_q <= 1'b0;
            group_done_pending_mask_q <= 4'd0;
            scan_issue_last_pipe_q <= {
                scan_issue_last_pipe_q[0],
                scan_issue && scan_issue_index_q == 7'd127
            };
            scan_response_valid_q <= all_fast_rd_valid;
            scan_response_last_q <=
                all_fast_rd_valid && scan_issue_last_pipe_q[1];
            if (all_fast_rd_valid)
                scan_response_data_q <= ring_fast_rd_data;
            scan_fold_valid_q <= scan_response_valid_q;
            scan_fold_last_q <=
                scan_response_valid_q && scan_response_last_q;
            if (scan_response_valid_q)
                scan_response_fold_q <= ring_response_fold;

            if (any_fast_rd_valid && !all_fast_rd_valid)
                enc_error_q <= 1'b1;

            if (enc_desc_claim) begin
                if (scan_active_q)
                    enc_error_q <= 1'b1;
                scan_active_q <= 1'b1;
                scan_issue_index_q <= 7'd0;
                scan_last_issued_q <= 1'b0;
                scan_group_mask_q <= enc_desc_group_mask;
                scan_checksum_work_q <= {GROUPS*36{1'b0}};
                scan_fold_work_q <= 36'd0;
                enc_active_block_id <= enc_desc_block_id;
                enc_active_channel_mask <= enc_desc_channel_mask;
                enc_active_trigger <= enc_desc_trigger;
                enc_active_source <= enc_desc_source;
                enc_active_slot <= enc_desc_slot;
                enc_block_claim_pulse <= 1'b1;
            end

            if (scan_issue) begin
                if (scan_issue_index_q == 7'd127)
                    scan_last_issued_q <= 1'b1;
                else
                    scan_issue_index_q <= scan_issue_index_q + 7'd1;
            end

            if (scan_response_valid_q) begin
                if (KEEP_GROUP_CHECKSUMS != 0)
                    scan_checksum_work_q <= scan_checksum_next;
            end

            if (scan_fold_valid_q) begin
                scan_fold_work_q <= scan_fold_next;
                if (scan_fold_last_q) begin
                    scan_active_q <= 1'b0;
                    scan_last_issued_q <= 1'b0;
                    if (KEEP_GROUP_CHECKSUMS != 0)
                        enc_group_checksums <= scan_checksum_work_q;
                    enc_scan_checksum <= scan_fold_next;
                    enc_scan_done_pulse <= 1'b1;
                    group_done_pending_q <= 1'b1;
                    group_done_pending_mask_q <= scan_group_mask_q;
                end
            end
        end
    end

    // rd_bin_enc is Gray-synchronized and decoded inside the descriptor CDC.
    // A stopped cap_clk may observe several releases at once; release_seen_q
    // catches up one slot per cap_clk, so an even number of releases cannot
    // disappear as it could with a pulse/toggle crossing.
    wire [7:0] active_start_mask =
        block_start_event ? capture_slot_oh_q : 8'd0;
    wire [7:0] slot_busy_next =
        slot_busy_after_release | active_start_mask;
    wire release_unowned_now =
        release_apply_q &&
        !(|(slot_busy_q & release_slot_oh_q));
    wire start_owned_now =
        block_start_event &&
        (|(slot_busy_after_release & capture_slot_oh_q));

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            release_seen_q <= 4'd0;
            release_count_cap_q <= 4'd0;
            release_slot_oh_q <= 8'b00000001;
            release_schedule_q <= 1'b0;
            release_apply_q <= 1'b0;
            slot_busy_q <= 8'd0;
            cap_slot_release_pulse <= 1'b0;
            cap_released_slot <= 3'd0;
            ownership_error_q <= 1'b0;
        end else if (cap_clear_owner_q) begin
            release_seen_q <= 4'd0;
            release_count_cap_q <= 4'd0;
            release_slot_oh_q <= 8'b00000001;
            release_schedule_q <= 1'b0;
            release_apply_q <= 1'b0;
            slot_busy_q <= 8'd0;
            cap_slot_release_pulse <= 1'b0;
            cap_released_slot <= 3'd0;
            ownership_error_q <= 1'b0;
        end else begin
            release_count_cap_q <= cap_consumer_count[3:0];
            release_schedule_q <= release_issue_next;
            release_apply_q <= release_schedule_q;
            cap_slot_release_pulse <= release_apply_q;
            if (release_apply_q) begin
                release_seen_q <= release_seen_q + 4'd1;
                release_slot_oh_q <= {
                    release_slot_oh_q[6:0], release_slot_oh_q[7]
                };
                cap_released_slot <= release_slot_cap;
            end
            slot_busy_q <= slot_busy_next;
            if ((KEEP_INTEGRITY_CHECKS != 0) &&
                (release_unowned_now || start_owned_now))
                ownership_error_q <= 1'b1;
        end
    end

    assign cap_capacity_stop =
        (|ring_capacity_stop) || capture_stopped_q || cap_desc_full;
    assign cap_error = cap_error_q || ownership_error_q || (|ring_error);
    assign enc_busy = scan_active_q || enc_owner_active;
    assign enc_error = enc_error_q;

    wire unused_pending_mask = ^enc_group_pending_mask;
endmodule

`timescale 1ns / 1ps

// Complete capture-to-frame-FIFO integration for the parameterized LV9 data
// path. Capture and encoder ownership are joined through the descriptor CDC
// inside the capture-ring probe. The encoder writes the frame FIFO at
// enc_clk, while CSI drains it independently at frame_clk.
module pb_lv9_capture_encoder_fifo_param_20260731 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer TRIGGER_TAG_ENABLE = 1,
    parameter integer RLE_MAX_RUNS = 63,
    parameter integer KEEP_RUNTIME_CHECKS = 1,
    parameter integer PREQUALIFIED_INGRESS = 0,
    parameter integer STATIC_TRIGGER_CONFIG = 0,
    parameter integer USE_PHASE_BSRAM_RING = (NUM_CHANNELS == 8)
) (
    input  wire                         cap_clk,
    input  wire                         enc_clk,
    input  wire                         frame_clk,
    input  wire                         cap_reset,
    input  wire                         enc_reset,
    input  wire                         frame_reset,
    input  wire                         cap_clear,
    input  wire                         enc_clear,
    input  wire                         frame_clear,

    input  wire                         capture_enable,
    input  wire                         source_valid,
    input  wire                         source_select,
    input  wire [NUM_CHANNELS-1:0]      channel_enable,
    input  wire [NUM_CHANNELS*8-1:0]    channel_major,
    input  wire [2:0]                   trigger_mode,
    input  wire [15:0]                  trigger_mask,
    input  wire [15:0]                  trigger_value,

    output wire                         cap_sample_accept,
    output wire                         cap_block_start_pulse,
    output wire [2:0]                   cap_started_slot,
    output wire                         cap_block_commit_pulse,
    output wire [15:0]                  cap_committed_block_id,
    output wire [2:0]                   cap_committed_slot,
    output wire                         cap_committed_trigger,
    output wire                         cap_slot_release_pulse,
    output wire [2:0]                   cap_released_slot,
    output wire [7:0]                   cap_slot_busy,
    output wire                         cap_capacity_stop,
    output wire                         cap_error,

    input  wire                         frame_read_ready,
    output wire                         frame_read_valid,
    output wire [31:0]                  frame_read_data,
    output wire                         frame_fifo_full,
    output wire                         frame_fifo_empty,
    output wire [12:0]                  frame_fifo_level,
    output wire [12:0]                  frame_fifo_free_words,
    output wire [12:0]                  frame_fifo_read_level,
    output wire                         frame_fifo_overflow,
    output wire                         frame_fifo_underflow,

    output wire                         backend_desc_valid,
    output wire                         backend_desc_ready,
    output wire [15:0]                  backend_block_id,
    output wire [15:0]                  backend_channel_mask,
    output wire                         backend_trigger,
    output wire                         backend_source,
    output wire [3:0]                   backend_group_mask,
    output wire [2:0]                   backend_slot,
    output wire                         backend_owner_active,
    output wire [3:0]                   backend_group_pending_mask,
    output wire                         backend_group_done_valid,
    output wire [3:0]                   backend_group_done_mask,
    output wire                         backend_release_pulse,

    output wire                         backend_frame_valid,
    output wire                         backend_frame_ready,
    output wire [31:0]                  backend_frame_data,
    output wire                         backend_busy,
    output wire                         backend_capacity_stop,
    output wire                         backend_error,
    output reg  [15:0]                  backend_group_done_count,
    output reg  [31:0]                  backend_frame_word_count,
    output reg  [15:0]                  backend_frame_count,
    output reg  [15:0]                  backend_error_count,

    output reg                          integration_error,
    output reg  [15:0]                  integration_error_count
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam [3:0] VALID_GROUP_MASK = 4'hf >> (4-GROUPS);

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display(
                "ERROR capture/encoder/FIFO integration: NUM_CHANNELS must be 8, 12, or 16"
            );
            $finish;
        end
    end
`endif

    wire [(NUM_CHANNELS/4)-1:0] backend_ring_rd_en;
    wire [(NUM_CHANNELS/4)*10-1:0] backend_ring_rd_addr;
    wire [(NUM_CHANNELS/4)*36-1:0] backend_ring_rd_data;
    wire [(NUM_CHANNELS/4)-1:0] backend_ring_rd_valid;
    wire [(NUM_CHANNELS/4)-1:0] backend_ring_rd_ready;
    wire [(NUM_CHANNELS/4)-1:0] backend_ring_stat_rd_en;
    wire [(NUM_CHANNELS/4)*3-1:0] backend_ring_stat_rd_slot;
    wire [(NUM_CHANNELS/4)*24-1:0] backend_ring_stat_rd_data;
    wire [(NUM_CHANNELS/4)-1:0] backend_ring_stat_rd_valid;
    wire [(NUM_CHANNELS/4)-1:0] backend_ring_stat_rd_ready;
    wire [12:0] encoder_frame_free_words =
        (frame_fifo_free_words > 13'd3) ?
        (frame_fifo_free_words - 13'd3) : 13'd0;

    wire probe_enc_block_claim_pulse;
    wire probe_enc_scan_done_pulse;
    wire [15:0] probe_enc_active_block_id;
    wire [15:0] probe_enc_active_channel_mask;
    wire probe_enc_active_trigger;
    wire probe_enc_active_source;
    wire [2:0] probe_enc_active_slot;
    wire [(NUM_CHANNELS/4)*36-1:0] probe_enc_group_checksums;
    wire [35:0] probe_enc_scan_checksum;
    wire probe_enc_busy;
    wire probe_enc_empty;
    wire probe_enc_error;

    pb_lv9_capture_ring_probe_param_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .KEEP_GROUP_CHECKSUMS(0),
        .KEEP_INTEGRITY_CHECKS(0),
        .EXTERNAL_ENCODER_BACKEND(1),
        .PREQUALIFIED_INGRESS(PREQUALIFIED_INGRESS),
        .STATIC_TRIGGER_CONFIG(STATIC_TRIGGER_CONFIG),
        .USE_PHASE_BSRAM_RING(USE_PHASE_BSRAM_RING)
    ) u_capture_ring (
        .cap_clk(cap_clk),
        .enc_clk(enc_clk),
        .cap_reset(cap_reset),
        .enc_reset(enc_reset),
        .cap_clear(cap_clear),
        .enc_clear(enc_clear),
        .capture_enable(capture_enable),
        .source_valid(source_valid),
        .source_select(source_select),
        .channel_enable(channel_enable),
        .channel_major(channel_major),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .cap_sample_accept(cap_sample_accept),
        .cap_block_start_pulse(cap_block_start_pulse),
        .cap_started_slot(cap_started_slot),
        .cap_block_commit_pulse(cap_block_commit_pulse),
        .cap_committed_block_id(cap_committed_block_id),
        .cap_committed_slot(cap_committed_slot),
        .cap_committed_trigger(cap_committed_trigger),
        .cap_slot_release_pulse(cap_slot_release_pulse),
        .cap_released_slot(cap_released_slot),
        .cap_slot_busy(cap_slot_busy),
        .cap_capacity_stop(cap_capacity_stop),
        .cap_error(cap_error),
        .enc_block_claim_pulse(probe_enc_block_claim_pulse),
        .enc_scan_done_pulse(probe_enc_scan_done_pulse),
        .enc_block_release_pulse(backend_release_pulse),
        .enc_active_block_id(probe_enc_active_block_id),
        .enc_active_channel_mask(probe_enc_active_channel_mask),
        .enc_active_trigger(probe_enc_active_trigger),
        .enc_active_source(probe_enc_active_source),
        .enc_active_slot(probe_enc_active_slot),
        .enc_group_checksums(probe_enc_group_checksums),
        .enc_scan_checksum(probe_enc_scan_checksum),
        .enc_busy(probe_enc_busy),
        .enc_empty(probe_enc_empty),
        .enc_error(probe_enc_error),
        .backend_desc_valid(backend_desc_valid),
        .backend_desc_ready(backend_desc_ready),
        .backend_block_id(backend_block_id),
        .backend_channel_mask(backend_channel_mask),
        .backend_trigger(backend_trigger),
        .backend_source(backend_source),
        .backend_group_mask(backend_group_mask),
        .backend_slot(backend_slot),
        .backend_owner_active(backend_owner_active),
        .backend_group_pending_mask(backend_group_pending_mask),
        .backend_group_done_valid(backend_group_done_valid),
        .backend_group_done_mask(backend_group_done_mask),
        .backend_ring_rd_en(backend_ring_rd_en),
        .backend_ring_rd_addr(backend_ring_rd_addr),
        .backend_ring_rd_data(backend_ring_rd_data),
        .backend_ring_rd_valid(backend_ring_rd_valid),
        .backend_ring_rd_ready(backend_ring_rd_ready),
        .backend_ring_stat_rd_en(backend_ring_stat_rd_en),
        .backend_ring_stat_rd_slot(backend_ring_stat_rd_slot),
        .backend_ring_stat_rd_data(backend_ring_stat_rd_data),
        .backend_ring_stat_rd_valid(backend_ring_stat_rd_valid),
        .backend_ring_stat_rd_ready(backend_ring_stat_rd_ready)
    );

    pb_lv9_single_encoder_backend_param_20260731 #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .TRIGGER_TAG_ENABLE(TRIGGER_TAG_ENABLE),
        .RLE_MAX_RUNS(RLE_MAX_RUNS),
        .KEEP_RUNTIME_CHECKS(KEEP_RUNTIME_CHECKS),
        .DIRECT_RUN_STATS(USE_PHASE_BSRAM_RING)
    ) u_encoder_backend (
        .clk(enc_clk),
        .reset(enc_reset),
        .clear(enc_clear),
        .desc_valid(backend_desc_valid),
        .desc_ready(backend_desc_ready),
        .desc_block_id(backend_block_id),
        .desc_channel_mask(backend_channel_mask),
        .desc_trigger(backend_trigger),
        .desc_source(backend_source),
        .desc_group_mask(backend_group_mask),
        .desc_slot(backend_slot),
        .group_done_valid(backend_group_done_valid),
        .group_done_mask(backend_group_done_mask),
        .ring_rd_en(backend_ring_rd_en),
        .ring_rd_addr(backend_ring_rd_addr),
        .ring_rd_data(backend_ring_rd_data),
        .ring_rd_valid(backend_ring_rd_valid),
        .ring_rd_ready(backend_ring_rd_ready),
        .ring_stat_rd_en(backend_ring_stat_rd_en),
        .ring_stat_rd_slot(backend_ring_stat_rd_slot),
        .ring_stat_rd_data(backend_ring_stat_rd_data),
        .ring_stat_rd_valid(backend_ring_stat_rd_valid),
        .ring_stat_rd_ready(backend_ring_stat_rd_ready),
        // The asynchronous FIFO's write-domain free count deliberately
        // trails accepted writes. Reserve three words so whole-frame
        // admission cannot consume that synchronization/observation margin.
        .frame_free_words(encoder_frame_free_words),
        // Admission reserves the entire frame before HDR0. This is the only
        // writer, so the FIFO cannot fill mid-frame after a successful
        // reservation; keeping the encoder side ready removes the FIFO level
        // comparator from the payload datapath. The physical write-ready is
        // still monitored below as an invariant.
        .frame_ready(1'b1),
        .frame_valid(backend_frame_valid),
        .frame_data(backend_frame_data),
        .busy(backend_busy),
        .capacity_stop(backend_capacity_stop),
        .error(backend_error)
    );

    wire frame_fifo_write_accept;
    wire frame_fifo_read_full;
    assign backend_frame_ready = !frame_fifo_full;

    pb_lv9_frame_async_fifo_4096x32_20260731 u_frame_fifo (
        .wr_clk(enc_clk),
        .rd_clk(frame_clk),
        .reset(enc_reset || frame_reset),
        .wr_clear(enc_clear),
        .rd_clear(frame_clear),
        .write_en(backend_frame_valid),
        .write_data(backend_frame_data),
        .wr_full(frame_fifo_full),
        .wr_overflow_seen(frame_fifo_overflow),
        .wr_level(frame_fifo_level),
        .wr_free_words(frame_fifo_free_words),
        .write_accept(frame_fifo_write_accept),
        .read_en(frame_read_ready),
        .read_data(frame_read_data),
        .read_valid(frame_read_valid),
        .rd_empty(frame_fifo_empty),
        .rd_full(frame_fifo_read_full),
        .rd_level(frame_fifo_read_level),
        .rd_overflow_seen(),
        .rd_underflow_seen(frame_fifo_underflow)
    );

    function [2:0] count_groups;
        input [3:0] mask;
        begin
            count_groups =
                {2'd0, mask[0]} + {2'd0, mask[1]} +
                {2'd0, mask[2]} + {2'd0, mask[3]};
        end
    endfunction

    // cap_error is expected to be sticky, but latch it before the CDC so a
    // future pulse-style source cannot be missed by enc_clk.
    reg cap_error_latched_q;
    reg cap_error_meta_q;
    reg cap_error_sync_q;
    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            cap_error_latched_q <= 1'b0;
        else if (cap_clear)
            cap_error_latched_q <= 1'b0;
        else if (cap_error)
            cap_error_latched_q <= 1'b1;
    end

    always @(posedge enc_clk or posedge enc_reset) begin
        if (enc_reset) begin
            cap_error_meta_q <= 1'b0;
            cap_error_sync_q <= 1'b0;
        end else if (enc_clear) begin
            cap_error_meta_q <= 1'b0;
            cap_error_sync_q <= 1'b0;
        end else begin
            cap_error_meta_q <= cap_error_latched_q;
            cap_error_sync_q <= cap_error_meta_q;
        end
    end

    wire frame_backpressure_error =
        backend_frame_valid && !frame_fifo_write_accept;
    wire group_done_protocol_error =
        backend_group_done_valid &&
        ((!backend_owner_active) ||
         (backend_group_done_mask == 4'd0) ||
         (|(backend_group_done_mask & ~VALID_GROUP_MASK)) ||
         (|(backend_group_done_mask &
             ~backend_group_pending_mask)));
    wire release_busy_error =
        backend_release_pulse && backend_busy;
    wire integration_fault = (KEEP_RUNTIME_CHECKS != 0) &&
        (frame_backpressure_error ||
         group_done_protocol_error ||
         release_busy_error ||
         backend_error ||
         cap_error_sync_q);

    reg frame_backpressure_error_q;
    reg backend_error_q;
    reg cap_error_sync_d_q;
    wire integration_fault_event = (KEEP_RUNTIME_CHECKS != 0) &&
        ((frame_backpressure_error &&
          !frame_backpressure_error_q) ||
         group_done_protocol_error ||
         release_busy_error ||
         (backend_error && !backend_error_q) ||
         (cap_error_sync_q && !cap_error_sync_d_q));

    always @(posedge enc_clk or posedge enc_reset) begin
        if (enc_reset) begin
            backend_group_done_count <= 16'd0;
            backend_frame_word_count <= 32'd0;
            backend_frame_count <= 16'd0;
            backend_error_count <= 16'd0;
            integration_error <= 1'b0;
            integration_error_count <= 16'd0;
            frame_backpressure_error_q <= 1'b0;
            backend_error_q <= 1'b0;
            cap_error_sync_d_q <= 1'b0;
        end else if (enc_clear) begin
            backend_group_done_count <= 16'd0;
            backend_frame_word_count <= 32'd0;
            backend_frame_count <= 16'd0;
            backend_error_count <= 16'd0;
            integration_error <= 1'b0;
            integration_error_count <= 16'd0;
            frame_backpressure_error_q <= 1'b0;
            backend_error_q <= 1'b0;
            cap_error_sync_d_q <= 1'b0;
        end else begin
            frame_backpressure_error_q <= frame_backpressure_error;
            backend_error_q <= backend_error;
            cap_error_sync_d_q <= cap_error_sync_q;

            if (backend_frame_valid && backend_frame_ready)
                backend_frame_word_count <=
                    backend_frame_word_count + 32'd1;

            if (backend_group_done_valid) begin
                backend_group_done_count <=
                    backend_group_done_count + 16'd1;
                backend_frame_count <=
                    backend_frame_count +
                    {13'd0, count_groups(backend_group_done_mask)};
            end

            if (backend_error && !backend_error_q)
                backend_error_count <= backend_error_count + 16'd1;

            if (integration_fault)
                integration_error <= 1'b1;
            if (integration_fault_event)
                integration_error_count <=
                    integration_error_count + 16'd1;
        end
    end

    // These outputs belong to the probe's disabled checksum backend. Keep
    // them consumed without treating its external-mode scan status as an
    // integration error.
    wire unused_probe_status =
        probe_enc_block_claim_pulse ^ probe_enc_scan_done_pulse ^
        (^probe_enc_active_block_id) ^
        (^probe_enc_active_channel_mask) ^
        probe_enc_active_trigger ^ probe_enc_active_source ^
        (^probe_enc_active_slot) ^ (^probe_enc_group_checksums) ^
        (^probe_enc_scan_checksum) ^ probe_enc_busy ^
        probe_enc_empty ^ probe_enc_error;
    wire unused_fifo_status = frame_fifo_read_full;
endmodule

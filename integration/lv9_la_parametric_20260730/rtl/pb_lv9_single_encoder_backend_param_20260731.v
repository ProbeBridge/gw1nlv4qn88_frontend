`timescale 1ns / 1ps

// One C4 encoder shared by every physical four-channel raw-ring group.
module pb_lv9_single_encoder_backend_param_20260731 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer TRIGGER_TAG_ENABLE = 1,
    parameter integer RLE_MAX_RUNS = 63,
    parameter integer KEEP_RUNTIME_CHECKS = 1,
    parameter integer DIRECT_RUN_STATS = 0
) (
    input  wire                          clk,
    input  wire                          reset,
    input  wire                          clear,

    input  wire                          desc_valid,
    output wire                          desc_ready,
    input  wire [15:0]                   desc_block_id,
    input  wire [15:0]                   desc_channel_mask,
    input  wire                          desc_trigger,
    input  wire                          desc_source,
    input  wire [3:0]                    desc_group_mask,
    input  wire [2:0]                    desc_slot,

    output reg                           group_done_valid,
    output reg  [3:0]                    group_done_mask,

    output wire [(NUM_CHANNELS/4)-1:0]   ring_rd_en,
    output wire [(NUM_CHANNELS/4)*10-1:0] ring_rd_addr,
    input  wire [(NUM_CHANNELS/4)*36-1:0] ring_rd_data,
    input  wire [(NUM_CHANNELS/4)-1:0]   ring_rd_valid,
    input  wire [(NUM_CHANNELS/4)-1:0]   ring_rd_ready,
    output wire [(NUM_CHANNELS/4)-1:0]   ring_stat_rd_en,
    output wire [(NUM_CHANNELS/4)*3-1:0] ring_stat_rd_slot,
    input  wire [(NUM_CHANNELS/4)*24-1:0] ring_stat_rd_data,
    input  wire [(NUM_CHANNELS/4)-1:0]   ring_stat_rd_valid,
    input  wire [(NUM_CHANNELS/4)-1:0]   ring_stat_rd_ready,

    input  wire [12:0]                   frame_free_words,
    input  wire                          frame_ready,
    output wire                          frame_valid,
    output wire [31:0]                   frame_data,

    output wire                          busy,
    output wire                          capacity_stop,
    output wire                          error
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam [3:0] VALID_GROUP_MASK = 4'hf >> (4-GROUPS);

    function [1:0] first_group;
        input [3:0] mask;
        begin
            if (mask[0])
                first_group = 2'd0;
            else if (mask[1])
                first_group = 2'd1;
            else if (mask[2])
                first_group = 2'd2;
            else
                first_group = 2'd3;
        end
    endfunction

    function [3:0] first_group_onehot;
        input [3:0] mask;
        begin
            if (mask[0])
                first_group_onehot = 4'b0001;
            else if (mask[1])
                first_group_onehot = 4'b0010;
            else if (mask[2])
                first_group_onehot = 4'b0100;
            else if (mask[3])
                first_group_onehot = 4'b1000;
            else
                first_group_onehot = 4'b0000;
        end
    endfunction

    function [3:0] channel_mask_for_group;
        input [15:0] channel_mask;
        input [1:0] group_id;
        begin
            case (group_id)
                2'd0: channel_mask_for_group = channel_mask[3:0];
                2'd1: channel_mask_for_group = channel_mask[7:4];
                2'd2: channel_mask_for_group = channel_mask[11:8];
                default:
                    channel_mask_for_group = channel_mask[15:12];
            endcase
        end
    endfunction

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display(
                "ERROR single encoder backend: NUM_CHANNELS must be 8, 12, or 16"
            );
            $finish;
        end
    end
`endif

    reg        desc_active_q;
    reg [15:0] active_block_id_q;
    reg [15:0] active_channel_mask_q;
    reg        active_trigger_q;
    reg        active_source_q;
    reg [2:0]  active_slot_q;
    reg [3:0]  pending_group_mask_q;
    reg [1:0]  active_group_q;
    reg [3:0]  active_group_onehot_q;
    (* syn_preserve = 1 *) reg [3:0] encoder_job_channel_mask_q;
    wire [3:0] active_job_channel_mask =
        encoder_job_channel_mask_q;
    reg        encoder_job_valid_q;
    reg        completion_pending_q;
    reg [2:0]  outstanding_q;
    (* syn_preserve = 1 *) reg scheduler_error_q;

    wire [3:0] accepted_group_mask =
        desc_group_mask & VALID_GROUP_MASK;
    wire desc_take = desc_valid && desc_ready;

    wire encoder_job_ready;
    wire encoder_job_done;
    wire [2:0] encoder_job_done_slot;
    wire [1:0] encoder_job_done_group;
    wire [15:0] encoder_job_done_block_id;
    wire encoder_busy;
    wire encoder_capacity_stop;
    wire encoder_error;
    wire encoder_ring_rd_en;
    wire [9:0] encoder_ring_rd_addr;
    reg [35:0] encoder_ring_rd_data;
    reg encoder_ring_rd_valid;
    reg encoder_ring_rd_ready;
    wire encoder_ring_stat_rd_en;
    reg [23:0] encoder_ring_stat_rd_data;
    reg encoder_ring_stat_rd_valid;
    reg encoder_ring_stat_rd_ready;
    reg [2:0] encoder_ring_rd_within_changes;
    wire [GROUPS*3-1:0] group_ring_within_changes;
    wire encoder_frame_valid;
    wire [31:0] encoder_frame_data;
    wire [11:0] encoder_frame_free_words =
        frame_free_words[12] ? 12'hfff : frame_free_words[11:0];

    wire encoder_job_take =
        encoder_job_valid_q && encoder_job_ready;
    wire [3:0] remaining_group_mask =
        pending_group_mask_q & ~active_group_onehot_q;

    integer response_index;
    always @* begin
        encoder_ring_rd_data = 36'd0;
        encoder_ring_rd_valid = 1'b0;
        encoder_ring_rd_ready = 1'b0;
        encoder_ring_stat_rd_data = 24'd0;
        encoder_ring_stat_rd_valid = 1'b0;
        encoder_ring_stat_rd_ready = 1'b0;
        encoder_ring_rd_within_changes = 3'd0;
        for (response_index = 0; response_index < GROUPS;
             response_index = response_index + 1) begin
            if (desc_active_q &&
                active_group_onehot_q[response_index]) begin
                encoder_ring_rd_data =
                    ring_rd_data[response_index*36 +: 36];
                encoder_ring_rd_valid =
                    ring_rd_valid[response_index];
                encoder_ring_rd_ready =
                    ring_rd_ready[response_index];
                if (DIRECT_RUN_STATS != 0) begin
                    encoder_ring_stat_rd_data =
                        ring_stat_rd_data[response_index*24 +: 24];
                    encoder_ring_stat_rd_valid =
                        ring_stat_rd_valid[response_index];
                    encoder_ring_stat_rd_ready =
                        ring_stat_rd_ready[response_index];
                end
                encoder_ring_rd_within_changes =
                    group_ring_within_changes[
                        response_index*3 +: 3];
            end
        end
    end

    genvar group_index;
    generate
        for (group_index = 0; group_index < GROUPS;
             group_index = group_index + 1) begin : gen_ring_route
            wire [31:0] group_response_data =
                ring_rd_data[group_index*36 +: 32];
            (* syn_keep = "true" *)
            wire [2:0] group_response_within_changes = {
                group_response_data[31:24] !=
                    group_response_data[23:16],
                group_response_data[23:16] !=
                    group_response_data[15:8],
                group_response_data[15:8] !=
                    group_response_data[7:0]
            };
            assign group_ring_within_changes[
                group_index*3 +: 3] =
                    group_response_within_changes;
            assign ring_rd_en[group_index] =
                desc_active_q &&
                active_group_onehot_q[group_index] &&
                encoder_ring_rd_en;
            assign ring_rd_addr[group_index*10 +: 10] =
                encoder_ring_rd_addr;
            assign ring_stat_rd_en[group_index] =
                (DIRECT_RUN_STATS != 0) && desc_active_q &&
                active_group_onehot_q[group_index] &&
                encoder_ring_stat_rd_en;
            assign ring_stat_rd_slot[group_index*3 +: 3] =
                active_slot_q;
        end
    endgenerate

    wire selected_raw_command =
        desc_active_q && encoder_ring_rd_en;
    wire selected_stat_command =
        (DIRECT_RUN_STATS != 0) && desc_active_q &&
        encoder_ring_stat_rd_en;
    wire selected_raw_request =
        selected_raw_command && encoder_ring_rd_ready;
    wire selected_stat_request =
        selected_stat_command && encoder_ring_stat_rd_ready;
    wire selected_request =
        selected_raw_request || selected_stat_request;
    wire selected_response =
        encoder_ring_rd_valid ||
        ((DIRECT_RUN_STATS != 0) && encoder_ring_stat_rd_valid);
    reg [2:0] outstanding_after_events;
    always @* begin
        outstanding_after_events = outstanding_q;
        case ({selected_request, selected_response})
            2'b10: outstanding_after_events = outstanding_q + 3'd1;
            2'b01: outstanding_after_events = outstanding_q - 3'd1;
            default: begin end
        endcase
    end

    // Encoder completion is first captured in completion_pending_q. Commit
    // it on the following cycle, after the registered outstanding counter is
    // empty, so job_done cannot form a same-cycle path through the scheduler
    // and descriptor CDC.
    wire completion_commit =
        completion_pending_q && (outstanding_q == 3'd0);
    wire [GROUPS-1:0] selected_group_vector =
        desc_active_q ? active_group_onehot_q[GROUPS-1:0] :
        {GROUPS{1'b0}};
    wire nonselected_response =
        |(ring_rd_valid & ~selected_group_vector) ||
        ((DIRECT_RUN_STATS != 0) &&
         |(ring_stat_rd_valid & ~selected_group_vector));

    assign desc_ready =
        !desc_active_q &&
        !encoder_job_valid_q &&
        !completion_pending_q &&
        (outstanding_q == 3'd0);
    assign frame_valid = encoder_frame_valid;
    assign frame_data = encoder_frame_data;
    assign busy =
        desc_active_q || encoder_job_valid_q ||
        completion_pending_q || encoder_busy;
    assign capacity_stop = encoder_capacity_stop;
    assign error = KEEP_RUNTIME_CHECKS ? scheduler_error_q : 1'b0;

    wire done_block_id_mismatch =
        (encoder_job_done_block_id[3:0] !=
         active_block_id_q[3:0]) ||
        (encoder_job_done_block_id[7:4] !=
         active_block_id_q[7:4]) ||
        (encoder_job_done_block_id[11:8] !=
         active_block_id_q[11:8]) ||
        (encoder_job_done_block_id[15:12] !=
         active_block_id_q[15:12]);

    // Keep protocol diagnostics out of the descriptor/scheduler register
    // muxes. The encoder error inputs are themselves preserved sticky
    // registers, so this remains a registered status path across hierarchy.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scheduler_error_q <= 1'b0;
        end else if (clear) begin
            scheduler_error_q <= 1'b0;
        end else begin
            if (encoder_error)
                scheduler_error_q <= 1'b1;
            if (encoder_ring_rd_en && !desc_active_q)
                scheduler_error_q <= 1'b1;
            if (encoder_ring_stat_rd_en && !desc_active_q)
                scheduler_error_q <= 1'b1;
            if (selected_raw_command && !encoder_ring_rd_ready)
                scheduler_error_q <= 1'b1;
            if (selected_raw_command && selected_stat_command)
                scheduler_error_q <= 1'b1;
            if (encoder_ring_rd_valid &&
                encoder_ring_stat_rd_valid)
                scheduler_error_q <= 1'b1;
            if (nonselected_response)
                scheduler_error_q <= 1'b1;
            if (selected_response &&
                !selected_request && (outstanding_q == 3'd0))
                scheduler_error_q <= 1'b1;
            if (selected_request && !selected_response &&
                (outstanding_q == 3'd7))
                scheduler_error_q <= 1'b1;
            if (encoder_job_take &&
                (!desc_active_q || outstanding_q != 3'd0))
                scheduler_error_q <= 1'b1;
            if (desc_take &&
                ((desc_group_mask & ~VALID_GROUP_MASK) ||
                 accepted_group_mask == 4'd0))
                scheduler_error_q <= 1'b1;
            if (encoder_job_done &&
                (!desc_active_q ||
                 encoder_job_done_slot != active_slot_q ||
                 encoder_job_done_group != active_group_q ||
                 done_block_id_mismatch ||
                 !(pending_group_mask_q &
                   active_group_onehot_q)))
                scheduler_error_q <= 1'b1;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            desc_active_q <= 1'b0;
            active_block_id_q <= 16'd0;
            active_channel_mask_q <= 16'd0;
            active_trigger_q <= 1'b0;
            active_source_q <= 1'b0;
            active_slot_q <= 3'd0;
            pending_group_mask_q <= 4'd0;
            active_group_q <= 2'd0;
            active_group_onehot_q <= 4'd0;
            encoder_job_channel_mask_q <= 4'd0;
            encoder_job_valid_q <= 1'b0;
            completion_pending_q <= 1'b0;
            outstanding_q <= 3'd0;
            group_done_valid <= 1'b0;
            group_done_mask <= 4'd0;
        end else if (clear) begin
            desc_active_q <= 1'b0;
            active_block_id_q <= 16'd0;
            active_channel_mask_q <= 16'd0;
            active_trigger_q <= 1'b0;
            active_source_q <= 1'b0;
            active_slot_q <= 3'd0;
            pending_group_mask_q <= 4'd0;
            active_group_q <= 2'd0;
            active_group_onehot_q <= 4'd0;
            encoder_job_channel_mask_q <= 4'd0;
            encoder_job_valid_q <= 1'b0;
            completion_pending_q <= 1'b0;
            outstanding_q <= 3'd0;
            group_done_valid <= 1'b0;
            group_done_mask <= 4'd0;
        end else begin
            group_done_valid <= 1'b0;
            group_done_mask <= 4'd0;
            outstanding_q <= outstanding_after_events;

            if (encoder_job_take) begin
                encoder_job_valid_q <= 1'b0;
            end

            if (desc_take) begin
                active_block_id_q <= desc_block_id;
                active_channel_mask_q <= desc_channel_mask;
                active_trigger_q <= desc_trigger;
                active_source_q <= desc_source;
                active_slot_q <= desc_slot;
                pending_group_mask_q <= accepted_group_mask;
                active_group_q <= first_group(accepted_group_mask);
                active_group_onehot_q <=
                    first_group_onehot(accepted_group_mask);
                encoder_job_channel_mask_q <=
                    channel_mask_for_group(
                        desc_channel_mask,
                        first_group(accepted_group_mask));
                if (accepted_group_mask == 4'd0) begin
                    group_done_valid <= 1'b1;
                    group_done_mask <= 4'd0;
                    desc_active_q <= 1'b0;
                    active_group_onehot_q <= 4'd0;
                    encoder_job_valid_q <= 1'b0;
                end else begin
                    desc_active_q <= 1'b1;
                    encoder_job_valid_q <= 1'b1;
                end
            end

            if (encoder_job_done) begin
                if (desc_active_q) begin
                    completion_pending_q <= 1'b1;
                end
            end

            if (completion_commit) begin
                completion_pending_q <= 1'b0;
                group_done_valid <= 1'b1;
                group_done_mask <= active_group_onehot_q;
                pending_group_mask_q <= remaining_group_mask;
                if (remaining_group_mask != 4'd0) begin
                    active_group_q <=
                        first_group(remaining_group_mask);
                    active_group_onehot_q <=
                        first_group_onehot(remaining_group_mask);
                    encoder_job_channel_mask_q <=
                        channel_mask_for_group(
                            active_channel_mask_q,
                            first_group(remaining_group_mask));
                    encoder_job_valid_q <= 1'b1;
                end else begin
                    desc_active_q <= 1'b0;
                    active_group_onehot_q <= 4'd0;
                end
            end
        end
    end

    pb_lv9_c4_block_encoder_fast_20260731 #(
        .TRIGGER_TAG_ENABLE(TRIGGER_TAG_ENABLE),
        .RLE_MAX_RUNS(RLE_MAX_RUNS),
        .KEEP_RUNTIME_CHECKS(KEEP_RUNTIME_CHECKS),
        .DIRECT_RUN_STATS(DIRECT_RUN_STATS)
    ) u_encoder (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .job_valid(encoder_job_valid_q),
        .job_ready(encoder_job_ready),
        .job_slot(active_slot_q),
        .job_group(active_group_q),
        .job_block_id(active_block_id_q),
        .job_channel_mask(encoder_job_channel_mask_q),
        .job_trigger(active_trigger_q),
        .job_source_synthetic(active_source_q),
        .job_done(encoder_job_done),
        .job_done_slot(encoder_job_done_slot),
        .job_done_group(encoder_job_done_group),
        .job_done_block_id(encoder_job_done_block_id),
        .ring_rd_data(encoder_ring_rd_data),
        .ring_rd_valid(encoder_ring_rd_valid),
        .ring_rd_within_changes(
            encoder_ring_rd_within_changes),
        .ring_rd_en(encoder_ring_rd_en),
        .ring_rd_addr(encoder_ring_rd_addr),
        .ring_stat_rd_data(encoder_ring_stat_rd_data),
        .ring_stat_rd_valid(encoder_ring_stat_rd_valid),
        .ring_stat_rd_ready(encoder_ring_stat_rd_ready),
        .ring_stat_rd_en(encoder_ring_stat_rd_en),
        .frame_free_words(encoder_frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(encoder_frame_valid),
        .frame_data(encoder_frame_data),
        .busy(encoder_busy),
        .capacity_stop(encoder_capacity_stop),
        .error(encoder_error),
        .frame_word_count(),
        .frame_count(),
        .raw_channel_count(),
        .rle_channel_count()
    );
endmodule

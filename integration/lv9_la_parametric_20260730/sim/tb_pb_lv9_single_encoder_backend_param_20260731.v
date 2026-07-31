`timescale 1ns / 1ps

module tb_pb_lv9_single_encoder_backend_param_20260731 #(
    parameter integer NUM_CHANNELS = 8
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam [3:0] VALID_GROUP_MASK = 4'hf >> (4-GROUPS);

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;

    reg desc_valid = 1'b0;
    wire desc_ready;
    reg [15:0] desc_block_id = 16'd0;
    reg [15:0] desc_channel_mask = 16'd0;
    reg desc_trigger = 1'b0;
    reg desc_source = 1'b0;
    reg [3:0] desc_group_mask = 4'd0;
    reg [2:0] desc_slot = 3'd0;

    wire group_done_valid;
    wire [3:0] group_done_mask;
    wire [GROUPS-1:0] ring_rd_en;
    wire [GROUPS*10-1:0] ring_rd_addr;
    reg [GROUPS*36-1:0] ring_rd_data = {GROUPS*36{1'b0}};
    reg [GROUPS-1:0] ring_rd_valid = {GROUPS{1'b0}};

    reg [12:0] frame_free_words = 13'd4096;
    reg frame_ready = 1'b1;
    wire frame_valid;
    wire [31:0] frame_data;
    wire busy;
    wire capacity_stop;
    wire error;

    reg [35:0] ring_mem [0:GROUPS*1024-1];
    reg [35:0] ring_stage_data [0:GROUPS-1];
    reg [GROUPS-1:0] ring_response_pending_q = {GROUPS{1'b0}};

    reg [15:0] test_block_id = 16'd0;
    reg [15:0] test_channel_mask = 16'd0;
    reg test_trigger = 1'b0;
    reg test_source = 1'b0;
    reg [3:0] test_group_mask = 4'd0;
    reg [2:0] test_slot = 3'd0;
    reg [15:0] test_rle_channel_mask = 16'd0;
    reg descriptor_inflight = 1'b0;
    reg [3:0] expected_pending_groups = 4'd0;
    reg [1:0] expected_group = 2'd0;

    integer group_done_count = 0;
    integer frame_count = 0;
    integer frame_word_count = 0;
    integer expected_frame_word_index = 0;
    integer ring_request_count = 0;
    integer ring_response_count = 0;
    integer model_outstanding = 0;
    integer max_model_outstanding = 0;
    integer stable_outstanding_group = 0;
    integer completed_descriptors = 0;
    integer group_index;
    integer address_index;
    integer one_count;
    integer expected_words;
    integer monitor_group;
    integer timeout;
    reg [3:0] monitor_local_mask;
    reg [3:0] monitor_local_rle_mask;
    reg stalled_frame_q = 1'b0;
    reg [31:0] stalled_frame_data_q = 32'd0;
    reg frame_in_progress_q = 1'b0;
    reg stalled_job_q = 1'b0;
    reg [39:0] stalled_job_identity_q = 40'd0;

    always #4 clk = ~clk;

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

    function integer popcount4;
        input [3:0] value;
        begin
            popcount4 = value[0] + value[1] + value[2] + value[3];
        end
    endfunction

    function [3:0] group_channel_mask;
        input [15:0] channel_mask;
        input [1:0] group_number;
        begin
            case (group_number)
                2'd0: group_channel_mask = channel_mask[3:0];
                2'd1: group_channel_mask = channel_mask[7:4];
                2'd2: group_channel_mask = channel_mask[11:8];
                default: group_channel_mask = channel_mask[15:12];
            endcase
        end
    endfunction

    function [31:0] make_payload_word;
        input integer payload_group;
        input integer payload_slot;
        input integer payload_channel;
        input integer payload_word;
        begin
            make_payload_word =
                32'h8000_0000 |
                ((payload_group & 3) << 24) |
                ((payload_slot & 7) << 20) |
                ((payload_channel & 3) << 16) |
                (payload_word & 31);
        end
    endfunction

    function [3:0] raw_sideband;
        input integer word_number;
        begin
            if (word_number == 30)
                raw_sideband = 4'hf;
            else if (word_number == 31)
                raw_sideband = 4'h7;
            else
                raw_sideband = 4'h0;
        end
    endfunction

    function [7:0] rle_channel_value;
        input integer global_channel;
        begin
            rle_channel_value = 8'h40 + global_channel[7:0];
        end
    endfunction

    function [31:0] expected_frame_word;
        input [1:0] frame_group;
        input integer word_index;
        reg [3:0] local_mask;
        reg [3:0] local_rle_mask;
        reg [7:0] frame_words_value;
        reg [9:0] payload_bytes_value;
        integer payload_index;
        integer local_channel;
        integer selected_channel;
        integer channel_words;
        integer global_channel;
        begin
            local_mask =
                group_channel_mask(test_channel_mask, frame_group);
            local_rle_mask =
                group_channel_mask(
                    test_rle_channel_mask, frame_group) &
                local_mask;
            frame_words_value = 8'd3;
            payload_bytes_value = 10'd0;
            for (local_channel = 0; local_channel < 4;
                 local_channel = local_channel + 1) begin
                if (local_mask[local_channel]) begin
                    if (local_rle_mask[local_channel]) begin
                        frame_words_value = frame_words_value + 8'd1;
                        payload_bytes_value =
                            payload_bytes_value + 10'd2;
                    end else begin
                        frame_words_value =
                            frame_words_value + 8'd32;
                        payload_bytes_value =
                            payload_bytes_value + 10'd128;
                    end
                end
            end
            if (word_index == 0) begin
                expected_frame_word = {
                    8'hf7, test_trigger, test_source, frame_group,
                    local_mask, test_block_id
                };
            end else if (word_index == 1) begin
                expected_frame_word = {
                    8'he3, local_rle_mask, test_slot[1:0],
                    frame_words_value, payload_bytes_value
                };
            end else if (word_index == 2) begin
                expected_frame_word = {
                    !local_mask[3] ? 8'h00 :
                        (local_rle_mask[3] ? 8'h02 : 8'h80),
                    !local_mask[2] ? 8'h00 :
                        (local_rle_mask[2] ? 8'h02 : 8'h80),
                    !local_mask[1] ? 8'h00 :
                        (local_rle_mask[1] ? 8'h02 : 8'h80),
                    !local_mask[0] ? 8'h00 :
                        (local_rle_mask[0] ? 8'h02 : 8'h80)
                };
            end else begin
                payload_index = word_index - 3;
                selected_channel = -1;
                for (local_channel = 0; local_channel < 4;
                     local_channel = local_channel + 1) begin
                    if (local_mask[local_channel] &&
                        selected_channel < 0) begin
                        channel_words =
                            local_rle_mask[local_channel] ? 1 : 32;
                        if (payload_index < channel_words)
                            selected_channel = local_channel;
                        else
                            payload_index =
                                payload_index - channel_words;
                    end
                end
                global_channel =
                    frame_group * 4 + selected_channel;
                if (local_rle_mask[selected_channel])
                    expected_frame_word = {
                        16'd0, rle_channel_value(global_channel), 8'h7f
                    };
                else
                    expected_frame_word = make_payload_word(
                        frame_group, test_slot,
                        selected_channel, payload_index);
            end
        end
    endfunction

    task fill_ring_memory;
        integer fill_group;
        integer fill_slot;
        integer fill_channel;
        integer fill_word;
        integer fill_address;
        begin
            for (fill_group = 0; fill_group < GROUPS;
                 fill_group = fill_group + 1)
                for (fill_slot = 0; fill_slot < 8;
                     fill_slot = fill_slot + 1)
                    for (fill_channel = 0; fill_channel < 4;
                         fill_channel = fill_channel + 1)
                        for (fill_word = 0; fill_word < 32;
                             fill_word = fill_word + 1) begin
                            fill_address =
                                fill_slot * 128 +
                                fill_channel * 32 +
                                fill_word;
                            ring_mem[
                                fill_group*1024 + fill_address
                            ] = {
                                raw_sideband(fill_word),
                                make_payload_word(
                                    fill_group, fill_slot,
                                    fill_channel, fill_word)
                            };
                        end
        end
    endtask

    task configure_rle1_channel;
        input integer rle_group;
        input integer rle_slot;
        input integer rle_channel;
        integer rle_word;
        integer rle_address;
        reg [7:0] rle_value;
        begin
            rle_value =
                rle_channel_value(rle_group * 4 + rle_channel);
            for (rle_word = 0; rle_word < 32;
                 rle_word = rle_word + 1) begin
                rle_address =
                    rle_slot * 128 + rle_channel * 32 + rle_word;
                ring_mem[rle_group*1024 + rle_address] = {
                    4'h0, rle_value, rle_value,
                    rle_value, rle_value
                };
            end
        end
    endtask

    task run_descriptor;
        input [15:0] block_id_value;
        input [15:0] channel_mask_value;
        input trigger_value;
        input source_value;
        input [3:0] group_mask_value;
        input [2:0] slot_value;
        input integer stall_first_header;
        integer done_start;
        integer frame_start;
        integer expected_frame_count;
        integer wait_count;
        integer check_group;
        reg [31:0] held_header;
        begin
            if ((group_mask_value & ~VALID_GROUP_MASK) != 4'd0)
                $fatal(1, "FAIL TB supplied invalid group mask %b",
                       group_mask_value);
            if ((group_mask_value & VALID_GROUP_MASK) == 4'd0)
                $fatal(1, "FAIL TB supplied empty group mask");

            done_start = group_done_count;
            frame_start = frame_count;
            expected_frame_count = 0;
            for (check_group = 0; check_group < GROUPS;
                 check_group = check_group + 1)
                if (group_mask_value[check_group] &&
                    (|group_channel_mask(
                        channel_mask_value, check_group[1:0])))
                    expected_frame_count = expected_frame_count + 1;

            test_block_id = block_id_value;
            test_channel_mask = channel_mask_value;
            test_trigger = trigger_value;
            test_source = source_value;
            test_group_mask = group_mask_value;
            test_slot = slot_value;
            descriptor_inflight = 1'b1;
            expected_pending_groups =
                group_mask_value & VALID_GROUP_MASK;
            expected_group = first_group(expected_pending_groups);
            expected_frame_word_index = 0;

            @(negedge clk);
            frame_ready = stall_first_header ? 1'b0 : 1'b1;
            desc_block_id = block_id_value;
            desc_channel_mask = channel_mask_value;
            desc_trigger = trigger_value;
            desc_source = source_value;
            desc_group_mask = group_mask_value;
            desc_slot = slot_value;
            desc_valid = 1'b1;
            wait_count = 0;
            while (!desc_ready && wait_count < 100) begin
                @(negedge clk);
                wait_count = wait_count + 1;
            end
            if (!desc_ready)
                $fatal(1, "FAIL descriptor ready timeout");
            @(posedge clk);
            @(negedge clk);
            desc_valid = 1'b0;

            if (stall_first_header) begin
                wait_count = 0;
                while (!frame_valid && wait_count < 2000) begin
                    @(posedge clk);
                    wait_count = wait_count + 1;
                end
                if (!frame_valid)
                    $fatal(1, "FAIL stalled header did not appear");
                held_header = frame_data;
                repeat (3) begin
                    @(posedge clk);
                    if (!frame_valid || frame_data !== held_header)
                        $fatal(1,
                            "FAIL first frame word changed under backpressure");
                end
                @(negedge clk);
                frame_ready = 1'b1;
            end

            wait_count = 0;
            while ((group_done_count - done_start) <
                   popcount4(group_mask_value & VALID_GROUP_MASK) &&
                   wait_count < 20000) begin
                @(posedge clk);
                wait_count = wait_count + 1;
            end
            if (wait_count >= 20000)
                $fatal(1,
                    "FAIL descriptor timeout N=%0d block=%04x done=%0d/%0d",
                    NUM_CHANNELS, block_id_value,
                    group_done_count - done_start,
                    popcount4(group_mask_value & VALID_GROUP_MASK));

            repeat (3) @(posedge clk);
            if (expected_pending_groups != 4'd0 ||
                descriptor_inflight)
                $fatal(1, "FAIL descriptor completion bookkeeping");
            if (frame_count - frame_start != expected_frame_count)
                $fatal(1,
                    "FAIL frame count block=%04x got=%0d expected=%0d",
                    block_id_value, frame_count - frame_start,
                    expected_frame_count);
            if (expected_frame_word_index != 0)
                $fatal(1, "FAIL partial frame remained after descriptor");
            if (error)
                $fatal(1, "FAIL backend sticky error after block=%04x",
                       block_id_value);
            completed_descriptors = completed_descriptors + 1;
        end
    endtask

    integer model_group;
    always @(posedge clk) begin
        if (reset || clear) begin
            ring_rd_valid <= {GROUPS{1'b0}};
            ring_response_pending_q <= {GROUPS{1'b0}};
            ring_rd_data <= {GROUPS*36{1'b0}};
            for (model_group = 0; model_group < GROUPS;
                 model_group = model_group + 1)
                ring_stage_data[model_group] <= 36'd0;
        end else begin
            ring_rd_valid <= ring_response_pending_q;
            ring_response_pending_q <= ring_rd_en;
            for (model_group = 0; model_group < GROUPS;
                 model_group = model_group + 1) begin
                if (ring_rd_en[model_group])
                    ring_stage_data[model_group] <=
                        ring_mem[
                            model_group*1024 +
                            ring_rd_addr[model_group*10 +: 10]
                        ];
                if (ring_response_pending_q[model_group])
                    ring_rd_data[model_group*36 +: 36] <=
                        ring_stage_data[model_group];
            end
        end
    end

    always @(posedge clk) begin
        if (reset || clear) begin
            group_done_count = 0;
            frame_count = 0;
            frame_word_count = 0;
            ring_request_count = 0;
            ring_response_count = 0;
            model_outstanding = 0;
            max_model_outstanding = 0;
            stalled_frame_q = 1'b0;
            frame_in_progress_q = 1'b0;
            stalled_job_q = 1'b0;
        end else begin
            if (frame_valid && !frame_ready) begin
                if (stalled_frame_q &&
                    frame_data !== stalled_frame_data_q)
                    $fatal(1,
                        "FAIL frame data changed while valid was stalled");
                stalled_frame_q = 1'b1;
                stalled_frame_data_q = frame_data;
            end else begin
                stalled_frame_q = 1'b0;
            end

            if (frame_in_progress_q && !frame_ready)
                $fatal(1,
                    "FAIL frame_ready dropped after atomic frame admission");

            if (u_dut.encoder_job_valid_q &&
                !u_dut.encoder_job_ready) begin
                if (stalled_job_q &&
                    {u_dut.active_slot_q, u_dut.active_group_q,
                     u_dut.active_block_id_q,
                     u_dut.active_job_channel_mask,
                     u_dut.active_trigger_q,
                     u_dut.active_source_q} !==
                    stalled_job_identity_q)
                    $fatal(1, "FAIL encoder job changed before ready");
                stalled_job_q = 1'b1;
                stalled_job_identity_q = {
                    u_dut.active_slot_q, u_dut.active_group_q,
                    u_dut.active_block_id_q,
                    u_dut.active_job_channel_mask,
                    u_dut.active_trigger_q,
                    u_dut.active_source_q
                };
            end else begin
                stalled_job_q = 1'b0;
            end

            one_count = 0;
            for (monitor_group = 0; monitor_group < GROUPS;
                 monitor_group = monitor_group + 1)
                if (ring_rd_en[monitor_group])
                    one_count = one_count + 1;
            if (one_count > 1)
                $fatal(1, "FAIL ring request was not one-hot: %b",
                       ring_rd_en);
            if (one_count == 1) begin
                if (!descriptor_inflight)
                    $fatal(1, "FAIL ring request without descriptor");
                if (ring_rd_en !==
                    ({{(GROUPS-1){1'b0}}, 1'b1} <<
                     expected_group))
                    $fatal(1,
                        "FAIL ring request group got=%b expected=%0d",
                        ring_rd_en, expected_group);
                for (monitor_group = 1; monitor_group < GROUPS;
                     monitor_group = monitor_group + 1)
                    if (ring_rd_addr[monitor_group*10 +: 10] !==
                        ring_rd_addr[9:0])
                        $fatal(1,
                            "FAIL ring address was not broadcast");
                if (ring_rd_addr[9:7] !== test_slot)
                    $fatal(1,
                        "FAIL ring slot address got=%0d expected=%0d",
                        ring_rd_addr[9:7], test_slot);
                if (model_outstanding == 0)
                    stable_outstanding_group = expected_group;
                model_outstanding = model_outstanding + 1;
                if (model_outstanding > max_model_outstanding)
                    max_model_outstanding = model_outstanding;
                ring_request_count = ring_request_count + 1;
            end

            one_count = 0;
            for (monitor_group = 0; monitor_group < GROUPS;
                 monitor_group = monitor_group + 1)
                if (ring_rd_valid[monitor_group])
                    one_count = one_count + 1;
            if (one_count > 1)
                $fatal(1, "FAIL ring response was not one-hot: %b",
                       ring_rd_valid);
            if (one_count == 1) begin
                if (model_outstanding <= 0)
                    $fatal(1, "FAIL ring response without request");
                if (ring_rd_valid !==
                    ({{(GROUPS-1){1'b0}}, 1'b1} <<
                     stable_outstanding_group))
                    $fatal(1,
                        "FAIL response group changed with outstanding read");
                model_outstanding = model_outstanding - 1;
                ring_response_count = ring_response_count + 1;
            end
            if (model_outstanding > 0 &&
                u_dut.active_group_q != stable_outstanding_group[1:0])
                $fatal(1,
                    "FAIL active group changed before response drain");

            if (frame_valid && frame_ready) begin
                if (!descriptor_inflight)
                    $fatal(1, "FAIL frame word without descriptor");
                if (!(|group_channel_mask(
                    test_channel_mask, expected_group)))
                    $fatal(1,
                        "FAIL empty-channel group emitted a frame");
                if (frame_data !== expected_frame_word(
                    expected_group, expected_frame_word_index))
                    $fatal(1,
                        "FAIL frame word N=%0d group=%0d index=%0d got=%08x expected=%08x",
                        NUM_CHANNELS, expected_group,
                        expected_frame_word_index, frame_data,
                        expected_frame_word(
                            expected_group,
                            expected_frame_word_index));
                monitor_local_mask = group_channel_mask(
                    test_channel_mask, expected_group);
                monitor_local_rle_mask = group_channel_mask(
                    test_rle_channel_mask, expected_group);
                expected_words = 3;
                for (monitor_group = 0; monitor_group < 4;
                     monitor_group = monitor_group + 1)
                    if (monitor_local_mask[monitor_group])
                        expected_words = expected_words +
                            (monitor_local_rle_mask[monitor_group] ?
                                1 : 32);
                frame_word_count = frame_word_count + 1;
                if (expected_frame_word_index == 0)
                    frame_in_progress_q = 1'b1;
                if (expected_frame_word_index + 1 == expected_words) begin
                    expected_frame_word_index = 0;
                    frame_count = frame_count + 1;
                    frame_in_progress_q = 1'b0;
                end else begin
                    expected_frame_word_index =
                        expected_frame_word_index + 1;
                end
            end

            if (u_dut.encoder_job_done) begin
                if (!descriptor_inflight)
                    $fatal(1, "FAIL internal job_done without descriptor");
                if (u_dut.encoder_job_done_slot !== test_slot ||
                    u_dut.encoder_job_done_group !== expected_group ||
                    u_dut.encoder_job_done_block_id !== test_block_id)
                    $fatal(1,
                        "FAIL internal job_done identity slot=%0d/%0d group=%0d/%0d block=%04x/%04x",
                        u_dut.encoder_job_done_slot, test_slot,
                        u_dut.encoder_job_done_group, expected_group,
                        u_dut.encoder_job_done_block_id, test_block_id);
            end

            if (group_done_valid) begin
                if (!descriptor_inflight)
                    $fatal(1, "FAIL group_done without descriptor");
                if (popcount4(group_done_mask) != 1)
                    $fatal(1,
                        "FAIL group_done mask was not one-hot: %b",
                        group_done_mask);
                if (group_done_mask !==
                    (4'b0001 << expected_group))
                    $fatal(1,
                        "FAIL group completion order got=%b expected=%0d",
                        group_done_mask, expected_group);
                if (model_outstanding != 0 ||
                    ring_rd_valid != {GROUPS{1'b0}} ||
                    ring_response_pending_q != {GROUPS{1'b0}})
                    $fatal(1,
                        "FAIL group changed before ring response drain");
                if (expected_frame_word_index != 0)
                    $fatal(1,
                        "FAIL group_done before complete frame output");
                expected_pending_groups =
                    expected_pending_groups & ~group_done_mask;
                group_done_count = group_done_count + 1;
                if (expected_pending_groups != 4'd0) begin
                    expected_group =
                        first_group(expected_pending_groups);
                end else begin
                    descriptor_inflight = 1'b0;
                end
            end

            if (error)
                $fatal(1, "FAIL backend error asserted");
        end
    end

    pb_lv9_single_encoder_backend_param_20260731 #(
        .NUM_CHANNELS(NUM_CHANNELS)
    ) u_dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .desc_valid(desc_valid),
        .desc_ready(desc_ready),
        .desc_block_id(desc_block_id),
        .desc_channel_mask(desc_channel_mask),
        .desc_trigger(desc_trigger),
        .desc_source(desc_source),
        .desc_group_mask(desc_group_mask),
        .desc_slot(desc_slot),
        .group_done_valid(group_done_valid),
        .group_done_mask(group_done_mask),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_ready({GROUPS{1'b1}}),
        .ring_stat_rd_en(),
        .ring_stat_rd_slot(),
        .ring_stat_rd_data({(GROUPS*24){1'b0}}),
        .ring_stat_rd_valid({GROUPS{1'b0}}),
        .ring_stat_rd_ready({GROUPS{1'b1}}),
        .frame_free_words(frame_free_words),
        .frame_ready(frame_ready),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .busy(busy),
        .capacity_stop(capacity_stop),
        .error(error)
    );

    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16)
            $fatal(1, "FAIL invalid NUM_CHANNELS=%0d", NUM_CHANNELS);

        fill_ring_memory();
        repeat (6) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;
        repeat (4) @(posedge clk);

        if (!desc_ready || busy)
            $fatal(1, "FAIL backend not idle after reset");
        if (u_dut.encoder_frame_free_words !== 12'hfff)
            $fatal(1,
                "FAIL 4096 free words did not saturate to 12'hfff");

        if (NUM_CHANNELS == 8) begin
            test_rle_channel_mask = 16'd0;
            run_descriptor(
                16'h8108, 16'h0021, 1'b1, 1'b1,
                4'b0011, 3'd6, 1);
            run_descriptor(
                16'h8208, 16'h0080, 1'b0, 1'b1,
                4'b0010, 3'd5, 0);
            run_descriptor(
                16'h8308, 16'h0010, 1'b1, 1'b0,
                4'b0011, 3'd7, 0);
            configure_rle1_channel(0, 4, 0);
            test_rle_channel_mask = 16'h0001;
            run_descriptor(
                16'h8408, 16'h0011, 1'b0, 1'b0,
                4'b0011, 3'd4, 0);
        end else if (NUM_CHANNELS == 12) begin
            test_rle_channel_mask = 16'd0;
            run_descriptor(
                16'h8112, 16'h0421, 1'b1, 1'b1,
                4'b0111, 3'd6, 1);
            run_descriptor(
                16'h8212, 16'h0808, 1'b0, 1'b1,
                4'b0101, 3'd5, 0);
            run_descriptor(
                16'h8312, 16'h0200, 1'b1, 1'b0,
                4'b0111, 3'd7, 0);
            configure_rle1_channel(0, 4, 0);
            test_rle_channel_mask = 16'h0001;
            run_descriptor(
                16'h8412, 16'h0101, 1'b0, 1'b0,
                4'b0101, 3'd4, 0);
        end else begin
            test_rle_channel_mask = 16'd0;
            run_descriptor(
                16'h8116, 16'h8421, 1'b1, 1'b1,
                4'b1111, 3'd6, 1);
            run_descriptor(
                16'h8216, 16'h8001, 1'b0, 1'b1,
                4'b1001, 3'd5, 0);
            run_descriptor(
                16'h8316, 16'h1000, 1'b1, 1'b0,
                4'b1111, 3'd7, 0);
            configure_rle1_channel(0, 4, 0);
            test_rle_channel_mask = 16'h0001;
            run_descriptor(
                16'h8416, 16'h1001, 1'b0, 1'b0,
                4'b1001, 3'd4, 0);
        end

        repeat (5) @(posedge clk);
        if (!desc_ready || busy || capacity_stop || error)
            $fatal(1,
                "FAIL final status ready=%b busy=%b stop=%b error=%b",
                desc_ready, busy, capacity_stop, error);
        if (ring_request_count != ring_response_count)
            $fatal(1,
                "FAIL ring request/response mismatch %0d/%0d",
                ring_request_count, ring_response_count);
        if (completed_descriptors != 4)
            $fatal(1,
                "FAIL completed descriptors got=%0d expected=4",
                completed_descriptors);
        if (max_model_outstanding < 2)
            $fatal(1,
                "FAIL outstanding coverage got=%0d expected>=2",
                max_model_outstanding);

        $display(
            "PASS single_encoder_backend N=%0d groups=%0d descriptors=%0d group_done=%0d frames=%0d frame_words=%0d ring_reads=%0d",
            NUM_CHANNELS, GROUPS, completed_descriptors,
            group_done_count, frame_count,
            frame_word_count, ring_request_count);
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1,
            "FAIL single encoder backend global timeout N=%0d",
            NUM_CHANNELS);
    end
endmodule

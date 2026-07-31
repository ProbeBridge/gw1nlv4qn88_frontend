`timescale 1ns / 1ps

module tb_pb_lv9_capture_ring_probe_param_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer KEEP_GROUP_CHECKSUMS = 1,
    parameter integer KEEP_INTEGRITY_CHECKS = 1
);
    localparam integer GROUPS = NUM_CHANNELS / 4;
    localparam integer BLOCKS = 12;

    reg cap_clk = 1'b0;
    reg enc_clk = 1'b0;
    reg cap_clock_enable = 1'b1;
    reg enc_clock_enable = 1'b1;
    initial begin
        forever begin
            #5;
            if (cap_clock_enable)
                cap_clk = !cap_clk;
            else
                cap_clk = 1'b0;
        end
    end
    initial begin
        #1.75;
        forever begin
            #3;
            if (enc_clock_enable)
                enc_clk = !enc_clk;
            else
                enc_clk = 1'b0;
        end
    end

    reg cap_reset = 1'b1;
    reg enc_reset = 1'b1;
    reg clear = 1'b0;
    reg capture_enable = 1'b0;
    reg source_valid = 1'b0;
    reg source_select = 1'b0;
    reg [NUM_CHANNELS-1:0] channel_enable =
        {NUM_CHANNELS{1'b1}};
    reg [NUM_CHANNELS*8-1:0] channel_major =
        {NUM_CHANNELS*8{1'b0}};
    reg [2:0] trigger_mode = 3'd1;
    reg [15:0] trigger_mask = 16'h0001;
    reg [15:0] trigger_value = 16'h0001;

    wire cap_sample_accept;
    wire cap_block_start_pulse;
    wire [2:0] cap_started_slot;
    wire cap_block_commit_pulse;
    wire [15:0] cap_committed_block_id;
    wire [2:0] cap_committed_slot;
    wire cap_committed_trigger;
    wire cap_slot_release_pulse;
    wire [2:0] cap_released_slot;
    wire [7:0] cap_slot_busy;
    wire cap_capacity_stop;
    wire cap_error;
    wire enc_block_claim_pulse;
    wire enc_scan_done_pulse;
    wire enc_block_release_pulse;
    wire [15:0] enc_active_block_id;
    wire [15:0] enc_active_channel_mask;
    wire enc_active_trigger;
    wire enc_active_source;
    wire [2:0] enc_active_slot;
    wire [GROUPS*36-1:0] enc_group_checksums;
    wire [35:0] enc_scan_checksum;
    wire enc_busy;
    wire enc_empty;
    wire enc_error;

    pb_lv9_capture_ring_probe_param_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .KEEP_GROUP_CHECKSUMS(KEEP_GROUP_CHECKSUMS),
        .KEEP_INTEGRITY_CHECKS(KEEP_INTEGRITY_CHECKS)
    ) dut (
        .cap_clk(cap_clk),
        .enc_clk(enc_clk),
        .cap_reset(cap_reset),
        .enc_reset(enc_reset),
        .cap_clear(clear),
        .enc_clear(clear),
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
        .enc_block_claim_pulse(enc_block_claim_pulse),
        .enc_scan_done_pulse(enc_scan_done_pulse),
        .enc_block_release_pulse(enc_block_release_pulse),
        .enc_active_block_id(enc_active_block_id),
        .enc_active_channel_mask(enc_active_channel_mask),
        .enc_active_trigger(enc_active_trigger),
        .enc_active_source(enc_active_source),
        .enc_active_slot(enc_active_slot),
        .enc_group_checksums(enc_group_checksums),
        .enc_scan_checksum(enc_scan_checksum),
        .enc_busy(enc_busy),
        .enc_empty(enc_empty),
        .enc_error(enc_error),
        .backend_desc_valid(),
        .backend_desc_ready(1'b0),
        .backend_block_id(),
        .backend_channel_mask(),
        .backend_trigger(),
        .backend_source(),
        .backend_group_mask(),
        .backend_slot(),
        .backend_owner_active(),
        .backend_group_pending_mask(),
        .backend_group_done_valid(1'b0),
        .backend_group_done_mask(4'd0),
        .backend_ring_rd_en({GROUPS{1'b0}}),
        .backend_ring_rd_addr({GROUPS*10{1'b0}}),
        .backend_ring_rd_data(),
        .backend_ring_rd_valid(),
        .backend_ring_rd_ready(),
        .backend_ring_stat_rd_en({GROUPS{1'b0}}),
        .backend_ring_stat_rd_slot({GROUPS*3{1'b0}}),
        .backend_ring_stat_rd_data(),
        .backend_ring_stat_rd_valid(),
        .backend_ring_stat_rd_ready()
    );

    function [7:0] sample_byte;
        input integer block_number;
        input integer global_channel;
        input integer beat_number;
        integer run_value;
        begin
            case (global_channel & 3)
                0: run_value = beat_number / 4;
                1: run_value = beat_number / 2;
                2: run_value = beat_number;
                default: run_value = beat_number / 7;
            endcase
            sample_byte =
                block_number * 17 + global_channel * 23 + run_value;
        end
    endfunction

    // run_minus1 is the number of byte changes after the first byte.
    function [5:0] run_m1_through;
        input integer block_number;
        input integer global_channel;
        input integer last_beat;
        integer beat_number;
        integer changes;
        reg [7:0] prior_byte;
        reg [7:0] this_byte;
        begin
            changes = 0;
            prior_byte = sample_byte(block_number, global_channel, 0);
            for (beat_number = 1; beat_number <= last_beat;
                 beat_number = beat_number + 1) begin
                this_byte = sample_byte(
                    block_number, global_channel, beat_number);
                if (this_byte != prior_byte && changes < 63)
                    changes = changes + 1;
                prior_byte = this_byte;
            end
            run_m1_through = changes[5:0];
        end
    endfunction

    // The current ring writes word30 at byte123, then word31 at byte127.
    // Therefore word30 carries the partial low nibble through byte123;
    // an encoder can correct it from the five visible tail bytes.
    function [3:0] expected_sideband;
        input integer block_number;
        input integer global_channel;
        input integer word_number;
        reg [5:0] partial_run_m1;
        reg [5:0] final_run_m1;
        begin
            partial_run_m1 =
                run_m1_through(block_number, global_channel, 123);
            final_run_m1 =
                run_m1_through(block_number, global_channel, 127);
            if (word_number == 30)
                expected_sideband = partial_run_m1[3:0];
            else if (word_number == 31)
                expected_sideband = {
                    1'b0,
                    final_run_m1 == 6'h3f,
                    final_run_m1[5:4]};
            else
                expected_sideband = 4'd0;
        end
    endfunction

    function [35:0] expected_entry;
        input integer block_number;
        input integer group_number;
        input [9:0] address;
        integer local_channel;
        integer global_channel;
        integer word_number;
        reg [31:0] word_data;
        begin
            local_channel = address[6:5];
            global_channel = group_number * 4 + local_channel;
            word_number = address[4:0];
            word_data[7:0] = sample_byte(
                block_number, global_channel, word_number * 4);
            word_data[15:8] = sample_byte(
                block_number, global_channel, word_number * 4 + 1);
            word_data[23:16] = sample_byte(
                block_number, global_channel, word_number * 4 + 2);
            word_data[31:24] = sample_byte(
                block_number, global_channel, word_number * 4 + 3);
            expected_entry = {
                expected_sideband(
                    block_number, global_channel, word_number),
                word_data};
        end
    endfunction

    function [35:0] expected_group_checksum;
        input integer block_number;
        input integer group_number;
        integer local_channel;
        integer word_number;
        reg [9:0] address;
        reg [35:0] checksum;
        begin
            checksum = 36'd0;
            for (local_channel = 0; local_channel < 4;
                 local_channel = local_channel + 1)
                for (word_number = 0; word_number < 32;
                     word_number = word_number + 1) begin
                    address = {
                        block_number[2:0],
                        local_channel[1:0],
                        word_number[4:0]};
                    checksum = checksum ^ expected_entry(
                        block_number, group_number, address);
                end
            expected_group_checksum = checksum;
        end
    endfunction

    integer failures = 0;
    integer starts = 0;
    integer commits = 0;
    integer cap_releases = 0;
    integer claims = 0;
    integer scans = 0;
    integer enc_releases = 0;
    integer read_cycles = 0;
    integer max_outstanding = 0;
    reg [7:0] model_busy = 8'd0;
    reg full_phase = 1'b0;

    task fail;
        input [8*160-1:0] message;
        begin
            failures = failures + 1;
            $display("FAIL N=%0d t=%0t %0s",
                     NUM_CHANNELS, $time, message);
        end
    endtask

    function integer popcount8;
        input [7:0] value;
        integer bit_number;
        begin
            popcount8 = 0;
            for (bit_number = 0; bit_number < 8;
                 bit_number = bit_number + 1)
                popcount8 = popcount8 + value[bit_number];
        end
    endfunction

    reg [7:0] expected_busy_temp;
    always @(posedge cap_clk) begin
        #1;
        if (!cap_reset && !clear) begin
            expected_busy_temp = model_busy;

            if (cap_slot_release_pulse) begin
                if (!expected_busy_temp[cap_released_slot])
                    fail("capture domain released a slot not owned");
                expected_busy_temp[cap_released_slot] = 1'b0;
                cap_releases = cap_releases + 1;
            end

            if (cap_block_start_pulse) begin
                if (expected_busy_temp[cap_started_slot])
                    fail("capture started in an owned slot");
                if (cap_started_slot !== starts[2:0])
                    fail("capture start slot sequence mismatch");
                expected_busy_temp[cap_started_slot] = 1'b1;
                starts = starts + 1;
            end

            model_busy = expected_busy_temp;
            if (cap_slot_busy !== model_busy) begin
                $display(
                    "BUSY_MISMATCH got=%02x expected=%02x release=%b/%0d start=%b/%0d seen=%0d schedule=%b apply=%b",
                    cap_slot_busy, model_busy,
                    cap_slot_release_pulse, cap_released_slot,
                    cap_block_start_pulse, cap_started_slot,
                    dut.release_seen_q, dut.release_schedule_q,
                    dut.release_apply_q
                );
                fail("slot_busy disagrees with ownership scoreboard");
            end
            if (popcount8(model_busy) > max_outstanding)
                max_outstanding = popcount8(model_busy);

            if (cap_block_commit_pulse) begin
                if (cap_committed_block_id !== commits[15:0])
                    fail("capture commit block id mismatch");
                if (cap_committed_slot !== commits[2:0])
                    fail("capture commit slot mismatch");
                if (cap_committed_trigger !== (commits == 0))
                    fail("one-shot trigger commit mismatch");
                commits = commits + 1;
            end

            if (cap_error)
                fail("capture probe asserted cap_error");
            if (cap_capacity_stop && !full_phase)
                fail("capture stopped despite encoder keeping pace");
        end
    end

    reg [9:0] issued_address_q;
    reg issued_address_valid_q;
    reg [9:0] returned_address_q;
    reg returned_address_valid_q;
    integer checked_group;
    reg [35:0] expected_read_data;
    reg [35:0] expected_fold;
    reg [35:0] expected_group_value;
    always @(posedge enc_clk) begin
        if (enc_reset || clear) begin
            issued_address_q = 10'd0;
            issued_address_valid_q = 1'b0;
            returned_address_q = 10'd0;
            returned_address_valid_q = 1'b0;
        end else begin
            returned_address_valid_q = issued_address_valid_q;
            returned_address_q = issued_address_q;
            issued_address_valid_q = dut.scan_issue;
            if (dut.scan_issue)
                issued_address_q = dut.ring_fast_rd_addr[9:0];
        end

        #1;
        if (!enc_reset && !clear) begin
            if (enc_block_claim_pulse) begin
                if (enc_active_block_id !== claims[15:0])
                    fail("encoder claim block id mismatch");
                if (enc_active_slot !== claims[2:0])
                    fail("encoder claim slot mismatch");
                if (enc_active_channel_mask !==
                    (16'hffff >> (16-NUM_CHANNELS))) begin
                    $display("MASK got=%04x expected=%04x",
                             enc_active_channel_mask,
                             (16'hffff >> (16-NUM_CHANNELS)));
                    $display("MASK internals tb=%04x enc_desc=%04x desc_q=%04x meta_q=%04x block_q=%04x comb=%04x",
                             channel_enable,
                             dut.enc_desc_channel_mask,
                             dut.desc_channel_mask_q,
                             dut.metadata_channel_mask_q,
                             dut.block_channel_mask_q,
                             dut.channel_mask_16);
                    fail("encoder channel mask mismatch");
                end
                if (enc_active_trigger !== (claims == 0))
                    fail("encoder descriptor one-shot trigger mismatch");
                if (enc_active_source !== claims[0])
                    fail("encoder descriptor source mismatch");
                claims = claims + 1;
            end

            if (|dut.ring_fast_rd_valid) begin
                if (!(&dut.ring_fast_rd_valid))
                    fail("parallel ring read valid mismatch");
                if (!returned_address_valid_q)
                    fail("ring returned data without a prior read issue");
                if (returned_address_q[9:7] !==
                    enc_active_block_id[2:0])
                    fail("scanner read from wrong slot");
                for (checked_group = 0; checked_group < GROUPS;
                     checked_group = checked_group + 1) begin
                    expected_read_data = expected_entry(
                        enc_active_block_id,
                        checked_group,
                        returned_address_q);
                    if (dut.ring_fast_rd_data[
                            checked_group*36 +: 36] !==
                        expected_read_data)
                        fail("ring data/sideband mismatch during scan");
                end
                read_cycles = read_cycles + 1;
            end

            if (enc_scan_done_pulse) begin
                if (enc_active_block_id !== scans[15:0])
                    fail("scan completion block order mismatch");
                expected_fold = 36'd0;
                for (checked_group = 0; checked_group < GROUPS;
                     checked_group = checked_group + 1) begin
                    expected_group_value = expected_group_checksum(
                        scans, checked_group);
                    if ((KEEP_GROUP_CHECKSUMS != 0) &&
                        enc_group_checksums[
                            checked_group*36 +: 36] !==
                        expected_group_value)
                        fail("per-group scan checksum mismatch");
                    expected_fold =
                        expected_fold ^ expected_group_value;
                end
                if (enc_scan_checksum !== expected_fold)
                    fail("folded scan checksum mismatch");
                scans = scans + 1;
            end

            if (enc_block_release_pulse)
                enc_releases = enc_releases + 1;
            if (enc_error)
                fail("capture probe asserted enc_error");
        end
    end

    integer drive_block;
    integer drive_beat;
    integer drive_channel;
    integer wait_cycles;
    integer normal_max_outstanding;
    integer paused_release_catchup;
    integer boundary_release_cases = 0;
    reg sampled_accept;
    reg [5:0] partial_tail_coverage;
    reg [5:0] final_tail_coverage;

    task run_release_boundary_case;
        input integer inject_beat;
        integer case_block;
        integer case_beat;
        integer case_channel;
        integer case_wait;
        integer release_injected;
        begin
            @(negedge cap_clk);
            full_phase = 1'b1;
            clear = 1'b1;
            force dut.cap_consumer_count = 5'd0;
            repeat (4) @(posedge cap_clk);
            @(negedge cap_clk);
            clear = 1'b0;

            starts = 0;
            commits = 0;
            cap_releases = 0;
            claims = 0;
            scans = 0;
            enc_releases = 0;
            read_cycles = 0;
            model_busy = 8'd0;
            max_outstanding = 0;
            release_injected = 0;

            capture_enable = 1'b1;
            source_valid = 1'b1;
            for (case_block = 0; case_block < 9;
                 case_block = case_block + 1) begin
                source_select = case_block[0];
                for (case_beat = 0; case_beat < 128;
                     case_beat = case_beat + 1) begin
                    for (case_channel = 0;
                         case_channel < NUM_CHANNELS;
                         case_channel = case_channel + 1)
                        channel_major[case_channel*8 +: 8] =
                            sample_byte(
                                case_block, case_channel, case_beat);

                    if (!release_injected &&
                        dut.capture_slot_q == 3'd7 &&
                        dut.input_beat_index_q == inject_beat[6:0]) begin
                        force dut.cap_consumer_count = 5'd1;
                        release_injected = 1;
                    end

                    @(posedge cap_clk);
                    sampled_accept = cap_sample_accept;
                    #1;
                    if (!sampled_accept)
                        fail("release-boundary stream beat was rejected");
                    @(negedge cap_clk);
                end
            end
            source_valid = 1'b0;

            case_wait = 0;
            while ((starts < 9 || commits < 9 ||
                    cap_releases < 1) && case_wait < 5000) begin
                @(posedge cap_clk);
                case_wait = case_wait + 1;
            end
            repeat (8) @(posedge cap_clk);

            if (!release_injected)
                fail("release-boundary injection point was not reached");
            if (starts != 9 || commits != 9)
                fail("release-boundary case did not capture nine blocks");
            if (cap_releases != 1)
                fail("release-boundary case did not release exactly slot 0");
            if (cap_slot_busy != 8'hff || model_busy != 8'hff)
                fail("released slot 0 was not reoccupied by block eight");
            if (cap_error || enc_error)
                fail("release-boundary case raised an error");

            boundary_release_cases =
                boundary_release_cases + 1;

            @(negedge cap_clk);
            clear = 1'b1;
            repeat (4) @(posedge cap_clk);
            release dut.cap_consumer_count;
            repeat (2) @(posedge cap_clk);
            @(negedge cap_clk);
            model_busy = 8'd0;
            clear = 1'b0;
            full_phase = 1'b0;
        end
    endtask

    initial begin
`ifdef DUMP_WAVE
        $dumpfile("tb_pb_lv9_capture_ring_probe_param_20260730.vcd");
        $dumpvars(0, tb_pb_lv9_capture_ring_probe_param_20260730);
`endif

        // Explicitly cover a low-nibble change in the final four bytes.
        partial_tail_coverage = run_m1_through(0, 0, 123);
        final_tail_coverage = run_m1_through(0, 0, 127);
        if (partial_tail_coverage[3:0] ==
            final_tail_coverage[3:0])
            fail("tail-change sideband coverage pattern is ineffective");

        repeat (8) @(posedge cap_clk);
        cap_reset = 1'b0;
        enc_reset = 1'b0;
        repeat (5) @(posedge cap_clk);

        capture_enable = 1'b1;
        source_valid = 1'b1;
        for (drive_block = 0; drive_block < BLOCKS;
             drive_block = drive_block + 1) begin
            source_select = drive_block[0];
            for (drive_beat = 0; drive_beat < 128;
                 drive_beat = drive_beat + 1) begin
                if (drive_block == 0 &&
                    (drive_beat == 17 || drive_beat == 54 ||
                     drive_beat == 91)) begin
                    source_valid = 1'b0;
                    @(posedge cap_clk);
                    sampled_accept = cap_sample_accept;
                    #1;
                    if (sampled_accept)
                        fail("source-valid gap was accepted");
                    @(negedge cap_clk);
                    source_valid = 1'b1;
                end
                for (drive_channel = 0;
                     drive_channel < NUM_CHANNELS;
                     drive_channel = drive_channel + 1)
                    channel_major[drive_channel*8 +: 8] =
                        sample_byte(
                            drive_block, drive_channel, drive_beat);
                @(posedge cap_clk);
                sampled_accept = cap_sample_accept;
                #1;
                if (!sampled_accept)
                    fail("continuous source beat was not accepted");
                @(negedge cap_clk);
            end
            // Model the product controller disarming after the committed
            // trigger. Keep LEVEL true for the remaining blocks so detector
            // pipeline residue cannot create a second marked descriptor.
            if (drive_block == 0) begin
                source_valid = 1'b0;
                wait_cycles = 0;
                while (commits < 1 && wait_cycles < 16) begin
                    @(posedge cap_clk);
                    wait_cycles = wait_cycles + 1;
                end
                @(negedge cap_clk);
                trigger_mode = 3'd0;
                source_valid = 1'b1;
            end
        end
        source_valid = 1'b0;
        channel_major = {NUM_CHANNELS*8{1'b0}};

        wait_cycles = 0;
        while ((enc_releases < BLOCKS || cap_releases < BLOCKS) &&
               wait_cycles < 10000) begin
            @(posedge cap_clk);
            wait_cycles = wait_cycles + 1;
        end
        repeat (8) @(posedge cap_clk);

        if (starts != BLOCKS)
            fail("not all block starts were observed");
        if (commits != BLOCKS)
            fail("not all block commits were observed");
        if (claims != BLOCKS)
            fail("not all descriptors were claimed");
        if (scans != BLOCKS)
            fail("not all blocks were scanned");
        if (enc_releases != BLOCKS)
            fail("not all encoder releases were observed");
        if (cap_releases != BLOCKS)
            fail("not all releases crossed back to cap_clk");
        if (read_cycles != BLOCKS * 128)
            fail("scanner did not read exactly 128 addresses per block");
        if (model_busy != 8'd0 || cap_slot_busy != 8'd0)
            fail("slot ownership did not drain to zero");
        if (!enc_empty || enc_busy)
            fail("descriptor/scan engine did not drain");
        if (max_outstanding < 2)
            fail("asynchronous overlap coverage was not reached");

        if (failures != 0) begin
            $display("FAIL normal phase N=%0d total_failures=%0d",
                     NUM_CHANNELS, failures);
            $fatal(1);
        end

        normal_max_outstanding = max_outstanding;

        // Hold the encoder reset while four blocks are captured, then stop
        // cap_clk and let the encoder release all four. On cap_clk resume,
        // the consumer-count crossing must replay four releases in order.
        @(negedge cap_clk);
        clear = 1'b1;
        enc_reset = 1'b1;
        repeat (4) @(posedge cap_clk);
        @(negedge cap_clk);
        clear = 1'b0;
        trigger_mode = 3'd1;
        starts = 0;
        commits = 0;
        cap_releases = 0;
        claims = 0;
        scans = 0;
        enc_releases = 0;
        read_cycles = 0;
        model_busy = 8'd0;
        max_outstanding = 0;

        capture_enable = 1'b1;
        source_valid = 1'b1;
        for (drive_block = 0; drive_block < 4;
             drive_block = drive_block + 1) begin
            source_select = drive_block[0];
            for (drive_beat = 0; drive_beat < 128;
                 drive_beat = drive_beat + 1) begin
                for (drive_channel = 0;
                     drive_channel < NUM_CHANNELS;
                     drive_channel = drive_channel + 1)
                    channel_major[drive_channel*8 +: 8] =
                        sample_byte(
                            drive_block, drive_channel, drive_beat);
                @(posedge cap_clk);
                sampled_accept = cap_sample_accept;
                #1;
                if (!sampled_accept)
                    fail("paused-clock setup block was not accepted");
                @(negedge cap_clk);
            end
        end
        source_valid = 1'b0;
        wait_cycles = 0;
        while ((dut.desc_pending_valid_q ||
                dut.desc_stage_valid_q ||
                dut.u_descriptor_cdc.cap_write_q ||
                dut.u_descriptor_cdc.wr_bin_cap != 4) &&
               wait_cycles < 32) begin
            @(posedge cap_clk);
            #1;
            wait_cycles = wait_cycles + 1;
        end
        if (commits != 4 || cap_slot_busy != 8'h0f)
            fail("paused-clock setup did not retain four committed slots");
        if (dut.u_descriptor_cdc.wr_bin_cap != 4 ||
            dut.u_descriptor_cdc.cap_write_q)
            fail("paused-clock setup did not publish four descriptors");

        @(negedge cap_clk);
        cap_clock_enable = 1'b0;
        enc_reset = 1'b0;
        wait_cycles = 0;
        while (enc_releases < 4 && wait_cycles < 5000) begin
            @(posedge enc_clk);
            wait_cycles = wait_cycles + 1;
        end
        repeat (6) @(posedge enc_clk);
        if (enc_releases != 4) begin
            $display(
                "PAUSED_DRAIN releases=%0d claims=%0d scans=%0d reads=%0d wr_bin=%0d wr_gray=%0h rd_bin=%0d rd_gray=%0h cap_write_q=%b pending=%b stage=%b",
                enc_releases, claims, scans, read_cycles,
                dut.u_descriptor_cdc.wr_bin_cap,
                dut.u_descriptor_cdc.wr_gray_cap,
                dut.u_descriptor_cdc.rd_bin_enc,
                dut.u_descriptor_cdc.rd_gray_enc,
                dut.u_descriptor_cdc.cap_write_q,
                dut.desc_pending_valid_q,
                dut.desc_stage_valid_q);
            fail("encoder did not release four blocks while cap_clk stopped");
        end
        if (claims != 4 || scans != 4 || read_cycles != 4 * 128)
            fail("paused-clock encoder did not scan all four blocks");
        if (cap_releases != 0 || cap_slot_busy != 8'h0f)
            fail("capture ownership changed while cap_clk was stopped");

        cap_clock_enable = 1'b1;
        wait_cycles = 0;
        while (cap_releases < 4 && wait_cycles < 100) begin
            @(posedge cap_clk);
            wait_cycles = wait_cycles + 1;
        end
        repeat (4) @(posedge cap_clk);
        if (cap_releases != 4)
            fail("consumer count did not replay four releases");
        if (cap_slot_busy != 8'd0 || model_busy != 8'd0)
            fail("consumer-count catch-up did not clear ownership");
        if (!enc_empty || enc_busy)
            fail("paused-clock descriptor engine did not drain");
        paused_release_catchup = cap_releases;

        if (failures != 0) begin
            $display("FAIL paused-clock phase N=%0d total_failures=%0d",
                     NUM_CHANNELS, failures);
            $fatal(1);
        end

        if (NUM_CHANNELS == 8) begin
            // With the two-stage release scheduler, forcing consumer count at
            // input beats 124/125 applies slot 0's release on the block-last
            // load edge and on the following final-processing edge.
            run_release_boundary_case(124);
            run_release_boundary_case(125);
            if (failures != 0) begin
                $display(
                    "FAIL release-boundary phase N=%0d total_failures=%0d",
                    NUM_CHANNELS, failures);
                $fatal(1);
            end
        end

        // Reset ownership, stop enc_clk, then deliberately fill all eight
        // slots. The ninth block must be rejected without changing slot 0.
        @(negedge cap_clk);
        full_phase = 1'b1;
        clear = 1'b1;
        repeat (4) @(posedge cap_clk);
        @(negedge cap_clk);
        clear = 1'b0;
        starts = 0;
        commits = 0;
        cap_releases = 0;
        model_busy = 8'd0;
        max_outstanding = 0;

        @(negedge enc_clk);
        enc_clock_enable = 1'b0;
        repeat (2) @(posedge cap_clk);

        capture_enable = 1'b1;
        source_valid = 1'b1;
        for (drive_block = 0; drive_block < 8;
             drive_block = drive_block + 1) begin
            source_select = drive_block[0];
            for (drive_beat = 0; drive_beat < 128;
                 drive_beat = drive_beat + 1) begin
                for (drive_channel = 0;
                     drive_channel < NUM_CHANNELS;
                     drive_channel = drive_channel + 1)
                    channel_major[drive_channel*8 +: 8] =
                        sample_byte(
                            drive_block, drive_channel, drive_beat);
                @(posedge cap_clk);
                sampled_accept = cap_sample_accept;
                #1;
                if (!sampled_accept)
                    fail("one of the first eight full-ring blocks stalled");
                @(negedge cap_clk);
            end
        end

        for (drive_channel = 0; drive_channel < NUM_CHANNELS;
             drive_channel = drive_channel + 1)
            channel_major[drive_channel*8 +: 8] =
                sample_byte(8, drive_channel, 0);
        @(posedge cap_clk);
        sampled_accept = cap_sample_accept;
        #1;
        if (sampled_accept)
            fail("ninth block overwrote a busy slot");
        @(negedge cap_clk);
        source_valid = 1'b0;
        repeat (12) @(posedge cap_clk);

        if (starts != 8)
            fail("full-ring phase did not start exactly eight blocks");
        if (commits != 8)
            fail("full-ring phase did not commit exactly eight blocks");
        if (cap_releases != 0)
            fail("slot released while encoder clock was stopped");
        if (model_busy != 8'hff || cap_slot_busy != 8'hff)
            fail("full-ring ownership bitmap is not ff");
        if (!cap_capacity_stop)
            fail("full-ring phase did not report capacity stop");
        if (cap_error)
            fail("full-ring protection raised a protocol error");

        if (failures == 0)
            $display(
                "PASS capture-ring N=%0d groups=%0d streaming_blocks=%0d input_gaps=3 boundary_release_cases=%0d max_outstanding=%0d paused_release_catchup=%0d full_slots=8 tail_partial=%0d tail_final=%0d",
                NUM_CHANNELS, GROUPS, BLOCKS,
                boundary_release_cases, normal_max_outstanding,
                paused_release_catchup,
                partial_tail_coverage, final_tail_coverage);
        else begin
            $display("FAIL full phase N=%0d total_failures=%0d",
                     NUM_CHANNELS, failures);
            $fatal(1);
        end
        $finish;
    end
endmodule

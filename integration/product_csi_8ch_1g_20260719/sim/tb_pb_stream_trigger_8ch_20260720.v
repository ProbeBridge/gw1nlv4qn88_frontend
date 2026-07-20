`timescale 1ns / 1ps

module tb_pb_stream_trigger_8ch_20260720;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg sample_accept = 1'b0;
    reg [31:0] channel_major = 32'd0;
    reg input_block_done = 1'b0;
    reg trigger_enable = 1'b1;
    reg [1:0] trigger_mode = 2'd0;
    reg [3:0] trigger_mask = 4'h1;
    reg [3:0] trigger_value = 4'h1;
    reg arm_event = 1'b0;
    reg ack_event = 1'b0;
    reg [2:0] next_capture_slot = 3'd0;
    wire armed;
    wire fired;
    wire block_triggered;
    wire [7:0] slot_trigger_fast;

    integer tests_passed = 0;
    integer beat_index;
    integer sample_bit;
    reg [7:0] baseline;
    reg [7:0] trigger_beat;

    always #5 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    pb_stream_trigger_8ch_20260720 u_trigger (
        .clk(cap_clk),
        .reset(reset),
        .clear(clear),
        .sample_accept(sample_accept),
        .channel_major(channel_major),
        .input_block_done(input_block_done),
        .trigger_enable(trigger_enable),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .arm_event(arm_event),
        .ack_event(ack_event),
        .armed(armed),
        .fired(fired),
        .block_triggered(block_triggered)
    );

    pb_trigger_slot_tags_8_20260720 u_tags (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(clear),
        .input_block_done(input_block_done),
        .next_capture_slot(next_capture_slot),
        .block_triggered(block_triggered),
        .slot_trigger_fast(slot_trigger_fast)
    );

    task cap_step;
        input [7:0] samples;
        input accept;
        input block_done;
        input [2:0] next_slot;
        input arm;
        input ack;
        begin
            @(negedge cap_clk);
            channel_major = 32'd0;
            channel_major[7:0] = samples;
            sample_accept = accept;
            input_block_done = block_done;
            next_capture_slot = next_slot;
            arm_event = arm;
            ack_event = ack;
            @(posedge cap_clk);
            #1;
        end
    endtask

    task apply_reset;
        begin
            reset = 1'b1;
            clear = 1'b0;
            sample_accept = 1'b0;
            channel_major = 32'd0;
            input_block_done = 1'b0;
            arm_event = 1'b0;
            ack_event = 1'b0;
            next_capture_slot = 3'd0;
            trigger_enable = 1'b1;
            trigger_mask = 4'h1;
            trigger_value = 4'h1;
            repeat (4) @(posedge cap_clk);
            reset = 1'b0;
            repeat (2) @(posedge cap_clk);
        end
    endtask

    task pulse_ack;
        begin
            cap_step(8'h00, 1'b0, 1'b0, next_capture_slot,
                     1'b0, 1'b1);
            cap_step(8'h00, 1'b0, 1'b0, next_capture_slot,
                     1'b0, 1'b0);
            if (armed || fired || u_trigger.arm_pending)
                $fatal(1, "FAIL ACK armed=%b fired=%b pending=%b",
                       armed, fired, u_trigger.arm_pending);
        end
    endtask

    task check_pc_first_event;
        input [1:0] mode;
        input [7:0] samples;
        input previous;
        input integer expected;
        integer index;
        integer first_event;
        reg prior;
        reg matched;
        reg event_now;
        begin
            prior = previous;
            first_event = -1;
            for (index = 0; index < 8; index = index + 1) begin
                matched = samples[index];
                event_now = (mode == 2'b01) ? (matched && !prior) :
                            (mode == 2'b10) ? (!matched && prior) :
                                             matched;
                if (event_now && first_event < 0)
                    first_event = index;
                prior = matched;
            end
            if (first_event != expected)
                $fatal(1, "FAIL PC scan mode=%0d first=%0d expected=%0d",
                       mode, first_event, expected);
        end
    endtask

    // Events in the old block, including those after ARM, must be ignored.
    // The first event in the next complete block must match a host scan from
    // that marked block's sample zero.
    task run_pending_boundary_case;
        input [1:0] mode;
        input integer offset;
        begin
            apply_reset();
            trigger_mode = mode;
            baseline = (mode == 2'b10) ? 8'hff : 8'h00;

            if (mode == 2'b10) begin
                cap_step(8'hff, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
                cap_step(8'hfb, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
                cap_step(8'hff, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
            end else begin
                cap_step(8'h04, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
                cap_step(8'h00, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
            end
            if (fired || block_triggered)
                $fatal(1, "FAIL pre-ARM event fired mode=%0d", mode);

            cap_step(baseline, 1'b1, 1'b0, 3'd0, 1'b1, 1'b0);
            if (armed || fired || !u_trigger.arm_pending)
                $fatal(1, "FAIL ARM did not remain pending mode=%0d", mode);

            if (mode == 2'b10) begin
                cap_step(8'hfb, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
                cap_step(8'hff, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
            end else begin
                cap_step(8'h04, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
                cap_step(8'h00, 1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
            end
            if (armed || fired || !u_trigger.arm_pending)
                $fatal(1, "FAIL pending ARM saw old-block event mode=%0d",
                       mode);

            trigger_beat = (mode == 2'b10) ?
                ~(8'h01 << offset) : (8'h01 << offset);
            cap_step(trigger_beat, 1'b1, 1'b1, 3'd1, 1'b0, 1'b0);
            if (!fired || armed || u_trigger.arm_pending ||
                !block_triggered)
                $fatal(1, "FAIL boundary mode=%0d offset=%0d armed=%b fired=%b pending=%b block=%b",
                       mode, offset, armed, fired, u_trigger.arm_pending,
                       block_triggered);
            check_pc_first_event(mode, trigger_beat,
                                 (mode == 2'b10), offset);

            for (beat_index = 1; beat_index < 128;
                 beat_index = beat_index + 1)
                cap_step(baseline, 1'b1, 1'b0, 3'd1, 1'b0, 1'b0);
            cap_step(baseline, 1'b1, 1'b1, 3'd2, 1'b0, 1'b0);
            cap_step(baseline, 1'b0, 1'b0, 3'd2, 1'b0, 1'b0);
            repeat (5) @(posedge fast_clk);
            #1;
            if (slot_trigger_fast !== 8'b00000010 || block_triggered)
                $fatal(1, "FAIL boundary tag mode=%0d offset=%0d tags=%b block=%b",
                       mode, offset, slot_trigger_fast, block_triggered);
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    task run_late_offset_case;
        input [1:0] mode;
        input integer offset;
        begin
            apply_reset();
            trigger_mode = mode;
            baseline = (mode == 2'b10) ? 8'hff : 8'h00;
            cap_step(baseline, 1'b1, 1'b0, 3'd0, 1'b1, 1'b0);
            if (armed || !u_trigger.arm_pending)
                $fatal(1, "FAIL late ARM pending mode=%0d", mode);

            cap_step(baseline, 1'b1, 1'b1, 3'd1, 1'b0, 1'b0);
            if (!armed || fired || u_trigger.arm_pending)
                $fatal(1, "FAIL late boundary activation mode=%0d", mode);
            for (beat_index = 1; beat_index < 128;
                 beat_index = beat_index + 1) begin
                trigger_beat = baseline;
                if (beat_index == (offset / 8)) begin
                    sample_bit = offset % 8;
                    trigger_beat[sample_bit] = (mode == 2'b10) ?
                                               1'b0 : 1'b1;
                end
                cap_step(trigger_beat, 1'b1, 1'b0, 3'd1, 1'b0, 1'b0);
            end
            if (!fired || armed || !block_triggered)
                $fatal(1, "FAIL late mode=%0d offset=%0d", mode, offset);

            cap_step(baseline, 1'b1, 1'b1, 3'd2, 1'b0, 1'b0);
            cap_step(baseline, 1'b0, 1'b0, 3'd2, 1'b0, 1'b0);
            repeat (5) @(posedge fast_clk);
            #1;
            if (slot_trigger_fast !== 8'b00000010 || block_triggered)
                $fatal(1, "FAIL late tag mode=%0d offset=%0d tags=%b",
                       mode, offset, slot_trigger_fast);
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    task run_no_trigger_case;
        begin
            apply_reset();
            trigger_mode = 2'b01;
            cap_step(8'h00, 1'b1, 1'b0, 3'd0, 1'b1, 1'b0);
            cap_step(8'h00, 1'b1, 1'b1, 3'd1, 1'b0, 1'b0);
            for (beat_index = 1; beat_index < 128;
                 beat_index = beat_index + 1)
                cap_step(8'h00, 1'b1, 1'b0, 3'd1, 1'b0, 1'b0);
            cap_step(8'h00, 1'b1, 1'b1, 3'd2, 1'b0, 1'b0);
            cap_step(8'h00, 1'b0, 1'b0, 3'd2, 1'b0, 1'b0);
            repeat (5) @(posedge fast_clk);
            #1;
            if (fired || !armed || slot_trigger_fast != 8'd0)
                $fatal(1, "FAIL no-trigger armed=%b fired=%b tags=%b",
                       armed, fired, slot_trigger_fast);
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    task run_offset1023_no_bubble_case;
        begin
            apply_reset();
            trigger_mode = 2'b01;
            cap_step(8'h00, 1'b1, 1'b0, 3'd7, 1'b1, 1'b0);
            cap_step(8'h00, 1'b1, 1'b1, 3'd0, 1'b0, 1'b0);
            for (beat_index = 1; beat_index < 128;
                 beat_index = beat_index + 1)
                cap_step((beat_index == 127) ? 8'h80 : 8'h00,
                         1'b1, 1'b0, 3'd0, 1'b0, 1'b0);
            if (!fired || !block_triggered)
                $fatal(1, "FAIL no-bubble offset1023 did not fire");

            // The next block's sample0 is accepted on the same edge that
            // publishes the completed slot. The old slot must retain its tag.
            cap_step(8'h00, 1'b1, 1'b1, 3'd1, 1'b0, 1'b0);
            cap_step(8'h00, 1'b0, 1'b0, 3'd1, 1'b0, 1'b0);
            repeat (5) @(posedge fast_clk);
            #1;
            if (slot_trigger_fast !== 8'b00000001 || block_triggered)
                $fatal(1, "FAIL no-bubble offset1023 tags=%b block=%b",
                       slot_trigger_fast, block_triggered);
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    task run_fire_ack_priority_case;
        begin
            apply_reset();
            trigger_mode = 2'b01;
            cap_step(8'h00, 1'b1, 1'b0, 3'd0, 1'b1, 1'b0);
            cap_step(8'h01, 1'b1, 1'b1, 3'd1, 1'b0, 1'b1);
            if (!fired || armed || u_trigger.arm_pending)
                $fatal(1, "FAIL simultaneous boundary fire/ACK priority");
            cap_step(8'h00, 1'b0, 1'b0, 3'd1, 1'b0, 1'b0);
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    task run_arm_on_boundary_case;
        begin
            apply_reset();
            trigger_mode = 2'b01;
            cap_step(8'h80, 1'b1, 1'b1, 3'd1, 1'b1, 1'b0);
            if (!fired || armed || u_trigger.arm_pending ||
                !block_triggered)
                $fatal(1, "FAIL same-cycle ARM/boundary offset7");
            pulse_ack();
            tests_passed = tests_passed + 1;
        end
    endtask

    initial begin
        run_pending_boundary_case(2'b00, 0);
        run_pending_boundary_case(2'b00, 7);
        run_pending_boundary_case(2'b01, 0);
        run_pending_boundary_case(2'b01, 7);
        run_pending_boundary_case(2'b10, 0);
        run_pending_boundary_case(2'b10, 7);
        run_late_offset_case(2'b00, 8);
        run_late_offset_case(2'b00, 1023);
        run_late_offset_case(2'b01, 8);
        run_late_offset_case(2'b01, 1023);
        run_late_offset_case(2'b10, 8);
        run_late_offset_case(2'b10, 1023);
        run_no_trigger_case();
        run_offset1023_no_bubble_case();
        run_fire_ack_priority_case();
        run_arm_on_boundary_case();
        $display("PASS tb_pb_stream_trigger_8ch_20260720 cases=%0d",
                 tests_passed);
        $finish;
    end
endmodule

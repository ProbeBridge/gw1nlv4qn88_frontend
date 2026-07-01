`timescale 1ns/1ps

module tb_la_bpd2_adaptive_encoder16;
    localparam [3:0] MODE_COUNTER16 = 4'h5;
    localparam [3:0] MODE_OVERFLOW  = 4'he;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg start_frame = 1'b0;
    reg end_frame = 1'b0;
    reg in_valid = 1'b0;
    reg [127:0] channel_major = 128'd0;
    reg fixed2_enable = 1'b1;
    reg event_enable = 1'b1;
    reg event_vcd_enable = 1'b1;
    reg bus_counter16_enable = 1'b1;
    reg raw_escape_enable = 1'b1;
    reg [15:0] fixed_mask = 16'd0;
    reg [15:0] frame_groups = 16'd0;
    reg [7:0] realtime_credit_words = 8'd0;
    reg external_valid = 1'b0;
    reg external_realtime_ok = 1'b0;
    reg [15:0] external_cost = 16'd0;
    reg [31:0] external_meta = 32'd0;
    reg out_ready = 1'b1;
    reg stall_output = 1'b0;

    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire frame_active;
    wire frame_done;
    wire [31:0] in_groups;
    wire [31:0] out_words;
    wire [3:0] final_mode;
    wire [15:0] counter_start;
    wire [15:0] counter_step;
    wire [31:0] counter_samples;
    wire counter16_valid_so_far;
    wire [15:0] est_fixed2_groups;
    wire [15:0] est_event_groups;
    wire [15:0] est_aux_groups;
    wire [15:0] est_external_groups;
    wire estimator_decision_valid;
    wire estimator_selected_valid;
    wire [1:0] estimator_selected_id;
    wire [3:0] estimator_selected_mode;
    wire [15:0] estimator_selected_cost;
    wire estimator_overflow_required;
    wire [3:0] estimator_candidate_valid;
    wire [3:0] estimator_candidate_realtime_ok;

    reg [15:0] captured [0:4095];
    integer captured_count;
    integer stall_count;
    integer fd_words;
    reg saw_frame_done;
    reg [255:0] active_case_name;
    integer i;

    la_bpd2_adaptive_encoder16 dut (
        .clk(clk),
        .reset(reset),
        .start_frame(start_frame),
        .end_frame(end_frame),
        .in_valid(in_valid),
        .channel_major(channel_major),
        .fixed2_enable(fixed2_enable),
        .event_enable(event_enable),
        .event_vcd_enable(event_vcd_enable),
        .bus_counter16_enable(bus_counter16_enable),
        .raw_escape_enable(raw_escape_enable),
        .fixed_mask(fixed_mask),
        .frame_groups(frame_groups),
        .realtime_credit_words(realtime_credit_words),
        .external_valid(external_valid),
        .external_realtime_ok(external_realtime_ok),
        .external_cost(external_cost),
        .external_meta(external_meta),
        .out_ready(out_ready),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .frame_active(frame_active),
        .frame_done(frame_done),
        .in_groups(in_groups),
        .out_words(out_words),
        .final_mode(final_mode),
        .counter_start(counter_start),
        .counter_step(counter_step),
        .counter_samples(counter_samples),
        .counter16_valid_so_far(counter16_valid_so_far),
        .est_fixed2_groups(est_fixed2_groups),
        .est_event_groups(est_event_groups),
        .est_aux_groups(est_aux_groups),
        .est_external_groups(est_external_groups),
        .estimator_decision_valid(estimator_decision_valid),
        .estimator_selected_valid(estimator_selected_valid),
        .estimator_selected_id(estimator_selected_id),
        .estimator_selected_mode(estimator_selected_mode),
        .estimator_selected_cost(estimator_selected_cost),
        .estimator_overflow_required(estimator_overflow_required),
        .estimator_candidate_valid(estimator_candidate_valid),
        .estimator_candidate_realtime_ok(estimator_candidate_realtime_ok)
    );

    always #4 clk = ~clk;

    always @(posedge clk) begin
        if (reset) begin
            captured_count <= 0;
            stall_count <= 0;
            saw_frame_done <= 1'b0;
            out_ready <= 1'b1;
        end else begin
            if (stall_output) begin
                stall_count <= stall_count + 1;
                out_ready <= stall_count[1:0] != 2'd0;
            end else begin
                out_ready <= 1'b1;
            end

            if (out_valid && out_ready) begin
                captured[captured_count] <= out_data;
                $fwrite(fd_words, "%0s,%0t,%0d,%04x\n",
                    active_case_name, $time, captured_count, out_data);
                captured_count <= captured_count + 1;
            end

            if (frame_done) begin
                saw_frame_done <= 1'b1;
            end
        end
    end

    function [127:0] counter_group;
        input [15:0] start_value;
        input [15:0] step_value;
        input integer group_index;
        input integer corrupt;
        integer bit_index;
        integer ch;
        reg [15:0] sample;
        reg [31:0] sample_index;
        begin
            counter_group = 128'd0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                sample_index = (group_index * 8) + bit_index;
                sample = start_value + (sample_index * step_value);
                if (corrupt && (bit_index == 3)) begin
                    sample = sample ^ 16'h0040;
                end
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    counter_group[ch * 8 + bit_index] = sample[ch];
                end
            end
        end
    endfunction

    function [127:0] fixed_group;
        input integer group_index;
        input integer channels;
        integer ch;
        integer value_index;
        begin
            fixed_group = 128'd0;
            value_index = group_index + 1;
            fixed_group[0 * 8 +: 8] = value_index[7:0];
            if (channels > 1) begin
                fixed_group[1 * 8 +: 8] = (value_index * 3) & 8'hff;
            end
            for (ch = 2; ch < 16; ch = ch + 1) begin
                fixed_group[ch * 8 +: 8] = 8'd0;
            end
        end
    endfunction

    task reset_dut;
        begin
            @(negedge clk);
            reset = 1'b1;
            start_frame = 1'b0;
            end_frame = 1'b0;
            in_valid = 1'b0;
            channel_major = 128'd0;
            fixed2_enable = 1'b1;
            event_enable = 1'b1;
            event_vcd_enable = 1'b1;
            bus_counter16_enable = 1'b1;
            raw_escape_enable = 1'b1;
            fixed_mask = 16'd0;
            frame_groups = 16'd0;
            realtime_credit_words = 8'd0;
            external_valid = 1'b0;
            external_realtime_ok = 1'b0;
            external_cost = 16'd0;
            external_meta = 32'd0;
            stall_output = 1'b0;
            repeat (6) @(negedge clk);
            reset = 1'b0;
            repeat (2) @(negedge clk);
        end
    endtask

    task check_word;
        input [255:0] name;
        input integer index;
        input [15:0] expected;
        begin
            if (captured[index] !== expected) begin
                $display("FAIL %0s word[%0d]=0x%04x expected=0x%04x",
                    name, index, captured[index], expected);
                $finish(1);
            end
        end
    endtask

    task check_error_frame;
        input [255:0] name;
        input integer start_index;
        input [15:0] reason;
        input [31:0] groups;
        begin
            check_word(name, start_index + 0, 16'hf0b2);
            check_word(name, start_index + 1, 16'hf0ef);
            check_word(name, start_index + 2, reason);
            check_word(name, start_index + 3, groups[15:0]);
            check_word(name, start_index + 4, groups[31:16]);
        end
    endtask

    task run_counter_case;
        input [255:0] name;
        input [15:0] start_value;
        input [15:0] step_value;
        input integer groups;
        input integer corrupt_group;
        input integer use_stall;
        input integer expect_overflow;
        integer timeout;
        integer corrupt;
        reg [31:0] expected_samples;
        begin
            reset_dut();
            active_case_name = name;
            fixed2_enable = 1'b0;
            bus_counter16_enable = 1'b1;
            stall_output = use_stall != 0;
            frame_groups = groups[15:0];
            expected_samples = groups * 8;

            @(negedge clk);
            start_frame = 1'b1;
            @(negedge clk);
            start_frame = 1'b0;

            for (i = 0; i < groups; i = i + 1) begin
                corrupt = (i == corrupt_group);
                @(negedge clk);
                channel_major = counter_group(start_value, step_value, i, corrupt);
                in_valid = 1'b1;
            end

            @(negedge clk);
            in_valid = 1'b0;
            channel_major = 128'd0;
            end_frame = 1'b1;
            @(negedge clk);
            end_frame = 1'b0;

            timeout = 0;
            while ((captured_count < (expect_overflow ? 5 : 6)) && (timeout < 400)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            repeat (8) @(negedge clk);

            if (timeout >= 400) begin
                $display("FAIL %0s timeout captured=%0d overflow=%0d frame_active=%0d",
                    name, captured_count, overflow, frame_active);
                $finish(1);
            end

            if (overflow !== (expect_overflow != 0)) begin
                $display("FAIL %0s overflow=%0d expected=%0d captured=%0d final_mode=0x%0x",
                    name, overflow, expect_overflow, captured_count, final_mode);
                $finish(1);
            end

            if (!saw_frame_done) begin
                $display("FAIL %0s did not pulse frame_done", name);
                $finish(1);
            end

            if (in_groups !== groups[31:0]) begin
                $display("FAIL %0s in_groups=%0d expected=%0d", name, in_groups, groups);
                $finish(1);
            end

            if (expect_overflow) begin
                if ((captured_count != 5) || (final_mode !== MODE_OVERFLOW) || counter16_valid_so_far) begin
                    $display("FAIL %0s overflow state captured=%0d final_mode=0x%0x counter_valid=%0d",
                        name, captured_count, final_mode, counter16_valid_so_far);
                    $finish(1);
                end
                check_error_frame(name, 0, 16'h0002, groups[31:0]);
            end else begin
                if ((captured_count != 6) || (final_mode !== MODE_COUNTER16) ||
                    (counter_start !== start_value) || (counter_step !== step_value) ||
                    (counter_samples !== expected_samples) || !counter16_valid_so_far) begin
                    $display("FAIL %0s descriptor state captured=%0d final=0x%0x start=0x%04x step=0x%04x samples=%0d valid=%0d",
                        name, captured_count, final_mode, counter_start, counter_step, counter_samples, counter16_valid_so_far);
                    $finish(1);
                end

                check_word(name, 0, 16'hf0b2);
                check_word(name, 1, 16'hf510);
                check_word(name, 2, start_value);
                check_word(name, 3, step_value);
                check_word(name, 4, expected_samples[15:0]);
                check_word(name, 5, expected_samples[31:16]);

                if ((est_aux_groups !== groups[15:0]) || (est_fixed2_groups != 16'd0) ||
                    (est_external_groups != 16'd0)) begin
                    $display("FAIL %0s estimator counts fixed=%0d event=%0d aux=%0d ext=%0d expected aux=%0d",
                        name, est_fixed2_groups, est_event_groups, est_aux_groups,
                        est_external_groups, groups);
                    $finish(1);
                end
            end

            $display("PASS %0s groups=%0d start=0x%04x step=0x%04x overflow=%0d words=%0d aux_groups=%0d",
                name, groups, start_value, step_value, overflow, captured_count, est_aux_groups);
        end
    endtask

    task run_fixed2_case;
        input [255:0] name;
        input [15:0] use_fixed_mask;
        input integer channels;
        input integer groups;
        input integer use_stall;
        integer timeout;
        integer expected_words;
        begin
            reset_dut();
            active_case_name = name;
            fixed2_enable = 1'b1;
            bus_counter16_enable = 1'b0;
            fixed_mask = use_fixed_mask;
            frame_groups = groups[15:0];
            stall_output = use_stall != 0;

            if (channels == 2) begin
                expected_words = 4 + groups + 1;
            end else if (channels == 1) begin
                expected_words = 4 + ((groups + 1) / 2) + 1;
            end else begin
                expected_words = 5;
            end

            @(negedge clk);
            start_frame = 1'b1;
            @(negedge clk);
            start_frame = 1'b0;

            for (i = 0; i < groups; i = i + 1) begin
                @(negedge clk);
                channel_major = fixed_group(i, channels);
                in_valid = 1'b1;
            end

            @(negedge clk);
            in_valid = 1'b0;
            channel_major = 128'd0;
            end_frame = 1'b1;
            @(negedge clk);
            end_frame = 1'b0;

            timeout = 0;
            while ((captured_count < expected_words) && (timeout < 1000)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            repeat (6) @(negedge clk);

            if (timeout >= 1000) begin
                $display("FAIL %0s timeout captured=%0d expected=%0d overflow=%0d frame_active=%0d",
                    name, captured_count, expected_words, overflow, frame_active);
                $finish(1);
            end

            if (overflow || !saw_frame_done || (final_mode !== 4'h1) ||
                (captured_count != expected_words) || (in_groups !== groups[31:0])) begin
                $display("FAIL %0s state overflow=%0d done=%0d final=0x%0x captured=%0d expected=%0d in_groups=%0d",
                    name, overflow, saw_frame_done, final_mode, captured_count,
                    expected_words, in_groups);
                $finish(1);
            end

            check_word(name, 0, 16'hf0b2);
            check_word(name, 1, 16'hf101);
            check_word(name, 2, use_fixed_mask);
            check_word(name, 3, groups[15:0]);
            check_word(name, expected_words - 1, 16'hf0e0);

            if (channels == 1) begin
                check_word(name, 4, 16'h0201);
            end else if (channels == 2) begin
                check_word(name, 4, 16'h0301);
                check_word(name, 5, 16'h0602);
                if (est_fixed2_groups !== groups[15:0]) begin
                    $display("FAIL %0s fixed2 estimator groups=%0d expected=%0d",
                        name, est_fixed2_groups, groups);
                    $finish(1);
                end
            end

            $display("PASS %0s fixed_mask=0x%04x channels=%0d groups=%0d words=%0d est_fixed=%0d",
                name, use_fixed_mask, channels, groups, captured_count, est_fixed2_groups);
        end
    endtask

    task run_fixed2_overflow_case;
        input [255:0] name;
        input integer groups;
        integer timeout;
        integer error_start;
        begin
            reset_dut();
            active_case_name = name;
            fixed2_enable = 1'b1;
            bus_counter16_enable = 1'b0;
            fixed_mask = 16'h0003;
            frame_groups = groups[15:0];
            stall_output = 1'b1;

            @(negedge clk);
            start_frame = 1'b1;
            @(negedge clk);
            start_frame = 1'b0;

            for (i = 0; i < groups; i = i + 1) begin
                @(negedge clk);
                if (!overflow) begin
                    channel_major = fixed_group(i, 2);
                    in_valid = 1'b1;
                end else begin
                    channel_major = 128'd0;
                    in_valid = 1'b0;
                end
            end

            @(negedge clk);
            in_valid = 1'b0;
            channel_major = 128'd0;

            timeout = 0;
            while ((!saw_frame_done || (captured_count < 5)) && (timeout < 2000)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            repeat (24) @(negedge clk);

            if (timeout >= 2000) begin
                $display("FAIL %0s timeout captured=%0d overflow=%0d frame_active=%0d fifo=%0d",
                    name, captured_count, overflow, frame_active, dut.output_fifo_level);
                $finish(1);
            end

            if (!overflow || (final_mode !== MODE_OVERFLOW) || (captured_count <= 5) ||
                (in_groups >= groups[31:0])) begin
                $display("FAIL %0s overflow state overflow=%0d final=0x%0x captured=%0d in_groups=%0d groups=%0d",
                    name, overflow, final_mode, captured_count, in_groups, groups);
                $finish(1);
            end

            error_start = captured_count - 5;
            check_error_frame(name, error_start, 16'h0003, in_groups);

            $display("PASS %0s overflow after in_groups=%0d captured_words=%0d error_start=%0d",
                name, in_groups, captured_count, error_start);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/bpd2_adaptive_encoder16/tb_la_bpd2_adaptive_encoder16.vcd");
        $dumpvars(0, tb_la_bpd2_adaptive_encoder16);
`endif
        fd_words = $fopen("reports/sim/bpd2_adaptive_encoder16/adaptive_counter16_words.csv", "w");
        $fwrite(fd_words, "case_name,time_ps,word_index,word_hex\n");

        run_counter_case("counter_step1_64_groups", 16'h0000, 16'h0001, 64, -1, 0, 0);
        run_counter_case("counter_step3_17_groups", 16'h1234, 16'h0003, 17, -1, 0, 0);
        run_counter_case("counter_step1_output_stall", 16'h0100, 16'h0001, 32, -1, 1, 0);
        run_counter_case("counter_corrupt_overflow", 16'h0000, 16'h0001, 16, 7, 0, 1);
        run_fixed2_case("fixed1_stream", 16'h0001, 1, 8, 0);
        run_fixed2_case("fixed2_stream", 16'h0003, 2, 8, 0);
        run_fixed2_case("fixed1_output_stall", 16'h0001, 1, 16, 1);
        run_fixed2_overflow_case("fixed2_output_fifo_overflow", 96);

        $display("PASS tb_la_bpd2_adaptive_encoder16");
        $fclose(fd_words);
        $finish;
    end
endmodule

`timescale 1ns/1ps

module tb_la_bpd2_candidate_estimator16;
    localparam [3:0] MODE_FIXED2     = 4'h1;
    localparam [3:0] MODE_EVENT      = 4'h2;
    localparam [3:0] MODE_RAW_ESCAPE = 4'h3;
    localparam [3:0] MODE_EVENT_VCD  = 4'h4;
    localparam [3:0] MODE_COUNTER16  = 4'h5;
    localparam [3:0] MODE_EXTERNAL   = 4'hf;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg in_valid = 1'b0;
    reg fixed2_enable = 1'b1;
    reg event_enable = 1'b1;
    reg event_vcd_enable = 1'b1;
    reg bus_counter16_enable = 1'b0;
    reg raw_escape_enable = 1'b1;
    reg event_run_pending = 1'b0;
    reg [7:0] realtime_credit_words = 8'd0;
    reg [127:0] prev_channel_major = 128'd0;
    reg [127:0] channel_major = 128'd0;
    reg [15:0] fixed_mask = 16'd0;
    reg [15:0] bus_prev_sample = 16'd0;
    reg [15:0] bus_curr_sample = 16'd0;
    reg [15:0] bus_expected_sample = 16'd0;
    reg external_valid = 1'b0;
    reg external_realtime_ok = 1'b0;
    reg [15:0] external_cost = 16'd0;
    reg [31:0] external_meta = 32'd0;

    wire decision_valid;
    wire selected_valid;
    wire [1:0] selected_id;
    wire [3:0] selected_mode;
    wire [3:0] selected_count;
    wire [15:0] selected_cost;
    wire [31:0] selected_meta;
    wire overflow_required;
    wire [3:0] candidate_valid;
    wire [3:0] candidate_realtime_ok;
    wire [63:0] candidate_cost_flat;
    wire [127:0] candidate_meta_flat;
    wire [15:0] event_mask;

    la_bpd2_candidate_estimator16 dut (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid),
        .fixed2_enable(fixed2_enable),
        .event_enable(event_enable),
        .event_vcd_enable(event_vcd_enable),
        .bus_counter16_enable(bus_counter16_enable),
        .raw_escape_enable(raw_escape_enable),
        .event_run_pending(event_run_pending),
        .realtime_credit_words(realtime_credit_words),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(fixed_mask),
        .bus_prev_sample(bus_prev_sample),
        .bus_curr_sample(bus_curr_sample),
        .bus_expected_sample(bus_expected_sample),
        .external_valid(external_valid),
        .external_realtime_ok(external_realtime_ok),
        .external_cost(external_cost),
        .external_meta(external_meta),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_count(selected_count),
        .selected_cost(selected_cost),
        .selected_meta(selected_meta),
        .overflow_required(overflow_required),
        .candidate_valid(candidate_valid),
        .candidate_realtime_ok(candidate_realtime_ok),
        .candidate_cost_flat(candidate_cost_flat),
        .candidate_meta_flat(candidate_meta_flat),
        .event_mask(event_mask)
    );

    always #4 clk = ~clk;

    task clear_inputs;
        begin
            in_valid = 1'b0;
            fixed2_enable = 1'b1;
            event_enable = 1'b1;
            event_vcd_enable = 1'b1;
            bus_counter16_enable = 1'b0;
            raw_escape_enable = 1'b1;
            event_run_pending = 1'b0;
            realtime_credit_words = 8'd0;
            prev_channel_major = 128'd0;
            channel_major = 128'd0;
            fixed_mask = 16'd0;
            bus_prev_sample = 16'd0;
            bus_curr_sample = 16'd0;
            bus_expected_sample = 16'd0;
            external_valid = 1'b0;
            external_realtime_ok = 1'b0;
            external_cost = 16'd0;
            external_meta = 32'd0;
        end
    endtask

    task set_ch;
        input integer ch;
        input [7:0] value;
        begin
            channel_major[ch*8 +: 8] = value;
        end
    endtask

    task apply_case;
        input [511:0] name;
        input integer expect_selected;
        input integer expect_overflow;
        input [1:0] expect_id;
        input [3:0] expect_mode;
        input [3:0] expect_count;
        input [15:0] expect_cost;
        input [15:0] expect_event_mask;
        input [3:0] expect_candidate_valid;
        input [3:0] expect_candidate_rt;
        begin
            @(negedge clk);
            in_valid = 1'b1;
            @(posedge clk);
            #1;

            if ((event_mask !== expect_event_mask) ||
                (candidate_valid !== expect_candidate_valid) ||
                (candidate_realtime_ok !== expect_candidate_rt)) begin
                $display("FAIL %0s staged candidates mask=0x%04x valid=0x%0x rt=0x%0x expected mask=0x%04x valid=0x%0x rt=0x%0x",
                    name, event_mask, candidate_valid, candidate_realtime_ok,
                    expect_event_mask, expect_candidate_valid, expect_candidate_rt);
                $finish(1);
            end

            @(negedge clk);
            in_valid = 1'b0;
            @(posedge clk);
            #1;

            if ((decision_valid !== 1'b1) ||
                (selected_valid !== (expect_selected != 0)) ||
                (overflow_required !== (expect_overflow != 0))) begin
                $display("FAIL %0s valid selected overflow got=%0d/%0d/%0d expected=1/%0d/%0d",
                    name, decision_valid, selected_valid, overflow_required,
                    expect_selected, expect_overflow);
                $finish(1);
            end

            if ((event_mask !== expect_event_mask) ||
                (candidate_valid !== expect_candidate_valid) ||
                (candidate_realtime_ok !== expect_candidate_rt)) begin
                $display("FAIL %0s held candidates mask=0x%04x valid=0x%0x rt=0x%0x expected mask=0x%04x valid=0x%0x rt=0x%0x",
                    name, event_mask, candidate_valid, candidate_realtime_ok,
                    expect_event_mask, expect_candidate_valid, expect_candidate_rt);
                $finish(1);
            end

            if (expect_selected &&
                ((selected_id !== expect_id) ||
                 (selected_mode !== expect_mode) ||
                 (selected_count !== expect_count) ||
                 (selected_cost !== expect_cost))) begin
                $display("FAIL %0s selected id=%0d mode=0x%0x count=%0d cost=%0d expected id=%0d mode=0x%0x count=%0d cost=%0d meta=0x%08x",
                    name, selected_id, selected_mode, selected_count, selected_cost,
                    expect_id, expect_mode, expect_count, expect_cost, selected_meta);
                $finish(1);
            end

            @(posedge clk);
            #1;
            if (decision_valid || selected_valid || overflow_required ||
                (candidate_valid != 4'd0) || (candidate_realtime_ok != 4'd0) ||
                (event_mask != 16'd0)) begin
                $display("FAIL %0s idle clear decision=%0d selected=%0d overflow=%0d valid=0x%0x rt=0x%0x mask=0x%04x",
                    name, decision_valid, selected_valid, overflow_required,
                    candidate_valid, candidate_realtime_ok, event_mask);
                $finish(1);
            end

            $display("PASS %0s", name);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/bpd2_candidate_estimator16/tb_la_bpd2_candidate_estimator16.vcd");
        $dumpvars(0, tb_la_bpd2_candidate_estimator16);
`endif

        clear_inputs();
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        clear_inputs();
        apply_case("static_event_zero_cost", 1, 0, 2'd1, MODE_EVENT, 4'd0, 16'd0,
            16'h0000, 4'b0110, 4'b0010);

        clear_inputs();
        set_ch(3, 8'h55);
        apply_case("one_changed_event", 1, 0, 2'd1, MODE_EVENT, 4'd1, 16'd1,
            16'h0008, 4'b0110, 4'b0010);

        clear_inputs();
        fixed_mask = 16'h0003;
        set_ch(0, 8'h12);
        set_ch(1, 8'h34);
        apply_case("two_changed_fixed2_wins", 1, 0, 2'd0, MODE_FIXED2, 4'd2, 16'd1,
            16'h0003, 4'b0111, 4'b0001);

        clear_inputs();
        set_ch(0, 8'h12);
        set_ch(1, 8'h34);
        apply_case("two_changed_no_credit_overflows", 0, 1, 2'd0, 4'd0, 4'd0, 16'd0,
            16'h0003, 4'b0110, 4'b0000);

        clear_inputs();
        realtime_credit_words = 8'd1;
        set_ch(0, 8'h12);
        set_ch(1, 8'h34);
        apply_case("two_changed_with_credit_event", 1, 0, 2'd1, MODE_EVENT, 4'd2, 16'd2,
            16'h0003, 4'b0110, 4'b0110);

        clear_inputs();
        event_run_pending = 1'b1;
        set_ch(0, 8'h12);
        apply_case("run_plus_event_no_credit_overflows", 0, 1, 2'd0, 4'd0, 4'd0, 16'd0,
            16'h0001, 4'b0110, 4'b0000);

        clear_inputs();
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        apply_case("raw_escape_not_realtime", 0, 1, 2'd0, 4'd0, 4'd0, 16'd0,
            16'h0007, 4'b0100, 4'b0000);

        clear_inputs();
        event_enable = 1'b0;
        event_vcd_enable = 1'b0;
        realtime_credit_words = 8'd7;
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        apply_case("raw_escape_with_credit", 1, 0, 2'd2, MODE_RAW_ESCAPE, 4'd3, 16'd8,
            16'h0007, 4'b0100, 4'b0100);

        clear_inputs();
        event_enable = 1'b0;
        raw_escape_enable = 1'b0;
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        realtime_credit_words = 8'd2;
        apply_case("event_vcd_three_changed_with_credit", 1, 0, 2'd2, MODE_EVENT_VCD, 4'd3, 16'd3,
            16'h0007, 4'b0100, 4'b0100);

        clear_inputs();
        bus_counter16_enable = 1'b1;
        bus_prev_sample = 16'h1234;
        bus_curr_sample = 16'h1235;
        bus_expected_sample = 16'h1235;
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        apply_case("counter16_aux_wins", 1, 0, 2'd2, MODE_COUNTER16, 4'd0, 16'd0,
            16'h0007, 4'b0100, 4'b0100);

        clear_inputs();
        bus_counter16_enable = 1'b1;
        bus_prev_sample = 16'h1234;
        bus_curr_sample = 16'h1236;
        bus_expected_sample = 16'h1235;
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        apply_case("counter16_mismatch_overflows", 0, 1, 2'd0, 4'd0, 4'd0, 16'd0,
            16'h0007, 4'b0100, 4'b0000);

        clear_inputs();
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        external_valid = 1'b1;
        external_realtime_ok = 1'b1;
        external_cost = 16'd1;
        external_meta = {MODE_EXTERNAL, 4'd3, 8'h5a, 16'h0007};
        apply_case("external_fourth_candidate", 1, 0, 2'd3, MODE_EXTERNAL, 4'd3, 16'd1,
            16'h0007, 4'b1100, 4'b1000);

        $display("PASS tb_la_bpd2_candidate_estimator16");
        $finish;
    end
endmodule

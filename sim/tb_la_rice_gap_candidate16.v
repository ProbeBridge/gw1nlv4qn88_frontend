`timescale 1ns/1ps

module tb_la_rice_gap_candidate16;
    localparam [3:0] MODE_FIXED2     = 4'h1;
    localparam [3:0] MODE_RAW_ESCAPE = 4'h3;
    localparam [3:0] MODE_EVENT_VCD  = 4'h4;
    localparam [3:0] MODE_RICE_GAP   = 4'h6;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg in_valid = 1'b0;
    reg rice_enable = 1'b1;
    reg fixed2_enable = 1'b0;
    reg event_enable = 1'b0;
    reg event_vcd_enable = 1'b0;
    reg bus_counter16_enable = 1'b0;
    reg raw_escape_enable = 1'b0;
    reg event_run_pending = 1'b0;
    reg [7:0] realtime_credit_words = 8'd0;
    reg [15:0] active_mask = 16'hffff;
    reg [127:0] prev_channel_major = 128'd0;
    reg [127:0] channel_major = 128'd0;
    reg [15:0] fixed_mask = 16'd0;
    reg [15:0] bus_prev_sample = 16'd0;
    reg [15:0] bus_curr_sample = 16'd0;
    reg [15:0] bus_expected_sample = 16'd0;

    wire rice_valid;
    wire rice_realtime_ok;
    wire [15:0] rice_cost;
    wire [31:0] rice_meta;
    wire [15:0] rice_event_mask;
    wire [4:0] rice_event_count;
    wire [7:0] rice_gap_bits;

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
    wire [15:0] estimator_event_mask;
    integer timeout;

    la_rice_gap_candidate16 #(
        .RICE_K(1),
        .REALTIME_WORD_BUDGET(1),
        .MODE_RICE_GAP(MODE_RICE_GAP)
    ) rice (
        .enable(rice_enable),
        .realtime_credit_words(realtime_credit_words),
        .active_mask(active_mask),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .candidate_valid(rice_valid),
        .candidate_realtime_ok(rice_realtime_ok),
        .candidate_cost(rice_cost),
        .candidate_meta(rice_meta),
        .event_mask(rice_event_mask),
        .event_count(rice_event_count),
        .rice_gap_bits(rice_gap_bits)
    );

    la_bpd2_candidate_estimator16 estimator (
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
        .external_valid(rice_valid),
        .external_realtime_ok(rice_realtime_ok),
        .external_cost(rice_cost),
        .external_meta(rice_meta),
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
        .event_mask(estimator_event_mask)
    );

    always #4 clk = ~clk;

    task clear_inputs;
        begin
            in_valid = 1'b0;
            rice_enable = 1'b1;
            fixed2_enable = 1'b0;
            event_enable = 1'b0;
            event_vcd_enable = 1'b0;
            bus_counter16_enable = 1'b0;
            raw_escape_enable = 1'b0;
            event_run_pending = 1'b0;
            realtime_credit_words = 8'd0;
            active_mask = 16'hffff;
            prev_channel_major = 128'd0;
            channel_major = 128'd0;
            fixed_mask = 16'd0;
            bus_prev_sample = 16'd0;
            bus_curr_sample = 16'd0;
            bus_expected_sample = 16'd0;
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
        input [7:0] expect_rice_gap_bits;
        input [3:0] expect_candidate_valid;
        input [3:0] expect_candidate_rt;
        begin
            #1;
            if ((rice_event_mask !== expect_event_mask) ||
                (rice_event_count !== {1'b0, expect_count}) ||
                (rice_gap_bits !== expect_rice_gap_bits)) begin
                $display("FAIL %0s rice mask=0x%04x count=%0d gap_bits=%0d expected mask=0x%04x count=%0d gap_bits=%0d",
                    name, rice_event_mask, rice_event_count, rice_gap_bits,
                    expect_event_mask, expect_count, expect_rice_gap_bits);
                $finish(1);
            end

            @(negedge clk);
            in_valid = 1'b1;
            @(posedge clk);
            #1;

            if ((estimator_event_mask !== expect_event_mask) ||
                (candidate_valid !== expect_candidate_valid) ||
                (candidate_realtime_ok !== expect_candidate_rt)) begin
                $display("FAIL %0s staged candidates mask=0x%04x valid=0x%0x rt=0x%0x expected mask=0x%04x valid=0x%0x rt=0x%0x",
                    name, estimator_event_mask, candidate_valid, candidate_realtime_ok,
                    expect_event_mask, expect_candidate_valid, expect_candidate_rt);
                $finish(1);
            end

            @(negedge clk);
            in_valid = 1'b0;

            timeout = 0;
            while (!decision_valid && (timeout < 12)) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (timeout >= 12) begin
                $display("FAIL %0s timeout", name);
                $finish(1);
            end

            if ((decision_valid !== 1'b1) ||
                (selected_valid !== (expect_selected != 0)) ||
                (overflow_required !== (expect_overflow != 0))) begin
                $display("FAIL %0s valid selected overflow got=%0d/%0d/%0d expected=1/%0d/%0d",
                    name, decision_valid, selected_valid, overflow_required,
                    expect_selected, expect_overflow);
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
                (estimator_event_mask != 16'd0)) begin
                $display("FAIL %0s idle clear decision=%0d selected=%0d overflow=%0d valid=0x%0x rt=0x%0x mask=0x%04x",
                    name, decision_valid, selected_valid, overflow_required,
                    candidate_valid, candidate_realtime_ok, estimator_event_mask);
                $finish(1);
            end

            $display("PASS %0s", name);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/rice_gap_candidate16/tb_la_rice_gap_candidate16.vcd");
        $dumpvars(0, tb_la_rice_gap_candidate16);
`endif

        clear_inputs();
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        clear_inputs();
        raw_escape_enable = 1'b1;
        realtime_credit_words = 8'd7;
        set_ch(0, 8'h10);
        set_ch(1, 8'h11);
        set_ch(2, 8'h12);
        set_ch(3, 8'h13);
        set_ch(4, 8'h14);
        set_ch(5, 8'h15);
        set_ch(6, 8'h16);
        set_ch(7, 8'h17);
        apply_case("rice_dense_eight_beats_raw_escape", 1, 0, 2'd3, MODE_RICE_GAP,
            4'd8, 16'd6, 16'h00ff, 8'd16, 4'b1100, 4'b1100);

        clear_inputs();
        realtime_credit_words = 8'd3;
        set_ch(0, 8'h21);
        set_ch(5, 8'h22);
        set_ch(15, 8'h23);
        apply_case("rice_sparse_three_external", 1, 0, 2'd3, MODE_RICE_GAP,
            4'd3, 16'd4, 16'h8021, 8'd12, 4'b1000, 4'b1000);

        clear_inputs();
        realtime_credit_words = 8'd2;
        set_ch(0, 8'h21);
        set_ch(5, 8'h22);
        set_ch(15, 8'h23);
        apply_case("rice_not_realtime_overflows", 0, 1, 2'd0, 4'd0,
            4'd3, 16'd0, 16'h8021, 8'd12, 4'b1000, 4'b0000);

        clear_inputs();
        event_vcd_enable = 1'b1;
        realtime_credit_words = 8'd2;
        set_ch(0, 8'h31);
        set_ch(1, 8'h32);
        set_ch(2, 8'h33);
        apply_case("rice_tie_loses_to_event_vcd", 1, 0, 2'd2, MODE_EVENT_VCD,
            4'd3, 16'd3, 16'h0007, 8'd6, 4'b1100, 4'b1100);

        $display("PASS tb_la_rice_gap_candidate16");
        $finish;
    end
endmodule

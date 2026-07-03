`timescale 1ns/1ps

module tb_la_codec_framework8;
    localparam [3:0] MODE_STATIC    = 4'h0;
    localparam [3:0] MODE_FIXED2    = 4'h1;
    localparam [3:0] MODE_EVENT_VCD = 4'h4;
    localparam [3:0] MODE_PATTERN   = 4'h7;
    localparam [3:0] MODE_RLE       = 4'h9;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg in_valid = 1'b0;
    reg [7:0] enable_mask = 8'hff;
    reg [7:0] realtime_credit_words = 8'd6;
    reg [7:0] encoder_cycle_budget = 8'd8;
    reg [127:0] prev_channel_major = 128'd0;
    reg [127:0] channel_major = 128'd0;
    reg [15:0] fixed_mask = 16'd0;

    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire decision_valid;
    wire selected_valid;
    wire [2:0] selected_id;
    wire [3:0] selected_mode;
    wire [15:0] selected_cost;
    wire [15:0] selected_cycles;
    wire [31:0] selected_meta;
    wire [7:0] candidate_valid;
    wire [7:0] candidate_realtime_ok;
    wire [15:0] event_mask;
    wire [4:0] event_count;
    wire [2:0] decision_level;
    wire [15:0] dispatched_blocks;

    integer timeout;
    integer start_dispatched;
    reg [2:0] got_id;
    reg [3:0] got_mode;
    reg [15:0] got_cost;
    reg [15:0] got_cycles;

    la_codec_framework8 dut (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid),
        .enable_mask(enable_mask),
        .realtime_credit_words(realtime_credit_words),
        .encoder_cycle_budget(encoder_cycle_budget),
        .prev_channel_major(prev_channel_major),
        .channel_major(channel_major),
        .fixed_mask(fixed_mask),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .decision_valid(decision_valid),
        .selected_valid(selected_valid),
        .selected_id(selected_id),
        .selected_mode(selected_mode),
        .selected_cost(selected_cost),
        .selected_cycles(selected_cycles),
        .selected_meta(selected_meta),
        .candidate_valid(candidate_valid),
        .candidate_realtime_ok(candidate_realtime_ok),
        .event_mask(event_mask),
        .event_count(event_count),
        .decision_level(decision_level),
        .dispatched_blocks(dispatched_blocks)
    );

    always #4 clk = ~clk;

    task clear_inputs;
        begin
            in_valid = 1'b0;
            enable_mask = 8'hff;
            realtime_credit_words = 8'd6;
            encoder_cycle_budget = 8'd8;
            prev_channel_major = 128'd0;
            channel_major = 128'd0;
            fixed_mask = 16'd0;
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
        input [2:0] expect_id;
        input [3:0] expect_mode;
        input [15:0] expect_cost;
        input [15:0] expect_cycles;
        input [4:0] expect_event_count;
        begin
            start_dispatched = dispatched_blocks;
            @(negedge clk);
            in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0;

            timeout = 0;
            while (!decision_valid && (timeout < 40)) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end
            if (timeout >= 40) begin
                $display("FAIL %0s decision timeout", name);
                $finish(1);
            end

            if ((selected_valid !== (expect_selected != 0)) ||
                (overflow !== (expect_overflow != 0))) begin
                $display("FAIL %0s decision selected=%0d overflow=%0d expected=%0d/%0d valid=0x%02x rt=0x%02x event_count=%0d expected_event_count=%0d",
                    name, selected_valid, overflow,
                    expect_selected, expect_overflow,
                    candidate_valid, candidate_realtime_ok,
                    event_count, expect_event_count);
                $finish(1);
            end

            if (expect_selected &&
                ((selected_id !== expect_id) ||
                 (selected_mode !== expect_mode) ||
                 (selected_cost !== expect_cost) ||
                 (selected_cycles !== expect_cycles))) begin
                $display("FAIL %0s selected id=%0d mode=0x%0x cost=%0d cycles=%0d expected id=%0d mode=0x%0x cost=%0d cycles=%0d meta=0x%08x",
                    name, selected_id, selected_mode, selected_cost, selected_cycles,
                    expect_id, expect_mode, expect_cost, expect_cycles, selected_meta);
                $finish(1);
            end

            got_id = selected_id;
            got_mode = selected_mode;
            got_cost = selected_cost;
            got_cycles = selected_cycles;

            timeout = 0;
            while ((dispatched_blocks == start_dispatched) && (timeout < 80)) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end
            if (timeout >= 80) begin
                $display("FAIL %0s dispatcher timeout", name);
                $finish(1);
            end

            $display("PASS %0s id=%0d mode=0x%0x cost=%0d cycles=%0d out=0x%04x",
                name, got_id, got_mode, got_cost, got_cycles, out_data);

            repeat (4) @(posedge clk);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/codec_framework8/tb_la_codec_framework8.vcd");
        $dumpvars(0, clk);
        $dumpvars(0, reset);
        $dumpvars(0, in_valid);
        $dumpvars(0, enable_mask);
        $dumpvars(0, realtime_credit_words);
        $dumpvars(0, encoder_cycle_budget);
        $dumpvars(0, fixed_mask);
        $dumpvars(0, decision_valid);
        $dumpvars(0, selected_valid);
        $dumpvars(0, selected_id);
        $dumpvars(0, selected_mode);
        $dumpvars(0, selected_cost);
        $dumpvars(0, selected_cycles);
        $dumpvars(0, overflow);
        $dumpvars(0, out_valid);
        $dumpvars(0, out_data);
        $dumpvars(0, event_mask);
        $dumpvars(0, event_count);
        $dumpvars(0, decision_level);
        $dumpvars(0, dispatched_blocks);
`endif

        clear_inputs();
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (3) @(posedge clk);

        clear_inputs();
        apply_case("static_zero", 1, 0, 3'd1, MODE_STATIC, 16'd0, 16'd1, 5'd0);

        clear_inputs();
        fixed_mask = 16'h0003;
        set_ch(0, 8'h12);
        set_ch(1, 8'h34);
        apply_case("fixed2_wins", 1, 0, 3'd2, MODE_FIXED2, 16'd1, 16'd1, 5'd2);

        clear_inputs();
        set_ch(0, 8'h55);  set_ch(1, 8'haa);  set_ch(2, 8'h55);  set_ch(3, 8'haa);
        set_ch(4, 8'h55);  set_ch(5, 8'haa);  set_ch(6, 8'h55);  set_ch(7, 8'haa);
        set_ch(8, 8'h55);  set_ch(9, 8'haa);  set_ch(10, 8'h55); set_ch(11, 8'haa);
        set_ch(12, 8'h55); set_ch(13, 8'haa); set_ch(14, 8'h55); set_ch(15, 8'haa);
        apply_case("pattern_full_clock", 1, 0, 3'd5, MODE_PATTERN, 16'd3, 16'd2, 5'd16);

        clear_inputs();
        enable_mask = 8'b1000_0001;
        set_ch(3, 8'h77);
        apply_case("rle_only_sparse", 1, 0, 3'd7, MODE_RLE, 16'd2, 16'd2, 5'd1);

        clear_inputs();
        enable_mask = 8'b0000_0001;
        realtime_credit_words = 8'd0;
        encoder_cycle_budget = 8'd1;
        set_ch(0, 8'h11);
        set_ch(1, 8'h22);
        set_ch(2, 8'h33);
        apply_case("raw_not_realtime_overflow", 0, 1, 3'd0, 4'd0, 16'd0, 16'd0, 5'd3);

        $display("PASS tb_la_codec_framework8");
        $finish;
    end
endmodule

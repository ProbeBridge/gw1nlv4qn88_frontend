`timescale 1ns/1ps

module tb_la_bpd2_encoder16;
    localparam integer GROUPS = 1024;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg start_frame = 1'b0;
    reg end_frame = 1'b0;
    reg in_valid = 1'b0;
    reg [127:0] channel_major = 128'd0;
    reg fixed_mode = 1'b0;
    reg [15:0] fixed_mask = 16'd0;
    reg [15:0] frame_groups = GROUPS[15:0];
    reg out_ready = 1'b1;

    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire frame_active;
    wire frame_done;
    wire [31:0] in_groups;
    wire [31:0] out_words;
    wire [3:0] fifo_level;

    integer seen_words;
    integer max_fifo_level;
    integer i;

    la_bpd2_encoder16 #(
        .FIFO_ADDR_BITS(3)
    ) dut (
        .clk(clk),
        .reset(reset),
        .start_frame(start_frame),
        .end_frame(end_frame),
        .in_valid(in_valid),
        .channel_major(channel_major),
        .fixed_mode(fixed_mode),
        .fixed_mask(fixed_mask),
        .frame_groups(frame_groups),
        .out_ready(out_ready),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .frame_active(frame_active),
        .frame_done(frame_done),
        .in_groups(in_groups),
        .out_words(out_words),
        .fifo_level(fifo_level)
    );

    always #4 clk = ~clk;

    always @(posedge clk) begin
        if (reset) begin
            seen_words <= 0;
            max_fifo_level <= 0;
        end else begin
            if (out_valid && out_ready) begin
                seen_words <= seen_words + 1;
            end
            if (fifo_level > max_fifo_level) begin
                max_fifo_level <= fifo_level;
            end
        end
    end

    task reset_dut;
        begin
            @(negedge clk);
            reset = 1'b1;
            start_frame = 1'b0;
            end_frame = 1'b0;
            in_valid = 1'b0;
            channel_major = 128'd0;
            repeat (8) @(negedge clk);
            reset = 1'b0;
            repeat (2) @(negedge clk);
        end
    endtask

    task set_group;
        input integer idx;
        input integer pattern;
        integer ch;
        reg [31:0] lfsr;
        begin
            channel_major = 128'd0;
            if (pattern == 0) begin
                channel_major = 128'd0;
            end else if (pattern == 1) begin
                channel_major[0 * 8 +: 8] = idx[7:0];
            end else if (pattern == 2) begin
                channel_major[0 * 8 +: 8] = idx[7:0];
                channel_major[1 * 8 +: 8] = (idx * 3) & 8'hff;
            end else if (pattern == 3) begin
                if ((idx % 16) == 0) begin
                    channel_major[0 * 8 +: 8] = (idx / 16) & 8'hff;
                end else begin
                    channel_major[0 * 8 +: 8] = ((idx - (idx % 16)) / 16) & 8'hff;
                end
                if ((idx % 80) == 0) begin
                    channel_major[3 * 8 +: 8] = ((idx / 80) * 8'h11) & 8'hff;
                end else begin
                    channel_major[3 * 8 +: 8] = (((idx - (idx % 80)) / 80) * 8'h11) & 8'hff;
                end
            end else begin
                lfsr = 32'h1f2e3d4c ^ idx;
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
                    channel_major[ch * 8 +: 8] = lfsr[7:0] + ch[7:0];
                end
            end
        end
    endtask

    task run_case;
        input [255:0] name;
        input integer use_fixed_mode;
        input [15:0] use_fixed_mask;
        input integer pattern;
        input integer groups;
        input integer expect_overflow;
        input integer min_words;
        input integer max_words;
        integer timeout;
        begin
            reset_dut();

            fixed_mode = use_fixed_mode != 0;
            fixed_mask = use_fixed_mask;
            frame_groups = groups[15:0];

            @(negedge clk);
            start_frame = 1'b1;
            @(negedge clk);
            start_frame = 1'b0;
            repeat (5) @(negedge clk);

            for (i = 0; i < groups; i = i + 1) begin
                @(negedge clk);
                set_group(i, pattern);
                in_valid = 1'b1;
            end

            @(negedge clk);
            in_valid = 1'b0;
            end_frame = !overflow;
            @(negedge clk);
            end_frame = 1'b0;

            timeout = 0;
            while ((fifo_level != 0 || out_valid || frame_active) && timeout < 2000) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 2000) begin
                $display("FAIL %0s timeout overflow=%0d frame_active=%0d fifo_level=%0d out_words=%0d",
                    name, overflow, frame_active, fifo_level, seen_words);
                $finish(1);
            end

            if (overflow != (expect_overflow != 0)) begin
                $display("FAIL %0s overflow=%0d expected=%0d out_words=%0d in_groups=%0d max_fifo=%0d",
                    name, overflow, expect_overflow, seen_words, in_groups, max_fifo_level);
                $finish(1);
            end

            if (!expect_overflow && ((seen_words < min_words) || (seen_words > max_words))) begin
                $display("FAIL %0s out_words=%0d expected_range=%0d..%0d in_groups=%0d max_fifo=%0d",
                    name, seen_words, min_words, max_words, in_groups, max_fifo_level);
                $finish(1);
            end

            $display("PASS %0s fixed=%0d mask=0x%04x pattern=%0d groups=%0d overflow=%0d out_words=%0d in_groups=%0d max_fifo=%0d",
                name, use_fixed_mode, use_fixed_mask, pattern, groups, overflow, seen_words, in_groups, max_fifo_level);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/bpd2_encoder16/tb_la_bpd2_encoder16.vcd");
        $dumpvars(0, tb_la_bpd2_encoder16);
`endif

        run_case("static_event", 0, 16'h0000, 0, GROUPS, 0, 6, 6);
        run_case("sparse_event", 0, 16'h0000, 3, GROUPS, 0, 100, 200);
        run_case("one_fast_event", 0, 16'h0000, 1, GROUPS, 0, 1029, 1029);
        run_case("one_fast_fixed", 1, 16'h0001, 1, GROUPS, 0, 517, 517);
        run_case("two_fast_fixed", 1, 16'h0003, 2, GROUPS, 0, 1029, 1029);
        run_case("two_fast_event_overflow", 0, 16'h0000, 2, GROUPS, 1, 0, 0);
        run_case("random16_event_overflow", 0, 16'h0000, 4, GROUPS, 1, 0, 0);
        run_case("three_fast_fixed_overflow", 1, 16'h0007, 4, GROUPS, 1, 0, 0);

        $display("PASS tb_la_bpd2_encoder16");
        $finish;
    end
endmodule

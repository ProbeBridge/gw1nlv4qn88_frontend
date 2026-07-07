`timescale 1ns/1ps

module tb_hb_group4_prediv8_majority_filter;
    localparam integer SAMPLE_COUNT = 4096;
    localparam integer EXPECTED_BYTES = SAMPLE_COUNT / 8;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg in_valid = 1'b0;
    reg [7:0] in_ch0 = 8'd0;
    reg [7:0] in_ch1 = 8'd0;
    reg [7:0] in_ch2 = 8'd0;
    reg [7:0] in_ch3 = 8'd0;

    wire [3:0] byte_valid;
    wire [7:0] byte_ch0;
    wire [7:0] byte_ch1;
    wire [7:0] byte_ch2;
    wire [7:0] byte_ch3;

    reg [7:0] expected0 [0:EXPECTED_BYTES-1];
    reg [7:0] expected1 [0:EXPECTED_BYTES-1];
    reg [7:0] expected2 [0:EXPECTED_BYTES-1];
    reg [7:0] expected3 [0:EXPECTED_BYTES-1];

    integer exp_rd;
    integer i;
    integer out_i;
    reg monitor_enable;

    always #4 clk = !clk;

    hb_group4_prediv8_majority_filter dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .in_valid(in_valid),
        .in_ch0(in_ch0),
        .in_ch1(in_ch1),
        .in_ch2(in_ch2),
        .in_ch3(in_ch3),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3)
    );

    function automatic [7:0] pattern_byte;
        input integer index;
        input integer channel;
        reg [31:0] x;
        begin
            x = (index * 32'h45d9_f3b) ^
                (index << (channel + 4)) ^
                (32'ha596_3c5d + channel * 32'h1020_3041);
            pattern_byte = x[7:0] ^ x[15:8] ^ x[23:16] ^ x[31:24];
        end
    endfunction

    function automatic [3:0] pop4;
        input [3:0] bits;
        reg [1:0] s01;
        reg [1:0] s23;
        begin
            s01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            s23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            pop4 = {2'd0, s01} + {2'd0, s23};
        end
    endfunction

    function automatic majority8;
        input [7:0] bits;
        reg [3:0] ones;
        begin
            ones = pop4(bits[3:0]) + pop4(bits[7:4]);
            majority8 = (ones >= 4'd5);
        end
    endfunction

    task build_expected;
        integer idx;
        integer bit_idx;
        reg [7:0] p0;
        reg [7:0] p1;
        reg [7:0] p2;
        reg [7:0] p3;
        begin
            for (idx = 0; idx < EXPECTED_BYTES; idx = idx + 1) begin
                p0 = 8'd0;
                p1 = 8'd0;
                p2 = 8'd0;
                p3 = 8'd0;
                for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                    p0[bit_idx] = majority8(pattern_byte(idx * 8 + bit_idx, 0));
                    p1[bit_idx] = majority8(pattern_byte(idx * 8 + bit_idx, 1));
                    p2[bit_idx] = majority8(pattern_byte(idx * 8 + bit_idx, 2));
                    p3[bit_idx] = majority8(pattern_byte(idx * 8 + bit_idx, 3));
                end
                expected0[idx] = p0;
                expected1[idx] = p1;
                expected2[idx] = p2;
                expected3[idx] = p3;
            end
        end
    endtask

    task check_output;
        begin
            if (byte_valid != 4'hf) begin
                $display("FAIL byte_valid mismatch at output %0d: %b", exp_rd, byte_valid);
                $finish;
            end
            if (exp_rd >= EXPECTED_BYTES) begin
                $display("FAIL unexpected extra output byte %0d", exp_rd);
                $finish;
            end
            if (byte_ch0 !== expected0[exp_rd] ||
                byte_ch1 !== expected1[exp_rd] ||
                byte_ch2 !== expected2[exp_rd] ||
                byte_ch3 !== expected3[exp_rd]) begin
                $display("FAIL output %0d got %02x %02x %02x %02x expected %02x %02x %02x %02x",
                         exp_rd,
                         byte_ch0, byte_ch1, byte_ch2, byte_ch3,
                         expected0[exp_rd], expected1[exp_rd], expected2[exp_rd], expected3[exp_rd]);
                $finish;
            end
            exp_rd = exp_rd + 1;
        end
    endtask

    always @(posedge clk) begin
        if (monitor_enable && |byte_valid) begin
            check_output();
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("wave/tb_hb_group4_prediv8_majority_filter.vcd");
        $dumpvars(0, tb_hb_group4_prediv8_majority_filter);
`endif

        build_expected();
        monitor_enable = 1'b0;
        exp_rd = 0;

        repeat (8) @(posedge clk);
        reset = 1'b0;
        repeat (4) @(posedge clk);

        clear = 1'b1;
        @(posedge clk);
        clear = 1'b0;
        @(posedge clk);

        @(negedge clk);
        monitor_enable = 1'b1;
        in_valid = 1'b1;
        for (i = 0; i < SAMPLE_COUNT; i = i + 1) begin
            in_ch0 = pattern_byte(i, 0);
            in_ch1 = pattern_byte(i, 1);
            in_ch2 = pattern_byte(i, 2);
            in_ch3 = pattern_byte(i, 3);
            @(negedge clk);
        end
        in_valid = 1'b0;
        in_ch0 = 8'd0;
        in_ch1 = 8'd0;
        in_ch2 = 8'd0;
        in_ch3 = 8'd0;

        repeat (16) @(posedge clk);

        if (exp_rd != EXPECTED_BYTES) begin
            $display("FAIL output count got %0d expected %0d", exp_rd, EXPECTED_BYTES);
            $finish;
        end

        $display("PASS tb_hb_group4_prediv8_majority_filter bytes=%0d", exp_rd);
        $finish;
    end
endmodule

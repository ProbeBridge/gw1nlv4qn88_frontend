`timescale 1ns / 1ps

module tb_pb_raw_ring_4ch_20260711;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg enable = 1'b0;
    reg [3:0] byte_valid = 4'h0;
    reg [7:0] byte_ch0 = 8'h00;
    reg [7:0] byte_ch1 = 8'h00;
    reg [7:0] byte_ch2 = 8'h00;
    reg [7:0] byte_ch3 = 8'h00;
    reg [15:0] debug_read_addr = 16'h0000;

    wire write_pulse;
    wire write_toggle;
    wire block_commit_pulse;
    wire block_commit_toggle;
    wire [15:0] write_count;
    wire [15:0] write_ptr;
    wire [15:0] block_count;
    wire [7:0] overflow_count;
    wire [7:0] drop_count;
    wire [7:0] status;
    wire [31:0] last_word;
    wire [31:0] debug_read_word;
    wire [7:0] desc_level;
    wire [7:0] desc_overflow_count;

    always #5 clk = ~clk;

    pb_raw_ring_4ch_20260711 #(
        .ADDR_WIDTH(8),
        .BLOCK_WORDS(8),
        .DESC_DEPTH_LOG2(2)
    ) dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .enable(enable),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3),
        .debug_read_addr(debug_read_addr),
        .write_pulse(write_pulse),
        .write_toggle(write_toggle),
        .block_commit_pulse(block_commit_pulse),
        .block_commit_toggle(block_commit_toggle),
        .write_count(write_count),
        .write_ptr(write_ptr),
        .block_count(block_count),
        .overflow_count(overflow_count),
        .drop_count(drop_count),
        .status(status),
        .last_word(last_word),
        .debug_read_word(debug_read_word),
        .desc_level(desc_level),
        .desc_overflow_count(desc_overflow_count)
    );

    task drive_full;
        input [7:0] base;
        begin
            byte_valid = 4'hf;
            byte_ch0 = base;
            byte_ch1 = base + 8'h11;
            byte_ch2 = base + 8'h22;
            byte_ch3 = base + 8'h33;
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset = 1'b0;
        enable = 1'b1;

        drive_full(8'h00);
        drive_full(8'h01);
        drive_full(8'h02);
        drive_full(8'h03);
        drive_full(8'h04);
        drive_full(8'h05);
        drive_full(8'h06);
        drive_full(8'h07);
        if (write_count !== 16'd8 || write_ptr !== 16'd8 || block_count !== 16'd1 ||
            !block_commit_pulse || last_word !== 32'h3a291807) begin
            $fatal(1, "FAIL first block wc=%0d ptr=%0d bc=%0d pulse=%0b last=0x%08x",
                   write_count, write_ptr, block_count, block_commit_pulse, last_word);
        end

        byte_valid = 4'h0;
        repeat (3) @(posedge clk);
        if (debug_read_word !== 32'h33221100) begin
            $fatal(1, "FAIL debug read word0 expected 0x33221100 got 0x%08x", debug_read_word);
        end

        clear = 1'b1;
        @(posedge clk);
        #1;
        clear = 1'b0;
        if (write_count !== 16'd0 || block_count !== 16'd0 || status[0] !== 1'b0) begin
            $fatal(1, "FAIL clear did not reset raw ring status");
        end

        byte_valid = 4'h1;
        byte_ch0 = 8'haa;
        @(posedge clk);
        #1;
        byte_valid = 4'h0;
        if (write_count !== 16'd0 || drop_count !== 8'd1 || status[3] !== 1'b1) begin
            $fatal(1, "FAIL partial valid drop wc=%0d drop=%0d status=0x%02x",
                   write_count, drop_count, status);
        end

        $display("PASS tb_pb_raw_ring_4ch_20260711");
        $finish;
    end
endmodule

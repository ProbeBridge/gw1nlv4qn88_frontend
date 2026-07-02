`timescale 1ns/1ps

module tb_la_channel_tile64_bank128;
    reg pclk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [127:0] channel_major = 128'd0;

    wire capture_overflow;
    wire rd_issued;
    wire rd_valid;
    wire [5:0] rd_chunk;
    wire [2:0] rd_pair;
    wire [127:0] rd_data;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    integer errors;
    integer seen_pairs;
    integer drive_chunk;
    integer drive_phase;

    always #4 pclk = ~pclk;

    la_channel_tile64_bank128 dut (
        .pclk(pclk),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .rd_ready(1'b1),
        .rd_issued(rd_issued),
        .capture_overflow(capture_overflow),
        .rd_valid(rd_valid),
        .rd_chunk(rd_chunk),
        .rd_pair(rd_pair),
        .rd_data(rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    function [7:0] byte_value;
        input [5:0] chunk;
        input [2:0] phase;
        input [3:0] ch;
        begin
            byte_value = {chunk[0], phase[2:0], ch[3:0]};
        end
    endfunction

    function [63:0] expected_word;
        input [5:0] chunk;
        input [3:0] ch;
        integer p;
        begin
            expected_word = 64'd0;
            for (p = 0; p < 8; p = p + 1) begin
                expected_word[p * 8 +: 8] = byte_value(chunk, p[2:0], ch);
            end
        end
    endfunction

    task drive_group;
        input [5:0] chunk;
        input [2:0] phase;
        integer ch;
        begin
            for (ch = 0; ch < 16; ch = ch + 1) begin
                channel_major[ch * 8 +: 8] = byte_value(chunk, phase, ch[3:0]);
            end
        end
    endtask

    always @(posedge pclk) begin
        if (!reset && rd_valid) begin
            seen_pairs = seen_pairs + 1;
            if (rd_data[63:0] !== expected_word(rd_chunk, {rd_pair, 1'b0})) begin
                $display("FAIL chunk=%0d pair=%0d low got=%016x expected=%016x",
                         rd_chunk, rd_pair, rd_data[63:0],
                         expected_word(rd_chunk, {rd_pair, 1'b0}));
                errors = errors + 1;
            end
            if (rd_data[127:64] !== expected_word(rd_chunk, {rd_pair, 1'b1})) begin
                $display("FAIL chunk=%0d pair=%0d high got=%016x expected=%016x",
                         rd_chunk, rd_pair, rd_data[127:64],
                         expected_word(rd_chunk, {rd_pair, 1'b1}));
                errors = errors + 1;
            end
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/channel_tile64_bank128/tb_la_channel_tile64_bank128.vcd");
        $dumpvars(0, tb_la_channel_tile64_bank128);
`endif
        errors = 0;
        seen_pairs = 0;
        drive_chunk = 0;
        drive_phase = 0;

        repeat (12) @(posedge pclk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (drive_chunk = 0; drive_chunk < 12; drive_chunk = drive_chunk + 1) begin
            for (drive_phase = 0; drive_phase < 8; drive_phase = drive_phase + 1) begin
                drive_group(drive_chunk[5:0], drive_phase[2:0]);
                @(posedge pclk);
            end
        end

        capture_enable = 1'b0;
        repeat (160) @(posedge pclk);

        if (capture_overflow) begin
            $display("FAIL unexpected capture_overflow");
            errors = errors + 1;
        end
        if (seen_pairs != 12 * 8) begin
            $display("FAIL seen_pairs=%0d expected=%0d", seen_pairs, 12 * 8);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_la_channel_tile64_bank128 chunks=12 pairs=%0d crc=%04x committed=%0d",
                     seen_pairs, rd_crc, committed_chunks);
        end else begin
            $display("FAIL tb_la_channel_tile64_bank128 errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule

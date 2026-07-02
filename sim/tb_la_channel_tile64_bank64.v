`timescale 1ns/1ps

module tb_la_channel_tile64_bank64;
    reg pclk = 1'b0;
    reg ram_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [127:0] channel_major = 128'd0;

    wire capture_overflow;
    wire rd_valid;
    wire [4:0] rd_chunk;
    wire [3:0] rd_ch;
    wire [63:0] rd_data;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    integer phase_idx;
    integer ch_idx;
    integer errors;
    integer seen_rows;
    integer drive_chunk;
    integer drive_phase;

    always #4 pclk = ~pclk;
    always #1.666 ram_clk = ~ram_clk;

    la_channel_tile64_bank64 dut (
        .pclk(pclk),
        .ram_clk(ram_clk),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .capture_overflow(capture_overflow),
        .rd_valid(rd_valid),
        .rd_chunk(rd_chunk),
        .rd_ch(rd_ch),
        .rd_data(rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    function [7:0] byte_value;
        input [4:0] chunk;
        input [2:0] phase;
        input [3:0] ch;
        begin
            byte_value = {chunk[1:0], phase[2:0], ch[2:0]};
        end
    endfunction

    function [63:0] expected_word;
        input [4:0] chunk;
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
        input [4:0] chunk;
        input [2:0] phase;
        integer ch;
        begin
            for (ch = 0; ch < 16; ch = ch + 1) begin
                channel_major[ch * 8 +: 8] = byte_value(chunk, phase, ch[3:0]);
            end
        end
    endtask

    always @(posedge ram_clk) begin
        if (!reset && rd_valid) begin
            seen_rows = seen_rows + 1;
            if (rd_data !== expected_word(rd_chunk, rd_ch)) begin
                $display("FAIL chunk=%0d ch=%0d got=%016x expected=%016x",
                         rd_chunk, rd_ch, rd_data, expected_word(rd_chunk, rd_ch));
                errors = errors + 1;
            end
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/channel_tile64_bank64/tb_la_channel_tile64_bank64.vcd");
        $dumpvars(0, tb_la_channel_tile64_bank64);
`endif
        errors = 0;
        seen_rows = 0;
        drive_chunk = 0;
        drive_phase = 0;

        repeat (12) @(posedge pclk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (drive_chunk = 0; drive_chunk < 12; drive_chunk = drive_chunk + 1) begin
            for (drive_phase = 0; drive_phase < 8; drive_phase = drive_phase + 1) begin
                drive_group(drive_chunk[4:0], drive_phase[2:0]);
                @(posedge pclk);
            end
        end

        capture_enable = 1'b0;
        repeat (400) @(posedge ram_clk);

        if (capture_overflow) begin
            $display("FAIL unexpected capture_overflow");
            errors = errors + 1;
        end
        if (seen_rows != 12 * 16) begin
            $display("FAIL seen_rows=%0d expected=%0d", seen_rows, 12 * 16);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_la_channel_tile64_bank64 chunks=12 rows=%0d crc=%04x",
                     seen_rows, rd_crc);
        end else begin
            $display("FAIL tb_la_channel_tile64_bank64 errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule

`timescale 1ns/1ps

module tb_la_bank128_replay_stage64;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [127:0] channel_major = 128'd0;
    reg [15:0] active_mask = 16'hb5a3;
    reg emit_ready = 1'b0;

    wire bank_rd_ready;
    wire bank_rd_issued;
    wire bank_rd_valid;
    wire [5:0] bank_rd_chunk;
    wire [2:0] bank_rd_pair;
    wire [127:0] bank_rd_data;
    wire capture_overflow;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    wire emit_valid;
    wire [5:0] emit_chunk;
    wire [3:0] emit_ch;
    wire [63:0] emit_data;
    wire row_fifo_overflow;
    wire [2:0] row_fifo_level;
    wire [2:0] outstanding_level;

    integer errors;
    integer got_count;
    integer exp_count;
    integer drive_chunk;
    integer drive_phase;
    integer cycle_count;
    integer chunk_i;
    integer ch_i;
    integer guard;

    always #4 clk = ~clk;

    la_channel_tile64_bank128 bank (
        .pclk(clk),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .rd_ready(bank_rd_ready),
        .rd_issued(bank_rd_issued),
        .capture_overflow(capture_overflow),
        .rd_valid(bank_rd_valid),
        .rd_chunk(bank_rd_chunk),
        .rd_pair(bank_rd_pair),
        .rd_data(bank_rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    la_bank128_replay_stage64 replay (
        .clk(clk),
        .reset(reset),
        .bank_rd_ready(bank_rd_ready),
        .bank_rd_issued(bank_rd_issued),
        .bank_rd_valid(bank_rd_valid),
        .bank_rd_chunk(bank_rd_chunk),
        .bank_rd_pair(bank_rd_pair),
        .bank_rd_data(bank_rd_data),
        .active_mask(active_mask),
        .emit_ready(emit_ready),
        .emit_valid(emit_valid),
        .emit_chunk(emit_chunk),
        .emit_ch(emit_ch),
        .emit_data(emit_data),
        .row_fifo_overflow(row_fifo_overflow),
        .row_fifo_level(row_fifo_level),
        .outstanding_level(outstanding_level)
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

    function [3:0] expected_ch_at;
        input integer index;
        integer count;
        integer c;
        integer ch;
        begin
            count = 0;
            expected_ch_at = 4'd0;
            for (c = 0; c < 16; c = c + 1) begin
                ch = c;
                if (active_mask[ch]) begin
                    if (count == index) begin
                        expected_ch_at = ch[3:0];
                    end
                    count = count + 1;
                end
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

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            emit_ready <= 1'b0;
            cycle_count <= 0;
        end else begin
            cycle_count <= cycle_count + 1;
            emit_ready <= (cycle_count[3:0] != 4'd2) &&
                          (cycle_count[3:0] != 4'd9) &&
                          (cycle_count[4:0] != 5'd17);
        end
    end

    always @(posedge clk) begin
        if (!reset && emit_valid && emit_ready) begin
            if (emit_chunk !== (got_count / exp_count)) begin
                $display("FAIL emit[%0d] chunk got=%0d expected=%0d",
                         got_count, emit_chunk, got_count / exp_count);
                errors = errors + 1;
            end
            if (emit_ch !== expected_ch_at(got_count % exp_count)) begin
                $display("FAIL emit[%0d] ch got=%0d expected=%0d",
                         got_count, emit_ch, expected_ch_at(got_count % exp_count));
                errors = errors + 1;
            end
            if (emit_data !== expected_word(emit_chunk, emit_ch)) begin
                $display("FAIL emit[%0d] data got=%016x expected=%016x",
                         got_count, emit_data, expected_word(emit_chunk, emit_ch));
                errors = errors + 1;
            end
            got_count = got_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/bank128_replay_stage64/tb_la_bank128_replay_stage64.vcd");
        $dumpvars(0, tb_la_bank128_replay_stage64);
`endif
        errors = 0;
        got_count = 0;
        exp_count = 0;

        for (ch_i = 0; ch_i < 16; ch_i = ch_i + 1) begin
            if (active_mask[ch_i]) begin
                exp_count = exp_count + 1;
            end
        end

        repeat (12) @(posedge clk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (drive_chunk = 0; drive_chunk < 12; drive_chunk = drive_chunk + 1) begin
            for (drive_phase = 0; drive_phase < 8; drive_phase = drive_phase + 1) begin
                drive_group(drive_chunk[5:0], drive_phase[2:0]);
                @(posedge clk);
            end
        end

        capture_enable = 1'b0;
        guard = 0;
        while ((got_count != 12 * exp_count) && (guard < 2000)) begin
            @(posedge clk);
            guard = guard + 1;
        end
        repeat (20) @(posedge clk);

        if (capture_overflow) begin
            $display("FAIL unexpected capture_overflow");
            errors = errors + 1;
        end
        if (row_fifo_overflow) begin
            $display("FAIL unexpected row_fifo_overflow");
            errors = errors + 1;
        end
        if (got_count != 12 * exp_count) begin
            $display("FAIL got_count=%0d expected=%0d", got_count, 12 * exp_count);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_la_bank128_replay_stage64 chunks=12 emitted=%0d mask=%04x row_level=%0d outstanding=%0d crc=%04x",
                     got_count, active_mask, row_fifo_level, outstanding_level, rd_crc);
        end else begin
            $display("FAIL tb_la_bank128_replay_stage64 errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule

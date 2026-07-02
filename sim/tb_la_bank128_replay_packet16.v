`timescale 1ns/1ps

module tb_la_bank128_replay_packet16;
    localparam [15:0] RAW_MASK = 16'hb5a3;
    localparam integer CHUNKS = 8;
    localparam integer ACTIVE_COUNT = 9;
    localparam [9:0] TOTAL_UNITS = CHUNKS * ACTIVE_COUNT;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [127:0] channel_major = 128'd0;
    reg packet_start = 1'b0;
    reg out_ready = 1'b0;

    wire bank_rd_ready;
    wire bank_rd_issued;
    wire bank_rd_valid;
    wire [5:0] bank_rd_chunk;
    wire [2:0] bank_rd_pair;
    wire [127:0] bank_rd_data;
    wire capture_overflow;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;
    wire unit_ready;
    wire unit_valid;
    wire [5:0] unit_chunk;
    wire [3:0] unit_ch;
    wire [63:0] unit_data;
    wire row_fifo_overflow;
    wire [2:0] row_fifo_level;
    wire [2:0] outstanding_level;
    wire packet_busy;
    wire packet_out_valid;
    wire [15:0] packet_out_data;
    wire protocol_error;

    integer words [0:511];
    integer word_count;
    integer errors;
    integer drive_chunk;
    integer drive_phase;
    integer cycle_count;
    integer active_count;
    integer ch_i;
    integer idx;
    integer chunk_i;
    integer active_idx;
    integer word_idx;
    integer guard;
    reg [63:0] expected64;
    reg [15:0] expected_word16;
    reg started;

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
        .active_mask(RAW_MASK),
        .emit_ready(unit_ready),
        .emit_valid(unit_valid),
        .emit_chunk(unit_chunk),
        .emit_ch(unit_ch),
        .emit_data(unit_data),
        .row_fifo_overflow(row_fifo_overflow),
        .row_fifo_level(row_fifo_level),
        .outstanding_level(outstanding_level)
    );

    la_cm64_packet16 packet (
        .clk(clk),
        .reset(reset),
        .start(packet_start),
        .seq(16'h1234),
        .raw_mask(RAW_MASK),
        .chunk_count(CHUNKS[7:0]),
        .total_units(TOTAL_UNITS),
        .unit_ready(unit_ready),
        .unit_valid(unit_valid),
        .unit_chunk(unit_chunk),
        .unit_ch(unit_ch),
        .unit_data(unit_data),
        .out_ready(out_ready),
        .out_valid(packet_out_valid),
        .out_data(packet_out_data),
        .busy(packet_busy),
        .protocol_error(protocol_error)
    );

    function [7:0] byte_value;
        input [5:0] chunk;
        input [2:0] phase;
        input [3:0] ch;
        begin
            byte_value = {chunk[0], phase[2:0], ch[3:0]};
        end
    endfunction

    function [63:0] expected_unit;
        input [5:0] chunk;
        input [3:0] ch;
        integer p;
        begin
            expected_unit = 64'd0;
            for (p = 0; p < 8; p = p + 1) begin
                expected_unit[p * 8 +: 8] = byte_value(chunk, p[2:0], ch);
            end
        end
    endfunction

    function [3:0] active_ch_at;
        input integer index;
        integer c;
        integer count;
        begin
            active_ch_at = 4'd0;
            count = 0;
            for (c = 0; c < 16; c = c + 1) begin
                if (RAW_MASK[c]) begin
                    if (count == index) begin
                        active_ch_at = c[3:0];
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
            out_ready <= 1'b0;
            cycle_count <= 0;
        end else begin
            cycle_count <= cycle_count + 1;
            out_ready <= (cycle_count[3:0] != 4'd4) &&
                         (cycle_count[4:0] != 5'd19);
        end
    end

    always @(posedge clk) begin
        if (!reset && packet_out_valid && out_ready) begin
            words[word_count] = packet_out_data;
            word_count = word_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/bank128_replay_packet16/tb_la_bank128_replay_packet16.vcd");
        $dumpvars(0, tb_la_bank128_replay_packet16);
`endif
        word_count = 0;
        errors = 0;
        active_count = 0;
        started = 1'b0;

        for (ch_i = 0; ch_i < 16; ch_i = ch_i + 1) begin
            if (RAW_MASK[ch_i]) begin
                active_count = active_count + 1;
            end
        end

        repeat (12) @(posedge clk);
        reset = 1'b0;
        capture_enable = 1'b1;

        for (drive_chunk = 0; drive_chunk < CHUNKS; drive_chunk = drive_chunk + 1) begin
            for (drive_phase = 0; drive_phase < 8; drive_phase = drive_phase + 1) begin
                drive_group(drive_chunk[5:0], drive_phase[2:0]);
                @(posedge clk);
            end
        end

        capture_enable = 1'b0;
        wait (committed_chunks >= CHUNKS);
        @(negedge clk);
        packet_start = 1'b1;
        @(negedge clk);
        packet_start = 1'b0;

        guard = 0;
        while (!(!packet_busy && word_count != 0) && guard < 10000) begin
            @(posedge clk);
            guard = guard + 1;
        end
        repeat (20) @(posedge clk);

        if (guard >= 10000) begin
            $display("FAIL packet timeout words=%0d busy=%0d state=%0d units_left=%0d unit_valid=%0d unit_ready=%0d row_level=%0d outstanding=%0d committed=%0d rd_ready=%0d",
                     word_count, packet_busy, packet.state, packet.units_left,
                     unit_valid, unit_ready, row_fifo_level, outstanding_level,
                     committed_chunks, bank_rd_ready);
            errors = errors + 1;
        end

        if (capture_overflow) begin
            $display("FAIL unexpected capture_overflow");
            errors = errors + 1;
        end
        if (row_fifo_overflow) begin
            $display("FAIL unexpected row_fifo_overflow");
            errors = errors + 1;
        end
        if (protocol_error) begin
            $display("FAIL unexpected protocol_error");
            errors = errors + 1;
        end
        if (word_count != 5 + CHUNKS * active_count * 4) begin
            $display("FAIL word_count=%0d expected=%0d", word_count, 5 + CHUNKS * active_count * 4);
            errors = errors + 1;
        end

        if (words[0] != 16'hba64) begin
            $display("FAIL header sync got=%04x", words[0]);
            errors = errors + 1;
        end
        if (words[1] != 16'h1234) begin
            $display("FAIL header seq got=%04x", words[1]);
            errors = errors + 1;
        end
        if (words[2] != RAW_MASK) begin
            $display("FAIL header mask got=%04x", words[2]);
            errors = errors + 1;
        end
        if (words[3] != CHUNKS) begin
            $display("FAIL header chunks got=%04x", words[3]);
            errors = errors + 1;
        end
        if (words[4] != TOTAL_UNITS) begin
            $display("FAIL header units got=%04x", words[4]);
            errors = errors + 1;
        end

        idx = 5;
        for (chunk_i = 0; chunk_i < CHUNKS; chunk_i = chunk_i + 1) begin
            for (active_idx = 0; active_idx < active_count; active_idx = active_idx + 1) begin
                for (word_idx = 0; word_idx < 4; word_idx = word_idx + 1) begin
                    expected64 = expected_unit(chunk_i[5:0], active_ch_at(active_idx));
                    expected_word16 = expected64[word_idx * 16 +: 16];
                    if (words[idx] !== expected_word16) begin
                        $display("FAIL payload idx=%0d chunk=%0d active_idx=%0d word=%0d got=%04x expected=%04x",
                                 idx, chunk_i, active_idx, word_idx, words[idx],
                                 expected_word16);
                        errors = errors + 1;
                    end
                    idx = idx + 1;
                end
            end
        end

        if (errors == 0) begin
            $display("PASS tb_la_bank128_replay_packet16 chunks=%0d active=%0d words=%0d",
                     CHUNKS, active_count, word_count);
        end else begin
            $display("FAIL tb_la_bank128_replay_packet16 errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule

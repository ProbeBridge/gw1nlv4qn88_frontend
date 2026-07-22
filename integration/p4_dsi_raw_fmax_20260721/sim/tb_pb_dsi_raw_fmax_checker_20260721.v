`timescale 1ns / 1ps

module tb_pb_dsi_raw_fmax_checker_20260721;
    reg byte_clk = 1'b0;
    reg reset_n = 1'b0;
    reg [7:0] data0 = 8'd0;
    reg [7:0] data1 = 8'd0;
    reg [15:0] expected_wc = 16'd256;
    reg link_clear_toggle = 1'b0;
    reg stats_clear_toggle = 1'b0;
    reg snapshot_req_toggle = 1'b0;

    wire parser_active;
    wire error_sticky;
    wire [23:0] byte_count_gray;
    wire [15:0] sot_count_gray;
    wire snapshot_ack_toggle;
    wire [63:0] snap_byteclk_edges;
    wire [63:0] snap_sot_count;
    wire [63:0] snap_target_packets;
    wire [63:0] snap_dsi_payload_bytes;
    wire [63:0] snap_good_user_bytes;
    wire [63:0] snap_crc16_fail;
    wire [63:0] snap_bit_errors;
    wire [63:0] snap_bits_checked;
    wire [63:0] snap_protocol_errors;

    integer errors = 0;
    integer timeout;
    integer stress_packet;
    reg ack_before;
    reg [63:0] held_target;
    reg [23:0] last_gray;
    reg gray_check_valid = 1'b0;
    reg [23:0] gray_delta;
    reg snapshot_event_at_edge;

    always #4 byte_clk = ~byte_clk; // 125 MHz byte-clock target

    pb_dsi_raw_fmax_checker_20260721 dut (
        .byte_clk(byte_clk),
        .reset_n(reset_n),
        .data0(data0),
        .data1(data1),
        .expected_wc_async(expected_wc),
        .link_clear_toggle_async(link_clear_toggle),
        .stats_clear_toggle_async(stats_clear_toggle),
        .snapshot_req_toggle_async(snapshot_req_toggle),
        .parser_active(parser_active),
        .error_sticky(error_sticky),
        .byte_count_gray(byte_count_gray),
        .sot_count_gray(sot_count_gray),
        .snapshot_ack_toggle(snapshot_ack_toggle),
        .snap_byteclk_edges(snap_byteclk_edges),
        .snap_sot_count(snap_sot_count),
        .snap_target_packets(snap_target_packets),
        .snap_dsi_payload_bytes(snap_dsi_payload_bytes),
        .snap_good_user_bytes(snap_good_user_bytes),
        .snap_crc16_fail(snap_crc16_fail),
        .snap_bit_errors(snap_bit_errors),
        .snap_bits_checked(snap_bits_checked),
        .snap_protocol_errors(snap_protocol_errors)
    );

    always @(negedge byte_clk) begin
        if (reset_n &&
            dut.sot_pair_q !== (dut.rx_word_q == 16'hb8b8)) begin
            $display("ERROR: SoT predecode is not aligned with rx_word_q");
            errors = errors + 1;
        end
    end

    always @(posedge byte_clk) begin
        snapshot_event_at_edge = dut.snapshot_req_event;
        #1;
        if (reset_n && snapshot_event_at_edge) begin
            if (dut.snapshot_wait_q !== 1'b1 ||
                dut.snapshot_capture !== 9'd0) begin
                $display("ERROR: snapshot request bypassed wait stage");
                errors = errors + 1;
            end
        end
    end

    task check;
        input condition;
        input [1023:0] message;
        begin
            if (!condition) begin
                $display("ERROR: %0s", message);
                errors = errors + 1;
            end
        end
    endtask

    function [5:0] header_ecc;
        input [23:0] d;
        begin
            header_ecc[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^
                            d[7] ^ d[10] ^ d[11] ^ d[13] ^ d[16] ^
                            d[20] ^ d[21] ^ d[22] ^ d[23];
            header_ecc[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^
                            d[8] ^ d[10] ^ d[12] ^ d[14] ^ d[17] ^
                            d[20] ^ d[21] ^ d[22] ^ d[23];
            header_ecc[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^
                            d[9] ^ d[11] ^ d[12] ^ d[15] ^ d[18] ^
                            d[20] ^ d[21] ^ d[22];
            header_ecc[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^
                            d[9] ^ d[13] ^ d[14] ^ d[15] ^ d[19] ^
                            d[20] ^ d[21] ^ d[23];
            header_ecc[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^
                            d[9] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^
                            d[20] ^ d[22] ^ d[23];
            header_ecc[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^
                            d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^
                            d[21] ^ d[22] ^ d[23];
        end
    endfunction

    function [15:0] crc16_byte;
        input [15:0] crc_in;
        input [7:0] value;
        integer bit_index;
        reg [15:0] c;
        begin
            c = crc_in;
            for (bit_index = 0; bit_index < 8;
                 bit_index = bit_index + 1) begin
                if (c[0] ^ value[bit_index]) begin
                    c = (c >> 1) ^ 16'h8408;
                end else begin
                    c = c >> 1;
                end
            end
            crc16_byte = c;
        end
    endfunction

    function [15:0] raw_crc16;
        input integer length;
        input [7:0] phase;
        integer byte_index;
        reg [15:0] c;
        begin
            c = 16'hffff;
            for (byte_index = 0; byte_index < length;
                 byte_index = byte_index + 1) begin
                c = crc16_byte(c, phase + byte_index[7:0]);
            end
            raw_crc16 = c;
        end
    endfunction

    task send_word;
        input [7:0] lane0;
        input [7:0] lane1;
        begin
            @(negedge byte_clk);
            data0 = lane0;
            data1 = lane1;
            @(posedge byte_clk);
            #1;
        end
    endtask

    task send_header;
        input [7:0] data_id;
        input [15:0] word_count;
        input integer corrupt_ecc;
        reg [23:0] header;
        reg [5:0] ecc;
        begin
            header = {word_count, data_id};
            ecc = header_ecc(header);
            if (corrupt_ecc != 0) ecc = ecc ^ 6'h01;
            send_word(header[7:0], header[15:8]);
            send_word(header[23:16], {2'b00, ecc});
        end
    endtask

    task send_short_packet;
        input [7:0] data_id;
        input [15:0] short_data;
        begin
            send_header(data_id, short_data, 0);
        end
    endtask

    task send_non_target_long;
        input [7:0] data_id;
        input integer length;
        integer byte_index;
        begin
            send_header(data_id, length[15:0], 0);
            for (byte_index = 0; byte_index < length;
                 byte_index = byte_index + 2) begin
                send_word(8'ha0 + byte_index[7:0],
                          8'ha1 + byte_index[7:0]);
            end
            send_word(8'h5a, 8'ha5);
        end
    endtask

    task send_zero_long_packet;
        input [7:0] data_id;
        input integer length;
        integer byte_index;
        begin
            send_header(data_id, length[15:0], 0);
            for (byte_index = 0; byte_index < length;
                 byte_index = byte_index + 2) begin
                send_word(8'h00, 8'h00);
            end
            send_word(8'h00, 8'h00);
        end
    endtask

    task send_eotp_and_trail;
        begin
            // Captured P4 EoTp bytes are 08 0f 0f 01. The following words
            // model deterministic and noisy HS trail before the next SoT.
            send_word(8'h08, 8'h0f);
            send_word(8'h0f, 8'h01);
            send_word(8'hff, 8'h00);
            send_word(8'h55, 8'haa);
            send_word(8'h0d, 8'h7f);
            send_word(8'h00, 8'h00);
            send_word(8'hf0, 8'h0f);
            send_word(8'h00, 8'h00);
            send_word(8'h13, 8'h37);
            send_word(8'h00, 8'h00);
        end
    endtask

    task send_target_packet_crc_phase;
        input integer length;
        input [7:0] payload_phase;
        input [7:0] crc_phase;
        input integer corrupt_payload_index;
        input integer corrupt_ecc;
        integer byte_index;
        reg [7:0] lane0;
        reg [7:0] lane1;
        reg [15:0] crc;
        begin
            crc = raw_crc16(length, crc_phase);
            send_header(8'h0e, length[15:0], corrupt_ecc);
            if (corrupt_ecc == 0) begin
                for (byte_index = 0; byte_index < length;
                     byte_index = byte_index + 2) begin
                    lane0 = payload_phase + byte_index[7:0];
                    lane1 = payload_phase + byte_index[7:0] + 8'd1;
                    if (byte_index == corrupt_payload_index) begin
                        lane0 = lane0 ^ 8'h01;
                    end
                    if ((byte_index + 1) == corrupt_payload_index) begin
                        lane1 = lane1 ^ 8'h01;
                    end
                    send_word(lane0, lane1);
                end
                send_word(crc[7:0], crc[15:8]);
            end
        end
    endtask

    task send_target_packet_phase;
        input integer length;
        input [7:0] phase;
        input integer corrupt_payload_index;
        input integer corrupt_ecc;
        begin
            send_target_packet_crc_phase(length, phase, phase,
                                         corrupt_payload_index, corrupt_ecc);
        end
    endtask

    task send_target_packet;
        input integer length;
        input integer corrupt_payload_index;
        input integer corrupt_ecc;
        begin
            send_target_packet_phase(length, 8'h50,
                                     corrupt_payload_index, corrupt_ecc);
        end
    endtask

    task send_target_with_mid_clear;
        input integer length;
        input [7:0] phase;
        integer byte_index;
        reg [15:0] crc;
        begin
            crc = raw_crc16(length, phase);
            send_header(8'h0e, length[15:0], 0);
            for (byte_index = 0; byte_index < length;
                 byte_index = byte_index + 2) begin
                if (byte_index == 32) begin
                    stats_clear_toggle = ~stats_clear_toggle;
                end
                send_word(phase + byte_index[7:0],
                          phase + byte_index[7:0] + 8'd1);
            end
            send_word(crc[7:0], crc[15:8]);
        end
    endtask

    task take_snapshot;
        begin
            ack_before = snapshot_ack_toggle;
            @(negedge byte_clk);
            snapshot_req_toggle = ~snapshot_req_toggle;
            timeout = 0;
            while ((snapshot_ack_toggle == ack_before) &&
                   (timeout < 20)) begin
                @(posedge byte_clk);
                #1;
                timeout = timeout + 1;
            end
            check(snapshot_ack_toggle != ack_before,
                  "snapshot toggle acknowledgement timeout");
        end
    endtask

    task send_idle_words;
        input integer count;
        integer word_index;
        begin
            for (word_index = 0; word_index < count;
                 word_index = word_index + 1) begin
                // All-zero is a valid non-target short header when repeated,
                // so it models a continuing byte clock without false ECCs.
                send_word(8'h00, 8'h00);
            end
        end
    endtask

    task force_clean_wrap_boundaries;
        begin
            force dut.u_stat_target.low_q = 8'hff;
            force dut.u_stat_target.high_q = 24'h0000ff;
            force dut.u_stat_target.pending_high_q = 1'b0;
            force dut.u_stat_target.pending_high2_q = 1'b0;
            force dut.u_stat_target.pending_high3_q = 1'b0;
            force dut.u_stat_dsi_bytes.low_q = 16'hff00;
            force dut.u_stat_dsi_bytes.high_q = 24'd0;
            force dut.u_stat_dsi_bytes.pending_high_q = 5'd0;
            force dut.u_stat_good_bytes.low_q = 16'hff00;
            force dut.u_stat_good_bytes.high_q = 24'd0;
            force dut.u_stat_good_bytes.pending_high_q = 5'd0;
            force dut.u_stat_bits_checked.low_q = 16'hf808;
            force dut.u_stat_bits_checked.high_q = 27'd0;
            force dut.u_stat_bits_checked.pending_high_q = 5'd0;
            #1;
            release dut.u_stat_target.low_q;
            release dut.u_stat_target.high_q;
            release dut.u_stat_target.pending_high_q;
            release dut.u_stat_target.pending_high2_q;
            release dut.u_stat_target.pending_high3_q;
            release dut.u_stat_dsi_bytes.low_q;
            release dut.u_stat_dsi_bytes.high_q;
            release dut.u_stat_dsi_bytes.pending_high_q;
            release dut.u_stat_good_bytes.low_q;
            release dut.u_stat_good_bytes.high_q;
            release dut.u_stat_good_bytes.pending_high_q;
            release dut.u_stat_bits_checked.low_q;
            release dut.u_stat_bits_checked.high_q;
            release dut.u_stat_bits_checked.pending_high_q;
        end
    endtask

    task force_error_wrap_boundaries;
        begin
            force dut.u_stat_crc_fail.low_q = 8'hff;
            force dut.u_stat_crc_fail.high_q = 24'h0000ff;
            force dut.u_stat_crc_fail.pending_high_q = 1'b0;
            force dut.u_stat_crc_fail.pending_high2_q = 1'b0;
            force dut.u_stat_crc_fail.pending_high3_q = 1'b0;
            force dut.u_stat_bit_errors.low_q = 16'hffff;
            force dut.u_stat_bit_errors.high_q = 24'd0;
            force dut.u_stat_bit_errors.pending_high_q = 5'd0;
            #1;
            release dut.u_stat_crc_fail.low_q;
            release dut.u_stat_crc_fail.high_q;
            release dut.u_stat_crc_fail.pending_high_q;
            release dut.u_stat_crc_fail.pending_high2_q;
            release dut.u_stat_crc_fail.pending_high3_q;
            release dut.u_stat_bit_errors.low_q;
            release dut.u_stat_bit_errors.high_q;
            release dut.u_stat_bit_errors.pending_high_q;
        end
    endtask

    task restart_packet_stream;
        begin
            @(negedge byte_clk);
            link_clear_toggle = ~link_clear_toggle;
            repeat (6) @(posedge byte_clk);
            send_word(8'hb8, 8'hb8);
        end
    endtask

    task force_clear_at_packet_end_valid;
        begin
            wait (dut.packet_end_valid_q === 1'b1);
            @(negedge byte_clk);
            force dut.stats_clear_event = 1'b1;
            @(posedge byte_clk);
            #1;
            release dut.stats_clear_event;
        end
    endtask

    task force_clear_at_target_start;
        begin
            wait (dut.decide_target_good === 1'b1);
            @(negedge byte_clk);
            force dut.stats_clear_event = 1'b1;
            @(posedge byte_clk);
            #1;
            release dut.stats_clear_event;
        end
    endtask

    task force_clear_at_complete_pending;
        begin
            wait (dut.complete_pending_q === 1'b1);
            @(negedge byte_clk);
            force dut.stats_clear_event = 1'b1;
            @(posedge byte_clk);
            #1;
            release dut.stats_clear_event;
        end
    endtask

    always @(posedge byte_clk) begin
        #2;
        if (reset_n) begin
            if (gray_check_valid) begin
                gray_delta = byte_count_gray ^ last_gray;
                check((gray_delta == 24'd0) ||
                      ((gray_delta & (gray_delta - 24'd1)) == 24'd0),
                      "registered byte counter Gray code changed multiple bits");
            end
            last_gray = byte_count_gray;
            gray_check_valid = 1'b1;
        end else begin
            last_gray = 24'd0;
            gray_check_valid = 1'b0;
        end
    end

    initial begin
        repeat (5) @(posedge byte_clk);
        reset_n = 1'b1;
        repeat (5) @(posedge byte_clk);
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);

        // Every packet carries its own phase seed in the first low byte. Clean
        // packets with unrelated even and odd phases are immediately counted.
        send_word(8'hb8, 8'hb8);
        send_short_packet(8'h21, 16'h1234);
        send_non_target_long(8'h1e, 6);
        send_short_packet(8'h01, 16'h5678);
        send_target_packet_phase(256, 8'h10, -1, 0);
        send_target_packet_phase(256, 8'h51, -1, 0);
        send_target_packet_phase(256, 8'hf2, -1, 0);

        // Model a changed seed with a payload that remains self-consistent,
        // while retaining the CRC from the original source phase. The first
        // byte is covered by CRC16 but excluded from pattern BER.
        send_target_packet_crc_phase(256, 8'h53, 8'h50, -1, 0);
        send_idle_words(8);

        take_snapshot();
        $display("seed1 sot=%0d target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d proto=%0d",
                 snap_sot_count, snap_target_packets,
                 snap_dsi_payload_bytes, snap_good_user_bytes,
                 snap_crc16_fail, snap_bit_errors, snap_bits_checked,
                 snap_protocol_errors);
        check(snap_sot_count == 64'd1,
              "continuous burst SoT count mismatch");
        check(snap_target_packets == 64'd4,
              "per-packet seed targets were not immediately counted");
        check(snap_dsi_payload_bytes == 64'd1024,
              "DSI payload byte count mismatch");
        check(snap_good_user_bytes == 64'd768,
              "good raw byte count mismatch");
        check(snap_crc16_fail == 64'd1,
              "changed seed was not covered by native CRC16");
        check(snap_bit_errors == 64'd0,
              "self-consistent seed change polluted pattern BER");
        check(snap_bits_checked == 64'd8160,
              "first seed byte was not excluded from checked bits");
        check(snap_protocol_errors == 64'd0,
              "clean per-packet seed stream reported protocol errors");
        check(error_sticky,
              "seed CRC error did not latch sticky status");

        // A first-word high-byte flip and malformed headers retain exact error
        // accounting. A later clean packet uses another unrelated phase.
        restart_packet_stream();
        send_target_packet_phase(256, 8'ha0, 1, 0);
        send_target_packet_phase(256, 8'hb1, -1, 1);
        send_target_packet_phase(64, 8'hc2, -1, 0);
        send_target_packet_phase(256, 8'hd3, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("seed2 target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d proto=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail,
                 snap_bit_errors, snap_bits_checked,
                 snap_protocol_errors);
        check(snap_target_packets == 64'd6,
              "later per-packet seed target count mismatch");
        check(snap_dsi_payload_bytes == 64'd1536,
              "later per-packet seed byte accounting mismatch");
        check(snap_good_user_bytes == 64'd1024,
              "later clean packet was not counted as good");
        check(snap_crc16_fail == 64'd2,
              "high-byte payload corruption did not fail CRC16");
        check(snap_bit_errors == 64'd1,
              "first high-byte corruption did not count exactly one bit");
        check(snap_bits_checked == 64'd12240,
              "later per-packet checked-bit count mismatch");
        check(snap_protocol_errors == 64'd1,
              "matching-WC bad-ECC protocol count mismatch");

        // Clear in the middle of a target payload. The parser must finish that
        // packet and accept the following differently phased packet without
        // another SoT. Only the packet straddling clear is excluded.
        restart_packet_stream();
        send_target_with_mid_clear(256, 8'h30);
        send_target_packet_phase(256, 8'h71, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("clear1 sot=%0d target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d proto=%0d sticky=%0d",
                 snap_sot_count, snap_target_packets,
                 snap_dsi_payload_bytes, snap_good_user_bytes,
                 snap_crc16_fail, snap_bit_errors, snap_bits_checked,
                 snap_protocol_errors, error_sticky);
        check(parser_active,
              "statistics clear interrupted continuous packet parsing");
        check(snap_sot_count == 64'd0,
              "statistics clear did not start a new SoT epoch");
        check(snap_target_packets == 64'd1,
              "mid-packet clear incorrectly counted a straddling packet");
        check(snap_dsi_payload_bytes == 64'd256,
              "post-clear DSI byte count mismatch");
        check(snap_good_user_bytes == 64'd256,
              "post-clear good byte count mismatch");
        check(snap_crc16_fail == 64'd0,
              "post-clear clean packet reported CRC failure");
        check(snap_bit_errors == 64'd0,
              "post-clear clean packet reported raw errors");
        check(snap_bits_checked == 64'd2040,
              "post-clear checked bit count mismatch");
        check(snap_protocol_errors == 64'd0,
              "post-clear clean stream reported protocol errors");
        check(!error_sticky,
              "statistics clear did not clear sticky error status");

        // Atomicity: a held snapshot must not change while live counters do.
        held_target = snap_target_packets;
        restart_packet_stream();
        send_target_packet_phase(256, 8'h92, -1, 0);
        send_idle_words(8);
        check(snap_target_packets == held_target,
              "snapshot data changed without a new request");
        take_snapshot();
        check(snap_target_packets == 64'd2,
              "second post-clear target was not atomically snapshotted");
        check(snap_good_user_bytes == 64'd512,
              "second post-clear good-byte snapshot mismatch");
        check(snap_bits_checked == 64'd4080,
              "second post-clear checked-bit snapshot mismatch");
        check(snap_byteclk_edges != 64'd0,
              "byte-clock edge statistic did not run after clear");

        // Force each segmented counter class to a low-word boundary. A
        // 256-byte packet contributes only 255 pattern bytes.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        force_clean_wrap_boundaries();
        send_target_packet_phase(256, 8'hb3, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("boundary1 target=%0d dsi=%0d good=%0d bits=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_bits_checked);
        check(snap_target_packets == 64'h0000000000010000,
              "segmented 32-bit target counter lost low-word carry");
        check(snap_dsi_payload_bytes == 64'h0000000000010000,
              "segmented 40-bit DSI byte counter lost low-word carry");
        check(snap_good_user_bytes == 64'h0000000000010000,
              "segmented 40-bit good-byte counter lost low-word carry");
        check(snap_bits_checked == 64'h0000000000010000,
              "segmented 43-bit checked-bit counter lost low-word carry");

        // Repeat at the error-counter boundary with the corruption in the
        // final payload byte, covering popcount and delayed packet-end flush.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        force_error_wrap_boundaries();
        send_target_packet_phase(256, 8'hc4, 255, 0);
        send_idle_words(8);
        take_snapshot();
        $display("boundary2 crc=%0d err=%0d target=%0d bits=%0d",
                 snap_crc16_fail, snap_bit_errors,
                 snap_target_packets, snap_bits_checked);
        check(snap_crc16_fail == 64'h0000000000010000,
              "segmented CRC counter lost low-word carry");
        check(snap_bit_errors == 64'h0000000000010000,
              "segmented bit-error counter or final popcount flush failed");
        check(snap_target_packets == 64'd1,
              "boundary error packet target count mismatch");
        check(snap_bits_checked == 64'd2040,
              "boundary error packet checked-bit count mismatch");
        check(snap_good_user_bytes == 64'd0,
              "corrupt boundary packet was incorrectly counted as good");

        // Four different packet phases share one uninterrupted HS burst and
        // one SoT. This covers completion overlap with the following header.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        send_target_packet_phase(256, 8'h00, -1, 0);
        send_target_packet_phase(256, 8'h41, -1, 0);
        send_target_packet_phase(256, 8'h82, -1, 0);
        send_target_packet_phase(256, 8'hc3, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("burst sot=%0d target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d",
                 snap_sot_count, snap_target_packets,
                 snap_dsi_payload_bytes, snap_good_user_bytes,
                 snap_crc16_fail, snap_bit_errors, snap_bits_checked);
        check(snap_sot_count == 64'd1,
              "continuous HS burst generated an extra SoT event");
        check(snap_target_packets == 64'd4,
              "continuous HS burst lost a packet at a boundary");
        check(snap_dsi_payload_bytes == 64'd1024,
              "continuous HS burst DSI byte count mismatch");
        check(snap_good_user_bytes == 64'd1024,
              "continuous HS burst good-byte count mismatch");
        check(snap_crc16_fail == 64'd0,
              "continuous HS burst reported CRC failure");
        check(snap_bit_errors == 64'd0,
              "continuous HS burst reported raw bit errors");
        check(snap_bits_checked == 64'd8160,
              "continuous HS burst checked-bit count mismatch");

        // Clear while CRC results occupy each completion pipeline stage.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        fork
            begin
                send_target_packet_phase(256, 8'hd4, -1, 0);
                send_idle_words(4);
            end
            begin
                force_clear_at_packet_end_valid();
            end
        join
        send_idle_words(8);
        take_snapshot();
        check(snap_target_packets == 64'd0 &&
              snap_dsi_payload_bytes == 64'd0 &&
              snap_good_user_bytes == 64'd0,
              "packet-end clear leaked packet accounting");
        check(snap_crc16_fail == 64'd0 && snap_bit_errors == 64'd0 &&
              snap_bits_checked == 64'd0,
              "packet-end clear leaked validation results");

        restart_packet_stream();
        fork
            begin
                send_target_packet_phase(256, 8'he5, -1, 0);
                send_idle_words(4);
            end
            begin
                force_clear_at_complete_pending();
            end
        join
        send_idle_words(8);
        take_snapshot();
        check(snap_target_packets == 64'd0 &&
              snap_dsi_payload_bytes == 64'd0 &&
              snap_good_user_bytes == 64'd0,
              "pending-completion clear leaked packet accounting");
        check(snap_crc16_fail == 64'd0 && snap_bit_errors == 64'd0 &&
              snap_bits_checked == 64'd0,
              "pending-completion clear leaked validation results");
        check(!error_sticky,
              "pending-completion clear left sticky error state");

        // The two-lane word checker rejects an odd configured WC.
        expected_wc = 16'd383;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        send_header(8'h0e, 16'd383, 0);
        send_idle_words(8);
        take_snapshot();
        check(snap_target_packets == 64'd0,
              "odd WC was accepted as a target packet");
        check(snap_protocol_errors == 64'd0,
              "invalid configured WC polluted protocol telemetry");
        expected_wc = 16'd256;

        // Clear and target DECIDE coincide. Countable suppresses that packet;
        // the next packet has a different seed and must count immediately.
        repeat (6) @(posedge byte_clk);
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        fork
            begin
                send_target_packet_phase(256, 8'h20, -1, 0);
                send_idle_words(4);
            end
            begin
                force_clear_at_target_start();
            end
        join
        send_target_packet_phase(256, 8'h31, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("start-clear target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail,
                 snap_bit_errors, snap_bits_checked);
        check(snap_target_packets == 64'd1 &&
              snap_dsi_payload_bytes == 64'd256 &&
              snap_good_user_bytes == 64'd256,
              "target-start clear leaked or lost packet accounting");
        check(snap_crc16_fail == 64'd0 && snap_bit_errors == 64'd0 &&
              snap_bits_checked == 64'd2040,
              "target-start clear leaked validation results");
        check(snap_protocol_errors == 64'd0 && !error_sticky,
              "target-start clear left a protocol or sticky error");

        // Recreate the packet layout in the captured wire fixture. With SoT
        // at offset zero, 18 zero words place the first target at 0x26. Packet
        // starts then match 0x26/0xac/0x18e/0x192/0x1ca exactly.
        expected_wc = 16'd128;
        repeat (6) @(posedge byte_clk);
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        send_idle_words(18);
        send_target_packet_phase(128, 8'h12, -1, 0);
        send_zero_long_packet(8'h19, 220);
        send_short_packet(8'h21, 16'h0000);
        send_zero_long_packet(8'h19, 50);
        send_target_packet_phase(128, 8'h83, -1, 0);
        send_idle_words(8);
        take_snapshot();
        $display("fixture target=%0d dsi=%0d good=%0d bits=%0d proto=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_bits_checked,
                 snap_protocol_errors);
        check(snap_target_packets == 64'd2 &&
              snap_dsi_payload_bytes == 64'd256 &&
              snap_good_user_bytes == 64'd256,
              "captured 128/220/short/50/128 layout target mismatch");
        check(snap_crc16_fail == 64'd0 && snap_bit_errors == 64'd0 &&
              snap_bits_checked == 64'd2032,
              "captured layout validation mismatch");
        check(snap_protocol_errors == 64'd0,
              "non-target fixture packets reported protocol errors");

        // EoTp/trail stays in the scanner and a new SoT resets its window.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        send_target_packet_phase(128, 8'h24, -1, 0);
        send_eotp_and_trail();
        send_word(8'hb8, 8'hb8);
        send_target_packet_phase(128, 8'h95, -1, 0);
        send_idle_words(8);
        take_snapshot();
        check(snap_sot_count == 64'd2 && snap_target_packets == 64'd2,
              "EoTp/trail/new-SoT target recovery mismatch");
        check(snap_good_user_bytes == 64'd256 &&
              snap_bits_checked == 64'd2032 &&
              snap_protocol_errors == 64'd0,
              "EoTp or HS trail polluted scanner statistics");

        // DT is present, but both WC and ECC are wrong. This near-header must
        // neither lock nor enter the narrow expected-WC/bad-ECC telemetry.
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        send_word(8'h0e, 8'h80);
        send_word(8'h01, 8'h7f);
        send_target_packet_phase(128, 8'ha6, -1, 0);
        send_idle_words(8);
        take_snapshot();
        check(snap_target_packets == 64'd1 &&
              snap_good_user_bytes == 64'd128,
              "fake header swallowed or created a target packet");
        check(snap_protocol_errors == 64'd0 && !error_sticky,
              "wrong-WC/wrong-ECC fake header was misclassified");

        // A tall DPI frame can keep one HS burst active for hundreds of
        // target packets. Exercise more than the failing 256-line hardware
        // case so no parser, validation, or segmented-counter state can
        // accumulate across otherwise independent packet phases.
        expected_wc = 16'd256;
        repeat (6) @(posedge byte_clk);
        stats_clear_toggle = ~stats_clear_toggle;
        repeat (6) @(posedge byte_clk);
        restart_packet_stream();
        for (stress_packet = 0; stress_packet < 256;
             stress_packet = stress_packet + 1) begin
            send_target_packet_phase(256,
                                     stress_packet[7:0] * 8'h31,
                                     -1, 0);
        end
        send_idle_words(8);
        take_snapshot();
        $display("tall-frame target=%0d dsi=%0d good=%0d crc=%0d err=%0d bits=%0d proto=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail,
                 snap_bit_errors, snap_bits_checked,
                 snap_protocol_errors);
        check(snap_target_packets == 64'd256 &&
              snap_dsi_payload_bytes == 64'd65536 &&
              snap_good_user_bytes == 64'd65536,
              "256-packet uninterrupted HS burst accounting mismatch");
        check(snap_crc16_fail == 64'd0 && snap_bit_errors == 64'd0 &&
              snap_bits_checked == 64'd522240 &&
              snap_protocol_errors == 64'd0 && !error_sticky,
              "256-packet uninterrupted HS burst validation mismatch");

        if (errors == 0) begin
            $display("PASS tb_pb_dsi_raw_fmax_checker_20260721");
        end else begin
            $display("FAIL tb_pb_dsi_raw_fmax_checker_20260721 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

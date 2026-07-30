`timescale 1ns / 1ps

module tb_pb_dsi_crc16_checker_1to16_20260730;
    reg byte_clk = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] data0 = 16'd0;
    reg [15:0] data1 = 16'd0;
    reg [15:0] expected_wc = 16'd256;
    reg link_clear_toggle = 1'b0;
    reg stats_clear_toggle = 1'b0;
    reg snapshot_req_toggle = 1'b0;
    wire parser_active;
    wire error_sticky;
    wire [23:0] byte_count_gray;
    wire [15:0] sot_count_gray;
    wire [15:0] b8_lane0_count_gray;
    wire [15:0] b8_lane1_count_gray;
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
    integer packet_index;
    integer byte_index;
    reg ack_before;
    reg pending_valid;
    reg [15:0] pending_pair;

    always #6.666 byte_clk = ~byte_clk;

    pb_dsi_raw_fmax_checker_1to16_20260730 dut (
        .byte_clk(byte_clk), .reset_n(reset_n),
        .data0(data0), .data1(data1),
        .expected_wc_async(expected_wc),
        .link_clear_toggle_async(link_clear_toggle),
        .stats_clear_toggle_async(stats_clear_toggle),
        .snapshot_req_toggle_async(snapshot_req_toggle),
        .parser_active(parser_active), .error_sticky(error_sticky),
        .byte_count_gray(byte_count_gray), .sot_count_gray(sot_count_gray),
        .b8_lane0_count_gray(b8_lane0_count_gray),
        .b8_lane1_count_gray(b8_lane1_count_gray),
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

    function [15:0] gray16_to_bin;
        input [15:0] gray;
        integer index;
        begin
            gray16_to_bin[15] = gray[15];
            for (index = 14; index >= 0; index = index - 1) begin
                gray16_to_bin[index] =
                    gray16_to_bin[index + 1] ^ gray[index];
            end
        end
    endfunction

    function [5:0] header_ecc;
        input [23:0] d;
        begin
            header_ecc[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^
                d[7] ^ d[10] ^ d[11] ^ d[13] ^ d[16] ^ d[20] ^ d[21] ^
                d[22] ^ d[23];
            header_ecc[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^
                d[8] ^ d[10] ^ d[12] ^ d[14] ^ d[17] ^ d[20] ^ d[21] ^
                d[22] ^ d[23];
            header_ecc[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^
                d[9] ^ d[11] ^ d[12] ^ d[15] ^ d[18] ^ d[20] ^ d[21] ^
                d[22];
            header_ecc[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^
                d[9] ^ d[13] ^ d[14] ^ d[15] ^ d[19] ^ d[20] ^ d[21] ^
                d[23];
            header_ecc[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^
                d[9] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[20] ^ d[22] ^
                d[23];
            header_ecc[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^
                d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[21] ^ d[22] ^
                d[23];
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
                if (c[0] ^ value[bit_index]) c = (c >> 1) ^ 16'h8408;
                else c = c >> 1;
            end
            crc16_byte = c;
        end
    endfunction

    function [15:0] raw_crc16;
        input integer length;
        input [7:0] phase;
        integer index;
        reg [15:0] c;
        begin
            c = 16'hffff;
            for (index = 0; index < length; index = index + 1) begin
                c = crc16_byte(c, phase + index[7:0]);
            end
            raw_crc16 = c;
        end
    endfunction

    // Queue one chronological two-byte DSI pair. Two calls form one 1:16
    // receiver cycle.
    task send_pair;
        input [15:0] pair;
        begin
            if (!pending_valid) begin
                pending_pair = pair;
                pending_valid = 1'b1;
            end else begin
                @(negedge byte_clk);
                data0 = {pair[7:0], pending_pair[7:0]};
                data1 = {pair[15:8], pending_pair[15:8]};
                @(posedge byte_clk);
                #1;
                pending_valid = 1'b0;
            end
        end
    endtask

    task flush_pending;
        begin
            if (pending_valid) send_pair(16'h0000);
        end
    endtask

    task send_idle_pairs;
        input integer count;
        integer index;
        begin
            for (index = 0; index < count; index = index + 1) begin
                send_pair(16'h0000);
            end
            flush_pending();
        end
    endtask

    task send_header;
        input [15:0] word_count;
        input integer corrupt_ecc;
        reg [23:0] header;
        reg [5:0] ecc;
        begin
            header = {word_count, 8'h0e};
            ecc = header_ecc(header);
            if (corrupt_ecc != 0) ecc = ecc ^ 6'h01;
            send_pair({word_count[7:0], 8'h0e});
            send_pair({2'b00, ecc, word_count[15:8]});
        end
    endtask

    task send_packet;
        input integer length;
        input [7:0] phase;
        input integer corrupt_payload_index;
        input integer corrupt_ecc;
        reg [7:0] payload0;
        reg [7:0] payload1;
        reg [15:0] crc;
        begin
            crc = raw_crc16(length, phase);
            send_header(length[15:0], corrupt_ecc);
            if (corrupt_ecc == 0) begin
                for (byte_index = 0; byte_index < length;
                     byte_index = byte_index + 2) begin
                    payload0 = phase + byte_index[7:0];
                    payload1 = phase + byte_index[7:0] + 8'd1;
                    if (byte_index == corrupt_payload_index) begin
                        payload0 = payload0 ^ 8'h01;
                    end
                    if ((byte_index + 1) == corrupt_payload_index) begin
                        payload1 = payload1 ^ 8'h01;
                    end
                    send_pair({payload1, payload0});
                end
                send_pair(crc);
            end
        end
    endtask

    // second_half=0 puts SoT in pair0 and header word0 in pair1.
    // second_half=1 puts SoT in pair1 and the header in the next cycle.
    task restart_stream;
        input integer second_half;
        begin
            flush_pending();
            @(negedge byte_clk);
            data0 = 16'd0;
            data1 = 16'd0;
            link_clear_toggle = ~link_clear_toggle;
            repeat (6) @(posedge byte_clk);
            pending_valid = 1'b0;
            if (second_half != 0) send_pair(16'h0000);
            send_pair(16'hb8b8);
        end
    endtask

    task clear_stats;
        begin
            flush_pending();
            @(negedge byte_clk);
            stats_clear_toggle = ~stats_clear_toggle;
            repeat (6) @(posedge byte_clk);
        end
    endtask

    task take_snapshot;
        begin
            flush_pending();
            ack_before = snapshot_ack_toggle;
            @(negedge byte_clk);
            snapshot_req_toggle = ~snapshot_req_toggle;
            timeout = 0;
            while ((snapshot_ack_toggle == ack_before) &&
                   (timeout < 128)) begin
                @(posedge byte_clk);
                #1;
                timeout = timeout + 1;
            end
            check(snapshot_ack_toggle != ack_before,
                  "snapshot toggle acknowledgement timeout");
        end
    endtask

    initial begin
        pending_valid = 1'b0;
        pending_pair = 16'd0;
        repeat (4) @(posedge byte_clk);
        reset_n = 1'b1;
        repeat (10) @(posedge byte_clk);

        // SoT in pair0. Continuous packets naturally exercise CRC and header
        // boundaries in both halves of the 32-bit receiver word.
        restart_stream(0);
        send_packet(256, 8'h10, -1, 0);
        send_packet(256, 8'h40, 17, 0);
        send_packet(256, 8'h80, -1, 0);
        send_packet(256, 8'h20, -1, 1);
        send_idle_pairs(12);
        take_snapshot();
        $display("align0 target=%0d payload=%0d good=%0d crc=%0d bits=%0d proto=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail, snap_bits_checked,
                 snap_protocol_errors);
        check(snap_target_packets == 64'd3,
              "pair0 SoT target packet count mismatch");
        check(snap_dsi_payload_bytes == 64'd768,
              "pair0 SoT payload byte count mismatch");
        check(snap_good_user_bytes == 64'd512,
              "pair0 SoT CRC-good byte count mismatch");
        check(snap_crc16_fail == 64'd1,
              "pair0 SoT CRC failure count mismatch");
        check(snap_bits_checked == 64'd6144,
              "pair0 SoT checked-bit count mismatch");
        check(snap_protocol_errors == 64'd1,
              "pair0 SoT protocol error count mismatch");
        check(error_sticky, "pair0 SoT errors did not set sticky status");

        // SoT in pair1 plus the minimum supported payload checks same-cycle
        // header/payload and payload/CRC transitions.
        expected_wc = 16'd4;
        repeat (10) @(posedge byte_clk);
        restart_stream(1);
        clear_stats();
        send_packet(4, 8'h53, -1, 0);
        send_packet(4, 8'h61, -1, 0);
        send_idle_pairs(8);
        take_snapshot();
        check(snap_target_packets == 64'd2,
              "pair1 SoT minimum packet count mismatch");
        check(snap_dsi_payload_bytes == 64'd8 &&
              snap_good_user_bytes == 64'd8,
              "pair1 SoT minimum payload mismatch");
        check(snap_crc16_fail == 64'd0 &&
              snap_protocol_errors == 64'd0,
              "pair1 SoT minimum packet errors");
        check(snap_bits_checked == 64'd64,
              "pair1 SoT minimum checked bits mismatch");
        check(!error_sticky, "stats clear did not clear sticky status");

        expected_wc = 16'd256;
        repeat (10) @(posedge byte_clk);
        restart_stream(1);
        clear_stats();
        for (packet_index = 0; packet_index < 256;
             packet_index = packet_index + 1) begin
            send_packet(256, packet_index[7:0], -1, 0);
        end
        send_idle_pairs(8);
        take_snapshot();
        $display("burst target=%0d payload=%0d good=%0d crc=%0d bits=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail, snap_bits_checked);
        check(snap_target_packets == 64'd256,
              "continuous 256-packet target count mismatch");
        check(snap_dsi_payload_bytes == 64'd65536 &&
              snap_good_user_bytes == 64'd65536,
              "continuous 256-packet byte count mismatch");
        check(snap_crc16_fail == 64'd0 &&
              snap_protocol_errors == 64'd0,
              "continuous clean packet errors");
        check(snap_bits_checked == 64'd524288,
              "continuous checked-bit count mismatch");
        $display("B8 lane0=%0d lane1=%0d",
                 gray16_to_bin(b8_lane0_count_gray),
                 gray16_to_bin(b8_lane1_count_gray));
        check(gray16_to_bin(b8_lane0_count_gray) != 16'd0,
              "lane0 B8 diagnostic count mismatch");
        check(gray16_to_bin(b8_lane1_count_gray) != 16'd0,
              "lane1 B8 diagnostic count mismatch");

        if (errors == 0) begin
            $display("PASS tb_pb_dsi_crc16_checker_1to16_20260730");
        end else begin
            $display("FAIL tb_pb_dsi_crc16_checker_1to16_20260730 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

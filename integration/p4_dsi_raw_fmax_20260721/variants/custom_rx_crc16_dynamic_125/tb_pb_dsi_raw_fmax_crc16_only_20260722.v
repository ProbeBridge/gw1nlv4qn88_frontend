`timescale 1ns / 1ps

module tb_pb_dsi_raw_fmax_crc16_only_20260722;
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
    integer packet_index;
    reg ack_before;
    reg snapshot_event_at_edge;

    always #4 byte_clk = ~byte_clk;

    pb_dsi_raw_fmax_checker_20260721 dut (
        .byte_clk(byte_clk), .reset_n(reset_n),
        .data0(data0), .data1(data1),
        .expected_wc_async(expected_wc),
        .link_clear_toggle_async(link_clear_toggle),
        .stats_clear_toggle_async(stats_clear_toggle),
        .snapshot_req_toggle_async(snapshot_req_toggle),
        .parser_active(parser_active), .error_sticky(error_sticky),
        .byte_count_gray(byte_count_gray), .sot_count_gray(sot_count_gray),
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
                dut.snapshot_fire_q !== 1'b0 ||
                dut.snapshot_capture_q !== 8'd0) begin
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
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                if (c[0] ^ value[bit_index]) c = (c >> 1) ^ 16'h8408;
                else c = c >> 1;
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
        input [15:0] word_count;
        input integer corrupt_ecc;
        reg [23:0] header;
        reg [5:0] ecc;
        begin
            header = {word_count, 8'h0e};
            ecc = header_ecc(header);
            if (corrupt_ecc != 0) ecc = ecc ^ 6'h01;
            send_word(header[7:0], header[15:8]);
            send_word(header[23:16], {2'b00, ecc});
        end
    endtask

    task send_packet;
        input integer length;
        input [7:0] phase;
        input integer corrupt_payload_index;
        input integer corrupt_ecc;
        integer byte_index;
        reg [7:0] lane0;
        reg [7:0] lane1;
        reg [15:0] crc;
        begin
            crc = raw_crc16(length, phase);
            send_header(length[15:0], corrupt_ecc);
            if (corrupt_ecc == 0) begin
                for (byte_index = 0; byte_index < length;
                     byte_index = byte_index + 2) begin
                    lane0 = phase + byte_index[7:0];
                    lane1 = phase + byte_index[7:0] + 8'd1;
                    if (byte_index == corrupt_payload_index) lane0 = lane0 ^ 8'h01;
                    if ((byte_index + 1) == corrupt_payload_index) begin
                        lane1 = lane1 ^ 8'h01;
                    end
                    send_word(lane0, lane1);
                end
                send_word(crc[7:0], crc[15:8]);
            end
        end
    endtask

    task send_idle;
        input integer count;
        integer index;
        begin
            for (index = 0; index < count; index = index + 1) begin
                send_word(8'h00, 8'h00);
            end
        end
    endtask

    task restart_stream;
        begin
            @(negedge byte_clk);
            link_clear_toggle = ~link_clear_toggle;
            repeat (6) @(posedge byte_clk);
            send_word(8'hb8, 8'hb8);
        end
    endtask

    task clear_stats;
        begin
            @(negedge byte_clk);
            stats_clear_toggle = ~stats_clear_toggle;
            repeat (6) @(posedge byte_clk);
        end
    endtask

    task take_snapshot;
        begin
            ack_before = snapshot_ack_toggle;
            @(negedge byte_clk);
            snapshot_req_toggle = ~snapshot_req_toggle;
            timeout = 0;
            while ((snapshot_ack_toggle == ack_before) && (timeout < 64)) begin
                @(posedge byte_clk);
                #1;
                timeout = timeout + 1;
            end
            check(snapshot_ack_toggle != ack_before,
                  "snapshot toggle acknowledgement timeout");
        end
    endtask

    initial begin
        repeat (4) @(posedge byte_clk);
        reset_n = 1'b1;
        repeat (10) @(posedge byte_clk);
        restart_stream();
        send_packet(256, 8'h10, -1, 0);
        send_packet(256, 8'h40, 17, 0);
        send_packet(256, 8'h80, -1, 0);
        send_packet(256, 8'h20, -1, 1);
        send_idle(12);
        take_snapshot();
        $display("crc-profile target=%0d payload=%0d good=%0d crc=%0d bits=%0d biterr=%0d proto=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail, snap_bits_checked,
                 snap_bit_errors, snap_protocol_errors);
        check(snap_target_packets == 64'd3, "target packet count mismatch");
        check(snap_dsi_payload_bytes == 64'd768, "payload byte count mismatch");
        check(snap_good_user_bytes == 64'd512, "CRC-good byte count mismatch");
        check(snap_crc16_fail == 64'd1, "CRC failure count mismatch");
        check(snap_bit_errors == 64'd0, "CRC profile bit_errors must be zero");
        check(snap_bits_checked == 64'd6144, "checked-bit count mismatch");
        check(snap_protocol_errors == 64'd1, "protocol error count mismatch");
        check(error_sticky, "CRC/protocol error did not set sticky status");

        clear_stats();
        send_packet(256, 8'ha0, -1, 0);
        send_idle(8);
        take_snapshot();
        check(snap_target_packets == 64'd1, "post-clear target count mismatch");
        check(snap_good_user_bytes == 64'd256, "post-clear good byte mismatch");
        check(snap_crc16_fail == 64'd0 && snap_protocol_errors == 64'd0,
              "post-clear error counters not zero");
        check(snap_bits_checked == 64'd2048,
              "post-clear bits_checked must stay nonzero");
        check(!error_sticky, "stats clear did not clear sticky status");

        clear_stats();
        for (packet_index = 0; packet_index < 256;
             packet_index = packet_index + 1) begin
            send_packet(256, packet_index[7:0], -1, 0);
        end
        send_idle(8);
        take_snapshot();
        $display("burst target=%0d payload=%0d good=%0d crc=%0d bits=%0d",
                 snap_target_packets, snap_dsi_payload_bytes,
                 snap_good_user_bytes, snap_crc16_fail, snap_bits_checked);
        check(snap_target_packets == 64'd256,
              "continuous 256-packet target count mismatch");
        check(snap_dsi_payload_bytes == 64'd65536 &&
              snap_good_user_bytes == 64'd65536,
              "continuous 256-packet byte count mismatch");
        check(snap_crc16_fail == 64'd0,
              "continuous clean packets reported CRC failure");
        check(snap_bits_checked == 64'd524288,
              "continuous packet checked-bit count mismatch");

        expected_wc = 16'd128;
        repeat (10) @(posedge byte_clk);
        restart_stream();
        clear_stats();
        send_packet(128, 8'h53, -1, 0);
        send_idle(8);
        take_snapshot();
        check(snap_target_packets == 64'd1 &&
              snap_dsi_payload_bytes == 64'd128 &&
              snap_good_user_bytes == 64'd128,
              "runtime WC update mismatch");
        check(snap_bits_checked == 64'd1024,
              "runtime WC bits_checked mismatch");

        if (errors == 0) begin
            $display("PASS tb_pb_dsi_raw_fmax_crc16_only_20260722");
        end else begin
            $display("FAIL tb_pb_dsi_raw_fmax_crc16_only_20260722 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

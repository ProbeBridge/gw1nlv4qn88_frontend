`timescale 1ns / 1ps

module tb_pb_csi2_custom_packet_dphy_2lane_f7_fixed_gap0;
    localparam integer PAYLOAD_BYTES = 1920;
    localparam integer PAYLOAD_WORDS = 960;
    localparam integer LINES = 546;
    localparam integer PACKETS = LINES + 2;
    localparam integer LPX = 8;
    localparam integer HS_ZERO = 32;
    localparam integer HS_TRAIL = 16;
    localparam integer HS_EXIT = 16;
    localparam integer SHORT_ACTIVE = HS_ZERO + 1 + 2 + HS_TRAIL;
    localparam integer LONG_ACTIVE = HS_ZERO + 1 + 2 + PAYLOAD_WORDS + 1 + HS_TRAIL;

    reg byteclk = 1'b0;
    always #8 byteclk = ~byteclk;

    reg reset_n = 1'b0;
    reg start = 1'b0;
    reg [7:0] packet_gap_cycles = 8'd8;
    reg [7:0] source_byte = 8'd0;
    wire [15:0] payload_word = {source_byte + 8'd1, source_byte};
    wire payload_ready;
    wire payload_line_start;
    wire payload_underflow;
    wire busy;
    wire frame_done;
    wire [15:0] frame_number;
    wire [9:0] line_number;
    wire [4:0] state_dbg;
    wire hs_clk_en;
    wire hs_data_en;
    wire [7:0] hs_clk_data;
    wire [7:0] hs_data0;
    wire [7:0] hs_data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data_out;

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(PAYLOAD_BYTES),
        .LINES_PER_FRAME(LINES),
        .LPX_CYCLES(LPX),
        .HS_PREP_CYCLES(LPX),
        .HS_ZERO_CYCLES(HS_ZERO),
        .CLK_PREP_CYCLES(LPX),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(HS_TRAIL),
        .HS_EXIT_CYCLES(HS_EXIT)
    ) dut (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start),
        .packet_gap_cycles(packet_gap_cycles),
        .payload_word(payload_word),
        .payload_valid(1'b1),
        .payload_ready(payload_ready),
        .payload_line_start(payload_line_start),
        .payload_underflow(payload_underflow),
        .busy(busy),
        .frame_done(frame_done),
        .frame_number(frame_number),
        .line_number(line_number),
        .state_dbg(state_dbg),
        .hs_clk_en(hs_clk_en),
        .hs_data_en(hs_data_en),
        .hs_clk_data(hs_clk_data),
        .hs_data0(hs_data0),
        .hs_data1(hs_data1),
        .lp_clk_out(lp_clk_out),
        .lp_data_out(lp_data_out)
    );

    function [7:0] csi2_ecc24;
        input [23:0] d;
        reg [7:0] e;
        begin
            e[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^ d[7] ^
                   d[10] ^ d[11] ^ d[13] ^ d[16] ^ d[20] ^
                   d[21] ^ d[22] ^ d[23];
            e[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^ d[8] ^
                   d[10] ^ d[12] ^ d[14] ^ d[17] ^ d[20] ^
                   d[21] ^ d[22] ^ d[23];
            e[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^ d[9] ^
                   d[11] ^ d[12] ^ d[15] ^ d[18] ^ d[20] ^
                   d[21] ^ d[22];
            e[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^ d[9] ^
                   d[13] ^ d[14] ^ d[15] ^ d[19] ^ d[20] ^
                   d[21] ^ d[23];
            e[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^ d[9] ^
                   d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[20] ^
                   d[22] ^ d[23];
            e[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^
                   d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^
                   d[21] ^ d[22] ^ d[23];
            e[7:6] = 2'b00;
            csi2_ecc24 = e;
        end
    endfunction

    function [15:0] crc16_byte;
        input [15:0] crc_in;
        input [7:0] data;
        integer i;
        reg [15:0] c;
        begin
            c = crc_in;
            for (i = 0; i < 8; i = i + 1) begin
                if (c[0] ^ data[i]) begin
                    c = (c >> 1) ^ 16'h8408;
                end else begin
                    c = c >> 1;
                end
            end
            crc16_byte = c;
        end
    endfunction

    integer frame_seen = 0;
    integer expected_frame = 1;
    integer burst_index = 0;
    integer active_pos = 0;
    integer total_active = 0;
    integer line_start_count = 0;
    integer data_lpx_count = 0;
    integer data_prep_count = 0;
    integer data_zero_count = 0;
    integer data_trail_count = 0;
    integer data_exit_count = 0;
    integer packet_gap_count = 0;
    integer clk_lpx_count = 0;
    integer clk_prep_count = 0;
    integer clk_zero_count = 0;
    integer clk_trail_count = 0;
    integer clk_exit_count = 0;
    integer proto_pos;
    integer payload_pos;
    integer expected_active;
    reg [15:0] expected_crc = 16'hffff;
    reg [7:0] expected_trail0 = 8'h00;
    reg [7:0] expected_trail1 = 8'h00;
    reg prev_hs_data_en = 1'b0;
    reg clock_started = 1'b0;

    task fail;
        input [8*160-1:0] message;
        begin
            $display("FAIL: %0s at %0t state=%0d burst=%0d active=%0d",
                     message, $time, state_dbg, burst_index, active_pos);
            $fatal(1);
        end
    endtask

    always @(posedge byteclk) begin
        if (!reset_n) begin
            source_byte <= 8'd0;
        end else if (payload_line_start) begin
            source_byte <= 8'd0;
        end else if (payload_ready) begin
            source_byte <= source_byte + 8'd2;
        end
    end

    always @(posedge byteclk) begin
        if (reset_n) begin
            if (hs_data_en && !hs_clk_en) begin
                fail("data lane entered HS while forwarded clock was disabled");
            end
            if (state_dbg == 5'd3 || state_dbg == 5'd17) begin
                if (!hs_clk_en || hs_clk_data != 8'h00) begin
                    fail("clock HS-zero/trail was not enable plus 0x00");
                end
            end else if (hs_clk_en && hs_clk_data != 8'haa) begin
                fail("forwarded clock pattern was not 0xaa after T_CLK-ZERO");
            end
            if (hs_clk_en) begin
                clock_started = 1'b1;
            end
            if (clock_started && burst_index < PACKETS && !hs_clk_en) begin
                fail("forwarded clock dropped between CSI packets");
            end

            if (payload_line_start) line_start_count = line_start_count + 1;
            case (state_dbg)
                5'd1: clk_lpx_count = clk_lpx_count + 1;
                5'd2: clk_prep_count = clk_prep_count + 1;
                5'd3: clk_zero_count = clk_zero_count + 1;
                5'd4: data_lpx_count = data_lpx_count + 1;
                5'd5: data_prep_count = data_prep_count + 1;
                5'd6: data_zero_count = data_zero_count + 1;
                5'd12: data_trail_count = data_trail_count + 1;
                5'd13: data_exit_count = data_exit_count + 1;
                5'd14: packet_gap_count = packet_gap_count + 1;
                5'd17: clk_trail_count = clk_trail_count + 1;
                5'd18: clk_exit_count = clk_exit_count + 1;
                default: begin end
            endcase

            if (hs_data_en && !prev_hs_data_en) begin
                active_pos = 0;
                expected_crc = 16'hffff;
            end

            if (hs_data_en) begin
                total_active = total_active + 1;
                if (active_pos < HS_ZERO) begin
                    if (hs_data0 !== 8'h00 || hs_data1 !== 8'h00) begin
                        fail("data HS-zero was not 0x00 on both lanes");
                    end
                end else if (active_pos == HS_ZERO) begin
                    if (hs_data0 !== 8'hb8 || hs_data1 !== 8'hb8) begin
                        fail("SoT sync was not paired 0xb8");
                    end
                end else begin
                    proto_pos = active_pos - HS_ZERO - 1;
                    if (burst_index == 0 || burst_index == (PACKETS - 1)) begin
                        if (proto_pos == 0) begin
                            if (hs_data0 !== ((burst_index == 0) ? 8'h00 : 8'h01) ||
                                hs_data1 !== expected_frame[7:0]) begin
                                fail("FS/FE first striped header word mismatch");
                            end
                        end else if (proto_pos == 1) begin
                            if (hs_data0 !== expected_frame[15:8] ||
                                hs_data1 !== csi2_ecc24({expected_frame[15:8],
                                    expected_frame[7:0],
                                    (burst_index == 0) ? 8'h00 : 8'h01})) begin
                                fail("FS/FE second striped header word or ECC mismatch");
                            end
                            expected_trail0 = hs_data0[7] ? 8'h00 : 8'hff;
                            expected_trail1 = hs_data1[7] ? 8'h00 : 8'hff;
                        end else begin
                            if (hs_data0 !== expected_trail0 ||
                                hs_data1 !== expected_trail1) begin
                                fail("short-packet HS trail did not invert the final bit");
                            end
                        end
                    end else begin
                        if (proto_pos == 0) begin
                            if (hs_data0 !== 8'h2a || hs_data1 !== 8'h80) begin
                                fail("RAW8 header DT/WC low mismatch");
                            end
                        end else if (proto_pos == 1) begin
                            if (hs_data0 !== 8'h07 ||
                                hs_data1 !== csi2_ecc24({8'h07, 8'h80, 8'h2a})) begin
                                fail("RAW8 header WC high/ECC mismatch");
                            end
                        end else if (proto_pos < (2 + PAYLOAD_WORDS)) begin
                            payload_pos = proto_pos - 2;
                            if (hs_data0 !== ((payload_pos * 2) & 8'hff) ||
                                hs_data1 !== (((payload_pos * 2) + 1) & 8'hff)) begin
                                fail("RAW8 payload striping or per-line pattern mismatch");
                            end
                            expected_crc = crc16_byte(expected_crc, hs_data0);
                            expected_crc = crc16_byte(expected_crc, hs_data1);
                        end else if (proto_pos == (2 + PAYLOAD_WORDS)) begin
                            if (hs_data0 !== expected_crc[7:0] ||
                                hs_data1 !== expected_crc[15:8]) begin
                                fail("RAW8 payload CRC mismatch");
                            end
                            expected_trail0 = hs_data0[7] ? 8'h00 : 8'hff;
                            expected_trail1 = hs_data1[7] ? 8'h00 : 8'hff;
                        end else begin
                            if (hs_data0 !== expected_trail0 ||
                                hs_data1 !== expected_trail1) begin
                                fail("long-packet HS trail did not invert the final bit");
                            end
                        end
                    end
                end
                active_pos = active_pos + 1;
            end

            if (!hs_data_en && prev_hs_data_en) begin
                expected_active = (burst_index == 0 ||
                                   burst_index == (PACKETS - 1)) ?
                                  SHORT_ACTIVE : LONG_ACTIVE;
                if (active_pos != expected_active) begin
                    fail("HS burst active-cycle count mismatch");
                end
                burst_index = burst_index + 1;
            end
            prev_hs_data_en = hs_data_en;

            if (frame_done) begin
                if (burst_index != PACKETS) fail("frame packet count was not 548");
                if (line_start_count != LINES) fail("line-start count was not 546");
                if (data_lpx_count != PACKETS * LPX) fail("data T_LPX count mismatch");
                if (data_prep_count != PACKETS * LPX) fail("data T_HS-PREPARE count mismatch");
                if (data_zero_count != PACKETS * HS_ZERO) fail("data T_HS-ZERO count mismatch");
                if (data_trail_count != PACKETS * HS_TRAIL) fail("data T_HS-TRAIL count mismatch");
                if (data_exit_count != PACKETS * HS_EXIT) fail("data T_HS-EXIT count mismatch");
                if (packet_gap_count != 0) begin
                    $display("gap actual=%0d expected=0", packet_gap_count);
                    fail("F2 fixed-zero packet-gap count mismatch");
                end
                if (clk_lpx_count != LPX || clk_prep_count != LPX ||
                    clk_zero_count != 24 || clk_trail_count != HS_TRAIL ||
                    clk_exit_count != HS_EXIT) begin
                    fail("clock-lane LPX/PREP/ZERO/TRAIL/EXIT count mismatch");
                end
                if (total_active != (2 * SHORT_ACTIVE + LINES * LONG_ACTIVE)) begin
                    fail("total active-cycle count mismatch");
                end
                if (payload_underflow) fail("payload stream underflowed");

                frame_seen = frame_seen + 1;
                expected_frame = expected_frame + 1;
                burst_index = 0;
                active_pos = 0;
                total_active = 0;
                line_start_count = 0;
                data_lpx_count = 0;
                data_prep_count = 0;
                data_zero_count = 0;
                data_trail_count = 0;
                data_exit_count = 0;
                packet_gap_count = 0;
                clk_lpx_count = 0;
                clk_prep_count = 0;
                clk_zero_count = 0;
                clk_trail_count = 0;
                clk_exit_count = 0;
                clock_started = 1'b0;
            end
        end
    end

    initial begin
        repeat (8) @(posedge byteclk);
        reset_n = 1'b1;
        repeat (4) @(posedge byteclk);
        @(negedge byteclk);
        start = 1'b1;
        @(negedge byteclk);
        start = 1'b0;

        wait (frame_seen == 1);
        packet_gap_cycles = 8'd2;
        repeat (4) @(posedge byteclk);
        @(negedge byteclk);
        start = 1'b1;
        @(negedge byteclk);
        start = 1'b0;

        wait (frame_seen == 2);
        $display("PASS: F7 one-hot fixed-zero-packet-gap custom 2-lane CSI-2 full geometry, 2x548 bursts, ECC/CRC, runtime packet gap 8->2 ignored");
        $finish;
    end

    initial begin
        #50000000;
        fail("simulation timeout");
    end
endmodule

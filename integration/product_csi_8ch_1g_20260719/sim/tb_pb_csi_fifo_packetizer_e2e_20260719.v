`timescale 1ns / 1ps

module tb_pb_csi_fifo_packetizer_e2e_20260719 #(
    parameter integer LINES_PER_FRAME = 8,
    parameter integer FRAME_COUNT = 1
);
    localparam integer LINE_WORDS32 = 480;
    localparam integer TOTAL_LINES = LINES_PER_FRAME * FRAME_COUNT;
    localparam integer TOTAL_WORDS32 = LINE_WORDS32 * TOTAL_LINES;

    reg wr_clk = 1'b0;
    reg byteclk = 1'b0;
    reg reset = 1'b1;
    reg run_core = 1'b0;
    always #6 wr_clk = ~wr_clk;
    always #4 byteclk = ~byteclk;

    reg write_en = 1'b0;
    reg [31:0] write_data = 32'd0;
    wire wr_full;
    wire wr_overflow_seen;
    wire [12:0] wr_level;
    wire [12:0] wr_free_words;
    wire write_accept;
    wire fifo_read_en;
    wire [31:0] fifo_read_data;
    wire fifo_read_valid;
    wire rd_empty;
    wire rd_full;
    wire [12:0] rd_level;
    wire rd_overflow_seen;
    wire rd_underflow_seen;

    pb_frame_async_fifo_4096x32_20260719 u_fifo (
        .wr_clk(wr_clk),
        .rd_clk(byteclk),
        .reset(reset),
        .wr_clear(1'b0),
        .rd_clear(1'b0),
        .write_en(write_en),
        .write_data(write_data),
        .wr_full(wr_full),
        .wr_overflow_seen(wr_overflow_seen),
        .wr_level(wr_level),
        .wr_free_words(wr_free_words),
        .write_accept(write_accept),
        .read_en(fifo_read_en),
        .read_data(fifo_read_data),
        .read_valid(fifo_read_valid),
        .rd_empty(rd_empty),
        .rd_full(rd_full),
        .rd_level(rd_level),
        .rd_overflow_seen(rd_overflow_seen),
        .rd_underflow_seen(rd_underflow_seen)
    );

    wire payload_line_start;
    wire payload_ready;
    wire [15:0] payload_word;
    wire payload_valid;
    wire line_waiting;
    wire line_active;
    wire line_done;
    wire adapter_underflow;
    wire adapter_protocol_error;
    wire [9:0] payload_beats_sent;
    wire [8:0] fifo_words_requested;

    pb_frame_fifo_to_csi16_20260719 #(
        .LINE_BYTES(1920)
    ) u_adapter (
        .byteclk(byteclk),
        .reset(reset),
        .clear(!run_core),
        .payload_line_start(payload_line_start),
        .payload_ready(payload_ready),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .fifo_rd_level(rd_level),
        .fifo_rd_empty(rd_empty),
        .fifo_rd_en(fifo_read_en),
        .fifo_rd_data(fifo_read_data),
        .fifo_rd_valid(fifo_read_valid),
        .line_waiting(line_waiting),
        .line_active(line_active),
        .line_done(line_done),
        .underflow_seen(adapter_underflow),
        .protocol_error_seen(adapter_protocol_error),
        .payload_beats_sent(payload_beats_sent),
        .fifo_words_requested(fifo_words_requested)
    );

    wire core_start;
    wire core_busy;
    wire core_frame_done;
    wire [15:0] core_frame_number;
    wire [9:0] core_line_number;
    wire [4:0] core_state;
    wire packetizer_underflow;
    wire hs_clk_en;
    wire hs_data_en;
    wire [7:0] hs_clk_data;
    wire [7:0] hs_data0;
    wire [7:0] hs_data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data_out;

    pb_csi_stream_start_ctrl_20260719 u_start_ctrl (
        .byteclk(byteclk),
        .reset_n(run_core),
        .core_busy(core_busy),
        .core_frame_done(core_frame_done),
        .fifo_rd_level(rd_level),
        .core_start(core_start)
    );

    pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
        .PAYLOAD_BYTES(1920),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(7),
        .HS_PREP_CYCLES(6),
        .HS_ZERO_CYCLES(14),
        .CLK_PREP_CYCLES(8),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(8),
        .HS_EXIT_CYCLES(13)
    ) u_packetizer (
        .byteclk(byteclk),
        .reset_n(run_core),
        .start(core_start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(payload_ready),
        .payload_line_start(payload_line_start),
        .payload_underflow(packetizer_underflow),
        .busy(core_busy),
        .frame_done(core_frame_done),
        .frame_number(core_frame_number),
        .line_number(core_line_number),
        .state_dbg(core_state),
        .hs_clk_en(hs_clk_en),
        .hs_data_en(hs_data_en),
        .hs_clk_data(hs_clk_data),
        .hs_data0(hs_data0),
        .hs_data1(hs_data1),
        .lp_clk_out(lp_clk_out),
        .lp_data_out(lp_data_out)
    );

    integer accepted_writes = 0;
    integer start_count = 0;
    integer frame_done_count = 0;
    integer line_start_count = 0;
    integer line_done_count = 0;
    integer line_read_count = 0;
    integer line_payload_count = 0;
    integer expected_word_index = 0;
    integer expected_half = 0;
    integer serialized_payload_count = 0;
    integer serialized_line_payload_count = 0;
    integer timeout_count;
    reg [31:0] expected_word;
    reg [15:0] expected_payload;
    reg [31:0] expected_serial_word;
    reg [15:0] expected_serial_payload;
    reg payload_state_prev = 1'b0;

    always @(posedge wr_clk) begin
        if (write_accept)
            accepted_writes = accepted_writes + 1;
    end

    always @(posedge byteclk) begin
        if (run_core) begin
            if (core_start)
                start_count = start_count + 1;
            if (core_frame_done)
                frame_done_count = frame_done_count + 1;
            if (payload_line_start) begin
                $display("TRACE line_start t=%0t line=%0d active=%b waiting=%b valid=%b",
                         $time, line_start_count + 1, line_active,
                         line_waiting, payload_valid);
                line_start_count = line_start_count + 1;
                line_read_count = 0;
                line_payload_count = 0;
            end
            if (fifo_read_en)
                line_read_count = line_read_count + 1;
            if (payload_valid && payload_ready) begin
                expected_word = 32'ha5000000 + expected_word_index;
                expected_payload = expected_half ? expected_word[31:16] :
                                                   expected_word[15:0];
                if (payload_word !== expected_payload) begin
                    $display("FAIL payload index=%0d half=%0d got=%h expected=%h",
                             expected_word_index, expected_half,
                             payload_word, expected_payload);
                    $fatal(1);
                end
                line_payload_count = line_payload_count + 1;
                if (expected_half) begin
                    expected_half = 0;
                    expected_word_index = expected_word_index + 1;
                end else begin
                    expected_half = 1;
                end
            end
            if (u_packetizer.state[10]) begin
                if (!payload_state_prev)
                    serialized_line_payload_count = 0;
                expected_serial_word = 32'ha5000000 +
                                       (serialized_payload_count >> 1);
                expected_serial_payload = (serialized_payload_count & 1) ?
                                          expected_serial_word[31:16] :
                                          expected_serial_word[15:0];
                if ({hs_data1, hs_data0} !== expected_serial_payload) begin
                    $display("FAIL serialized payload beat=%0d got=%h expected=%h",
                             serialized_payload_count, {hs_data1, hs_data0},
                             expected_serial_payload);
                    $fatal(1);
                end
                if (payload_ready !==
                    (u_packetizer.payload_index != 10'd959)) begin
                    $display("FAIL ready look-ahead index=%0d ready=%b",
                             u_packetizer.payload_index, payload_ready);
                    $fatal(1);
                end
                if (payload_ready && !payload_valid) begin
                    $display("FAIL payload input bubble index=%0d",
                             u_packetizer.payload_index);
                    $fatal(1);
                end
                serialized_payload_count = serialized_payload_count + 1;
                serialized_line_payload_count =
                    serialized_line_payload_count + 1;
            end else if (payload_state_prev) begin
                if (serialized_line_payload_count != 960) begin
                    $display("FAIL serialized line beats=%0d expected=960",
                             serialized_line_payload_count);
                    $fatal(1);
                end
            end
            payload_state_prev = u_packetizer.state[10];
            if (line_done) begin
                $display("TRACE line_done t=%0t line=%0d reads=%0d beats=%0d",
                         $time, line_done_count + 1, line_read_count,
                         line_payload_count);
                line_done_count = line_done_count + 1;
                if (line_read_count != LINE_WORDS32) begin
                    $display("FAIL line %0d read count=%0d expected=%0d",
                             line_done_count, line_read_count, LINE_WORDS32);
                    $fatal(1);
                end
                if (line_payload_count != 960) begin
                    $display("FAIL line %0d payload count=%0d expected=960",
                             line_done_count, line_payload_count);
                    $fatal(1);
                end
            end
            if (adapter_underflow || adapter_protocol_error ||
                packetizer_underflow || rd_underflow_seen ||
                wr_overflow_seen || rd_overflow_seen) begin
                $display("FAIL error flags adapter_u=%b adapter_p=%b packet_u=%b rd_u=%b wr_o=%b rd_o=%b",
                         adapter_underflow, adapter_protocol_error,
                         packetizer_underflow, rd_underflow_seen,
                         wr_overflow_seen, rd_overflow_seen);
                $fatal(1);
            end
        end
    end

    integer i;
    initial begin
        repeat (8) @(posedge wr_clk);
        reset = 1'b0;
        repeat (4) @(posedge wr_clk);

        for (i = 0; i < TOTAL_WORDS32; i = i + 1) begin
            @(negedge wr_clk);
            write_en = 1'b1;
            write_data = 32'ha5000000 + i;
        end
        @(negedge wr_clk);
        write_en = 1'b0;
        write_data = 32'd0;

        if (accepted_writes != TOTAL_WORDS32) begin
            $display("FAIL accepted writes=%0d expected=%0d",
                     accepted_writes, TOTAL_WORDS32);
            $fatal(1);
        end

        repeat (12) @(posedge byteclk);
        run_core = 1'b1;

        timeout_count = 0;
        while (frame_done_count < FRAME_COUNT && timeout_count < 20000) begin
            @(posedge byteclk);
            timeout_count = timeout_count + 1;
        end
        repeat (4) @(posedge byteclk);

        if (frame_done_count != FRAME_COUNT ||
            start_count != FRAME_COUNT) begin
            $display("FAIL starts=%0d frame_done=%0d expected=%0d/%0d",
                     start_count, frame_done_count,
                     FRAME_COUNT, FRAME_COUNT);
            $fatal(1);
        end
        if (line_start_count != TOTAL_LINES ||
            line_done_count != TOTAL_LINES) begin
            $display("FAIL line starts=%0d done=%0d expected=%0d",
                     line_start_count, line_done_count, TOTAL_LINES);
            $fatal(1);
        end
        if (expected_word_index != TOTAL_WORDS32 || expected_half != 0) begin
            $display("FAIL consumed words=%0d half=%0d expected=%0d/0",
                     expected_word_index, expected_half, TOTAL_WORDS32);
            $fatal(1);
        end
        if (serialized_payload_count != TOTAL_WORDS32 * 2) begin
            $display("FAIL serialized payload beats=%0d expected=%0d",
                     serialized_payload_count, TOTAL_WORDS32 * 2);
            $fatal(1);
        end
        if (rd_level != 13'd0) begin
            $display("FAIL final rd_level=%0d expected=0", rd_level);
            $fatal(1);
        end

        $display("PASS tb_pb_csi_fifo_packetizer_e2e_20260719 starts=%0d frames=%0d lines=%0d words=%0d beats=%0d",
                 start_count, frame_done_count, line_done_count,
                 expected_word_index, expected_word_index * 2);
        $finish;
    end
endmodule

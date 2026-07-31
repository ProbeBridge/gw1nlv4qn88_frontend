`timescale 1ns / 1ps

module tb_pb_lv9_csi_session_restart_20260731;
    localparam integer LINES_PER_FRAME = 8;
    localparam integer LINE_WORDS32 = 480;
    localparam integer FRAME_WORDS32 =
        LINES_PER_FRAME * LINE_WORDS32;
    localparam [31:0] OLD_BASE = 32'ha5000000;
    localparam [31:0] NEW_BASE = 32'hb6000000;

    reg wr_clk = 1'b0;
    reg byteclk = 1'b0;
    reg reset = 1'b1;
    always #6 wr_clk = ~wr_clk;
    always #4 byteclk = ~byteclk;

    reg capture_active_sys = 1'b0;
    reg capture_clear_sys = 1'b1;
    wire tx_enable_sys =
        capture_active_sys && !capture_clear_sys;

    // Match the two-stage shell synchronizer which drives core_reset_n.
    reg tx_enable_meta = 1'b0;
    reg tx_enable_byte = 1'b0;
    always @(posedge byteclk or posedge reset) begin
        if (reset) begin
            tx_enable_meta <= 1'b0;
            tx_enable_byte <= 1'b0;
        end else begin
            tx_enable_meta <= tx_enable_sys;
            tx_enable_byte <= tx_enable_meta;
        end
    end

    reg [1:0] wr_clear_sync = 2'b11;
    reg [1:0] rd_clear_sync = 2'b11;
    always @(posedge wr_clk or posedge reset) begin
        if (reset)
            wr_clear_sync <= 2'b11;
        else
            wr_clear_sync <=
                {wr_clear_sync[0], capture_clear_sys};
    end
    always @(posedge byteclk or posedge reset) begin
        if (reset)
            rd_clear_sync <= 2'b11;
        else
            rd_clear_sync <=
                {rd_clear_sync[0], capture_clear_sys};
    end
    wire wr_clear = wr_clear_sync[1];
    wire rd_clear = rd_clear_sync[1];
    wire stream_reset_n = tx_enable_byte;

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

    pb_lv9_frame_async_fifo_4096x32_20260731 u_fifo (
        .wr_clk(wr_clk),
        .rd_clk(byteclk),
        .reset(reset),
        .wr_clear(wr_clear),
        .rd_clear(rd_clear),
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

    pb_lv9_frame_fifo_to_csi16_20260731 #(
        .LINE_BYTES(1920)
    ) u_adapter (
        .byteclk(byteclk),
        .reset(reset),
        .clear(rd_clear || !stream_reset_n),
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

    pb_lv9_csi_stream_start_ctrl_20260731 u_start_ctrl (
        .byteclk(byteclk),
        .reset_n(stream_reset_n && !rd_clear),
        .core_busy(core_busy),
        .core_frame_done(core_frame_done),
        .fifo_rd_level(rd_level),
        .core_start(core_start)
    );

    pb_csi2_custom_packet_dphy_2lane #(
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
        .reset_n(stream_reset_n),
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
        .hs_data0(hs_data0),
        .hs_data1(hs_data1),
        .hs_clk_data(hs_clk_data),
        .lp_clk_out(lp_clk_out),
        .lp_data_out(lp_data_out)
    );

    integer old_payload_beats = 0;
    integer new_payload_beats = 0;
    integer new_word_index = 0;
    integer new_half = 0;
    integer new_line_starts = 0;
    integer new_line_dones = 0;
    integer new_fifo_reads = 0;
    integer new_core_starts = 0;
    integer new_frame_dones = 0;
    integer accepted_writes = 0;
    integer timeout_count;
    reg check_new_session = 1'b0;
    reg [31:0] expected_word;
    reg [15:0] expected_payload;

    always @(posedge wr_clk) begin
        if (write_accept)
            accepted_writes = accepted_writes + 1;
    end

    always @(posedge byteclk) begin
        if (stream_reset_n) begin
            if (!check_new_session) begin
                if (payload_valid && payload_ready)
                    old_payload_beats = old_payload_beats + 1;
            end else begin
                if (core_start)
                    new_core_starts = new_core_starts + 1;
                if (core_frame_done)
                    new_frame_dones = new_frame_dones + 1;
                if (payload_line_start)
                    new_line_starts = new_line_starts + 1;
                if (line_done)
                    new_line_dones = new_line_dones + 1;
                if (fifo_read_en)
                    new_fifo_reads = new_fifo_reads + 1;
                if (payload_valid && payload_ready) begin
                    expected_word = NEW_BASE + new_word_index;
                    expected_payload = new_half ?
                                       expected_word[31:16] :
                                       expected_word[15:0];
                    if (payload_word !== expected_payload) begin
                        $display(
                            "FAIL restart payload word=%0d half=%0d got=%h expected=%h",
                            new_word_index, new_half,
                            payload_word, expected_payload);
                        $fatal(1);
                    end
                    new_payload_beats = new_payload_beats + 1;
                    if (new_half) begin
                        new_half = 0;
                        new_word_index = new_word_index + 1;
                    end else begin
                        new_half = 1;
                    end
                end
                if (adapter_underflow || adapter_protocol_error ||
                    packetizer_underflow || rd_underflow_seen ||
                    wr_overflow_seen || rd_overflow_seen) begin
                    $display(
                        "FAIL restart status adapter_u=%b adapter_p=%b packet_u=%b rd_u=%b wr_o=%b rd_o=%b",
                        adapter_underflow, adapter_protocol_error,
                        packetizer_underflow, rd_underflow_seen,
                        wr_overflow_seen, rd_overflow_seen);
                    $fatal(1);
                end
            end
        end
    end

    task write_frame;
        input [31:0] base;
        integer index;
        begin
            accepted_writes = 0;
            for (index = 0; index < FRAME_WORDS32;
                 index = index + 1) begin
                @(negedge wr_clk);
                write_en = 1'b1;
                write_data = base + index;
            end
            @(negedge wr_clk);
            write_en = 1'b0;
            write_data = 32'd0;
            if (accepted_writes != FRAME_WORDS32) begin
                $display(
                    "FAIL restart writes=%0d expected=%0d",
                    accepted_writes, FRAME_WORDS32);
                $fatal(1);
            end
        end
    endtask

    initial begin
        repeat (8) @(posedge wr_clk);
        reset = 1'b0;
        repeat (8) @(posedge wr_clk);
        capture_clear_sys = 1'b0;

        write_frame(OLD_BASE);
        repeat (12) @(posedge byteclk);
        capture_active_sys = 1'b1;

        timeout_count = 0;
        while (old_payload_beats < 1200 &&
               timeout_count < 20000) begin
            @(posedge byteclk);
            timeout_count = timeout_count + 1;
        end
        if (old_payload_beats < 1200 || !core_busy) begin
            $display(
                "FAIL old session did not reach mid-frame beats=%0d busy=%b",
                old_payload_beats, core_busy);
            $fatal(1);
        end

        // Stop in the second line and flush all three pipeline domains.
        @(negedge byteclk);
        capture_active_sys = 1'b0;
        capture_clear_sys = 1'b1;
        repeat (12) @(posedge byteclk);
        if (stream_reset_n || core_busy || line_active) begin
            $display(
                "FAIL stop did not reset stream reset_n=%b busy=%b line=%b",
                stream_reset_n, core_busy, line_active);
            $fatal(1);
        end

        capture_clear_sys = 1'b0;
        repeat (12) @(posedge wr_clk);
        write_frame(NEW_BASE);
        repeat (12) @(posedge byteclk);

        check_new_session = 1'b1;
        capture_active_sys = 1'b1;
        timeout_count = 0;
        while (new_frame_dones < 1 &&
               timeout_count < 20000) begin
            @(posedge byteclk);
            timeout_count = timeout_count + 1;
        end
        repeat (8) @(posedge byteclk);

        if (new_frame_dones != 1 || new_core_starts != 1) begin
            $display(
                "FAIL restart starts=%0d frame_done=%0d",
                new_core_starts, new_frame_dones);
            $fatal(1);
        end
        if (new_line_starts != LINES_PER_FRAME ||
            new_line_dones != LINES_PER_FRAME) begin
            $display(
                "FAIL restart lines start=%0d done=%0d expected=%0d",
                new_line_starts, new_line_dones, LINES_PER_FRAME);
            $fatal(1);
        end
        if (new_fifo_reads != FRAME_WORDS32 ||
            new_word_index != FRAME_WORDS32 ||
            new_half != 0 ||
            new_payload_beats != FRAME_WORDS32 * 2) begin
            $display(
                "FAIL restart data reads=%0d words=%0d half=%0d beats=%0d",
                new_fifo_reads, new_word_index,
                new_half, new_payload_beats);
            $fatal(1);
        end
        if (rd_level != 13'd0) begin
            $display(
                "FAIL restart final FIFO level=%0d expected=0",
                rd_level);
            $fatal(1);
        end

        $display(
            "PASS tb_pb_lv9_csi_session_restart_20260731 old_beats=%0d new_lines=%0d new_words=%0d",
            old_payload_beats, new_line_dones, new_word_index);
        $finish;
    end
endmodule

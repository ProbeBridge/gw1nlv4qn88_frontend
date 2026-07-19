`timescale 1ns / 1ps

module tb_pb_frame_fifo_to_csi16_20260719;
    reg wr_clk = 1'b0;
    reg byteclk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg write_en = 1'b0;
    reg [31:0] write_data = 32'd0;
    reg payload_line_start = 1'b0;
    reg payload_ready = 1'b0;

    wire fifo_wr_full;
    wire fifo_wr_overflow;
    wire [12:0] fifo_wr_level;
    wire [12:0] fifo_wr_free;
    wire fifo_write_accept;
    wire fifo_rd_en;
    wire [31:0] fifo_rd_data;
    wire fifo_rd_valid;
    wire fifo_rd_empty;
    wire fifo_rd_full;
    wire [12:0] fifo_rd_level;
    wire fifo_rd_overflow;
    wire fifo_rd_underflow;

    wire [15:0] payload_word;
    wire payload_valid;
    wire line_waiting;
    wire line_active;
    wire line_done;
    wire underflow_seen;
    wire protocol_error_seen;
    wire [9:0] payload_beats_sent;
    wire [8:0] fifo_words_requested;

    integer i;
    integer handshakes;
    integer read_requests;
    integer timeout;
    integer base_word;
    reg [15:0] expected_half;
    reg [15:0] held_word;

    always #6 wr_clk = ~wr_clk;
    initial begin
        #2;
        forever #4 byteclk = ~byteclk;
    end

    pb_frame_async_fifo_4096x32_20260719 u_fifo (
        .wr_clk(wr_clk),
        .rd_clk(byteclk),
        .reset(reset),
        .wr_clear(clear),
        .rd_clear(clear),
        .write_en(write_en),
        .write_data(write_data),
        .wr_full(fifo_wr_full),
        .wr_overflow_seen(fifo_wr_overflow),
        .wr_level(fifo_wr_level),
        .wr_free_words(fifo_wr_free),
        .write_accept(fifo_write_accept),
        .read_en(fifo_rd_en),
        .read_data(fifo_rd_data),
        .read_valid(fifo_rd_valid),
        .rd_empty(fifo_rd_empty),
        .rd_full(fifo_rd_full),
        .rd_level(fifo_rd_level),
        .rd_overflow_seen(fifo_rd_overflow),
        .rd_underflow_seen(fifo_rd_underflow)
    );

    pb_frame_fifo_to_csi16_20260719 u_adapter (
        .byteclk(byteclk),
        .reset(reset),
        .clear(clear),
        .payload_line_start(payload_line_start),
        .payload_ready(payload_ready),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .fifo_rd_level(fifo_rd_level),
        .fifo_rd_empty(fifo_rd_empty),
        .fifo_rd_en(fifo_rd_en),
        .fifo_rd_data(fifo_rd_data),
        .fifo_rd_valid(fifo_rd_valid),
        .line_waiting(line_waiting),
        .line_active(line_active),
        .line_done(line_done),
        .underflow_seen(underflow_seen),
        .protocol_error_seen(protocol_error_seen),
        .payload_beats_sent(payload_beats_sent),
        .fifo_words_requested(fifo_words_requested)
    );

    always @(posedge byteclk) begin
        if (fifo_rd_en)
            read_requests <= read_requests + 1;
        if (payload_valid && payload_ready) begin
            expected_half = handshakes[0] ?
                16'ha500 : base_word + (handshakes >> 1);
            if (payload_word !== expected_half)
                $fatal(1, "payload mismatch beat=%0d got=%04x expected=%04x",
                       handshakes, payload_word, expected_half);
            handshakes <= handshakes + 1;
        end
    end

    task write_words;
        input integer first_word;
        input integer count;
        integer n;
        begin
            for (n = 0; n < count; n = n + 1) begin
                @(negedge wr_clk);
                if (fifo_wr_full)
                    $fatal(1, "FIFO full before word %0d", n);
                write_data = 32'ha5000000 | (first_word + n);
                write_en = 1'b1;
                @(negedge wr_clk);
                write_en = 1'b0;
            end
        end
    endtask

    task pulse_line_start;
        begin
            @(negedge byteclk);
            payload_line_start = 1'b1;
            @(negedge byteclk);
            payload_line_start = 1'b0;
        end
    endtask

    task wait_for_handshakes;
        input integer target;
        begin
            timeout = 0;
            while (handshakes < target && timeout < 4000) begin
                @(negedge byteclk);
                timeout = timeout + 1;
            end
            if (handshakes != target)
                $fatal(1, "handshake timeout got=%0d target=%0d wait=%0b active=%0b level=%0d empty=%0b rd_en=%0b rd_valid=%0b current=%0b next=%0b req=%0d",
                       handshakes, target, line_waiting, line_active,
                       fifo_rd_level, fifo_rd_empty, fifo_rd_en,
                       fifo_rd_valid, u_adapter.current_valid,
                       u_adapter.next_valid, fifo_words_requested);
        end
    endtask

    initial begin
        handshakes = 0;
        read_requests = 0;
        base_word = 0;
        repeat (8) @(posedge byteclk);
        reset = 1'b0;
        repeat (6) @(posedge wr_clk);
        repeat (6) @(posedge byteclk);

        // A 479-word partial line must remain untouched.
        write_words(0, 479);
        repeat (8) @(posedge byteclk);
        pulse_line_start();
        payload_ready = 1'b1;
        repeat (40) @(posedge byteclk);
        if (!line_waiting || line_active || read_requests != 0 ||
            handshakes != 0)
            $fatal(1, "479-word admission guard failed wait=%0b active=%0b reads=%0d beats=%0d",
                   line_waiting, line_active, read_requests, handshakes);

        // The 480th word admits the line. Stall after the PREFETCH transfer
        // and prove the high half remains stable until ready returns.
        write_words(479, 1);
        wait_for_handshakes(1);
        @(negedge byteclk);
        payload_ready = 1'b0;
        held_word = payload_word;
        repeat (16) begin
            @(negedge byteclk);
            if (!payload_valid || payload_word !== held_word)
                $fatal(1, "payload changed while ready low valid=%0b got=%04x held=%04x",
                       payload_valid, payload_word, held_word);
        end
        payload_ready = 1'b1;
        wait_for_handshakes(960);
        repeat (4) @(posedge byteclk);
        if (!line_done && line_active)
            $fatal(1, "first line did not complete");
        if (read_requests != 480 || fifo_words_requested != 480)
            $fatal(1, "first line read count mismatch monitor=%0d adapter=%0d",
                   read_requests, fifo_words_requested);

        // A second line with ready continuously asserted must have no valid
        // gaps after its first transfer.
        write_words(480, 480);
        repeat (8) @(posedge byteclk);
        base_word = 480;
        handshakes = 0;
        read_requests = 0;
        pulse_line_start();
        payload_ready = 1'b1;
        wait_for_handshakes(1);
        while (handshakes < 960) begin
            @(negedge byteclk);
            if (handshakes < 960 && payload_ready && !payload_valid)
                $fatal(1, "valid gap within admitted line at beat %0d",
                       handshakes);
        end
        repeat (4) @(posedge byteclk);

        if (read_requests != 480 || fifo_words_requested != 480 ||
            line_active || line_waiting || fifo_wr_overflow ||
            fifo_rd_underflow || underflow_seen || protocol_error_seen)
            $fatal(1, "final status failed reads=%0d req=%0d active=%0b waiting=%0b fifo_ovf=%0b fifo_udf=%0b udf=%0b proto=%0b",
                   read_requests, fifo_words_requested, line_active,
                   line_waiting, fifo_wr_overflow, fifo_rd_underflow,
                   underflow_seen, protocol_error_seen);

        $display("PASS tb_pb_frame_fifo_to_csi16_20260719 lines=2 words_per_line=480 beats_per_line=960");
        $finish;
    end
endmodule

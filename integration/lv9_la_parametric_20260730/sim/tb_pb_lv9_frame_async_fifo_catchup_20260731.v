`timescale 1ns / 1ps

module tb_pb_lv9_frame_async_fifo_catchup_20260731;
    reg wr_clk = 1'b0;
    reg rd_clk = 1'b0;
    always #7 wr_clk = ~wr_clk;
    initial begin
        #2;
        forever #3 rd_clk = ~rd_clk;
    end

    reg reset = 1'b1;
    reg wr_clear = 1'b0;
    reg rd_clear = 1'b0;

    reg write_en = 1'b0;
    reg [31:0] write_data = 32'd0;
    wire wr_full;
    wire wr_overflow_seen;
    wire [12:0] wr_level;
    wire [12:0] wr_free_words;
    wire write_accept;

    reg read_en = 1'b0;
    wire [31:0] read_data;
    wire read_valid;
    wire rd_empty;
    wire rd_full;
    wire [12:0] rd_level;
    wire rd_overflow_seen;
    wire rd_underflow_seen;

    pb_lv9_frame_async_fifo_4096x32_20260731 u_dut (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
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
        .read_en(read_en),
        .read_data(read_data),
        .read_valid(read_valid),
        .rd_empty(rd_empty),
        .rd_full(rd_full),
        .rd_level(rd_level),
        .rd_overflow_seen(rd_overflow_seen),
        .rd_underflow_seen(rd_underflow_seen)
    );

    function [31:0] expected_word;
        input integer index;
        reg [7:0] low;
        begin
            low = index[7:0];
            expected_word = {
                8'hc3 ^ low,
                low + 8'h37,
                ~low,
                low ^ 8'ha5
            };
        end
    endfunction

    integer failures = 0;
    task fail;
        input [8*96-1:0] message;
        begin
            failures = failures + 1;
            $display("FAIL async_fifo_catchup t=%0t %0s", $time, message);
        end
    endtask

    reg [31:0] oracle [0:511];
    integer write_count = 0;
    integer read_request_count = 0;
    integer read_valid_count = 0;
    integer drive_word_index = 0;
    integer max_backlog = 0;
    integer catchup_events = 0;
    integer writer_bursts = 0;
    integer reader_pause_cycles = 0;
    reg writer_low6_wrap_seen = 1'b0;
    reg reader_low6_wrap_seen = 1'b0;
    reg reader_pause_with_backlog_seen = 1'b0;
    reg overflow_reported = 1'b0;
    reg underflow_reported = 1'b0;

    reg sampled_write_accept;
    reg [31:0] sampled_write_data;
    reg [5:0] sampled_wr_low;
    always @(posedge wr_clk) begin
        sampled_write_accept = write_accept;
        sampled_write_data = write_data;
        sampled_wr_low = u_dut.wr_bin[5:0];
        #1;
        if (!reset && !u_dut.wr_local_reset) begin
            if (sampled_write_accept) begin
                if (write_count >= 512) begin
                    fail("oracle capacity exceeded");
                end else begin
                    if (sampled_write_data !== expected_word(write_count))
                        fail("write stimulus sequence mismatch");
                    oracle[write_count] = sampled_write_data;
                end
                write_count = write_count + 1;
                if (sampled_wr_low == 6'h3f)
                    writer_low6_wrap_seen = 1'b1;
            end
            if (wr_overflow_seen && !overflow_reported) begin
                overflow_reported = 1'b1;
                fail("write overflow asserted");
            end
        end
    end

    reg reader_desire = 1'b0;
    always @(negedge rd_clk) begin
        if (reset || u_dut.rd_local_reset)
            read_en = 1'b0;
        else
            read_en = reader_desire && !rd_empty;

        if (!reset && !u_dut.rd_local_reset && !reader_desire &&
            write_count > read_valid_count) begin
            reader_pause_cycles = reader_pause_cycles + 1;
            reader_pause_with_backlog_seen = 1'b1;
        end
    end

    reg sampled_read_accept;
    reg [5:0] sampled_rd_low;
    integer backlog_before_read;
    always @(posedge rd_clk) begin
        sampled_read_accept = read_en && !rd_empty;
        sampled_rd_low = u_dut.rd_bin[5:0];
        backlog_before_read = write_count - read_valid_count;
        #1;
        if (!reset && !u_dut.rd_local_reset) begin
            if (sampled_read_accept)
                read_request_count = read_request_count + 1;
            if (read_valid !== sampled_read_accept)
                fail("read request/valid latency mismatch");

            if (read_valid) begin
                if (read_valid_count >= write_count) begin
                    fail("reader advanced beyond accepted writes");
                end else if (read_data !== oracle[read_valid_count]) begin
                    fail("read data disagrees with word oracle");
                end
                if (sampled_rd_low == 6'h3f)
                    reader_low6_wrap_seen = 1'b1;
                if (backlog_before_read == 1)
                    catchup_events = catchup_events + 1;
                read_valid_count = read_valid_count + 1;
            end

            if (write_count - read_valid_count > max_backlog)
                max_backlog = write_count - read_valid_count;
            if (rd_underflow_seen && !underflow_reported) begin
                underflow_reported = 1'b1;
                fail("read underflow asserted");
            end
            if (rd_overflow_seen && !overflow_reported) begin
                overflow_reported = 1'b1;
                fail("read-domain overflow asserted");
            end
        end
    end

    task write_burst;
        input integer word_count;
        integer burst_word;
        begin
            writer_bursts = writer_bursts + 1;
            @(negedge wr_clk);
            write_en = 1'b1;
            for (burst_word = 0; burst_word < word_count;
                 burst_word = burst_word + 1) begin
                write_data = expected_word(drive_word_index);
                drive_word_index = drive_word_index + 1;
                @(posedge wr_clk);
                #2;
                if (wr_full)
                    fail("FIFO became full during bounded test");
                if (burst_word + 1 < word_count)
                    @(negedge wr_clk);
            end
            @(negedge wr_clk);
            write_en = 1'b0;
        end
    endtask

    task writer_gap;
        input integer cycles;
        integer gap_cycle;
        begin
            for (gap_cycle = 0; gap_cycle < cycles;
                 gap_cycle = gap_cycle + 1)
                @(posedge wr_clk);
        end
    endtask

    task wait_for_drain;
        input integer timeout_cycles;
        integer wait_cycle;
        begin
            wait_cycle = 0;
            while ((read_valid_count != write_count || !rd_empty) &&
                   wait_cycle < timeout_cycles) begin
                @(posedge rd_clk);
                wait_cycle = wait_cycle + 1;
            end
            if (wait_cycle == timeout_cycles)
                fail("final drain timed out");
        end
    endtask

    initial begin
        repeat (6) @(posedge wr_clk);
        reset = 1'b0;
        repeat (8) @(posedge wr_clk);
        repeat (8) @(posedge rd_clk);

        // A faster reader repeatedly catches a continuous, slower writer.
        reader_desire = 1'b1;
        write_burst(96);
        wait_for_drain(800);
        if (write_count != 96 || read_valid_count != 96)
            fail("continuous catch-up phase count mismatch");

        // Interleave write bursts/gaps with independent reader pauses.
        fork
            begin
                write_burst(9);
                writer_gap(3);
                write_burst(24);
                writer_gap(1);
                write_burst(5);
                writer_gap(8);
                write_burst(41);
                writer_gap(2);
                write_burst(17);
            end
            begin
                reader_desire = 1'b0;
                repeat (30) @(negedge rd_clk);
                reader_desire = 1'b1;
                repeat (20) @(negedge rd_clk);
                reader_desire = 1'b0;
                repeat (45) @(negedge rd_clk);
                reader_desire = 1'b1;
                repeat (35) @(negedge rd_clk);
                reader_desire = 1'b0;
                repeat (55) @(negedge rd_clk);
                reader_desire = 1'b1;
                repeat (25) @(negedge rd_clk);
                reader_desire = 1'b0;
                repeat (40) @(negedge rd_clk);
                reader_desire = 1'b1;
            end
        join

        reader_desire = 1'b1;
        wait_for_drain(2000);
        repeat (8) @(posedge rd_clk);
        repeat (8) @(posedge wr_clk);

        if (drive_word_index != 192 || write_count != 192)
            fail("write total mismatch");
        if (read_valid_count != write_count)
            fail("final response total mismatch");
        if (read_request_count != read_valid_count)
            fail("read request/valid totals differ");
        if (!rd_empty || rd_level != 13'd0 || wr_level != 13'd0)
            fail("FIFO did not finish fully drained");
        if (wr_full || rd_full)
            fail("full status asserted after drain");
        if (wr_overflow_seen || rd_overflow_seen || rd_underflow_seen)
            fail("sticky error status asserted");
        if (!writer_low6_wrap_seen || !reader_low6_wrap_seen)
            fail("63-to-64 low-pointer crossing was not covered");
        if (!reader_pause_with_backlog_seen || reader_pause_cycles == 0)
            fail("reader gap with queued data was not covered");
        if (writer_bursts != 6)
            fail("write burst coverage count mismatch");
        if (catchup_events < 2)
            fail("reader did not catch the writer often enough");
        if (max_backlog < 16)
            fail("burst/gap phase did not build meaningful backlog");

        if (failures != 0) begin
            $display(
                "FAIL async_fifo_catchup total_failures=%0d writes=%0d requests=%0d valids=%0d max_backlog=%0d catchups=%0d",
                failures, write_count, read_request_count,
                read_valid_count, max_backlog, catchup_events);
            $fatal(1);
        end

        $display(
            "PASS async_fifo_catchup writes=%0d requests=%0d valids=%0d bursts=%0d pause_cycles=%0d max_backlog=%0d catchups=%0d wrap63_64=%0d/%0d",
            write_count, read_request_count, read_valid_count,
            writer_bursts, reader_pause_cycles, max_backlog,
            catchup_events, writer_low6_wrap_seen,
            reader_low6_wrap_seen);
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "FAIL async_fifo_catchup global timeout");
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_frame_async_fifo_4096x32_20260719;
    reg wr_clk = 1'b0;
    reg rd_clk = 1'b0;
    reg reset = 1'b1;
    reg wr_clear = 1'b0;
    reg rd_clear = 1'b0;
    reg write_en = 1'b0;
    reg [31:0] write_data = 32'd0;
    reg read_en = 1'b0;

    wire wr_full;
    wire wr_overflow_seen;
    wire [12:0] wr_level;
    wire [12:0] wr_free_words;
    wire write_accept;
    wire [31:0] read_data;
    wire read_valid;
    wire rd_empty;
    wire rd_full;
    wire [12:0] rd_level;
    wire rd_overflow_seen;
    wire rd_underflow_seen;

    integer i;
    integer accepted_writes;
    integer accepted_reads;
    integer timeout;
    reg [31:0] expected_word;

    always #6 wr_clk = ~wr_clk;
    initial begin
        #1;
        forever #4 rd_clk = ~rd_clk;
    end

    pb_frame_async_fifo_4096x32_20260719 dut (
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

    task write_word;
        input [31:0] value;
        begin
            @(negedge wr_clk);
            if (wr_full)
                $fatal(1, "write attempted while full value=%08x", value);
            write_data = value;
            write_en = 1'b1;
            @(negedge wr_clk);
            write_en = 1'b0;
        end
    endtask

    task read_and_check;
        input [31:0] expected;
        begin
            timeout = 0;
            while (rd_empty && timeout < 8) begin
                @(negedge rd_clk);
                timeout = timeout + 1;
            end
            if (rd_empty)
                $fatal(1, "read domain did not observe data expected=%08x",
                       expected);
            @(negedge rd_clk);
            read_en = 1'b1;
            @(negedge rd_clk);
            read_en = 1'b0;
            timeout = 0;
            while (!read_valid && timeout < 8) begin
                @(negedge rd_clk);
                timeout = timeout + 1;
            end
            if (!read_valid)
                $fatal(1, "read response timeout expected=%08x", expected);
            if (read_data !== expected)
                $fatal(1, "read mismatch got=%08x expected=%08x",
                       read_data, expected);
        end
    endtask

    initial begin
        repeat (8) @(posedge rd_clk);
        reset = 1'b0;
        repeat (6) @(posedge wr_clk);
        repeat (6) @(posedge rd_clk);

        // Fill all 4096 addresses and prove the otherwise unrepresentable
        // terminal occupancy/free values are exact.
        for (i = 0; i < 4096; i = i + 1)
            write_word(32'h41000000 + i);

        repeat (5) @(posedge wr_clk);
        if (!wr_full || wr_level != 13'd4096 || wr_free_words != 13'd0)
            $fatal(1, "full accounting failed full=%0b level=%0d free=%0d",
                   wr_full, wr_level, wr_free_words);

        @(negedge wr_clk);
        write_data = 32'hdeadbeef;
        write_en = 1'b1;
        @(negedge wr_clk);
        write_en = 1'b0;
        if (!wr_overflow_seen || write_accept)
            $fatal(1, "4097th write was not rejected");

        repeat (5) @(posedge rd_clk);
        if (!rd_full || rd_level != 13'd4096)
            $fatal(1, "read-domain full level failed full=%0b level=%0d",
                   rd_full, rd_level);

        for (i = 0; i < 4096; i = i + 1)
            read_and_check(32'h41000000 + i);

        repeat (5) @(posedge rd_clk);
        if (!rd_empty || rd_level != 13'd0)
            $fatal(1, "empty accounting failed empty=%0b level=%0d",
                   rd_empty, rd_level);

        @(negedge rd_clk);
        read_en = 1'b1;
        @(negedge rd_clk);
        read_en = 1'b0;
        if (!rd_underflow_seen)
            $fatal(1, "empty read did not set underflow");

        // Coordinated clear resets both domains and sticky status before a
        // wraparound pass that crosses the physical end of RAM twice.
        @(negedge wr_clk);
        wr_clear = 1'b1;
        rd_clear = 1'b1;
        repeat (3) @(negedge wr_clk);
        wr_clear = 1'b0;
        rd_clear = 1'b0;
        repeat (6) @(posedge wr_clk);
        repeat (5) @(posedge rd_clk);

        for (i = 0; i < 9000; i = i + 1) begin
            write_word(32'h82000000 + i);
            read_and_check(32'h82000000 + i);
        end

        repeat (5) @(posedge rd_clk);
        if (!rd_empty || wr_overflow_seen || rd_underflow_seen ||
            rd_overflow_seen)
            $fatal(1, "wrap pass status failed empty=%0b ovf=%0b udf=%0b mirror=%0b",
                   rd_empty, wr_overflow_seen, rd_underflow_seen,
                   rd_overflow_seen);

        $display("PASS tb_pb_frame_async_fifo_4096x32_20260719 full=4096 wrap_words=9000");
        $finish;
    end
endmodule

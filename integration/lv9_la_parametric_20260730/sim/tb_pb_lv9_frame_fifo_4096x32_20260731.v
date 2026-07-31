`timescale 1ns / 1ps

module tb_pb_lv9_frame_fifo_4096x32_20260731;
    localparam integer DEPTH = 4096;
    localparam integer RANDOM_WRITES = 12000;
    localparam integer SCOREBOARD_DEPTH = 32768;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg write_valid = 1'b0;
    reg [31:0] write_data = 32'd0;
    reg read_ready = 1'b0;

    wire write_ready;
    wire read_valid;
    wire [31:0] read_data;
    wire full;
    wire empty;
    wire [12:0] level;
    wire [12:0] free_words;

    reg [31:0] expected [0:SCOREBOARD_DEPTH-1];
    integer expected_head;
    integer expected_tail;
    integer expected_count;
    integer accepted_writes;
    integer accepted_reads;
    integer rejected_writes;
    integer empty_read_cycles;
    integer stalled_read_cycles;
    reg stall_active;
    reg [31:0] stalled_data;
    reg unavailable_last_cycle;

    integer i;
    integer random_cycles;
    integer random_accepted;
    integer random_stall_start;
    integer producer_sequence;
    reg [31:0] lfsr;
    reg producer_valid;
    reg [31:0] producer_data;
    reg random_read_ready;
    reg did_write;
    reg did_read;

    always #4 clk = ~clk;

    pb_lv9_frame_fifo_4096x32_20260731 u_dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .write_valid(write_valid),
        .write_ready(write_ready),
        .write_data(write_data),
        .read_valid(read_valid),
        .read_ready(read_ready),
        .read_data(read_data),
        .full(full),
        .empty(empty),
        .level(level),
        .free_words(free_words)
    );

    function [31:0] next_lfsr;
        input [31:0] value;
        begin
            next_lfsr = {
                value[30:0],
                value[31] ^ value[21] ^ value[1] ^ value[0]
            };
        end
    endfunction

    function [31:0] random_payload;
        input integer sequence_value;
        reg [31:0] product;
        begin
            product = sequence_value * 32'h1f123bb5;
            random_payload = 32'hc35a0000 ^ product ^
                             {sequence_value[15:0],
                              sequence_value[31:16]};
        end
    endfunction

    task drive_cycle;
        input write_valid_value;
        input [31:0] write_data_value;
        input read_ready_value;
        output sampled_write_fire;
        output sampled_read_fire;
        begin
            @(negedge clk);
            write_valid = write_valid_value;
            write_data = write_data_value;
            read_ready = read_ready_value;
            #1;
            sampled_write_fire = write_valid && write_ready;
            sampled_read_fire = read_valid && read_ready;
            @(posedge clk);
            #2;
        end
    endtask

    always @(posedge clk) begin : scoreboard
        reg monitor_write_fire;
        reg monitor_read_fire;

        if (reset || clear) begin
            expected_head = 0;
            expected_tail = 0;
            expected_count = 0;
            stall_active = 1'b0;
            stalled_data = 32'd0;
            unavailable_last_cycle = 1'b0;
        end else begin
            monitor_write_fire = write_valid && write_ready;
            monitor_read_fire = read_valid && read_ready;

            if (stall_active) begin
                if (!read_valid)
                    $fatal(1,
                        "read_valid dropped while backpressured");
                if (read_data !== stalled_data)
                    $fatal(1,
                        "read_data changed under backpressure got=%08x expected=%08x",
                        read_data, stalled_data);
            end

            if (monitor_read_fire) begin
                if (expected_count == 0)
                    $fatal(1, "FIFO produced data with an empty scoreboard");
                if (read_data !== expected[expected_head])
                    $fatal(1,
                        "order mismatch read=%0d got=%08x expected=%08x level=%0d",
                        accepted_reads, read_data,
                        expected[expected_head], expected_count);
                expected_head = expected_head + 1;
                expected_count = expected_count - 1;
                accepted_reads = accepted_reads + 1;
            end else if (read_ready && !read_valid) begin
                empty_read_cycles = empty_read_cycles + 1;
            end

            if (monitor_write_fire) begin
                if (expected_count >= DEPTH)
                    $fatal(1,
                        "FIFO accepted a write beyond depth=%0d", DEPTH);
                if (expected_tail >= SCOREBOARD_DEPTH)
                    $fatal(1, "scoreboard storage exhausted");
                expected[expected_tail] = write_data;
                expected_tail = expected_tail + 1;
                expected_count = expected_count + 1;
                accepted_writes = accepted_writes + 1;
            end else if (write_valid && !write_ready) begin
                rejected_writes = rejected_writes + 1;
            end

            if (read_valid && !read_ready) begin
                stall_active = 1'b1;
                stalled_data = read_data;
                stalled_read_cycles = stalled_read_cycles + 1;
            end else begin
                stall_active = 1'b0;
            end

            #1;
            if (expected_count < 0 || expected_count > DEPTH)
                $fatal(1, "scoreboard count out of range: %0d",
                       expected_count);
            if (level !== expected_count[12:0])
                $fatal(1,
                    "level mismatch got=%0d expected=%0d",
                    level, expected_count);
            if (free_words !==
                (13'd4096 - expected_count[12:0]))
                $fatal(1,
                    "free mismatch got=%0d expected=%0d",
                    free_words, DEPTH - expected_count);
            if (full !== (expected_count == DEPTH))
                $fatal(1, "full mismatch full=%0b count=%0d",
                       full, expected_count);
            if (empty !== (expected_count == 0))
                $fatal(1, "empty mismatch empty=%0b count=%0d",
                       empty, expected_count);
            if (write_ready !==
                (!full || (read_valid && read_ready)))
                $fatal(1,
                    "write_ready mismatch full=%0b rv=%0b rr=%0b ready=%0b",
                    full, read_valid, read_ready, write_ready);
            if (read_valid && expected_count == 0)
                $fatal(1, "read_valid asserted at level zero");

            // A non-empty FIFO may hide its head for only the one cycle
            // required by a synchronous BSRAM read.
            if (expected_count != 0 && !read_valid) begin
                if (unavailable_last_cycle)
                    $fatal(1,
                        "synchronous read response took more than one cycle");
                unavailable_last_cycle = 1'b1;
            end else begin
                unavailable_last_cycle = 1'b0;
            end
        end
    end

    initial begin
        accepted_writes = 0;
        accepted_reads = 0;
        rejected_writes = 0;
        empty_read_cycles = 0;
        stalled_read_cycles = 0;
        expected_head = 0;
        expected_tail = 0;
        expected_count = 0;
        stall_active = 1'b0;
        stalled_data = 32'd0;
        unavailable_last_cycle = 1'b0;

        repeat (6) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;

        // Fill every location while the output is stalled.  This also proves
        // that read_valid/data remain stable for thousands of cycles.
        for (i = 0; i < DEPTH; i = i + 1)
            drive_cycle(1'b1, 32'h41000000 + i, 1'b0,
                        did_write, did_read);

        if (!full || level != 13'd4096 || free_words != 13'd0)
            $fatal(1,
                "exact full accounting failed full=%0b level=%0d free=%0d",
                full, level, free_words);

        drive_cycle(1'b1, 32'hdeadbeef, 1'b0,
                    did_write, did_read);
        if (did_write || rejected_writes == 0)
            $fatal(1, "write beyond 4096 entries was not rejected");

        // A simultaneous read/write at full must accept both operations and
        // leave the exact occupancy at 4096.
        drive_cycle(1'b1, 32'ha5f00d5a, 1'b1,
                    did_write, did_read);
        if (!did_write || !did_read || !full ||
            level != 13'd4096)
            $fatal(1,
                "full simultaneous transfer failed w=%0b r=%0b level=%0d",
                did_write, did_read, level);

        drive_cycle(1'b0, 32'd0, 1'b0,
                    did_write, did_read);
        while (expected_count != 0)
            drive_cycle(1'b0, 32'd0, 1'b1,
                        did_write, did_read);

        drive_cycle(1'b0, 32'd0, 1'b1,
                    did_write, did_read);
        if (did_read || !empty || level != 13'd0 ||
            free_words != 13'd4096)
            $fatal(1, "empty read rejection/accounting failed");

        // Keep a non-trivial queue while accepting a read and a write on
        // every cycle.  Occupancy must stay constant and ordering must hold.
        for (i = 0; i < 64; i = i + 1)
            drive_cycle(1'b1, 32'h62000000 + i, 1'b0,
                        did_write, did_read);
        for (i = 0; i < 512; i = i + 1)
            drive_cycle(1'b1, 32'h73000000 + i, 1'b1,
                        did_write, did_read);
        if (expected_count != 64 || level != 13'd64)
            $fatal(1,
                "simultaneous stream changed occupancy count=%0d level=%0d",
                expected_count, level);
        while (expected_count != 0)
            drive_cycle(1'b0, 32'd0, 1'b1,
                        did_write, did_read);

        // Cross the 4096-word physical address wrap more than twice with a
        // protocol-correct producer and randomized downstream backpressure.
        lfsr = 32'h6d2b79f5;
        producer_valid = 1'b0;
        producer_data = 32'd0;
        producer_sequence = 0;
        random_accepted = 0;
        random_cycles = 0;
        random_stall_start = stalled_read_cycles;

        while (random_accepted < RANDOM_WRITES &&
               random_cycles < 60000) begin
            if (!producer_valid && (lfsr[1] || lfsr[7])) begin
                producer_valid = 1'b1;
                producer_data = random_payload(producer_sequence);
            end
            random_read_ready = lfsr[0] ^ lfsr[5];

            drive_cycle(producer_valid, producer_data,
                        random_read_ready, did_write, did_read);
            if (did_write) begin
                producer_valid = 1'b0;
                producer_sequence = producer_sequence + 1;
                random_accepted = random_accepted + 1;
            end

            lfsr = next_lfsr(lfsr);
            random_cycles = random_cycles + 1;
        end

        if (random_accepted != RANDOM_WRITES)
            $fatal(1,
                "random phase timeout accepted=%0d cycles=%0d",
                random_accepted, random_cycles);
        if (stalled_read_cycles - random_stall_start < 100)
            $fatal(1,
                "random phase did not exercise enough backpressure");

        while (expected_count != 0)
            drive_cycle(1'b0, 32'd0, 1'b1,
                        did_write, did_read);
        drive_cycle(1'b0, 32'd0, 1'b0,
                    did_write, did_read);

        if (!empty || level != 13'd0 ||
            free_words != 13'd4096 ||
            accepted_writes != accepted_reads)
            $fatal(1,
                "final accounting failed writes=%0d reads=%0d level=%0d free=%0d",
                accepted_writes, accepted_reads, level, free_words);

        $display(
            "PASS frame_fifo depth=4096 random_writes=%0d random_cycles=%0d total_words=%0d stalls=%0d rejected=%0d",
            RANDOM_WRITES, random_cycles, accepted_writes,
            stalled_read_cycles, rejected_writes);
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "simulation watchdog expired");
    end
endmodule

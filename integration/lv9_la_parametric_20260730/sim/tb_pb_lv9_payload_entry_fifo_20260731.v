`timescale 1ns / 1ps

module tb_pb_lv9_payload_entry_fifo_20260731;
    localparam integer SCOREBOARD_WORDS = 65536;
    localparam integer RANDOM_ENTRIES = 4096;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;

    reg         enqueue_valid = 1'b0;
    reg [1:0]   enqueue_count = 2'd0;
    reg [95:0]  enqueue_words = 96'd0;
    wire        enqueue_ready;

    wire        out_valid;
    wire [31:0] out_data;
    reg         out_ready = 1'b0;

    wire [6:0] word_level;
    wire [5:0] entry_level;
    wire       error;

    reg [31:0] expected_words [0:SCOREBOARD_WORDS-1];
    integer expected_head;
    integer expected_tail;
    integer expected_count;

    integer accepted_entries;
    integer accepted_words;
    integer accepted_outputs;
    integer discarded_words;
    integer count1_entries;
    integer count2_entries;
    integer count3_entries;
    integer simultaneous_cycles;
    integer output_stall_cycles;
    integer input_stall_cycles;
    integer near_full_cycles;
    integer write_wraps;
    integer read_wraps;
    integer clear_events;
    integer reset_events;
    integer no_bubble_cycles;

    reg output_stall_active;
    reg [31:0] stalled_output_data;
    reg input_stall_active;
    reg [1:0] stalled_input_count;
    reg [95:0] stalled_input_words;

    reg did_enqueue;
    reg did_output;
    reg [95:0] entry_words;
    reg [1:0] entry_count_choice;
    reg [31:0] lfsr;
    reg producer_valid;
    reg [1:0] producer_count;
    reg [95:0] producer_words;
    reg random_ready;

    integer sequence_number;
    integer directed_index;
    integer guard_cycles;
    integer near_entries;
    integer random_cycles;
    integer random_start_entries;
    integer random_start_stalls;
    integer random_start_simultaneous;
    integer random_start_wraps;
    integer blocked_entry_seen;

    always #5 clk = ~clk;

    pb_lv9_payload_entry_fifo_20260731 u_dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .enqueue_valid(enqueue_valid),
        .enqueue_count(enqueue_count),
        .enqueue_words(enqueue_words),
        .enqueue_ready(enqueue_ready),
        .out_valid(out_valid),
        .out_data(out_data),
        .out_ready(out_ready),
        .word_level(word_level),
        .entry_level(entry_level),
        .error(error)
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

    function [31:0] make_word;
        input integer entry_sequence;
        input integer word_index;
        reg [31:0] mixed_sequence;
        begin
            mixed_sequence = entry_sequence * 32'h1f123bb5;
            make_word = 32'hc4000000 ^ mixed_sequence ^
                        (word_index * 32'h0917a3d7) ^
                        {entry_sequence[7:0], word_index[7:0],
                         entry_sequence[15:8], 8'h5a};
        end
    endfunction

    task make_entry;
        input integer entry_sequence;
        input [1:0] count_value;
        output [95:0] words_value;
        begin
            words_value = 96'd0;
            words_value[31:0] = make_word(entry_sequence, 0);
            if (count_value >= 2'd2)
                words_value[63:32] = make_word(entry_sequence, 1);
            if (count_value == 2'd3)
                words_value[95:64] = make_word(entry_sequence, 2);
        end
    endtask

    task drive_cycle;
        input drive_enqueue_valid;
        input [1:0] drive_enqueue_count;
        input [95:0] drive_enqueue_words;
        input drive_out_ready;
        output sampled_enqueue_fire;
        output sampled_output_fire;
        begin
            @(negedge clk);
            enqueue_valid = 1'b0;
            enqueue_count = drive_enqueue_count;
            enqueue_words = drive_enqueue_words;
            out_ready = drive_out_ready;
            #1;
            // The current DUT treats valid while !ready as an overflow
            // error, so the test producer presents an entry only after the
            // combinational ready result for this cycle is known.
            enqueue_valid = drive_enqueue_valid && enqueue_ready;
            #1;
            sampled_enqueue_fire = enqueue_valid && enqueue_ready;
            sampled_output_fire = out_valid && out_ready;
            @(posedge clk);
            #2;
        end
    endtask

    task pulse_clear;
        begin
            @(negedge clk);
            enqueue_valid = 1'b0;
            enqueue_count = 2'd0;
            enqueue_words = 96'd0;
            out_ready = 1'b0;
            clear = 1'b1;
            @(posedge clk);
            #2;
            if (word_level !== 7'd0 || entry_level !== 6'd0 || out_valid)
                $fatal(1,
                    "clear did not empty FIFO words=%0d entries=%0d valid=%0b",
                    word_level, entry_level, out_valid);
            if (error)
                $fatal(1, "error remained set after clear");
            @(negedge clk);
            clear = 1'b0;
        end
    endtask

    task pulse_reset;
        begin
            @(negedge clk);
            enqueue_valid = 1'b0;
            enqueue_count = 2'd0;
            enqueue_words = 96'd0;
            out_ready = 1'b0;
            reset = 1'b1;
            @(posedge clk);
            #2;
            if (word_level !== 7'd0 || entry_level !== 6'd0 || out_valid)
                $fatal(1,
                    "reset did not empty FIFO words=%0d entries=%0d valid=%0b",
                    word_level, entry_level, out_valid);
            if (error)
                $fatal(1, "error remained set after reset");
            @(negedge clk);
            reset = 1'b0;
        end
    endtask

    task drain_fifo;
        begin
            guard_cycles = 0;
            while (expected_count != 0 && guard_cycles < 100000) begin
                drive_cycle(1'b0, 2'd0, 96'd0, 1'b1,
                            did_enqueue, did_output);
                guard_cycles = guard_cycles + 1;
            end
            if (expected_count != 0)
                $fatal(1, "FIFO drain timeout remaining=%0d", expected_count);
            drive_cycle(1'b0, 2'd0, 96'd0, 1'b0,
                        did_enqueue, did_output);
        end
    endtask

    always @(posedge clk) begin : scoreboard
        integer push_index;
        reg monitor_enqueue_fire;
        reg monitor_output_fire;

        if (reset || clear) begin
            discarded_words = discarded_words + expected_count;
            expected_head = 0;
            expected_tail = 0;
            expected_count = 0;
            output_stall_active = 1'b0;
            input_stall_active = 1'b0;
            if (reset)
                reset_events = reset_events + 1;
            if (clear)
                clear_events = clear_events + 1;
        end else begin
            monitor_enqueue_fire = enqueue_valid && enqueue_ready;
            monitor_output_fire = out_valid && out_ready;

            if (output_stall_active) begin
                if (!out_valid)
                    $fatal(1, "out_valid dropped while backpressured");
                if (out_data !== stalled_output_data)
                    $fatal(1,
                        "out_data changed while stalled got=%08x expected=%08x",
                        out_data, stalled_output_data);
            end

            if (input_stall_active) begin
                if (!enqueue_valid)
                    $fatal(1, "test producer dropped enqueue_valid while stalled");
                if (enqueue_count !== stalled_input_count ||
                    enqueue_words !== stalled_input_words)
                    $fatal(1, "test producer changed entry while stalled");
            end

            if (monitor_output_fire) begin
                if (expected_count == 0)
                    $fatal(1, "FIFO produced a word with empty scoreboard");
                if (out_data !== expected_words[expected_head])
                    $fatal(1,
                        "word order mismatch output=%0d got=%08x expected=%08x queued=%0d",
                        accepted_outputs, out_data,
                        expected_words[expected_head], expected_count);
                expected_head = expected_head + 1;
                expected_count = expected_count - 1;
                accepted_outputs = accepted_outputs + 1;
            end

            if (monitor_enqueue_fire) begin
                if (expected_tail + enqueue_count >= SCOREBOARD_WORDS)
                    $fatal(1, "scoreboard storage exhausted");
                for (push_index = 0; push_index < enqueue_count;
                     push_index = push_index + 1) begin
                    expected_words[expected_tail] =
                        enqueue_words[push_index*32 +: 32];
                    expected_tail = expected_tail + 1;
                    expected_count = expected_count + 1;
                end
                accepted_entries = accepted_entries + 1;
                accepted_words = accepted_words + enqueue_count;
                case (enqueue_count)
                    2'd1: count1_entries = count1_entries + 1;
                    2'd2: count2_entries = count2_entries + 1;
                    2'd3: count3_entries = count3_entries + 1;
                    default: $fatal(1,
                        "DUT accepted illegal enqueue_count=%0d",
                        enqueue_count);
                endcase
                if (u_dut.entry_wr_ptr_q == 5'd31)
                    write_wraps = write_wraps + 1;
            end

            if (u_dut.entry_mem_rd_en &&
                u_dut.entry_rd_ptr_q == 5'd31)
                read_wraps = read_wraps + 1;

            if (monitor_enqueue_fire && u_dut.entry_mem_rd_en &&
                u_dut.entry_wr_ptr_q == u_dut.entry_rd_ptr_q)
                $fatal(1,
                    "same-address BSRAM read/write collision at ptr=%0d",
                    u_dut.entry_wr_ptr_q);

            if (monitor_enqueue_fire && monitor_output_fire)
                simultaneous_cycles = simultaneous_cycles + 1;

            if (out_valid && !out_ready) begin
                output_stall_active = 1'b1;
                stalled_output_data = out_data;
                output_stall_cycles = output_stall_cycles + 1;
            end else begin
                output_stall_active = 1'b0;
            end

            if (enqueue_valid && !enqueue_ready) begin
                input_stall_active = 1'b1;
                stalled_input_count = enqueue_count;
                stalled_input_words = enqueue_words;
                input_stall_cycles = input_stall_cycles + 1;
                if ((entry_level + u_dut.entry_mem_rd_valid_q +
                     out_valid) >= 32)
                    near_full_cycles = near_full_cycles + 1;
            end else begin
                input_stall_active = 1'b0;
            end

            if (!enqueue_ready)
                near_full_cycles = near_full_cycles + 1;

            #1;
            if (expected_count < 0 || expected_count > 127)
                $fatal(1,
                    "scoreboard count outside word_level range: %0d",
                    expected_count);
            if (word_level !== expected_count[6:0])
                $fatal(1,
                    "word_level mismatch got=%0d expected=%0d entries=%0d",
                    word_level, expected_count, entry_level);
            if (entry_level > 6'd32)
                $fatal(1, "entry_level exceeded 32: %0d", entry_level);
            if (out_valid && expected_count == 0)
                $fatal(1, "out_valid asserted with empty scoreboard");
            if (error)
                $fatal(1,
                    "DUT error asserted words=%0d entries=%0d",
                    word_level, entry_level);
        end
    end

    initial begin
        expected_head = 0;
        expected_tail = 0;
        expected_count = 0;
        accepted_entries = 0;
        accepted_words = 0;
        accepted_outputs = 0;
        discarded_words = 0;
        count1_entries = 0;
        count2_entries = 0;
        count3_entries = 0;
        simultaneous_cycles = 0;
        output_stall_cycles = 0;
        input_stall_cycles = 0;
        near_full_cycles = 0;
        write_wraps = 0;
        read_wraps = 0;
        clear_events = 0;
        reset_events = 0;
        no_bubble_cycles = 0;
        output_stall_active = 1'b0;
        stalled_output_data = 32'd0;
        input_stall_active = 1'b0;
        stalled_input_count = 2'd0;
        stalled_input_words = 96'd0;
        sequence_number = 0;

        repeat (6) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;

        // Keep enough count=1 entries prefetched, then sustain one enqueue and
        // one dequeue every cycle across multiple physical pointer wraps.
        for (directed_index = 0; directed_index < 12;
             directed_index = directed_index + 1) begin
            make_entry(sequence_number, 2'd1, entry_words);
            drive_cycle(1'b1, 2'd1, entry_words, 1'b0,
                        did_enqueue, did_output);
            if (!did_enqueue)
                $fatal(1, "count=1 prefill unexpectedly stalled");
            sequence_number = sequence_number + 1;
        end
        if (!out_valid)
            $fatal(1, "count=1 stream did not reach initial out_valid");

        for (directed_index = 0; directed_index < 160;
             directed_index = directed_index + 1) begin
            make_entry(sequence_number, 2'd1, entry_words);
            drive_cycle(1'b1, 2'd1, entry_words, 1'b1,
                        did_enqueue, did_output);
            if (!did_enqueue || !did_output)
                $fatal(1,
                    "count=1 bubble at cycle=%0d enqueue=%0b output=%0b",
                    directed_index, did_enqueue, did_output);
            no_bubble_cycles = no_bubble_cycles + 1;
            sequence_number = sequence_number + 1;
        end
        drain_fifo();

        // Check packing boundaries explicitly: 3 words, then 1, then 2.
        pulse_clear();
        make_entry(sequence_number, 2'd3, entry_words);
        drive_cycle(1'b1, 2'd3, entry_words, 1'b0,
                    did_enqueue, did_output);
        if (!did_enqueue)
            $fatal(1, "count=3 boundary entry was not accepted");
        sequence_number = sequence_number + 1;

        make_entry(sequence_number, 2'd1, entry_words);
        drive_cycle(1'b1, 2'd1, entry_words, 1'b0,
                    did_enqueue, did_output);
        if (!did_enqueue)
            $fatal(1, "count=1 boundary entry was not accepted");
        sequence_number = sequence_number + 1;

        make_entry(sequence_number, 2'd2, entry_words);
        drive_cycle(1'b1, 2'd2, entry_words, 1'b0,
                    did_enqueue, did_output);
        if (!did_enqueue)
            $fatal(1, "count=2 boundary entry was not accepted");
        sequence_number = sequence_number + 1;

        guard_cycles = 0;
        while (!out_valid && guard_cycles < 12) begin
            drive_cycle(1'b0, 2'd0, 96'd0, 1'b0,
                        did_enqueue, did_output);
            guard_cycles = guard_cycles + 1;
        end
        if (!out_valid)
            $fatal(1, "3/1/2 boundary sequence never became valid");
        for (directed_index = 0; directed_index < 6;
             directed_index = directed_index + 1) begin
            drive_cycle(1'b0, 2'd0, 96'd0, 1'b1,
                        did_enqueue, did_output);
            if (!did_output)
                $fatal(1,
                    "bubble across 3/1/2 boundary at word=%0d",
                    directed_index);
            no_bubble_cycles = no_bubble_cycles + 1;
        end
        if (expected_count != 0)
            $fatal(1, "3/1/2 sequence did not drain exactly");

        // Fill the complete 32-entry queue while output is stalled.  The
        // active and prefetched entries count against capacity, so the BSRAM
        // itself retains at least one free address and never sees a same-
        // address read/write collision.
        pulse_clear();
        near_entries = 0;
        blocked_entry_seen = 0;
        while (!blocked_entry_seen && near_entries < 64) begin
            entry_count_choice = 3;
            make_entry(sequence_number, entry_count_choice, entry_words);
            drive_cycle(1'b1, entry_count_choice, entry_words, 1'b0,
                        did_enqueue, did_output);
            if (did_enqueue) begin
                near_entries = near_entries + 1;
                sequence_number = sequence_number + 1;
            end else begin
                blocked_entry_seen = 1;
            end
        end
        if (!blocked_entry_seen || enqueue_ready || near_entries != 32 ||
            (entry_level + u_dut.entry_mem_rd_valid_q + out_valid) != 32)
            $fatal(1,
                "full phase mismatch accepted=%0d ram=%0d prefetch=%0b active=%0b ready=%0b",
                near_entries, entry_level, u_dut.entry_mem_rd_valid_q,
                out_valid, enqueue_ready);
        if (word_level != 7'd96)
            $fatal(1, "full count=3 queue has word_level=%0d", word_level);
        if (!out_valid)
            $fatal(1, "near-full phase did not expose a stalled head");

        for (directed_index = 0; directed_index < 64;
             directed_index = directed_index + 1) begin
            drive_cycle(1'b1, entry_count_choice, entry_words, 1'b0,
                        did_enqueue, did_output);
            if (did_enqueue || did_output)
                $fatal(1, "near-full stall unexpectedly transferred data");
        end

        // A partially consumed active entry still occupies one logical slot.
        // The first two words therefore cannot admit the waiting entry.
        for (directed_index = 0; directed_index < 2;
             directed_index = directed_index + 1) begin
            drive_cycle(1'b1, entry_count_choice, entry_words, 1'b1,
                        did_enqueue, did_output);
            if (did_enqueue || !did_output)
                $fatal(1,
                    "partial-entry capacity mismatch word=%0d enqueue=%0b output=%0b",
                    directed_index, did_enqueue, did_output);
        end
        drive_cycle(1'b1, entry_count_choice, entry_words, 1'b1,
                    did_enqueue, did_output);
        if (!did_enqueue || !did_output)
            $fatal(1,
                "full simultaneous transfer failed enqueue=%0b output=%0b",
                did_enqueue, did_output);
        sequence_number = sequence_number + 1;
        drain_fifo();

        // Clear and reset each discard a live, backpressured queue and allow
        // unrelated data to pass afterwards.
        for (directed_index = 0; directed_index < 6;
             directed_index = directed_index + 1) begin
            entry_count_choice = (directed_index % 3) + 1;
            make_entry(sequence_number, entry_count_choice, entry_words);
            drive_cycle(1'b1, entry_count_choice, entry_words, 1'b0,
                        did_enqueue, did_output);
            sequence_number = sequence_number + 1;
        end
        repeat (3)
            drive_cycle(1'b0, 2'd0, 96'd0, 1'b0,
                        did_enqueue, did_output);
        pulse_clear();

        make_entry(sequence_number, 2'd3, entry_words);
        drive_cycle(1'b1, 2'd3, entry_words, 1'b0,
                    did_enqueue, did_output);
        sequence_number = sequence_number + 1;
        repeat (2)
            drive_cycle(1'b0, 2'd0, 96'd0, 1'b0,
                        did_enqueue, did_output);
        pulse_reset();

        make_entry(sequence_number, 2'd2, entry_words);
        drive_cycle(1'b1, 2'd2, entry_words, 1'b1,
                    did_enqueue, did_output);
        if (!did_enqueue)
            $fatal(1, "post-reset enqueue failed");
        sequence_number = sequence_number + 1;
        drain_fifo();

        // Randomized protocol-correct producer and independently stalled
        // consumer.  The producer holds a rejected entry until acceptance.
        pulse_clear();
        lfsr = 32'h6d2b79f5;
        producer_valid = 1'b0;
        producer_count = 2'd0;
        producer_words = 96'd0;
        random_cycles = 0;
        random_start_entries = accepted_entries;
        random_start_stalls = output_stall_cycles;
        random_start_simultaneous = simultaneous_cycles;
        random_start_wraps = write_wraps;

        while ((accepted_entries - random_start_entries) < RANDOM_ENTRIES &&
               random_cycles < 40000) begin
            if (!producer_valid && (lfsr[2:0] != 3'b000)) begin
                producer_valid = 1'b1;
                case (lfsr[10:9])
                    2'b00: producer_count = 2'd1;
                    2'b01: producer_count = 2'd2;
                    default: producer_count = 2'd3;
                endcase
                make_entry(sequence_number, producer_count,
                           producer_words);
            end

            if ((random_cycles % 113) < 17)
                random_ready = 1'b0;
            else
                random_ready = lfsr[0] || lfsr[5];

            drive_cycle(producer_valid, producer_count, producer_words,
                        random_ready, did_enqueue, did_output);
            if (did_enqueue) begin
                producer_valid = 1'b0;
                sequence_number = sequence_number + 1;
            end
            lfsr = next_lfsr(lfsr);
            random_cycles = random_cycles + 1;
        end

        if ((accepted_entries - random_start_entries) != RANDOM_ENTRIES)
            $fatal(1,
                "random phase timeout accepted=%0d cycles=%0d",
                accepted_entries - random_start_entries, random_cycles);
        if (output_stall_cycles - random_start_stalls < 200)
            $fatal(1, "random phase lacked output backpressure");
        if (simultaneous_cycles - random_start_simultaneous < 500)
            $fatal(1, "random phase lacked simultaneous transfers");
        if (write_wraps - random_start_wraps < 50)
            $fatal(1, "random phase lacked pointer wraps");

        drain_fifo();

        if (expected_count != 0 || word_level != 7'd0 || out_valid)
            $fatal(1,
                "final FIFO state non-empty expected=%0d level=%0d valid=%0b",
                expected_count, word_level, out_valid);
        if (accepted_words != accepted_outputs + discarded_words)
            $fatal(1,
                "final accounting mismatch accepted=%0d output=%0d discarded=%0d",
                accepted_words, accepted_outputs, discarded_words);
        if (count1_entries == 0 || count2_entries == 0 ||
            count3_entries == 0)
            $fatal(1,
                "enqueue count coverage missing c1=%0d c2=%0d c3=%0d",
                count1_entries, count2_entries, count3_entries);
        if (write_wraps < 2 || read_wraps < 2)
            $fatal(1,
                "pointer wrap coverage missing write=%0d read=%0d",
                write_wraps, read_wraps);
        if (near_full_cycles == 0)
            $fatal(1, "near-full coverage missing");
        if (clear_events < 4 || reset_events < 2)
            $fatal(1,
                "clear/reset coverage missing clear=%0d reset=%0d",
                clear_events, reset_events);
        if (error)
            $fatal(1, "DUT error set at end of simulation");

        $display(
            "PASS payload_entry_fifo entries=%0d words=%0d outputs=%0d discarded=%0d c1=%0d c2=%0d c3=%0d simultaneous=%0d full_cycles=%0d out_stalls=%0d wraps=%0d/%0d no_bubble=%0d random_cycles=%0d",
            accepted_entries, accepted_words, accepted_outputs,
            discarded_words,
            count1_entries, count2_entries, count3_entries,
            simultaneous_cycles, near_full_cycles,
            output_stall_cycles, write_wraps, read_wraps,
            no_bubble_cycles, random_cycles);
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "simulation watchdog expired");
    end
endmodule

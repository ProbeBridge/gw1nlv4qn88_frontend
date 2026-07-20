`timescale 1ns / 1ps

// Cycle-budget characterization for the four-channel encoder profile.
// A source block arrives every 320 encoder clocks at 160 MS/s/ch and 50 MHz.
module tb_pb_c4_encoder_budget_20260720;
    localparam integer MODE_RAW = 0;
    localparam integer MODE_RLE63 = 1;
    localparam integer MODE_RLE1 = 2;
    localparam integer MODE_RLE63_FRONT = 3;
    localparam integer MODE_RLE63_BACK = 4;
    localparam integer MODE_RLE30 = 5;
    localparam integer MODE_RLE30_FRONT = 6;
    localparam integer MODE_RLE30_BACK = 7;

    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg input_block_done = 1'b0;
    reg block_commit = 1'b0;

    wire ring_rd_en;
    wire [9:0] ring_rd_addr;
    reg [35:0] ring_rd_data = 36'd0;
    reg ring_rd_valid = 1'b0;
    reg [35:0] ring_mem [0:1023];

    wire frame_valid;
    wire [31:0] frame_data;
    wire capacity_stop;
    wire encoder_error;
    wire [15:0] release_count;

    integer fast_cycle = 0;
    integer start_cycle = 0;
    integer ring_reads = 0;
    integer fifo_writes = 0;
    integer strict_budget = 0;
    integer i;
    reg [4:0] previous_state = 5'd0;

    always #13 cap_clk = ~cap_clk;
    always #10 fast_clk = ~fast_clk;

    function [7:0] pattern_byte;
        input integer mode;
        input integer byte_index;
        integer run_index;
        begin
            case (mode)
                MODE_RAW: pattern_byte = byte_index[0] ? 8'haa : 8'h55;
                MODE_RLE63: begin
                    run_index = (byte_index * 63) / 128;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE63_FRONT: begin
                    run_index = (byte_index < 63) ? byte_index : 62;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE63_BACK: begin
                    run_index = (byte_index < 65) ? 0 : byte_index - 65;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30: begin
                    run_index = (byte_index * 30) / 128;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30_FRONT: begin
                    run_index = (byte_index < 30) ? byte_index : 29;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                MODE_RLE30_BACK: begin
                    run_index = (byte_index < 98) ? 0 : byte_index - 98;
                    pattern_byte = 8'h20 + run_index[7:0];
                end
                default: pattern_byte = 8'h5a;
            endcase
        end
    endfunction

    function [5:0] pattern_meta;
        input integer mode;
        begin
            case (mode)
                MODE_RAW: pattern_meta = 6'h3f;
                MODE_RLE63,
                MODE_RLE63_FRONT,
                MODE_RLE63_BACK: pattern_meta = 6'd62;
                MODE_RLE30,
                MODE_RLE30_FRONT,
                MODE_RLE30_BACK: pattern_meta = 6'd29;
                default: pattern_meta = 6'd0;
            endcase
        end
    endfunction

    function [3:0] pattern_sideband;
        input integer mode;
        input integer word_index;
        reg [5:0] meta;
        integer final_delta;
        integer base;
        begin
            meta = pattern_meta(mode);
            final_delta =
                (pattern_byte(mode, 123) != pattern_byte(mode, 124)) +
                (pattern_byte(mode, 124) != pattern_byte(mode, 125)) +
                (pattern_byte(mode, 125) != pattern_byte(mode, 126)) +
                (pattern_byte(mode, 126) != pattern_byte(mode, 127));
            base = meta - final_delta;
            if (word_index == 30)
                pattern_sideband = (meta == 6'h3f) ? 4'd0 : base[3:0];
            else if (word_index == 31)
                pattern_sideband = (meta == 6'h3f) ?
                    4'b0100 : {2'b00, meta[5:4]};
            else
                pattern_sideband = 4'd0;
        end
    endfunction

    task fill_ring;
        input integer mode;
        integer ch;
        integer word_index;
        begin
            for (i = 0; i < 1024; i = i + 1)
                ring_mem[i] = 36'd0;
            for (ch = 0; ch < 4; ch = ch + 1) begin
                for (word_index = 0; word_index < 32;
                     word_index = word_index + 1) begin
                    ring_mem[ch * 32 + word_index] = {
                        pattern_sideband(mode, word_index),
                        pattern_byte(mode, word_index * 4 + 3),
                        pattern_byte(mode, word_index * 4 + 2),
                        pattern_byte(mode, word_index * 4 + 1),
                        pattern_byte(mode, word_index * 4)
                    };
                end
            end
        end
    endtask

    task reset_dut;
        begin
            capture_enable = 1'b0;
            input_block_done = 1'b0;
            block_commit = 1'b0;
            reset = 1'b1;
            repeat (6) @(posedge fast_clk);
            reset = 1'b0;
            repeat (5) @(posedge fast_clk);
            ring_reads = 0;
            fifo_writes = 0;
            start_cycle = 0;
            previous_state = 5'd0;
        end
    endtask

    task publish_slot;
        begin
            @(negedge cap_clk);
            capture_enable = 1'b1;
            input_block_done = 1'b1;
            @(negedge cap_clk);
            input_block_done = 1'b0;
            block_commit = 1'b1;
            @(negedge cap_clk);
            block_commit = 1'b0;
        end
    endtask

    task run_case;
        input integer mode;
        input [8*12-1:0] name;
        input integer expected_fifo_writes;
        integer timeout;
        integer elapsed;
        begin : wait_for_release
            reset_dut();
            fill_ring(mode);
            publish_slot();
            for (timeout = 0; timeout < 2000; timeout = timeout + 1) begin
                @(posedge fast_clk);
                if (release_count == 16'd1) begin
                    elapsed = fast_cycle - start_cycle;
                    if (encoder_error || capacity_stop)
                        $fatal(1, "FAIL %0s error=%0b stop=%0b",
                               name, encoder_error, capacity_stop);
                    if (ring_reads != 136)
                        $fatal(1, "FAIL %0s ring_reads=%0d expected=136",
                               name, ring_reads);
                    if (fifo_writes != expected_fifo_writes)
                        $fatal(1, "FAIL %0s fifo_writes=%0d expected=%0d",
                               name, fifo_writes, expected_fifo_writes);
                    if (elapsed > 320)
                        $fatal(1, "FAIL %0s cycles=%0d exceeds source interval=320",
                               name, elapsed);
                    if (strict_budget && elapsed > 224)
                        $fatal(1, "FAIL %0s cycles=%0d exceeds 30%% service budget=224",
                               name, elapsed);
                    $display("BUDGET mode=%0s cycles=%0d ring_reads=%0d fifo_writes=%0d idle=%0d",
                             name, elapsed, ring_reads, fifo_writes,
                             320 - elapsed);
                    disable wait_for_release;
                end
            end
            $fatal(1, "FAIL %0s timeout state=%0d", name, u_dut.state);
        end
    endtask

    always @(posedge fast_clk) begin
        fast_cycle = fast_cycle + 1;
        ring_rd_valid <= ring_rd_en;
        if (ring_rd_en)
            ring_rd_data <= ring_mem[ring_rd_addr];

        if (!reset) begin
            if (ring_rd_en)
                ring_reads = ring_reads + 1;
            if (frame_valid)
                fifo_writes = fifo_writes + 1;
            if (u_dut.state == 5'd1 && previous_state == 5'd0)
                start_cycle = fast_cycle - 1;
            previous_state = u_dut.state;
        end
    end

    pb_stats_replay_encoder_c4_20260720 u_dut (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .cap_reset(reset),
        .fast_reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(1'b0),
        .pretrigger_keep_fast(2'd0),
        .input_block_done(input_block_done),
        .block_commit(block_commit),
        .slot_available_cap(),
        .next_block_permit_cap(),
        .producer_capacity_stop(),
        .producer_gray_cap(),
        .producer_level_cap(),
        .channel_enable_fast(4'hf),
        .source_synthetic_fast(1'b0),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(12'd4095),
        .frame_ready(1'b1),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .capacity_stop(capacity_stop),
        .error(encoder_error),
        .consumer_gray_fast(),
        .consumer_level_fast(),
        .frame_word_count(),
        .frame_count(),
        .release_count(release_count),
        .raw_channel_count(),
        .rle_channel_count()
    );

    initial begin
        strict_budget = $test$plusargs("STRICT_BUDGET");
        run_case(MODE_RAW, "all_raw", 131);
        run_case(MODE_RLE30, "all_rle30", 63);
        run_case(MODE_RLE30_BACK, "rle30_back", 63);
        run_case(MODE_RLE30_FRONT, "rle30_front", 63);
        run_case(MODE_RLE63, "all_rle63", 131);
        run_case(MODE_RLE63_BACK, "rle63_back", 131);
        run_case(MODE_RLE63_FRONT, "rle63_front", 131);
        run_case(MODE_RLE1, "all_rle1", 7);
        $display("PASS tb_pb_c4_encoder_budget_20260720");
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "FAIL C4 encoder budget timeout");
    end
endmodule

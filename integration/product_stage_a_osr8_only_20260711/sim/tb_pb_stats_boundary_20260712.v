`timescale 1ns / 1ps

module tb_pb_stats_boundary_20260712;
    reg cap_clk = 1'b0;
    reg fast_clk = 1'b0;
    reg reset = 1'b1;
    reg capture_enable = 1'b0;
    reg [7:0] byte_ch0 = 8'h00;
    reg [7:0] previous_byte_ch0 = 8'h00;

    wire ring_input_done;
    wire ring_commit;
    wire [1:0] ring_slot;
    wire ring_capacity_stop;
    wire ring_error;
    wire [143:0] ring_rd_data;
    wire [3:0] ring_rd_valid;
    wire [127:0] channel_major = {120'd0, byte_ch0};
    wire [15:0] byte_changed = {
        15'd0, (byte_ch0 != previous_byte_ch0)};

    wire slot_available;
    wire next_block_permit;
    wire producer_capacity_stop;
    wire [2:0] producer_gray;
    wire [2:0] producer_level;
    wire [3:0] ring_rd_en;
    wire [8:0] ring_rd_addr;
    wire frame_valid;
    wire [31:0] frame_data;
    wire encoder_capacity_stop;
    wire encoder_error;
    wire [2:0] consumer_gray;
    wire [2:0] consumer_level;
    wire [31:0] frame_word_count;
    wire [15:0] frame_count;
    wire [15:0] release_count;
    wire [15:0] raw_channel_count;
    wire [15:0] rle_channel_count;

    reg [31:0] output_words [0:63];
    integer output_count = 0;
    integer case_kind = 0;

    always #4 cap_clk = ~cap_clk;
    always #6 fast_clk = ~fast_clk;

    pb_cm_ring_stats_16ch_shared_20260712 u_ring (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable(capture_enable),
        .slot_available(slot_available),
        .next_block_permit(next_block_permit),
        .channel_enable(16'h0001),
        .channel_any_enabled(1'b1),
        .source_valid(1'b1),
        .channel_major(channel_major),
        .byte_changed(byte_changed),
        .input_block_done(ring_input_done),
        .block_commit(ring_commit),
        .capture_slot(ring_slot),
        .capacity_stop(ring_capacity_stop),
        .error(ring_error),
        .fast_rd_en(ring_rd_en),
        .fast_rd_addr(ring_rd_addr),
        .fast_rd_data(ring_rd_data),
        .fast_rd_valid(ring_rd_valid)
    );

    pb_stats_replay_encoder_word_pipeline_20260712 u_encoder (
        .cap_clk(cap_clk),
        .fast_clk(fast_clk),
        .reset(reset),
        .cap_clear(1'b0),
        .fast_clear(1'b0),
        .capture_enable_cap(capture_enable),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(1'b0),
        .pretrigger_keep_fast(2'd0),
        .active_group_mask_cap(4'b0001),
        .group_input_block_done({3'b000, ring_input_done}),
        .group_block_commit({3'b000, ring_commit}),
        .slot_available_cap(slot_available),
        .next_block_permit_cap(next_block_permit),
        .producer_capacity_stop(producer_capacity_stop),
        .producer_gray_cap(producer_gray),
        .producer_level_cap(producer_level),
        .channel_enable_fast(16'h0001),
        .source_synthetic_fast(1'b0),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(12'd2048),
        .frame_ready(1'b1),
        .frame_valid(frame_valid),
        .frame_data(frame_data),
        .capacity_stop(encoder_capacity_stop),
        .error(encoder_error),
        .consumer_gray_fast(consumer_gray),
        .consumer_level_fast(consumer_level),
        .frame_word_count(frame_word_count),
        .frame_count(frame_count),
        .release_count(release_count),
        .raw_channel_count(raw_channel_count),
        .rle_channel_count(rle_channel_count)
    );

    always @(posedge fast_clk) begin
        if (!reset && frame_valid) begin
            if (output_count >= 64) begin
                $fatal(1, "FAIL boundary output array overflow");
            end
            output_words[output_count] = frame_data;
            output_count = output_count + 1;
        end
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset)
            previous_byte_ch0 <= 8'h00;
        else
            previous_byte_ch0 <= byte_ch0;
    end

    function [7:0] boundary_byte;
        input integer kind;
        input integer byte_index;
        integer run_index;
        begin
            // Spread exactly kind runs over 128 bytes.  The 63/64 cases
            // both place a transition in word31, exercising reconstruction
            // from the word30 base count plus the final four-byte delta.
            run_index = (byte_index * kind) / 128;
            boundary_byte = 8'h40 + run_index[7:0];
        end
    endfunction

    task apply_reset;
        begin
            capture_enable = 1'b0;
            byte_ch0 = 8'h00;
            reset = 1'b1;
            repeat (6) @(posedge fast_clk);
            output_count = 0;
            reset = 1'b0;
            repeat (4) @(posedge fast_clk);
        end
    endtask

    task capture_one_block;
        input integer kind;
        integer i;
        begin
            case_kind = kind;
            @(negedge cap_clk);
            capture_enable = 1'b1;
            byte_ch0 = boundary_byte(kind, 0);
            for (i = 1; i < 128; i = i + 1) begin
                @(negedge cap_clk);
                byte_ch0 = boundary_byte(kind, i);
            end
            @(negedge cap_clk);
            capture_enable = 1'b0;
            byte_ch0 = 8'h00;
        end
    endtask

    task wait_for_words;
        input integer expected_count;
        integer i;
        begin : wait_words_block
            for (i = 0; i < 5000; i = i + 1) begin
                @(posedge fast_clk);
                if (output_count >= expected_count) begin
                    disable wait_words_block;
                end
            end
            $fatal(1, "FAIL boundary timeout kind=%0d words=%0d expected=%0d state=%0d producer=%0d consumer=%0d",
                   case_kind, output_count, expected_count,
                   u_encoder.state, producer_level, consumer_level);
        end
    endtask

    task validate_rle;
        input integer kind;
        integer t;
        integer r;
        integer decoded_index;
        integer run_length;
        integer expected_payload;
        integer expected_words;
        reg [15:0] token;
        reg [7:0] actual;
        begin
            expected_payload = kind * 2;
            expected_words = 3 + ((expected_payload + 3) / 4);
            if (output_count != expected_words ||
                output_words[0][31:24] != 8'hf7 ||
                output_words[0][19:16] != 4'h1 ||
                output_words[1][31:24] != 8'he3 ||
                output_words[1][23:20] != 4'h1 ||
                output_words[1][17:10] != expected_words[7:0] ||
                output_words[1][9:0] != expected_payload[9:0] ||
                output_words[2] != expected_payload) begin
                $fatal(1, "FAIL %0d-run RLE header count=%0d expected=%0d w0=%08x w1=%08x w2=%08x",
                       kind, output_count, expected_words, output_words[0],
                       output_words[1], output_words[2]);
            end

            decoded_index = 0;
            for (t = 0; t < kind; t = t + 1) begin
                if ((t & 1) == 0)
                    token = output_words[3 + (t / 2)][15:0];
                else
                    token = output_words[3 + (t / 2)][31:16];
                actual = token[15:8];
                run_length = token[7:0] + 1;
                for (r = 0; r < run_length; r = r + 1) begin
                    if (decoded_index >= 128 ||
                        actual != boundary_byte(kind, decoded_index)) begin
                        $fatal(1, "FAIL %0d-run token=%0d decoded=%0d actual=%02x expected=%02x",
                               kind, t, decoded_index, actual,
                               boundary_byte(kind, decoded_index));
                    end
                    decoded_index = decoded_index + 1;
                end
            end
            if (decoded_index != 128 ||
                ((kind & 1) &&
                 output_words[expected_words - 1][31:16] != 16'd0)) begin
                $fatal(1, "FAIL %0d-run decoded=%0d pad=%04x",
                       kind, decoded_index,
                       output_words[expected_words - 1][31:16]);
            end
            if (ring_error || encoder_error || ring_capacity_stop ||
                encoder_capacity_stop || raw_channel_count != 0 ||
                rle_channel_count != 1) begin
                $fatal(1, "FAIL %0d-run RLE status ring_err=%0b enc_err=%0b raw=%0d rle=%0d",
                       kind, ring_error, encoder_error,
                       raw_channel_count, rle_channel_count);
            end
            $display("PASS boundary exactly %0d runs -> RLE size=%0d",
                     kind, expected_payload);
        end
    endtask

    task validate_raw;
        input integer kind;
        integer w;
        integer b;
        reg [7:0] actual;
        begin
            if (output_count != 35 ||
                output_words[0][31:24] != 8'hf7 ||
                output_words[0][19:16] != 4'h1 ||
                output_words[1][31:24] != 8'he3 ||
                output_words[1][23:20] != 4'h0 ||
                output_words[1][17:10] != 8'd35 ||
                output_words[1][9:0] != 10'd128 ||
                output_words[2] != 32'h00000080) begin
                $fatal(1, "FAIL %0d-run RAW header count=%0d w0=%08x w1=%08x w2=%08x",
                       kind, output_count, output_words[0],
                       output_words[1], output_words[2]);
            end
            for (w = 0; w < 32; w = w + 1) begin
                for (b = 0; b < 4; b = b + 1) begin
                    case (b)
                        0: actual = output_words[3 + w][7:0];
                        1: actual = output_words[3 + w][15:8];
                        2: actual = output_words[3 + w][23:16];
                        default: actual = output_words[3 + w][31:24];
                    endcase
                    if (actual != boundary_byte(kind, w * 4 + b)) begin
                        $fatal(1, "FAIL %0d-run RAW byte=%0d actual=%02x expected=%02x",
                               kind, w * 4 + b, actual,
                               boundary_byte(kind, w * 4 + b));
                    end
                end
            end
            if (ring_error || encoder_error || ring_capacity_stop ||
                encoder_capacity_stop || raw_channel_count != 1 ||
                rle_channel_count != 0) begin
                $fatal(1, "FAIL %0d-run RAW status ring_err=%0b enc_err=%0b raw=%0d rle=%0d",
                       kind, ring_error, encoder_error,
                       raw_channel_count, rle_channel_count);
            end
            $display("PASS boundary exactly %0d runs -> RAW size=128", kind);
        end
    endtask

    initial begin
        #1000000;
        $fatal(1, "FAIL boundary simulation timeout");
    end

    initial begin
        apply_reset();
        capture_one_block(30);
        wait_for_words(18);
        repeat (10) @(posedge fast_clk);
        validate_rle(30);

        apply_reset();
        capture_one_block(33);
        wait_for_words(20);
        repeat (10) @(posedge fast_clk);
        validate_rle(33);

        apply_reset();
        capture_one_block(63);
        wait_for_words(35);
        repeat (10) @(posedge fast_clk);
        validate_rle(63);

        apply_reset();
        capture_one_block(64);
        wait_for_words(35);
        repeat (10) @(posedge fast_clk);
        validate_raw(64);

        $display("PASS tb_pb_stats_boundary_20260712");
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_stage_a_ides_stats_frame_8ch_top_20260712;
    localparam [31:0] REG_VERSION       = 32'h00000000;
    localparam [31:0] REG_BUILD_ID      = 32'h00000001;
    localparam [31:0] REG_STATUS0       = 32'h00000003;
    localparam [31:0] REG_CAPTURE_CTRL0 = 32'h00000004;
    localparam [31:0] REG_CH_EN0        = 32'h00000005;
    localparam [31:0] REG_CH_EN1        = 32'h00000006;
    localparam [31:0] REG_INPUT_CTRL    = 32'h00000007;
    localparam [31:0] REG_TRIGGER_CTRL  = 32'h00000018;
    localparam [31:0] REG_TRIGGER_MASK0 = 32'h00000019;
    localparam [31:0] REG_TRIGGER_MASK1 = 32'h0000001a;
    localparam [31:0] REG_TRIGGER_VAL0  = 32'h0000001b;
    localparam [31:0] REG_TRIGGER_VAL1  = 32'h0000001c;
    localparam [31:0] REG_TRIGGER_STATUS = 32'h0000001d;
    localparam [31:0] REG_TRIGGER_BLOCK0 = 32'h0000001e;
    localparam [31:0] REG_TRIGGER_OFFSET0 = 32'h00000020;
    localparam [31:0] REG_INVALID_CFG   = 32'h00000023;
    localparam [31:0] REG_FRAME_CTRL    = 32'h00000034;
    localparam [31:0] REG_FRAME_STATUS  = 32'h00000035;
    localparam [31:0] REG_FRAME_LEVEL_L = 32'h00000036;
    localparam [31:0] REG_FRAME_WORD_B0 = 32'h00000038;

    reg osc_50m = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    reg [7:0] la_din_p = 8'h5a;
    reg [7:0] la_ref_n = ~8'h5a;

    wire spi_miso;
    wire irq;
    wire dbg_pin23;
    wire dbg_pin24;
    wire dbg_pin29;
    wire dbg_pin30;
    wire bank2_vccio33_anchor;

    reg [7:0] rd;
    reg [7:0] status0;
    reg [7:0] frame_status;
    reg [15:0] level_before;
    reg [15:0] level_after;
    reg [31:0] frame_mem [0:255];
    integer current_frame_words;
    integer trigger_frame_index;
    integer tests_passed = 0;

    integer throughput_arm = 0;
    integer throughput_done = 0;
    integer throughput_cycle = 0;
    integer throughput_first_cycle = 0;
    integer throughput_accepts = 0;
    integer throughput_span_cycles = 0;
    integer raw_first_cycle = 0;
    integer raw_span_cycles = 0;
    real gross_mbps;
    real encoded_payload_mbps;
    real source_equivalent_mbps;
    real raw_burst_mbps;

    always #10 osc_50m = ~osc_50m;

    pb_stage_a_ides_stats_frame_8ch_top_20260712 #(
        .FAST_RESET_HOLD_CYCLES(2),
        .FAST_LOCK_STABLE_CYCLES(4),
        .SAMPLE_RESET_HOLD_CYCLES(2),
        .SAMPLE_LOCK_STABLE_CYCLES(4)
    ) dut (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .bank2_vccio33_anchor(bank2_vccio33_anchor)
    );

    // Measure the first synthetic mixed frame from its accepted FIFO writes.
    // Report rates at the physical 80 MHz encoder clock, independent of the
    // accelerated SIM clock model used by the rPLL wrapper.
    always @(posedge dut.fast_clk) begin
        if (throughput_arm != 0) begin
            throughput_cycle = throughput_cycle + 1;
            if (dut.frame_fifo_write_accept) begin
                if (throughput_accepts == 0) begin
                    throughput_first_cycle = throughput_cycle;
                end
                throughput_accepts = throughput_accepts + 1;
                // W0..W2 and the three one-word RLE channels precede the
                // 32-word RAW channel in this deterministic mixed frame.
                if (throughput_accepts == 7) begin
                    raw_first_cycle = throughput_cycle;
                end
                if (throughput_accepts == 38) begin
                    throughput_span_cycles = throughput_cycle -
                                             throughput_first_cycle + 1;
                    raw_span_cycles = throughput_cycle - raw_first_cycle + 1;
                    throughput_done = 1;
                    throughput_arm = 0;
                end
            end
        end
    end

    task spi_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer i;
        begin
            rx = 8'h00;
            for (i = 7; i >= 0; i = i - 1) begin
                spi_mosi = tx[i];
                #10;
                spi_sck = 1'b1;
                #5;
                rx = {rx[6:0], spi_miso};
                #10;
                spi_sck = 1'b0;
                #10;
            end
        end
    endtask

    task spi_burst_words;
        input integer start_word;
        input integer word_count;
        reg [7:0] tmp;
        integer byte_number;
        integer target_word;
        begin
            if ((word_count < 1) || (word_count > 16)) begin
                $fatal(1, "FAIL invalid burst word count=%0d", word_count);
            end
            spi_cs_n = 1'b0;
            #50;
            spi_byte(8'h0b, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(word_count * 4, tmp);
            for (byte_number = 0; byte_number < word_count * 4;
                 byte_number = byte_number + 1) begin
                spi_byte(8'h00, tmp);
                target_word = start_word + (byte_number / 4);
                case (byte_number & 3)
                    0: frame_mem[target_word][7:0] = tmp;
                    1: frame_mem[target_word][15:8] = tmp;
                    2: frame_mem[target_word][23:16] = tmp;
                    default: frame_mem[target_word][31:24] = tmp;
                endcase
            end
            #50;
            spi_cs_n = 1'b1;
            #100;
        end
    endtask

    task spi_abort_burst_header;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #50;
            spi_byte(8'h0b, tmp);
            spi_byte(8'h00, tmp);
            #25;
            spi_cs_n = 1'b1;
            #200;
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #50;
            spi_byte(8'h03, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(8'h00, value);
            #50;
            spi_cs_n = 1'b1;
            #100;
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #50;
            spi_byte(8'h02, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(value, tmp);
            #50;
            spi_cs_n = 1'b1;
            #100;
        end
    endtask

    task expect_spi;
        input [31:0] addr;
        input [7:0] expected;
        begin
            spi_read8(addr, rd);
            if (rd !== expected) begin
                $fatal(1, "FAIL SPI addr=%08x expected=%02x got=%02x",
                       addr, expected, rd);
            end
        end
    endtask

    task read_level;
        output [15:0] value;
        reg [7:0] lo;
        reg [7:0] hi;
        begin
            spi_read8(REG_FRAME_LEVEL_L, lo);
            spi_read8(REG_FRAME_LEVEL_L + 32'd1, hi);
            value = {hi, lo};
        end
    endtask

    task wait_ready;
        integer i;
        begin : wait_ready_block
            rd = 8'h00;
            for (i = 0; i < 80; i = i + 1) begin
                spi_read8(REG_STATUS0, rd);
                if ((rd & 8'h05) == 8'h01) begin
                    disable wait_ready_block;
                end
            end
            $fatal(1, "FAIL sample clock did not become ready status=%02x", rd);
        end
    endtask

    task wait_level_at_least;
        input integer minimum;
        integer i;
        reg [15:0] observed;
        begin : wait_level_block
            observed = 16'd0;
            for (i = 0; i < 100; i = i + 1) begin
                read_level(observed);
                if (observed >= minimum) begin
                    disable wait_level_block;
                end
            end
            $fatal(1, "FAIL FIFO level did not reach %0d, last=%0d",
                   minimum, observed);
        end
    endtask

    task wait_capture_inactive;
        integer i;
        begin : wait_inactive_block
            status0 = 8'h02;
            for (i = 0; i < 100; i = i + 1) begin
                spi_read8(REG_STATUS0, status0);
                if ((status0 & 8'h02) == 8'h00) begin
                    disable wait_inactive_block;
                end
            end
            $fatal(1, "FAIL capture did not stop status=%02x", status0);
        end
    endtask

    task clear_frame_path;
        begin
            spi_write8(REG_FRAME_CTRL, 8'h02);
            #1000;
            read_level(level_after);
            spi_read8(REG_FRAME_STATUS, frame_status);
            if (level_after != 16'd0 || (frame_status & 8'h01) == 8'h00 ||
                (frame_status & 8'h64) != 8'h00) begin
                $fatal(1, "FAIL frame clear level=%0d status=%02x",
                       level_after, frame_status);
            end
        end
    endtask

    task pop_frame_word;
        output [31:0] value;
        reg [7:0] b0;
        reg [7:0] b1;
        reg [7:0] b2;
        reg [7:0] b3;
        begin
            spi_write8(REG_FRAME_CTRL, 8'h01);
            // A complete SPI transaction is much longer than the two
            // fast-clock cycles needed by FIFO read and overlay latching.
            spi_read8(REG_FRAME_WORD_B0 + 32'd0, b0);
            spi_read8(REG_FRAME_WORD_B0 + 32'd1, b1);
            spi_read8(REG_FRAME_WORD_B0 + 32'd2, b2);
            spi_read8(REG_FRAME_WORD_B0 + 32'd3, b3);
            value = {b3, b2, b1, b0};
        end
    endtask

    task read_frame_exact;
        integer i;
        begin
            pop_frame_word(frame_mem[0]);
            pop_frame_word(frame_mem[1]);
            if (frame_mem[0][31:24] !== 8'hf7 ||
                frame_mem[1][31:24] !== 8'he3) begin
                $fatal(1, "FAIL bad frame prefix w0=%08x w1=%08x",
                       frame_mem[0], frame_mem[1]);
            end
            current_frame_words = frame_mem[1][17:10];
            if (current_frame_words < 3 || current_frame_words > 255) begin
                $fatal(1, "FAIL invalid declared frame length=%0d",
                       current_frame_words);
            end
            for (i = 2; i < current_frame_words; i = i + 1) begin
                pop_frame_word(frame_mem[i]);
            end
        end
    endtask

    task read_frame_exact_burst;
        integer words_read;
        integer chunk_words;
        begin
            spi_burst_words(0, 2);
            if (frame_mem[0][31:24] !== 8'hf7 ||
                frame_mem[1][31:24] !== 8'he3) begin
                $fatal(1, "FAIL bad burst frame prefix w0=%08x w1=%08x",
                       frame_mem[0], frame_mem[1]);
            end
            current_frame_words = frame_mem[1][17:10];
            if (current_frame_words < 3 || current_frame_words > 255) begin
                $fatal(1, "FAIL invalid burst frame length=%0d",
                       current_frame_words);
            end
            words_read = 2;
            while (words_read < current_frame_words) begin
                chunk_words = current_frame_words - words_read;
                if (chunk_words > 16) begin
                    chunk_words = 16;
                end
                spi_burst_words(words_read, chunk_words);
                words_read = words_read + chunk_words;
            end
        end
    endtask

    function [7:0] synthetic_oracle_byte;
        input integer global_channel;
        input integer byte_index;
        input [15:0] block_id;
        integer k;
        integer sample_value;
        begin
            synthetic_oracle_byte = 8'h00;
            for (k = 0; k < 8; k = k + 1) begin
                sample_value = ((block_id * 1024) + (byte_index * 8) + k) &
                               16'hffff;
                synthetic_oracle_byte[k] =
                    (sample_value >> global_channel) & 1;
            end
        end
    endfunction

    function [7:0] expected_byte;
        input integer oracle_kind;
        input integer global_channel;
        input integer byte_index;
        input [15:0] block_id;
        begin
            if (oracle_kind == 0) begin
                expected_byte = synthetic_oracle_byte(
                    global_channel, byte_index, block_id);
            end else begin
                expected_byte = la_din_p[global_channel] ? 8'hff : 8'h00;
            end
        end
    endfunction

    function [7:0] channel_size;
        input [31:0] size_word;
        input integer channel_index;
        begin
            case (channel_index)
                0: channel_size = size_word[7:0];
                1: channel_size = size_word[15:8];
                2: channel_size = size_word[23:16];
                default: channel_size = size_word[31:24];
            endcase
        end
    endfunction

    task validate_current_frame;
        input integer expected_source;
        input integer expected_group;
        input [3:0] expected_mask;
        input [3:0] expected_rle_mask;
        input integer oracle_kind;
        input [15:0] expected_block_id;
        integer ch;
        integer w;
        integer b;
        integer t;
        integer r;
        integer index;
        integer byte_count;
        integer token_count;
        integer run_length;
        integer payload_sum;
        integer global_channel;
        reg [7:0] size_bytes;
        reg [7:0] actual;
        reg [7:0] expected;
        reg [15:0] token;
        reg [15:0] block_id;
        reg [3:0] rle_mask;
        begin
            block_id = frame_mem[0][15:0];
            rle_mask = frame_mem[1][23:20];

            if (frame_mem[0][23] !== 1'b0 ||
                frame_mem[0][22] !== expected_source[0] ||
                frame_mem[0][21:20] !== expected_group[1:0] ||
                frame_mem[0][19:16] !== expected_mask ||
                block_id !== expected_block_id) begin
                $fatal(1, "FAIL W0=%08x source=%0d group=%0d mask=%x block=%0d",
                       frame_mem[0], expected_source, expected_group,
                       expected_mask, block_id);
            end
            if (rle_mask !== expected_rle_mask ||
                frame_mem[1][19:18] !== expected_block_id[1:0] ||
                current_frame_words !== frame_mem[1][17:10]) begin
                $fatal(1, "FAIL W1=%08x rle=%x expected=%x slot=%0d words=%0d",
                       frame_mem[1], rle_mask, expected_rle_mask,
                       expected_block_id[1:0], current_frame_words);
            end

            payload_sum = channel_size(frame_mem[2], 0) +
                          channel_size(frame_mem[2], 1) +
                          channel_size(frame_mem[2], 2) +
                          channel_size(frame_mem[2], 3);
            if (payload_sum != frame_mem[1][9:0]) begin
                $fatal(1, "FAIL payload sum=%0d declared=%0d sizes=%08x",
                       payload_sum, frame_mem[1][9:0], frame_mem[2]);
            end

            index = 3;
            for (ch = 0; ch < 4; ch = ch + 1) begin
                size_bytes = channel_size(frame_mem[2], ch);
                global_channel = expected_group * 4 + ch;
                if (!expected_mask[ch]) begin
                    if (size_bytes != 0 || rle_mask[ch]) begin
                        $fatal(1, "FAIL disabled ch%0d size=%0d rle=%0b",
                               ch, size_bytes, rle_mask[ch]);
                    end
                end else if (rle_mask[ch]) begin
                    if (size_bytes == 0 || size_bytes[0] || size_bytes > 30) begin
                        $fatal(1, "FAIL bad RLE size ch%0d size=%0d", ch,
                               size_bytes);
                    end
                    token_count = size_bytes / 2;
                    byte_count = 0;
                    for (t = 0; t < token_count; t = t + 1) begin
                        if ((t & 1) == 0) begin
                            token = frame_mem[index + (t / 2)][15:0];
                        end else begin
                            token = frame_mem[index + (t / 2)][31:16];
                        end
                        actual = token[15:8];
                        run_length = token[7:0] + 1;
                        for (r = 0; r < run_length; r = r + 1) begin
                            if (byte_count >= 128) begin
                                $fatal(1, "FAIL RLE overflow ch%0d token=%0d",
                                       ch, t);
                            end
                            expected = expected_byte(oracle_kind,
                                global_channel, byte_count, block_id);
                            if (actual !== expected) begin
                                $fatal(1, "FAIL RLE oracle ch%0d byte=%0d actual=%02x expected=%02x token=%04x",
                                       global_channel, byte_count, actual,
                                       expected, token);
                            end
                            byte_count = byte_count + 1;
                        end
                    end
                    if (byte_count != 128) begin
                        $fatal(1, "FAIL RLE length ch%0d decoded=%0d",
                               global_channel, byte_count);
                    end
                    if ((token_count & 1) != 0 &&
                        frame_mem[index + (token_count / 2)][31:16] != 16'd0) begin
                        $fatal(1, "FAIL nonzero RLE padding ch%0d word=%08x",
                               global_channel,
                               frame_mem[index + (token_count / 2)]);
                    end
                    index = index + ((size_bytes + 3) / 4);
                end else begin
                    if (size_bytes != 128) begin
                        $fatal(1, "FAIL RAW size ch%0d size=%0d", ch,
                               size_bytes);
                    end
                    for (w = 0; w < 32; w = w + 1) begin
                        for (b = 0; b < 4; b = b + 1) begin
                            case (b)
                                0: actual = frame_mem[index + w][7:0];
                                1: actual = frame_mem[index + w][15:8];
                                2: actual = frame_mem[index + w][23:16];
                                default: actual = frame_mem[index + w][31:24];
                            endcase
                            expected = expected_byte(oracle_kind,
                                global_channel, w * 4 + b, block_id);
                            if (actual !== expected) begin
                                $fatal(1, "FAIL RAW oracle ch%0d byte=%0d actual=%02x expected=%02x",
                                       global_channel, w * 4 + b, actual,
                                       expected);
                            end
                        end
                    end
                    index = index + 32;
                end
            end

            if (index != current_frame_words) begin
                $fatal(1, "FAIL parser consumed=%0d declared=%0d",
                       index, current_frame_words);
            end
            tests_passed = tests_passed + 1;
            $display("PASS frame source=%0d group=%0d mask=%x rle=%x words=%0d payload=%0d",
                     expected_source, expected_group, expected_mask,
                     expected_rle_mask, current_frame_words,
                     frame_mem[1][9:0]);
        end
    endtask

    initial begin
        // Independent timeout catches clock/reset or SPI handshakes that stall.
        #5000000;
        $fatal(1, "FAIL simulation timeout");
    end

    initial begin
        #3000;
        expect_spi(REG_VERSION, 8'ha8);
        expect_spi(REG_BUILD_ID, 8'h40);
        expect_spi(REG_INPUT_CTRL, 8'h01);
        wait_ready();

        // Synthetic counter16: ch0..2 each compress to one run while ch3
        // alternates every byte and must be RAW. Also prove guarded source
        // writes cannot change the mux during active capture.
        clear_frame_path();
        spi_write8(REG_INVALID_CFG, 8'hff);
        spi_write8(REG_CH_EN0, 8'h0f);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_INPUT_CTRL, 8'h01);
        throughput_cycle = 0;
        throughput_accepts = 0;
        throughput_done = 0;
        throughput_arm = 1;
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        expect_spi(REG_CAPTURE_CTRL0, 8'h01);
        spi_write8(REG_INPUT_CTRL, 8'h00);
        expect_spi(REG_INPUT_CTRL, 8'h01);
        spi_read8(REG_INVALID_CFG, rd);
        if ((rd & 8'h20) == 8'h00) begin
            $fatal(1, "FAIL active INPUT_CTRL write was not reported guarded");
        end
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        #10000;
        wait_level_at_least(38);
        read_level(level_before);
        read_frame_exact_burst();
        validate_current_frame(1, 0, 4'hf, 4'h7, 0, 16'd0);
        read_level(level_after);
        if ((level_before - level_after) != current_frame_words) begin
            $fatal(1, "FAIL non-atomic read before=%0d after=%0d declared=%0d",
                   level_before, level_after, current_frame_words);
        end
        if (throughput_done == 0 || throughput_span_cycles <= 0) begin
            $fatal(1, "FAIL no complete accepted-frame throughput interval");
        end
        gross_mbps = (38.0 * 32.0 * 75.0) / throughput_span_cycles;
        encoded_payload_mbps = (134.0 * 8.0 * 75.0) /
                               throughput_span_cycles;
        source_equivalent_mbps = (512.0 * 8.0 * 75.0) /
                                 throughput_span_cycles;
        raw_burst_mbps = (32.0 * 32.0 * 75.0) / raw_span_cycles;
        if (throughput_span_cycles > 163 || raw_span_cycles != 32) begin
            $fatal(1, "FAIL encoder bandwidth frame_span=%0d raw_span=%0d limits=163/32",
                   throughput_span_cycles, raw_span_cycles);
        end
        $display("BANDWIDTH accepted=38 span_cycles=%0d duty=%0.4f physical_port=2400.00Mbps frame_gross=%0.2fMbps encoded_payload=%0.2fMbps source_equivalent=%0.2fMbps raw_words=32 raw_span_cycles=%0d raw_gross_valid=%0.2fMbps",
                 throughput_span_cycles, 38.0 / throughput_span_cycles,
                 gross_mbps, encoded_payload_mbps,
                 source_equivalent_mbps, raw_span_cycles, raw_burst_mbps);

        // Stopped-only selection of the real IDES path. Static complementary
        // TLVDS levels produce exact 00/ff bytes after the IDES8 gearbox.
        clear_frame_path();
        spi_write8(REG_INVALID_CFG, 8'hff);
        spi_write8(REG_INPUT_CTRL, 8'h00);
        expect_spi(REG_INPUT_CTRL, 8'h00);
        spi_write8(REG_CH_EN0, 8'h0f);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #6000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        #10000;
        wait_level_at_least(7);
        read_level(level_before);
        read_frame_exact();
        validate_current_frame(0, 0, 4'hf, 4'hf, 1, 16'd0);
        read_level(level_after);
        if ((level_before - level_after) != current_frame_words) begin
            $fatal(1, "FAIL IDES declared-length read before=%0d after=%0d words=%0d",
                   level_before, level_after, current_frame_words);
        end


        // A burst abandoned after its opcode/header has already prefetched
        // one FIFO word. It must fail-stop with sticky underflow rather than
        // silently continue parsing a shifted frame stream.
        clear_frame_path();
        spi_write8(REG_INPUT_CTRL, 8'h01);
        spi_write8(REG_CH_EN0, 8'h01);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #6000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        #10000;
        wait_level_at_least(4);
        spi_abort_burst_header();
        spi_read8(REG_FRAME_STATUS, frame_status);
        if ((frame_status & 8'h08) == 8'h00) begin
            $fatal(1, "FAIL aborted burst did not set underflow status=%02x",
                   frame_status);
        end

        // Let RAW-dominated frames fill the FIFO. Capacity stop must occur
        // before a partial 38-word frame or physical overflow is possible.
        clear_frame_path();
        spi_write8(REG_INPUT_CTRL, 8'h01);
        spi_write8(REG_CH_EN0, 8'h0f);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #150000;
        wait_capture_inactive();
        #10000;
        read_level(level_before);
        spi_read8(REG_FRAME_STATUS, frame_status);
        spi_read8(REG_STATUS0, status0);
        if ((frame_status & 8'h20) == 8'h00 ||
            (frame_status & 8'h06) != 8'h00 ||
            (status0 & 8'h12) != 8'h10 ||
            level_before > 16'd2048 ||
            (16'd2048 - level_before) >= 16'd38 ||
            (level_before % 38) != 0) begin
            $fatal(1, "FAIL atomic capacity stop level=%0d frame_status=%02x status=%02x remainder=%0d",
                   level_before, frame_status, status0, level_before % 38);
        end
        $display("PASS atomic capacity stop level=%0d free=%0d status=%02x",
                 level_before, 2048 - level_before, frame_status);

        // Clear all sticky stop state and prove capture can restart. Use only
        // global channel 7, which is a single counter16 run in block zero.
        clear_frame_path();
        spi_write8(REG_CH_EN0, 8'h00);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CH_EN0, 8'h80);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #6000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        #10000;
        wait_level_at_least(4);
        read_frame_exact();
        validate_current_frame(1, 1, 4'h8, 4'h8, 0, 16'd0);

        // Counter16 trigger: keep two complete pre-trigger blocks, fire on
        // low byte 0 at block 2 sample 0, then capture one post block.
        clear_frame_path();
        spi_write8(REG_TRIGGER_CTRL, 8'h00);
        spi_write8(REG_CH_EN0, 8'h01);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_INPUT_CTRL, 8'h01);
        spi_write8(REG_TRIGGER_MASK0, 8'hff);
        spi_write8(REG_TRIGGER_MASK1, 8'h00);
        spi_write8(REG_TRIGGER_VAL0, 8'h00);
        spi_write8(REG_TRIGGER_VAL1, 8'h00);
        // enable | level | pre=2 | post=1
        spi_write8(REG_TRIGGER_CTRL, 8'h31);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        wait_capture_inactive();
        #10000;
        spi_read8(REG_TRIGGER_STATUS, rd);
        if ((rd & 8'h07) != 8'h06) begin
            $fatal(1, "FAIL trigger status=%02x expected fired+complete", rd);
        end
        spi_read8(REG_STATUS0, status0);
        if ((status0 & 8'h10) != 8'h00) begin
            $fatal(1, "FAIL normal trigger completion reported force_stop status=%02x",
                   status0);
        end
        spi_read8(REG_TRIGGER_BLOCK0, rd);
        if (rd != 8'h02) begin
            $fatal(1, "FAIL trigger block low=%02x expected=02", rd);
        end
        spi_read8(REG_TRIGGER_BLOCK0 + 32'd1, rd);
        if (rd != 8'h00) begin
            $fatal(1, "FAIL trigger block high=%02x expected=00", rd);
        end
        spi_read8(REG_TRIGGER_OFFSET0, rd);
        if (rd != 8'h00) begin
            $fatal(1, "FAIL trigger offset low=%02x expected=00", rd);
        end
        spi_read8(REG_TRIGGER_OFFSET0 + 32'd1, rd);
        if ((rd & 8'h03) != 8'h00) begin
            $fatal(1, "FAIL trigger offset high=%02x expected=00", rd);
        end
        wait_level_at_least(16);
        for (trigger_frame_index = 0; trigger_frame_index < 4;
             trigger_frame_index = trigger_frame_index + 1) begin
            read_frame_exact_burst();
            validate_current_frame(1, 0, 4'h1, 4'h1, 0,
                                   trigger_frame_index);
        end
        spi_write8(REG_TRIGGER_CTRL, 8'h00);

        clear_frame_path();
        if (tests_passed != 7) begin
            $fatal(1, "FAIL expected 7 validated frames got=%0d", tests_passed);
        end
        $display("PASS tb_pb_stage_a_ides_stats_frame_8ch_top_20260712 tests=%0d",
                 tests_passed);
        $finish;
    end
endmodule

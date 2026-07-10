`timescale 1ns/1ps

module tb_spi_pll_osr16;
    reg osc_50m = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    wire spi_miso;
    wire irq;

    wire dbg_pin23;
    wire dbg_pin24;
    wire dbg_pin25;
    wire dbg_pin26;
    wire dbg_pin27;
    wire dbg_pin28;
    wire dbg_pin29;
    wire dbg_pin30;
    wire dbg_pin38;
    wire dbg_pin39;
    wire dbg_pin40;
    wire dbg_pin41;
    wire dbg_pin42;
    wire dbg_pin43;
    wire dbg_pin44;
    wire dbg_pin45;

    always #10 osc_50m = ~osc_50m;

    spi_pll_osr16_lq144_top #(
        .FW_VERSION(8'h68),
        .RESET_HOLD_CYCLES(8),
        .LOCK_STABLE_CYCLES(16),
        .FRAME_FIFO_RESERVE_WORDS(480)
    ) dut (
        .osc_50m(osc_50m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .dbg_pin38(dbg_pin38),
        .dbg_pin39(dbg_pin39),
        .dbg_pin40(dbg_pin40),
        .dbg_pin41(dbg_pin41),
        .dbg_pin42(dbg_pin42),
        .dbg_pin43(dbg_pin43),
        .dbg_pin44(dbg_pin44),
        .dbg_pin45(dbg_pin45)
    );

    task spi_xfer_byte;
        input [7:0] din;
        output [7:0] dout;
        integer i;
        begin
            dout = 8'd0;
            for (i = 7; i >= 0; i = i - 1) begin
                spi_mosi = din[i];
                #100;
                spi_sck = 1'b1;
                #100;
                dout = {dout[6:0], spi_miso};
                spi_sck = 1'b0;
                #100;
            end
        end
    endtask

    task write8;
        input [7:0] addr;
        input [7:0] data;
        reg [7:0] dummy;
        begin
            spi_cs_n = 1'b0;
            #200;
            spi_xfer_byte(8'h02, dummy);
            spi_xfer_byte(addr, dummy);
            spi_xfer_byte(data, dummy);
            #200;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #1200;
        end
    endtask

    task read8;
        input [7:0] addr;
        output [7:0] data;
        reg [7:0] dummy;
        begin
            spi_cs_n = 1'b0;
            #200;
            spi_xfer_byte(8'h03, dummy);
            spi_xfer_byte(addr, dummy);
            spi_xfer_byte(8'h00, data);
            #200;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #1200;
        end
    endtask

    task read32;
        input [7:0] addr;
        output [31:0] data;
        reg [7:0] b0;
        reg [7:0] b1;
        reg [7:0] b2;
        reg [7:0] b3;
        begin
            read8(addr, b0);
            read8(addr + 8'd1, b1);
            read8(addr + 8'd2, b2);
            read8(addr + 8'd3, b3);
            data = {b3, b2, b1, b0};
        end
    endtask

    function [31:0] frame_header;
        input [3:0] channel;
        input       mode_rle;
        input [8:0] payload_words;
        begin
            frame_header = {8'hfb, channel, 8'd0, mode_rle, payload_words, 2'd0};
        end
    endfunction

    task frame_fail;
        input [1023:0] msg;
        begin
            $display("FAIL: frame fifo %0s", msg);
            $finish;
        end
    endtask

    task select_frame_fifo;
        input fifo_sel;
        begin
            write8(8'h60, fifo_sel ? 8'h04 : 8'h00);
        end
    endtask

    task wait_frame_level;
        input fifo_sel;
        input integer min_level;
        integer n;
        reg [7:0] lo;
        reg [7:0] hi;
        reg [9:0] level;
        begin
            select_frame_fifo(fifo_sel);
            level = 10'd0;
            for (n = 0; n < 100 && level < min_level[9:0]; n = n + 1) begin
                read8(8'h61, lo);
                read8(8'h62, hi);
                level = {hi[1:0], lo};
            end
            if (level < min_level[9:0]) begin
                $display("FAIL: frame fifo level=%0d expected at least %0d", level, min_level);
                $finish;
            end
        end
    endtask

    task read_frame_level;
        input fifo_sel;
        output [9:0] level;
        reg [7:0] lo;
        reg [7:0] hi;
        begin
            select_frame_fifo(fifo_sel);
            read8(8'h61, lo);
            read8(8'h62, hi);
            level = {hi[1:0], lo};
        end
    endtask

    task wait_auto_stop;
        integer n;
        reg [7:0] ctrl;
        reg [7:0] status1;
        begin
            ctrl = 8'hff;
            status1 = 8'd0;
            for (n = 0; n < 400 && ((ctrl[0] != 1'b0) || !status1[2]); n = n + 1) begin
                read8(8'h40, ctrl);
                read8(8'h45, status1);
            end
            if (ctrl[0] || !status1[2]) begin
                $display("FAIL: auto stop not seen ctrl=%02x status1=%02x", ctrl, status1);
                $finish;
            end
        end
    endtask

    task pop_frame_word_any;
        input fifo_sel;
        output [3:0] tag;
        output [31:0] data;
        reg [7:0] meta;
        integer n;
        begin
            write8(8'h60, fifo_sel ? 8'h05 : 8'h01);
            meta = 8'd0;
            for (n = 0; n < 20 && !meta[4]; n = n + 1) begin
                read8(8'h63, meta);
            end
            read32(8'h64, data);
            if (!meta[4]) begin
                frame_fail("pop timeout");
            end
            tag = meta[3:0];
        end
    endtask

    task pop_frame_word;
        input fifo_sel;
        input [3:0] exp_tag;
        input [31:0] exp_data;
        reg [7:0] meta;
        reg [31:0] data;
        integer n;
        begin
            write8(8'h60, fifo_sel ? 8'h05 : 8'h01);
            meta = 8'd0;
            for (n = 0; n < 20 && !meta[4]; n = n + 1) begin
                read8(8'h63, meta);
            end
            read32(8'h64, data);
            if (!meta[4]) begin
                frame_fail("pop timeout");
            end
            if (meta[3:0] != exp_tag || data != exp_data) begin
                $display("FAIL: frame fifo tag=%x/%x data=%08x/%08x",
                         meta[3:0], exp_tag, data, exp_data);
                $finish;
            end
        end
    endtask

    task check_frame_word_by_index;
        input integer channel_base;
        input integer index;
        input [3:0] tag;
        input [31:0] data;
        begin
            case (index)
            0: if (tag != 4'hf || data != frame_header(channel_base[3:0], 1'b1, 9'd1)) frame_fail("first RLE header mismatch");
            1: if (tag != 4'h2 || data != 32'h0000_80ff) frame_fail("first ch0 rle token mismatch");
            2: if (tag != 4'hf || data != frame_header((channel_base + 1) & 4'hf, 1'b1, 9'd1)) frame_fail("second RLE header mismatch");
            3: if (tag != 4'h2 || data != 32'h40ff_4000) begin
                $display("FAIL: first ch1 rle tokens got tag=%x data=%08x", tag, data);
                frame_fail("first ch1 rle tokens mismatch");
            end
            4: if (tag != 4'hf || data != frame_header((channel_base + 2) & 4'hf, 1'b0, 9'd32)) frame_fail("first RAW header mismatch");
            5: if (tag != 4'h1 || data != 32'h55aa_55aa) frame_fail("first ch2 raw word mismatch");
            default: begin end
            endcase
        end
    endtask

    task drain_frame_fifo_complete;
        input fifo_sel;
        input integer channel_base;
        input integer min_words;
        integer n;
        integer pop_count;
        reg [9:0] level;
        reg [7:0] status;
        reg [7:0] desc_status;
        reg [3:0] tag;
        reg [31:0] data;
        begin
            pop_count = 0;
            select_frame_fifo(fifo_sel);
            for (n = 0; n < 260; n = n + 1) begin
                read_frame_level(fifo_sel, level);
                if (level != 10'd0) begin
                    pop_frame_word_any(fifo_sel, tag, data);
                    if (pop_count < 16) begin
                        $display("DBG fifo%0d frame[%0d] tag=%x data=%08x", fifo_sel, pop_count, tag, data);
                    end
                    check_frame_word_by_index(channel_base, pop_count, tag, data);
                    pop_count = pop_count + 1;
                end else begin
                    select_frame_fifo(fifo_sel);
                    read8(8'h60, status);
                    read8(8'h6f, desc_status);
                    if (status[4] && !status[3]) begin
                        if (pop_count < min_words) begin
                            $display("FAIL: drained too few frame fifo words: %0d", pop_count);
                            $finish;
                        end
                        $display("PASS frame fifo%0d drained words=%0d desc_status=%02x", fifo_sel, pop_count, desc_status);
                        n = 260;
                    end else begin
                        #5000;
                    end
                end
            end
            if (pop_count < min_words) begin
                frame_fail("drain did not reach expected word count");
            end
        end
    endtask

    task wait_ready;
        integer n;
        reg [7:0] status;
        begin
            status = 8'd0;
            for (n = 0; n < 200 && ((status & 8'h07) != 8'h07); n = n + 1) begin
                read8(8'h21, status);
            end
            if ((status & 8'h07) != 8'h07) begin
                $display("FAIL: PLL not ready status=%02x", status);
                $finish;
            end
        end
    endtask

    task wait_osr_stopped;
        integer n;
        reg [7:0] ctrl;
        reg [7:0] pclk_status;
        begin
            ctrl = 8'h01;
            pclk_status = 8'h04;
            for (n = 0; n < 200 && (ctrl[0] || pclk_status[2]); n = n + 1) begin
                read8(8'h40, ctrl);
                read8(8'h44, pclk_status);
            end
            if (ctrl[0] || pclk_status[2]) begin
                $display("FAIL: OSR did not stop ctrl=%02x pclk_status=%02x", ctrl, pclk_status);
                $finish;
            end
        end
    endtask

    task configure_pll_20m_pclk;
        begin
            write8(8'h20, 8'h00);
            write8(8'h22, 8'h0f);
            write8(8'h30, 8'd59);
            write8(8'h31, 8'd56);
            write8(8'h33, 8'h3c);
            write8(8'h34, 8'h01);
            write8(8'h20, 8'h01);
            wait_ready;
        end
    endtask

    task run_osr_case;
        input [1:0] mode;
        input integer is_osr8;
        reg [31:0] pclk_count;
        reg [31:0] ch0_count;
        reg [31:0] total_count;
        reg [7:0] last_byte [0:15];
        integer i;
        begin
            write8(8'h40, {5'd0, mode, 1'b0});
            wait_osr_stopped();
            write8(8'h60, 8'h02);
            #5000;
            write8(8'h41, 8'hff);
            write8(8'h42, 8'hff);
            write8(8'h45, 8'hff);
            write8(8'h40, {5'd0, mode, 1'b1});
            #8000;
            write8(8'h40, {5'd0, mode, 1'b0});
            #2000;

            read32(8'h50, pclk_count);
            read32(8'h54, ch0_count);
            read32(8'h58, total_count);
            for (i = 0; i < 16; i = i + 1) begin
                read8(8'h70 + i[7:0], last_byte[i]);
            end

            if (pclk_count < 32'd100) begin
                $display("FAIL: too few PCLK cycles mode=%0d count=%0d", mode, pclk_count);
                $finish;
            end

            if (!is_osr8) begin
                if (ch0_count != pclk_count || total_count != (pclk_count << 4)) begin
                    $display("FAIL: OSR1 count pclk=%0d ch0=%0d total=%0d", pclk_count, ch0_count, total_count);
                    $finish;
                end
                for (i = 0; i < 16; i = i + 1) begin
                    case (i % 4)
                    0: if (last_byte[i] != 8'hff) begin $display("FAIL: OSR1 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    1: if (last_byte[i] != 8'h00) begin $display("FAIL: OSR1 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    2: if (last_byte[i] != 8'h0f) begin $display("FAIL: OSR1 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    3: if (last_byte[i] != 8'hf0) begin $display("FAIL: OSR1 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    endcase
                end
            end else begin
                if (ch0_count < (pclk_count / 10) || ch0_count > (pclk_count / 6)) begin
                    $display("FAIL: OSR8 ratio pclk=%0d ch0=%0d", pclk_count, ch0_count);
                    $finish;
                end
                if (total_count != (ch0_count << 4)) begin
                    $display("FAIL: OSR8 total pclk=%0d ch0=%0d total=%0d", pclk_count, ch0_count, total_count);
                    $finish;
                end
                for (i = 0; i < 16; i = i + 1) begin
                    case (i % 4)
                    0: if (last_byte[i] != 8'hff) begin $display("FAIL: OSR8 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    1: if (last_byte[i] != 8'h00) begin $display("FAIL: OSR8 ch%0d last=%02x", i, last_byte[i]); $finish; end
                    2: if (last_byte[i] != 8'hff) begin $display("FAIL: OSR8 tie-high ch%0d last=%02x", i, last_byte[i]); $finish; end
                    3: if (last_byte[i] != 8'h00) begin $display("FAIL: OSR8 tie-low ch%0d last=%02x", i, last_byte[i]); $finish; end
                    endcase
                end
            end
            $display("PASS case mode=%0d pclk=%0d ch0=%0d total=%0d", mode, pclk_count, ch0_count, total_count);
        end
    endtask

    task check_stat_channel;
        input integer channel;
        input [7:0] exp_run;
        input [8:0] exp_rle_payload;
        input [8:0] exp_selected_payload;
        input       exp_mode_rle;
        input [7:0] exp_last;
        reg [7:0] seq;
        reg [7:0] run;
        reg [7:0] rle_low;
        reg [7:0] rle_high;
        reg [7:0] selected_low;
        reg [7:0] flags;
        reg [7:0] last_byte;
        reg [7:0] live_count;
        reg [7:0] base;
        reg [8:0] rle_payload;
        reg [8:0] selected_payload;
        begin
            base = 8'h80 + channel[7:0] * 8'd8;
            read8(base + 8'd0, seq);
            read8(base + 8'd1, run);
            read8(base + 8'd2, rle_low);
            read8(base + 8'd3, rle_high);
            read8(base + 8'd4, selected_low);
            read8(base + 8'd5, flags);
            read8(base + 8'd6, last_byte);
            read8(base + 8'd7, live_count);
            rle_payload = {rle_high[0], rle_low};
            selected_payload = {flags[1], selected_low};

            if (!flags[0] || seq == 8'd0) begin
                $display("FAIL: stat ch%0d no completed block seq=%0d flags=%02x live=%0d",
                         channel, seq, flags, live_count);
                $finish;
            end
            if (run != exp_run || rle_payload != exp_rle_payload ||
                selected_payload != exp_selected_payload ||
                flags[2] != exp_mode_rle || last_byte != exp_last) begin
                $display("FAIL: stat ch%0d run=%0d/%0d rle=%0d/%0d payload=%0d/%0d mode=%0d/%0d last=%02x/%02x",
                         channel, run, exp_run, rle_payload, exp_rle_payload,
                         selected_payload, exp_selected_payload, flags[2],
                         exp_mode_rle, last_byte, exp_last);
                $finish;
            end
        end
    endtask

    task run_stat_case;
        input [1:0] mode;
        integer i;
        reg [7:0] pattern_rd;
        reg [7:0] ctrl_rd;
        begin
            write8(8'h40, {5'd0, mode, 1'b0});
            wait_osr_stopped();
            write8(8'h60, 8'h02);
            #5000;
            write8(8'h46, 8'h01);
            read8(8'h46, pattern_rd);
            if (pattern_rd[1:0] != 2'd1) begin
                $display("FAIL: stat_pattern write did not stick: %02x", pattern_rd);
                $finish;
            end
            write8(8'h41, 8'hff);
            write8(8'h42, 8'hff);
            write8(8'h45, 8'hff);
            write8(8'h40, {5'd0, mode, 1'b1});
            read8(8'h40, ctrl_rd);
            if (!ctrl_rd[0]) begin
                $display("FAIL: stat case start did not hold ctrl=%02x", ctrl_rd);
                $finish;
            end
            #8000;

            for (i = 0; i < 16; i = i + 1) begin
                case (i % 4)
                0: check_stat_channel(i, 8'd1,   9'd2,   9'd2,   1'b1, 8'hff);
                1: check_stat_channel(i, 8'd2,   9'd4,   9'd4,   1'b1, 8'hff);
                2: check_stat_channel(i, 8'd128, 9'd256, 9'd128, 1'b0, 8'h55);
                3: check_stat_channel(i, 8'd64,  9'd128, 9'd128, 1'b0, 8'hf0);
                endcase
            end
            write8(8'h40, {5'd0, mode, 1'b0});
            #2000;
            write8(8'h46, 8'h00);
            $display("PASS stat case mode=%0d", mode);
        end
    endtask

    task run_frame_fifo_case;
        input [1:0] mode;
        reg [7:0] pattern_rd;
        reg [7:0] ctrl_rd;
        begin
            write8(8'h40, {5'd0, mode, 1'b0});
            wait_osr_stopped();
            write8(8'h60, 8'h02);
            #5000;
            write8(8'h46, 8'h01);
            read8(8'h46, pattern_rd);
            if (pattern_rd[1:0] != 2'd1) begin
                $display("FAIL: frame stat_pattern write did not stick: %02x", pattern_rd);
                $finish;
            end
            write8(8'h41, 8'hff);
            write8(8'h42, 8'hff);
            write8(8'h45, 8'hff);
            write8(8'h40, {5'd0, mode, 1'b1});
            read8(8'h40, ctrl_rd);
            if (!ctrl_rd[0]) begin
                $display("FAIL: frame case start did not hold ctrl=%02x", ctrl_rd);
                $finish;
            end
            wait_auto_stop();
            drain_frame_fifo_complete(1'b0, 0, 6);
            drain_frame_fifo_complete(1'b1, 8, 6);
            write8(8'h46, 8'h00);
            $display("PASS frame fifo overflow-drain case mode=%0d", mode);
        end
    endtask

    initial begin
        #5000;
        configure_pll_20m_pclk;
        if (!$test$plusargs("FRAME_ONLY")) begin
            run_osr_case(2'd0, 0);
            run_osr_case(2'd3, 1);
            run_stat_case(2'd0);
            run_stat_case(2'd3);
        end
        run_frame_fifo_case(2'd0);
        $display("PASS tb_spi_pll_osr16");
        $finish;
    end

    initial begin
        #20000000;
        $display("FAIL: tb_spi_pll_osr16 timeout");
        $finish;
    end
endmodule

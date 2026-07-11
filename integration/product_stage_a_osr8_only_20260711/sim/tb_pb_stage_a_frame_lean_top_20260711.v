`timescale 1ns / 1ps

module tb_pb_stage_a_frame_lean_top_20260711;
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

    reg [7:0] rd;
    reg [7:0] status0;
    reg [7:0] invalid_cfg;
    reg [7:0] raw0;
    reg [7:0] raw1;
    reg [7:0] raw2;
    reg [7:0] raw3;
    reg [15:0] block_count;
    reg [15:0] frame_level;
    reg [15:0] frame_word_count;
    reg [15:0] frame_release_count;
    reg [31:0] frame_word;

    localparam [31:0] REG_STATUS0 = 32'h00000003;
    localparam [31:0] REG_CAPTURE_CTRL0 = 32'h00000004;
    localparam [31:0] REG_CH_EN0 = 32'h00000005;
    localparam [31:0] REG_CH_EN1 = 32'h00000006;
    localparam [31:0] REG_INVALID_CFG = 32'h00000023;
    localparam [31:0] REG_BLOCK_CNT_L = 32'h00000026;
    localparam [31:0] REG_STAGE_STATUS = 32'h00000028;
    localparam [31:0] REG_GROUP_SEL = 32'h00000033;
    localparam [31:0] REG_FRAME_CTRL = 32'h00000034;
    localparam [31:0] REG_FRAME_STATUS = 32'h00000035;
    localparam [31:0] REG_FRAME_LEVEL_L = 32'h00000036;
    localparam [31:0] REG_FRAME_WORD_B0 = 32'h00000038;
    localparam [31:0] REG_FRAME_WR_CNT_L = 32'h0000003c;
    localparam [31:0] REG_FRAME_REL_CNT_L = 32'h0000003e;

    always #10 osc_50m = ~osc_50m;

    pb_stage_a_frame_lean_top_20260711 #(
        .RESET_HOLD_CYCLES(4),
        .LOCK_STABLE_CYCLES(8),
        .FAST_RESET_HOLD_CYCLES(4),
        .FAST_LOCK_STABLE_CYCLES(8)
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
        .dbg_pin30(dbg_pin30)
    );

    task spi_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer i;
        begin
            rx = 8'h00;
            for (i = 7; i >= 0; i = i - 1) begin
                spi_mosi = tx[i];
                #500;
                spi_sck = 1'b1;
                #100;
                rx = {rx[6:0], spi_miso};
                #400;
                spi_sck = 1'b0;
                #500;
            end
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #500;
            spi_byte(8'h03, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(8'h00, value);
            #500;
            spi_cs_n = 1'b1;
            #3000;
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #500;
            spi_byte(8'h02, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(value, tmp);
            #500;
            spi_cs_n = 1'b1;
            #3000;
        end
    endtask

    task expect_spi;
        input [31:0] addr;
        input [7:0] exp;
        begin
            spi_read8(addr, rd);
            if (rd !== exp) begin
                $fatal(1, "FAIL SPI addr 0x%08x expected 0x%02x got 0x%02x", addr, exp, rd);
            end
        end
    endtask

    task wait_ready;
        integer i;
        begin
            for (i = 0; i < 24; i = i + 1) begin
                spi_read8(REG_STATUS0, rd);
                if ((rd & 8'h05) == 8'h01) begin
                    disable wait_ready;
                end
            end
            if ((rd & 8'h05) != 8'h01) begin
                $fatal(1, "FAIL ready status not stable, last 0x%02x", rd);
            end
        end
    endtask

    task read_u16;
        input [31:0] lo_addr;
        output [15:0] value;
        reg [7:0] lo;
        reg [7:0] hi;
        begin
            spi_read8(lo_addr, lo);
            spi_read8(lo_addr + 32'd1, hi);
            value = {hi, lo};
        end
    endtask

    task select_group;
        input [1:0] group_index;
        begin
            spi_write8(REG_GROUP_SEL, {6'b000000, group_index});
        end
    endtask

    task read_frame_word;
        begin
            spi_read8(REG_FRAME_WORD_B0 + 32'd0, raw0);
            spi_read8(REG_FRAME_WORD_B0 + 32'd1, raw1);
            spi_read8(REG_FRAME_WORD_B0 + 32'd2, raw2);
            spi_read8(REG_FRAME_WORD_B0 + 32'd3, raw3);
            frame_word = {raw3, raw2, raw1, raw0};
        end
    endtask

    task pop_frame_word;
        begin
            spi_write8(REG_FRAME_CTRL, 8'h01);
            #4000;
            read_frame_word();
        end
    endtask

    task require_group_active;
        input [1:0] group_index;
        reg [7:0] st;
        begin
            select_group(group_index);
            read_u16(REG_BLOCK_CNT_L, block_count);
            spi_read8(REG_STAGE_STATUS, st);
            if (block_count < 16'd1 || (st & 8'h03) != 8'h03) begin
                $fatal(1, "FAIL group %0d inactive blocks=%0d status=0x%02x", group_index, block_count, st);
            end
        end
    endtask

    task require_frame_common;
        input [1:0] expected_mode;
        input [1:0] expected_group;
        reg [7:0] frame_status;
        begin
            read_u16(REG_FRAME_LEVEL_L, frame_level);
            read_u16(REG_FRAME_WR_CNT_L, frame_word_count);
            read_u16(REG_FRAME_REL_CNT_L, frame_release_count);
            spi_read8(REG_FRAME_STATUS, frame_status);
            if (frame_release_count < 16'd1 || frame_word_count < 16'd3 || frame_level < 16'd3 ||
                (frame_status & 8'h70) != 8'h70) begin
                spi_read8(REG_STATUS0, status0);
                $fatal(1, "FAIL frame fifo counts level=%0d words=%0d release=%0d frame_status=0x%02x top_status=0x%02x stop=%0b rd_ovf=%0b fast_ovf=%0b sys_fast_ovf=%0b full_sys=%0b sys_fast_full=%0b cap=%0b",
                       frame_level, frame_word_count, frame_release_count, frame_status, status0,
                       dut.frame_stop_req, dut.frame_fifo_overflow_seen, dut.frame_fifo_overflow_fast,
                       dut.sys_frame_fifo_overflow_fast_sync, dut.frame_fifo_full_sys,
                       dut.sys_frame_fifo_full_fast_sync, dut.capture_active);
            end

            pop_frame_word();
            if (frame_word[31:24] !== 8'hf7 ||
                frame_word[19:18] !== expected_group ||
                frame_word[17:16] !== expected_mode) begin
                $fatal(1, "FAIL frame word0 0x%08x expected group %0d mode %0d",
                       frame_word, expected_group, expected_mode);
            end
        end
    endtask

    task require_frame_raw;
        input [1:0] expected_mode;
        input [1:0] expected_group;
        begin
            require_frame_common(expected_mode, expected_group);
            pop_frame_word();
            if (frame_word[31:24] !== 8'he1) begin
                $fatal(1, "FAIL raw frame meta 0x%08x", frame_word);
            end

            pop_frame_word();
            if (frame_word === 32'h00000000 ||
                frame_word[15:8] !== (frame_word[7:0] + 8'h11) ||
                frame_word[23:16] !== (frame_word[7:0] + 8'h22) ||
                frame_word[31:24] !== (frame_word[7:0] + 8'h33)) begin
                $fatal(1, "FAIL raw summary relation 0x%08x", frame_word);
            end
        end
    endtask

    task require_frame_mix;
        input [1:0] expected_mode;
        input [1:0] expected_group;
        input [3:0] expected_rle_mask;
        reg [31:0] meta_word;
        reg [31:0] word01;
        reg [31:0] word23;
        begin
            require_frame_common(expected_mode, expected_group);
            pop_frame_word();
            meta_word = frame_word;
            if (meta_word[31:24] !== 8'he2 || meta_word[19:16] !== expected_rle_mask) begin
                $fatal(1, "FAIL mix meta 0x%08x expected rle_mask 0x%1x",
                       meta_word, expected_rle_mask);
            end

            pop_frame_word();
            word01 = frame_word;
            pop_frame_word();
            word23 = frame_word;

            if (!((word01[15:8] === 8'h55) || (word01[15:8] === 8'haa)) ||
                word01[7:0] !== 8'h00 ||
                word01[31:16] !== 16'h003f ||
                word23[15:0] !== 16'hff3f ||
                word23[31:16] !== 16'h003f) begin
                $fatal(1, "FAIL mix payload word01=0x%08x word23=0x%08x", word01, word23);
            end
        end
    endtask

    task require_frame_overflow_stop;
        reg [7:0] frame_status;
        reg [7:0] top_status;
        begin
            spi_write8(REG_FRAME_CTRL, 8'h02);
            spi_write8(REG_CH_EN0, 8'h00);
            spi_write8(REG_CH_EN1, 8'h0f);
            spi_write8(REG_CAPTURE_CTRL0, 8'h01);
            #700000;
            spi_read8(REG_STATUS0, top_status);
            spi_read8(REG_FRAME_STATUS, frame_status);
            read_u16(REG_FRAME_LEVEL_L, frame_level);
            read_u16(REG_FRAME_WR_CNT_L, frame_word_count);
            if ((top_status & 8'h02) != 8'h00 || (top_status & 8'h10) == 8'h00 ||
                (frame_status & 8'h02) == 8'h00 || frame_level < 16'd512 ||
                frame_word_count < 16'd512) begin
                $fatal(1, "FAIL frame overflow stop status=0x%02x frame_status=0x%02x level=%0d words=%0d",
                       top_status, frame_status, frame_level, frame_word_count);
            end
            spi_write8(REG_FRAME_CTRL, 8'h02);
        end
    endtask

    initial begin
        repeat (20) @(posedge osc_50m);

        expect_spi(32'h00000000, 8'ha8);
        expect_spi(32'h00000001, 8'h3a);
        wait_ready();

        spi_write8(REG_CH_EN0, 8'hff);
        spi_write8(REG_CH_EN1, 8'hff);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #12000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        require_group_active(2'd0);
        require_group_active(2'd1);
        require_group_active(2'd2);
        require_group_active(2'd3);

        spi_write8(REG_FRAME_CTRL, 8'h02);
        spi_write8(REG_CH_EN0, 8'h0f);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #12000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        require_frame_raw(2'd0, 2'd0);

        spi_write8(REG_FRAME_CTRL, 8'h02);
        spi_write8(REG_CH_EN0, 8'h00);
        spi_write8(REG_CH_EN1, 8'h0f);
        spi_write8(REG_CAPTURE_CTRL0, 8'h01);
        #12000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        require_frame_raw(2'd0, 2'd2);

        spi_write8(REG_FRAME_CTRL, 8'h02);
        spi_write8(REG_CH_EN0, 8'h0f);
        spi_write8(REG_CH_EN1, 8'h00);
        spi_write8(REG_CAPTURE_CTRL0, 8'h07);
        #16000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        require_frame_mix(2'd3, 2'd0, 4'he);

        spi_write8(REG_FRAME_CTRL, 8'h02);
        spi_write8(REG_CH_EN0, 8'h00);
        spi_write8(REG_CH_EN1, 8'h0f);
        spi_write8(REG_CAPTURE_CTRL0, 8'h07);
        #16000;
        spi_write8(REG_CAPTURE_CTRL0, 8'h00);
        require_frame_mix(2'd3, 2'd2, 4'he);

        require_frame_overflow_stop();

        spi_write8(REG_CH_EN0, 8'hff);
        spi_write8(REG_CH_EN1, 8'hff);
        spi_write8(REG_INVALID_CFG, 8'hff);
        spi_write8(REG_CAPTURE_CTRL0, 8'h03);
        #4000;
        spi_read8(REG_STATUS0, status0);
        spi_read8(REG_INVALID_CFG, invalid_cfg);
        if ((status0 & 8'h0a) != 8'h08 || (invalid_cfg & 8'h02) == 8'h00) begin
            $fatal(1, "FAIL reserved mode reject status=0x%02x invalid=0x%02x",
                   status0, invalid_cfg);
        end

        $display("PASS tb_pb_stage_a_frame_lean_top_20260711 frame_words=%0d releases=%0d",
                 frame_word_count, frame_release_count);
        $finish;
    end
endmodule

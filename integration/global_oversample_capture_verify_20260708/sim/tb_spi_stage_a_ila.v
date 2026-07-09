`timescale 1ns / 1ps

module tb_spi_stage_a_ila;
    reg osc_20m = 1'b0;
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

    spi_stage_a_ila_lq144_top dut (
        .osc_20m(osc_20m),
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

    integer fail_count = 0;
    integer i;

`ifndef NO_VCD
    initial begin
        $dumpfile("reports/sim/spi_stage_a_ila/tb_spi_stage_a_ila.vcd");
        $dumpvars(0, tb_spi_stage_a_ila);
    end
`endif

    always #25 osc_20m = ~osc_20m;

    task wait_sys;
        input integer cycles;
        begin
            for (i = 0; i < cycles; i = i + 1) begin
                @(posedge osc_20m);
            end
        end
    endtask

    task spi_xfer_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer bit_i;
        begin
            rx = 8'h00;
            for (bit_i = 7; bit_i >= 0; bit_i = bit_i - 1) begin
                spi_mosi = tx[bit_i];
                #500;
                spi_sck = 1'b1;
                #500;
                rx[bit_i] = (spi_miso === 1'b1) ? 1'b1 : 1'b0;
                spi_sck = 1'b0;
                #500;
            end
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b0;
            #500;
            spi_xfer_byte(8'h02, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            spi_xfer_byte(value, rx);
            #500;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #3000;
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b0;
            #500;
            spi_xfer_byte(8'h03, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            spi_xfer_byte(8'h00, value);
            #500;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #3000;
        end
    endtask

    task expect8;
        input [1023:0] label;
        input [7:0] got;
        input [7:0] expected;
        begin
            if (got !== expected) begin
                $display("FAIL %0s got=0x%02x expected=0x%02x", label, got, expected);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS %0s value=0x%02x", label, got);
            end
        end
    endtask

    task expect_bit_set;
        input [1023:0] label;
        input [31:0] value;
        input integer bit_index;
        begin
            if (value[bit_index] !== 1'b1) begin
                $display("FAIL %0s value=0x%08x bit%0d not set", label, value, bit_index);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS %0s value=0x%08x bit%0d set", label, value, bit_index);
            end
        end
    endtask

    task ila_read_word32;
        input [8:0] addr;
        output [31:0] value;
        reg [7:0] b0;
        reg [7:0] b1;
        reg [7:0] b2;
        reg [7:0] b3;
        begin
            spi_write8(32'h00000030, addr[7:0]);
            spi_write8(32'h00000031, {7'd0, addr[8]});
            wait_sys(4);
            spi_read8(32'h00000032, b0);
            spi_read8(32'h00000033, b1);
            spi_read8(32'h00000034, b2);
            spi_read8(32'h00000035, b3);
            value = {b3, b2, b1, b0};
        end
    endtask

    task read_desc64;
        output [63:0] value;
        reg [7:0] b0;
        reg [7:0] b1;
        reg [7:0] b2;
        reg [7:0] b3;
        reg [7:0] b4;
        reg [7:0] b5;
        reg [7:0] b6;
        reg [7:0] b7;
        begin
            spi_read8(32'h00000068, b0);
            spi_read8(32'h00000069, b1);
            spi_read8(32'h0000006a, b2);
            spi_read8(32'h0000006b, b3);
            spi_read8(32'h0000006c, b4);
            spi_read8(32'h0000006d, b5);
            spi_read8(32'h0000006e, b6);
            spi_read8(32'h0000006f, b7);
            value = {b7, b6, b5, b4, b3, b2, b1, b0};
        end
    endtask

    task read_raw_word32;
        input [8:0] addr;
        output [31:0] value;
        reg [7:0] b0;
        reg [7:0] b1;
        reg [7:0] b2;
        reg [7:0] b3;
        begin
            spi_write8(32'h00000070, addr[7:0]);
            spi_write8(32'h00000071, {7'd0, addr[8]});
            wait_sys(8);
            spi_read8(32'h00000072, b0);
            spi_read8(32'h00000073, b1);
            spi_read8(32'h00000074, b2);
            spi_read8(32'h00000075, b3);
            value = {b3, b2, b1, b0};
        end
    endtask

    reg [7:0] value8;
    reg [7:0] status;
    reg [7:0] trig_lo;
    reg [7:0] trig_hi;
    reg [8:0] trigger_addr;
    reg [31:0] ila_word;
    reg [63:0] desc64;
    reg [31:0] raw32;

    initial begin
        wait_sys(20);

        spi_read8(32'h00000000, value8);
        expect8("id", value8, 8'ha9);

        spi_read8(32'h00000001, value8);
        expect8("version", value8, 8'h31);

        spi_write8(32'h00000024, 8'h02);
        spi_write8(32'h00000025, 8'h00);
        spi_write8(32'h00000026, 8'h00);
        spi_write8(32'h00000027, 8'h00);
        spi_write8(32'h00000028, 8'h02);
        spi_write8(32'h00000029, 8'h00);
        spi_write8(32'h0000002a, 8'h00);
        spi_write8(32'h0000002b, 8'h00);
        spi_write8(32'h0000002c, 8'h10);
        spi_write8(32'h0000002d, 8'h00);
        spi_write8(32'h00000020, 8'h01);
        wait_sys(8);

        spi_read8(32'h00000021, status);
        if ((status & 8'h08) == 8'h00) begin
            $display("FAIL ila armed status=0x%02x", status);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS ila armed status=0x%02x", status);
        end

        spi_write8(32'h00000041, 8'h0f);
        spi_write8(32'h00000042, 8'h00);
        spi_write8(32'h00000043, 8'h00);
        spi_write8(32'h00000044, 8'h00);
        spi_write8(32'h00000045, 8'h00);
        spi_write8(32'h00000046, 8'h00);
        spi_write8(32'h00000040, 8'h01);
        wait_sys(512);

        spi_read8(32'h00000050, status);
        if ((status & 8'h14) != 8'h14) begin
            $display("FAIL stage active status0=0x%02x", status);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS stage active status0=0x%02x", status);
        end

        spi_read8(32'h00000021, status);
        if ((status & 8'h30) != 8'h30) begin
            $display("FAIL ila desc trigger done status=0x%02x", status);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS ila desc trigger done status=0x%02x", status);
        end

        spi_read8(32'h00000036, trig_lo);
        spi_read8(32'h00000037, trig_hi);
        trigger_addr = {trig_hi[0], trig_lo};
        ila_read_word32(trigger_addr, ila_word);
        expect_bit_set("ila trigger word desc_wr_en", ila_word, 1);

        spi_read8(32'h00000060, status);
        if ((status & 8'h01) == 8'h00) begin
            $display("FAIL desc latch status=0x%02x", status);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS desc latch status=0x%02x", status);
        end

        read_desc64(desc64);
        if (desc64[63:60] !== 4'd0 || desc64[59:58] > 2'd3) begin
            $display("FAIL desc64 malformed value=0x%016x", desc64);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS desc64 value=0x%016x", desc64);
        end

        read_raw_word32(9'd0, raw32);
        if (raw32 === 32'd0) begin
            $display("FAIL raw32 addr0 is zero");
            fail_count = fail_count + 1;
        end else begin
            $display("PASS raw32 addr0 value=0x%08x", raw32);
        end

        spi_write8(32'h00000061, 8'h02);
        wait_sys(64);

        if (fail_count == 0) begin
            $display("PASS tb_spi_stage_a_ila");
        end else begin
            $display("FAIL tb_spi_stage_a_ila failures=%0d", fail_count);
            $finish(1);
        end
        $finish;
    end
endmodule

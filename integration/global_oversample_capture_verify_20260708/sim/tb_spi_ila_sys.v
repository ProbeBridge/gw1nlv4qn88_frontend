`timescale 1ns / 1ps

module tb_spi_ila_sys;
    reg osc_20m = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    wire spi_miso;
    wire irq;
    wire dbg_pin15;
    wire dbg_pin11;
    wire dbg_pin9;
    wire dbg_pin7;
    wire dbg_pin142;
    wire dbg_pin141;

    spi_ila_sys_lq144_top dut (
        .osc_20m(osc_20m),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dbg_pin15(dbg_pin15),
        .dbg_pin11(dbg_pin11),
        .dbg_pin9(dbg_pin9),
        .dbg_pin7(dbg_pin7),
        .dbg_pin142(dbg_pin142),
        .dbg_pin141(dbg_pin141)
    );

    integer fail_count = 0;
    integer i;

`ifndef NO_VCD
    initial begin
        $dumpfile("reports/sim/spi_ila_sys/tb_spi_ila_sys.vcd");
        $dumpvars(0, tb_spi_ila_sys);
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

    task expect32_masked;
        input [1023:0] label;
        input [31:0] got;
        input [31:0] mask;
        input [31:0] expected;
        begin
            if ((got & mask) !== expected) begin
                $display("FAIL %0s got=0x%08x mask=0x%08x expected=0x%08x", label, got, mask, expected);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS %0s value=0x%08x", label, got);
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

    reg [7:0] value8;
    reg [7:0] status;
    reg [7:0] trig_lo;
    reg [7:0] trig_hi;
    reg [8:0] trigger_addr;
    reg [31:0] ila_word;

    initial begin
        wait_sys(20);

        spi_read8(32'h00000000, value8);
        expect8("id", value8, 8'ha6);

        spi_read8(32'h00000001, value8);
        expect8("version", value8, 8'h10);

        spi_read8(32'h00000002, value8);
        expect8("scratch-initial", value8, 8'h5a);

        spi_write8(32'h00000002, 8'h3c);
        spi_read8(32'h00000002, value8);
        expect8("scratch-readback", value8, 8'h3c);

        spi_write8(32'h0000002c, 8'h04);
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

        spi_write8(32'h00000020, 8'h08);
        wait_sys(20);
        spi_read8(32'h00000021, status);
        if ((status & 8'h30) != 8'h30) begin
            $display("FAIL ila done status=0x%02x", status);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS ila done status=0x%02x", status);
        end

        spi_read8(32'h00000036, trig_lo);
        spi_read8(32'h00000037, trig_hi);
        trigger_addr = {trig_hi[0], trig_lo};
        ila_read_word32(trigger_addr, ila_word);
        expect32_masked("ila trigger word addr/data", ila_word, 32'h0000ffff, 32'h00000820);
        expect_bit_set("ila trigger word force", ila_word, 19);

        if (dbg_pin9 !== 1'b1) begin
            $display("FAIL dbg_pin9 ila_done not high");
            fail_count = fail_count + 1;
        end else begin
            $display("PASS dbg_pin9 ila_done high");
        end

        if (fail_count == 0) begin
            $display("PASS tb_spi_ila_sys");
        end else begin
            $display("FAIL tb_spi_ila_sys failures=%0d", fail_count);
            $finish(1);
        end
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_spi_slave;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    wire spi_miso;
    wire spi_miso_dbg;
    wire irq;

    spi_slave dut (
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq)
    );

    integer fail_count = 0;

`ifndef NO_VCD
    initial begin
        $dumpfile("reports/sim/spi_slave/tb_spi_slave.vcd");
        $dumpvars(0, tb_spi_slave);
    end
`endif

    task spi_xfer_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer i;
        begin
            rx = 8'h00;
            for (i = 7; i >= 0; i = i - 1) begin
                spi_mosi = tx[i];
                #5;
                spi_sck = 1'b1;
                #5;
                rx[i] = (spi_miso === 1'b1) ? 1'b1 : 1'b0;
                spi_sck = 1'b0;
                #5;
            end
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b0;
            #5;
            spi_xfer_byte(8'h02, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            spi_xfer_byte(value, rx);
            #5;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #40;
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b0;
            #5;
            spi_xfer_byte(8'h03, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            spi_xfer_byte(8'h00, value);
            #5;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #40;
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

    reg [7:0] value;

    initial begin
        #50;
        spi_read8(32'h00000000, value);
        expect8("id", value, 8'ha5);

        spi_read8(32'h00000001, value);
        expect8("version", value, 8'h01);

        spi_read8(32'h00000002, value);
        expect8("scratch-initial", value, 8'h5a);

        spi_write8(32'h00000002, 8'h3c);
        spi_read8(32'h00000002, value);
        expect8("scratch-readback", value, 8'h3c);

        spi_write8(32'h000000a7, 8'hc9);
        spi_read8(32'h000000a7, value);
        expect8("arbitrary-readback", value, 8'hc9);

        spi_read8(32'h00000003, value);
        expect8("write-count", value, 8'h02);

        spi_read8(32'h00000009, value);
        expect8("error-count", value, 8'h00);

        if (fail_count == 0) begin
            $display("PASS tb_spi_slave");
        end else begin
            $display("FAIL tb_spi_slave failures=%0d", fail_count);
            $finish(1);
        end
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_qspi_ila_sys;
    reg osc_20m = 1'b0;
    reg qspi_cs_n = 1'b1;
    reg qspi_sck = 1'b0;
    wire [3:0] qspi_dq;
    wire irq;

    reg [3:0] master_dq_out = 4'd0;
    reg [3:0] master_dq_oe = 4'd0;
    assign qspi_dq[0] = master_dq_oe[0] ? master_dq_out[0] : 1'bz;
    assign qspi_dq[1] = master_dq_oe[1] ? master_dq_out[1] : 1'bz;
    assign qspi_dq[2] = master_dq_oe[2] ? master_dq_out[2] : 1'bz;
    assign qspi_dq[3] = master_dq_oe[3] ? master_dq_out[3] : 1'bz;

    qspi_ila_sys_lq144_top dut (
        .osc_20m(osc_20m),
        .qspi_cs_n(qspi_cs_n),
        .qspi_sck(qspi_sck),
        .qspi_dq(qspi_dq),
        .irq(irq)
    );

    integer fail_count = 0;
    integer i;

`ifndef NO_VCD
    initial begin
        $dumpfile("reports/sim/qspi_ila_sys/tb_qspi_ila_sys.vcd");
        $dumpvars(0, tb_qspi_ila_sys);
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

    task qspi_sck_pulse;
        begin
            #500;
            qspi_sck = 1'b1;
            #500;
            qspi_sck = 1'b0;
            #500;
        end
    endtask

    task spi_xfer_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer bit_i;
        begin
            rx = 8'h00;
            master_dq_oe = 4'b0001;
            for (bit_i = 7; bit_i >= 0; bit_i = bit_i - 1) begin
                master_dq_out[0] = tx[bit_i];
                #500;
                qspi_sck = 1'b1;
                #500;
                rx[bit_i] = (qspi_dq[1] === 1'b1) ? 1'b1 : 1'b0;
                qspi_sck = 1'b0;
                #500;
            end
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] rx;
        begin
            qspi_cs_n = 1'b0;
            #500;
            spi_xfer_byte(8'h02, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            spi_xfer_byte(value, rx);
            #500;
            qspi_cs_n = 1'b1;
            master_dq_oe = 4'd0;
            master_dq_out = 4'd0;
            #3000;
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] rx;
        begin
            qspi_cs_n = 1'b0;
            #500;
            spi_xfer_byte(8'h03, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
            master_dq_oe = 4'd0;
            spi_xfer_byte(8'h00, value);
            #500;
            qspi_cs_n = 1'b1;
            master_dq_oe = 4'd0;
            master_dq_out = 4'd0;
            #3000;
        end
    endtask

    task qspi_cmd_addr;
        input [7:0] opcode;
        input [31:0] addr;
        reg [7:0] rx;
        begin
            spi_xfer_byte(opcode, rx);
            spi_xfer_byte(addr[31:24], rx);
            spi_xfer_byte(addr[23:16], rx);
            spi_xfer_byte(addr[15:8], rx);
            spi_xfer_byte(addr[7:0], rx);
        end
    endtask

    task qspi_write_burst8;
        input [31:0] addr;
        input integer count;
        input [8*16-1:0] data;
        integer byte_i;
        reg [7:0] b;
        begin
            qspi_cs_n = 1'b0;
            #500;
            qspi_cmd_addr(8'h32, addr);
            master_dq_oe = 4'b1111;
            for (byte_i = 0; byte_i < count; byte_i = byte_i + 1) begin
                b = data[8*(15-byte_i) +: 8];
                master_dq_out = b[7:4];
                qspi_sck_pulse();
                master_dq_out = b[3:0];
                qspi_sck_pulse();
            end
            #500;
            qspi_cs_n = 1'b1;
            master_dq_oe = 4'd0;
            master_dq_out = 4'd0;
            #3000;
        end
    endtask

    task qspi_read_burst8;
        input [31:0] addr;
        input integer count;
        output [8*16-1:0] data;
        integer byte_i;
        reg [3:0] hi;
        reg [3:0] lo;
        begin
            data = {128{1'b0}};
            qspi_cs_n = 1'b0;
            #500;
            qspi_cmd_addr(8'h6b, addr);
            master_dq_oe = 4'd0;
            for (byte_i = 0; byte_i < 8; byte_i = byte_i + 1) begin
                qspi_sck_pulse();
            end
            for (byte_i = 0; byte_i < count; byte_i = byte_i + 1) begin
                #500;
                qspi_sck = 1'b1;
                #500;
                hi = qspi_dq;
                qspi_sck = 1'b0;
                #500;
                #500;
                qspi_sck = 1'b1;
                #500;
                lo = qspi_dq;
                qspi_sck = 1'b0;
                #500;
                data[8*(15-byte_i) +: 8] = {hi, lo};
            end
            #500;
            qspi_cs_n = 1'b1;
            master_dq_oe = 4'd0;
            master_dq_out = 4'd0;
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

    reg [7:0] value8;
    reg [7:0] status;
    reg [7:0] trig_lo;
    reg [7:0] trig_hi;
    reg [8:0] trigger_addr;
    reg [127:0] burst_data;
    reg [31:0] ila_word;

    initial begin
        wait_sys(20);

        spi_read8(32'h00000000, value8);
        expect8("legacy id", value8, 8'ha7);

        spi_read8(32'h00000001, value8);
        expect8("legacy version", value8, 8'h20);

        spi_read8(32'h00000002, value8);
        expect8("legacy scratch initial", value8, 8'h5a);

        spi_write8(32'h00000002, 8'hc3);
        spi_read8(32'h00000002, value8);
        expect8("legacy scratch readback", value8, 8'hc3);

        qspi_write_burst8(32'h00000080, 8, 128'hde_ad_be_ef_01_23_45_67_00_00_00_00_00_00_00_00);
        qspi_read_burst8(32'h00000080, 8, burst_data);
        expect32_masked("quad burst word0", burst_data[127:96], 32'hffffffff, 32'hdeadbeef);
        expect32_masked("quad burst word1", burst_data[95:64], 32'hffffffff, 32'h01234567);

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
        spi_write8(32'h00000030, trigger_addr[7:0]);
        spi_write8(32'h00000031, {7'd0, trigger_addr[8]});
        wait_sys(4);
        qspi_read_burst8(32'h00000032, 4, burst_data);
        ila_word = {burst_data[103:96], burst_data[111:104], burst_data[119:112], burst_data[127:120]};
        expect32_masked("quad ila trigger addr/data", ila_word, 32'h0000ffff, 32'h00000820);
        expect32_masked("quad ila trigger force", ila_word, 32'h00080000, 32'h00080000);

        if (fail_count == 0) begin
            $display("PASS tb_qspi_ila_sys");
        end else begin
            $display("FAIL tb_qspi_ila_sys failures=%0d", fail_count);
            $finish(1);
        end
        $finish;
    end
endmodule

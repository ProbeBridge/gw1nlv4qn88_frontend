`timescale 1ns / 1ps

module tb_pb_stage_a_lane4_lq144_top_20260711;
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
    reg [15:0] bypass_count;
    reg [15:0] osr8_count;

    always #10 osc_50m = ~osc_50m;

    pb_stage_a_lane4_lq144_top_20260711 #(
        .RESET_HOLD_CYCLES(4),
        .LOCK_STABLE_CYCLES(8)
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

    task wait_pll_ready;
        integer i;
        begin
            for (i = 0; i < 16; i = i + 1) begin
                spi_read8(32'h00000003, rd);
                if ((rd & 8'h05) == 8'h01) begin
                    disable wait_pll_ready;
                end
            end
            if ((rd & 8'h05) != 8'h01) begin
                $fatal(1, "FAIL PLL status not ready, last 0x%02x", rd);
            end
        end
    endtask

    task read_count0;
        output [15:0] value;
        reg [7:0] lo;
        reg [7:0] hi;
        begin
            spi_read8(32'h00000020, lo);
            spi_read8(32'h00000021, hi);
            value = {hi, lo};
        end
    endtask

    initial begin
        repeat (20) @(posedge osc_50m);

        expect_spi(32'h00000000, 8'ha8);
        expect_spi(32'h00000001, 8'h33);
        wait_pll_ready();

        spi_write8(32'h00000005, 8'h01);
        spi_write8(32'h00000004, 8'h01);
        #2000;
        spi_write8(32'h00000004, 8'h00);
        read_count0(bypass_count);
        if (bypass_count < 16'd100) begin
            $fatal(1, "FAIL bypass count too small: %0d", bypass_count);
        end

        spi_write8(32'h00000004, 8'h07);
        #2000;
        spi_write8(32'h00000004, 8'h00);
        read_count0(osr8_count);
        if (osr8_count < 16'd10) begin
            $fatal(1, "FAIL OSR8 count too small: %0d", osr8_count);
        end
        if (bypass_count <= osr8_count) begin
            $fatal(1, "FAIL bypass count should exceed OSR8 count in top smoke bypass=%0d osr8=%0d", bypass_count, osr8_count);
        end
        expect_spi(32'h00000022, 8'h55);

        spi_write8(32'h00000004, 8'h03);
        expect_spi(32'h00000003, 8'h09);
        expect_spi(32'h00000023, 8'h02);

        $display("PASS tb_pb_stage_a_lane4_lq144_top_20260711 bypass_count=%0d osr8_count=%0d", bypass_count, osr8_count);
        $finish;
    end
endmodule

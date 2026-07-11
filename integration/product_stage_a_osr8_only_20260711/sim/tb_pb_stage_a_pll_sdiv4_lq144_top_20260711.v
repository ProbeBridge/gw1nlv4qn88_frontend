`timescale 1ns / 1ps

module tb_pb_stage_a_pll_sdiv4_lq144_top_20260711;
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

    always #10 osc_50m = ~osc_50m;

    pb_stage_a_pll_sdiv4_lq144_top_20260711 #(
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

    initial begin
        repeat (20) @(posedge osc_50m);

        expect_spi(32'h00000000, 8'ha8);
        expect_spi(32'h00000001, 8'h32);
        expect_spi(32'h00000015, 8'h04);

        spi_write8(32'h00000014, 8'h09);
        spi_write8(32'h00000010, 8'h3f);
        spi_write8(32'h00000011, 8'h38);
        spi_write8(32'h00000012, 8'h3f);
        spi_write8(32'h00000013, 8'h01);
        wait_pll_ready();

        expect_spi(32'h00000014, 8'h09);
        expect_spi(32'h00000010, 8'h3f);
        expect_spi(32'h00000011, 8'h38);
        expect_spi(32'h00000012, 8'h3f);
        expect_spi(32'h00000013, 8'h00);

        spi_write8(32'h00000014, 8'h0c);
        spi_write8(32'h00000010, 8'h3f);
        spi_write8(32'h00000011, 8'h3c);
        spi_write8(32'h00000012, 8'h3e);
        spi_write8(32'h00000013, 8'h01);
        wait_pll_ready();
        expect_spi(32'h00000014, 8'h0c);
        expect_spi(32'h00000011, 8'h3c);
        expect_spi(32'h00000012, 8'h3e);

        $display("PASS tb_pb_stage_a_pll_sdiv4_lq144_top_20260711");
        $finish;
    end
endmodule

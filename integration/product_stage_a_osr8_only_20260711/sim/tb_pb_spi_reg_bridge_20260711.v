`timescale 1ns / 1ps

module tb_pb_spi_reg_bridge_20260711;
    reg sys_clk = 1'b0;
    reg sys_reset = 1'b1;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;

    wire spi_miso;
    wire spi_miso_dbg;
    wire irq;
    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    reg  [7:0] sys_rdata;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;

    reg [7:0] scratch = 8'h00;
    reg [7:0] rd;

    always #10 sys_clk = ~sys_clk;

    pb_spi_reg_bridge_20260711 dut (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    always @* begin
        case (sys_addr)
            8'h00: sys_rdata = 8'hc5;
            8'h01: sys_rdata = 8'h11;
            8'h02: sys_rdata = scratch;
            default: sys_rdata = 8'he5;
        endcase
    end

    always @(posedge sys_clk) begin
        if (sys_wr_en && (sys_addr == 8'h02)) begin
            scratch <= sys_wdata;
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
            #1500;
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

    initial begin
        repeat (5) @(posedge sys_clk);
        sys_reset = 1'b0;
        repeat (5) @(posedge sys_clk);

        spi_read8(32'h00000000, rd);
        if (rd !== 8'hc5) begin
            $display("FAIL read VERSION got 0x%02x", rd);
            $finish;
        end

        spi_write8(32'h00000002, 8'h5a);
        spi_read8(32'h00000002, rd);
        if (rd !== 8'h5a) begin
            $display("FAIL scratch readback got 0x%02x", rd);
            $finish;
        end

        spi_read8(32'h00000123, rd);
        if (rd !== 8'he5) begin
            $display("FAIL default read got 0x%02x", rd);
            $finish;
        end

        $display("PASS tb_pb_spi_reg_bridge_20260711 version=0x%02x scratch=0x%02x default=0x%02x",
                 8'hc5, scratch, rd);
        $finish;
    end
endmodule

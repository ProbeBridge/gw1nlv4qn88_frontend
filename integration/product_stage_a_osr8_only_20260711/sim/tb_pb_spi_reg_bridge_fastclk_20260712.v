`timescale 1ns / 1ps

module tb_pb_spi_reg_bridge_fastclk_20260712;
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
    wire sys_burst_start;
    wire sys_burst_take;
    wire sys_burst_abort;
    wire [6:0] sys_burst_length;
    reg [7:0] sys_burst_data = 8'h30;
    reg sys_burst_valid = 1'b1;

    reg [7:0] scratch = 8'h00;
    reg [7:0] rd;
    reg prev_wr_en = 1'b0;
    reg prev_rd_en = 1'b0;
    integer wr_count = 0;
    integer rd_count = 0;
    integer burst_take_count = 0;
    integer burst_abort_count = 0;
    integer i;
    time spi_half_period;

    always #6.25 sys_clk = ~sys_clk;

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
        .sys_burst_start(sys_burst_start),
        .sys_burst_take(sys_burst_take),
        .sys_burst_abort(sys_burst_abort),
        .sys_burst_length(sys_burst_length),
        .sys_burst_data(sys_burst_data),
        .sys_burst_valid(sys_burst_valid),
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
        if (sys_wr_en && prev_wr_en) begin
            $fatal(1, "FAIL sys_wr_en wider than one sys_clk cycle");
        end
        if (sys_rd_en && prev_rd_en) begin
            $fatal(1, "FAIL sys_rd_en wider than one sys_clk cycle");
        end

        prev_wr_en <= sys_wr_en;
        prev_rd_en <= sys_rd_en;
        if (sys_wr_en) begin
            wr_count <= wr_count + 1;
            if (sys_addr == 8'h02) begin
                scratch <= sys_wdata;
            end
        end
        if (sys_rd_en) begin
            rd_count <= rd_count + 1;
        end
        if (sys_burst_start) begin
            sys_burst_data <= 8'h30;
            burst_take_count <= 0;
        end else if (sys_burst_take) begin
            sys_burst_data <= sys_burst_data + 8'd1;
            burst_take_count <= burst_take_count + 1;
        end
        if (sys_burst_abort) begin
            burst_abort_count <= burst_abort_count + 1;
        end
    end

    task spi_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer bit_index;
        begin
            rx = 8'h00;
            for (bit_index = 7; bit_index >= 0; bit_index = bit_index - 1) begin
                spi_mosi = tx[bit_index];
                #(spi_half_period);
                spi_sck = 1'b1;
                #1;
                if ((spi_miso !== 1'b0) && (spi_miso !== 1'b1)) begin
                    $fatal(1, "FAIL MISO unknown at SCK rising edge");
                end
                rx = {rx[6:0], spi_miso};
                #(spi_half_period - 1);
                spi_sck = 1'b0;
                #(spi_half_period);
            end
        end
    endtask

    task spi_abort_burst_header;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #(spi_half_period);
            spi_byte(8'h0b, tmp);
            spi_byte(8'h00, tmp);
            spi_cs_n = 1'b1;
            #(4 * spi_half_period);
            if (burst_abort_count != 1) begin
                $fatal(1, "FAIL aborted burst header count=%0d",
                       burst_abort_count);
            end
        end
    endtask

    task spi_expect_burst16;
        reg [7:0] tmp;
        integer byte_number;
        begin
            spi_cs_n = 1'b0;
            #(spi_half_period);
            spi_byte(8'h0b, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(8'h00, tmp);
            spi_byte(8'h10, tmp);
            for (byte_number = 0; byte_number < 16; byte_number = byte_number + 1) begin
                spi_byte(8'h00, tmp);
                if (tmp !== (8'h30 + byte_number)) begin
                    $fatal(1, "FAIL burst byte=%0d expected=%02x got=%02x",
                           byte_number, 8'h30 + byte_number, tmp);
                end
            end
            #(spi_half_period);
            spi_cs_n = 1'b1;
            #(spi_half_period);
            if (sys_burst_length !== 7'd16) begin
                $fatal(1, "FAIL burst length expected=16 got=%0d", sys_burst_length);
            end
            if (burst_take_count != 16) begin
                $fatal(1, "FAIL burst take count expected=16 got=%0d",
                       burst_take_count);
            end
        end
    endtask

    task spi_read8;
        input [31:0] addr;
        output [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #(spi_half_period);
            spi_byte(8'h03, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(8'h00, value);
            #(spi_half_period);
            spi_cs_n = 1'b1;
            #(spi_half_period);
        end
    endtask

    task spi_write8;
        input [31:0] addr;
        input [7:0] value;
        reg [7:0] tmp;
        begin
            spi_cs_n = 1'b0;
            #(spi_half_period);
            spi_byte(8'h02, tmp);
            spi_byte(addr[31:24], tmp);
            spi_byte(addr[23:16], tmp);
            spi_byte(addr[15:8], tmp);
            spi_byte(addr[7:0], tmp);
            spi_byte(value, tmp);
            #(spi_half_period);
            spi_cs_n = 1'b1;
            #(spi_half_period);
        end
    endtask

    task expect_read;
        input [31:0] addr;
        input [7:0] expected;
        begin
            spi_read8(addr, rd);
            if (rd !== expected) begin
                $fatal(1, "FAIL SPI read addr=%08x expected=%02x got=%02x",
                       addr, expected, rd);
            end
        end
    endtask

    initial begin
        repeat (8) @(posedge sys_clk);
        sys_reset = 1'b0;
        repeat (8) @(posedge sys_clk);

        // Project default and SDC rate: 1 MHz mode 0.
        spi_half_period = 500ns;
        #3;
        expect_read(32'h00000000, 8'hc5);
        spi_write8(32'h00000002, 8'h5a);
        expect_read(32'h00000002, 8'h5a);
        expect_read(32'h00000123, 8'he5);

        // Keep margin for the two-flop synchronizers while covering a
        // practical rate ten times higher than the current project default.
        spi_half_period = 50ns;
        #7;
        spi_write8(32'h00000002, 8'ha6);
        expect_read(32'h00000002, 8'ha6);
        expect_read(32'h00000001, 8'h11);
        expect_read(32'habcdef23, 8'he5);
        spi_abort_burst_header();
        spi_expect_burst16();

        // Deasserting CS in the middle of a command must discard it.
        #5;
        spi_cs_n = 1'b0;
        #(spi_half_period);
        spi_byte(8'h02, rd);
        for (i = 7; i >= 5; i = i - 1) begin
            spi_mosi = i[0];
            #(spi_half_period);
            spi_sck = 1'b1;
            #(spi_half_period);
            spi_sck = 1'b0;
            #(spi_half_period);
        end
        spi_cs_n = 1'b1;
        #(4 * spi_half_period);
        expect_read(32'h00000000, 8'hc5);

        repeat (4) @(posedge sys_clk);
        if ((wr_count != 2) || (rd_count != 7)) begin
            $fatal(1, "FAIL request counts writes=%0d reads=%0d",
                   wr_count, rd_count);
        end
        if ((dbg_sys_wr_toggle !== 1'b0) ||
            (dbg_sys_rd_toggle !== 1'b1) ||
            (dbg_spi_req_toggle !== 1'b1) || (irq !== 1'b1)) begin
            $fatal(1, "FAIL transaction toggle outputs");
        end

        $display("PASS tb_pb_spi_reg_bridge_fastclk_20260712 1MHz+10MHz+burst aborts=%0d writes=%0d reads=%0d",
                 burst_abort_count, wr_count, rd_count);
        $finish;
    end
endmodule

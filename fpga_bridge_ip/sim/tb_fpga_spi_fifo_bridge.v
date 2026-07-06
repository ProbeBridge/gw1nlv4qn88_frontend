`timescale 1ns/1ps

module tb_fpga_spi_fifo_bridge;
    localparam integer FIFO_ADDR_BITS = 11;
    localparam integer FIFO_DEPTH = (1 << FIFO_ADDR_BITS);
    localparam real SPI_HALF_NS = 6.25;

    reg reset;
    reg sys_clk;
    reg spi_sck;
    reg spi_cs_n;
    reg spi_mosi;
    wire spi_miso;

    reg rx_rd_en;
    wire [7:0] rx_rd_data;
    wire rx_rd_valid;
    wire rx_empty;
    wire [FIFO_ADDR_BITS:0] rx_level;

    reg tx_wr_en;
    reg [7:0] tx_wr_data;
    wire tx_full;
    wire [FIFO_ADDR_BITS:0] tx_space;

    wire rx_overflow;
    wire tx_underflow;

    integer i;
    reg [7:0] tmp;
    reg [7:0] status_bytes [0:7];
    reg [15:0] rx_space;
    reg [15:0] tx_level;
    reg [7:0] got;

    fpga_spi_fifo_bridge #(
        .FIFO_ADDR_BITS(FIFO_ADDR_BITS)
    ) dut (
        .reset(reset),
        .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .sys_clk(sys_clk),
        .rx_rd_en(rx_rd_en),
        .rx_rd_data(rx_rd_data),
        .rx_rd_valid(rx_rd_valid),
        .rx_empty(rx_empty),
        .rx_level(rx_level),
        .tx_wr_en(tx_wr_en),
        .tx_wr_data(tx_wr_data),
        .tx_full(tx_full),
        .tx_space(tx_space),
        .rx_overflow(rx_overflow),
        .tx_underflow(tx_underflow)
    );

    initial begin
        sys_clk = 1'b0;
        forever #5 sys_clk = ~sys_clk;
    end

`ifdef DEBUG_SPI_FIFO_TB
    always @(posedge spi_sck) begin
        if (!spi_cs_n && dut.bit_count == 3'd7) begin
            $display("spi byte %02x state=%0d wr_rem=%0d at %0t",
                     dut.rx_byte, dut.state, dut.write_remaining, $time);
        end
        if (dut.rx_wr_en) begin
            $display("spi rx write %02x at %0t", dut.rx_wr_data, $time);
        end
    end
`endif

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $fatal(1);
        end
    endtask

    task spi_select;
        begin
            spi_sck = 1'b0;
            spi_mosi = 1'b0;
            spi_cs_n = 1'b0;
            #(SPI_HALF_NS * 2.0);
        end
    endtask

    task spi_deselect;
        begin
            spi_sck = 1'b0;
            spi_mosi = 1'b0;
            #(SPI_HALF_NS * 2.0);
            spi_cs_n = 1'b1;
            #(SPI_HALF_NS * 6.0);
        end
    endtask

    task spi_byte;
        input [7:0] din;
        output [7:0] dout;
        integer bit_index;
        begin
            dout = 8'd0;
            for (bit_index = 7; bit_index >= 0; bit_index = bit_index - 1) begin
                spi_mosi = din[bit_index];
                #(SPI_HALF_NS);
                dout = {dout[6:0], spi_miso};
                spi_sck = 1'b1;
                #(SPI_HALF_NS);
                spi_sck = 1'b0;
                #(SPI_HALF_NS);
            end
        end
    endtask

    task read_status;
        begin
            spi_select();
            spi_byte(8'h05, tmp);
            for (i = 0; i < 8; i = i + 1) begin
                spi_byte(8'h00, status_bytes[i]);
            end
            spi_deselect();

            if (status_bytes[0] !== 8'ha5) begin
                $display("status bytes: %02x %02x %02x %02x %02x %02x %02x %02x",
                         status_bytes[0], status_bytes[1], status_bytes[2], status_bytes[3],
                         status_bytes[4], status_bytes[5], status_bytes[6], status_bytes[7]);
                fail("bad STATUS magic");
            end
            rx_space = {status_bytes[3], status_bytes[2]};
            tx_level = {status_bytes[5], status_bytes[4]};
        end
    endtask

    task wait_status_tx_at_least;
        input [15:0] required;
        integer tries;
        begin
            for (tries = 0; tries < 20; tries = tries + 1) begin
                read_status();
                if (tx_level >= required) begin
                    tries = 20;
                end
            end
            if (tx_level < required) begin
                fail("TX level did not reach required value");
            end
        end
    endtask

    task wait_status_rx_space_at_least;
        input [15:0] required;
        integer tries;
        begin
            for (tries = 0; tries < 20; tries = tries + 1) begin
                read_status();
                if (rx_space >= required) begin
                    tries = 20;
                end
            end
            if (rx_space < required) begin
                fail("RX space did not reach required value");
            end
        end
    endtask

    task app_write_tx;
        input [7:0] value;
        begin
            while (tx_full) begin
                @(posedge sys_clk);
            end
            @(posedge sys_clk);
            tx_wr_data <= value;
            tx_wr_en <= 1'b1;
            @(posedge sys_clk);
            tx_wr_en <= 1'b0;
            tx_wr_data <= 8'd0;
        end
    endtask

    task app_read_rx;
        output [7:0] value;
        integer waits;
        begin
            waits = 0;
            while (rx_empty && waits < 2000) begin
                waits = waits + 1;
                @(posedge sys_clk);
            end
            if (rx_empty) begin
                $display("rx_level=%0d rx_space=%0d status_flags=%02x", rx_level, rx_space, status_bytes[1]);
                fail("RX app read timeout");
            end
            rx_rd_en = 1'b1;
            @(posedge sys_clk);
            rx_rd_en = 1'b0;
            #1;
            value = rx_rd_data;
            if (!rx_rd_valid) begin
                fail("RX rd_valid missing");
            end
            @(posedge sys_clk);
        end
    endtask

    task spi_write_rx_5;
        begin
            spi_select();
            spi_byte(8'h11, tmp);
            spi_byte(8'd5, tmp);
            spi_byte(8'd0, tmp);
            spi_byte(8'h10, tmp);
            spi_byte(8'h11, tmp);
            spi_byte(8'h12, tmp);
            spi_byte(8'h13, tmp);
            spi_byte(8'h14, tmp);
            spi_deselect();
        end
    endtask

    task spi_read_tx_6;
        reg [7:0] data [0:5];
        begin
            spi_select();
            spi_byte(8'h12, tmp);
            spi_byte(8'd6, tmp);
            spi_byte(8'd0, tmp);
            spi_byte(8'h00, tmp);
            for (i = 0; i < 6; i = i + 1) begin
                spi_byte(8'h00, data[i]);
            end
            spi_deselect();

            if (data[0] !== 8'ha1 || data[1] !== 8'ha2 || data[2] !== 8'ha3 ||
                data[3] !== 8'ha4 || data[4] !== 8'ha5 || data[5] !== 8'ha6) begin
                $display("read data: %02x %02x %02x %02x %02x %02x",
                         data[0], data[1], data[2], data[3], data[4], data[5]);
                fail("READ_TX data mismatch");
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_spi_fifo_bridge.vcd");
        $dumpvars(0, tb_fpga_spi_fifo_bridge);
`endif

        reset = 1'b1;
        spi_sck = 1'b0;
        spi_cs_n = 1'b1;
        spi_mosi = 1'b0;
        rx_rd_en = 1'b0;
        tx_wr_en = 1'b0;
        tx_wr_data = 8'd0;

        repeat (10) @(posedge sys_clk);
        reset = 1'b0;
        repeat (10) @(posedge sys_clk);

        read_status();
        if (rx_space !== FIFO_DEPTH[15:0]) begin
            $display("rx_space=%0d expected=%0d", rx_space, FIFO_DEPTH);
            fail("initial RX space mismatch");
        end
        if (tx_level !== 16'd0) begin
            fail("initial TX level mismatch");
        end

        app_write_tx(8'ha1);
        app_write_tx(8'ha2);
        app_write_tx(8'ha3);
        app_write_tx(8'ha4);
        app_write_tx(8'ha5);
        app_write_tx(8'ha6);
        repeat (10) @(posedge sys_clk);

        wait_status_tx_at_least(16'd6);
        spi_read_tx_6();

        wait_status_rx_space_at_least(16'd5);
        spi_write_rx_5();
        repeat (20) @(posedge sys_clk);

        for (i = 0; i < 5; i = i + 1) begin
            app_read_rx(got);
            if (got !== (8'h10 + i[7:0])) begin
                $display("rx[%0d]=%02x", i, got);
                fail("WRITE_RX payload mismatch");
            end
        end

        repeat (20) @(posedge sys_clk);
        read_status();
        if (rx_overflow || tx_underflow || status_bytes[6] != 8'd0) begin
            $display("flags=%02x sticky=%02x rx_overflow=%0d tx_underflow=%0d",
                     status_bytes[1], status_bytes[6], rx_overflow, tx_underflow);
            fail("unexpected sticky error");
        end

        $display("PASS tb_fpga_spi_fifo_bridge rx_space=%0d tx_level=%0d", rx_space, tx_level);
        $finish;
    end
endmodule

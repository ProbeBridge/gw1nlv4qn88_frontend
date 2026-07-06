`timescale 1ns/1ps

module fpga_spi_fifo_bridge #(
    parameter integer FIFO_ADDR_BITS = 11
) (
    input  wire       reset,

    input  wire       spi_sck,
    input  wire       spi_cs_n,
    input  wire       spi_mosi,
    output wire       spi_miso,

    input  wire       sys_clk,
    input  wire       rx_rd_en,
    output wire [7:0] rx_rd_data,
    output wire       rx_rd_valid,
    output wire       rx_empty,
    output wire [FIFO_ADDR_BITS:0] rx_level,

    input  wire       tx_wr_en,
    input  wire [7:0] tx_wr_data,
    output wire       tx_full,
    output wire [FIFO_ADDR_BITS:0] tx_space,

    output wire       rx_overflow,
    output wire       tx_underflow
);
    localparam [7:0] OP_STATUS   = 8'h05;
    localparam [7:0] OP_WRITE_RX = 8'h11;
    localparam [7:0] OP_READ_TX  = 8'h12;

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_STATUS     = 4'd1;
    localparam [3:0] ST_WRITE_LEN0 = 4'd2;
    localparam [3:0] ST_WRITE_LEN1 = 4'd3;
    localparam [3:0] ST_WRITE_DATA = 4'd4;
    localparam [3:0] ST_READ_LEN0  = 4'd5;
    localparam [3:0] ST_READ_LEN1  = 4'd6;
    localparam [3:0] ST_READ_WAIT  = 4'd7;
    localparam [3:0] ST_READ_DATA  = 4'd8;

    wire rx_wr_full;
    wire [FIFO_ADDR_BITS:0] rx_wr_level;
    wire [FIFO_ADDR_BITS:0] rx_wr_space;
    wire rx_wr_en;
    wire [7:0] rx_wr_data;

    wire tx_rd_empty;
    wire [7:0] tx_rd_data;
    wire [FIFO_ADDR_BITS:0] tx_rd_level;
    wire [FIFO_ADDR_BITS:0] tx_wr_level;
    wire [FIFO_ADDR_BITS:0] tx_space_w;
    wire tx_rd_en;
    reg tx_rd_en_r;

    reg [7:0] rx_shift;
    reg [7:0] tx_shift;
    reg [2:0] bit_count;
    reg [3:0] state;
    reg [2:0] status_index;
    reg [7:0] len_low;
    reg [15:0] write_remaining;
    reg [15:0] read_remaining;
    reg rx_overflow_r;
    reg tx_underflow_r;
    reg tx_prefetch_valid;
    reg rx_wr_ready_r;
    reg tx_rd_ready_r;
    reg rx_wr_full_status_r;
    reg tx_rd_empty_status_r;
    reg [15:0] rx_space_status_r;
    reg [15:0] tx_level_status_r;

    wire [7:0] rx_byte = {rx_shift[6:0], spi_mosi};
    wire byte_done = !spi_cs_n && (bit_count == 3'd7);
    wire write_data_byte = byte_done && (state == ST_WRITE_DATA);
    wire [15:0] rx_space_status_live = {{(16-(FIFO_ADDR_BITS+1)){1'b0}}, rx_wr_space};
    wire [15:0] tx_level_status_live = {{(16-(FIFO_ADDR_BITS+1)){1'b0}}, tx_rd_level};

    assign spi_miso = spi_cs_n ? 1'bz : tx_shift[7];
    assign rx_overflow = rx_overflow_r;
    assign tx_underflow = tx_underflow_r;
    assign tx_space = tx_space_w;
    assign rx_wr_en = write_data_byte && rx_wr_ready_r;
    assign rx_wr_data = rx_byte;
    assign tx_rd_en = tx_rd_en_r;

    fpga_bridge_async_fifo #(
        .DATA_WIDTH(8),
        .ADDR_BITS(FIFO_ADDR_BITS)
    ) rx_fifo (
        .wr_clk(spi_sck),
        .rd_clk(sys_clk),
        .reset(reset),
        .wr_en(rx_wr_en),
        .wr_data(rx_wr_data),
        .full(rx_wr_full),
        .wr_level(rx_wr_level),
        .wr_space(rx_wr_space),
        .rd_en(rx_rd_en),
        .rd_data(rx_rd_data),
        .rd_valid(rx_rd_valid),
        .empty(rx_empty),
        .rd_level(rx_level)
    );

    fpga_bridge_async_fifo #(
        .DATA_WIDTH(8),
        .ADDR_BITS(FIFO_ADDR_BITS)
    ) tx_fifo (
        .wr_clk(sys_clk),
        .rd_clk(spi_sck),
        .reset(reset),
        .wr_en(tx_wr_en),
        .wr_data(tx_wr_data),
        .full(tx_full),
        .wr_level(tx_wr_level),
        .wr_space(tx_space_w),
        .rd_en(tx_rd_en),
        .rd_data(tx_rd_data),
        .rd_valid(),
        .empty(tx_rd_empty),
        .rd_level(tx_rd_level)
    );

    function [7:0] status_byte;
        input [2:0] index;
        begin
            case (index)
                3'd0: status_byte = 8'ha5;
                3'd1: status_byte = {4'd0, tx_underflow_r, rx_overflow_r, tx_rd_empty_status_r, rx_wr_full_status_r};
                3'd2: status_byte = rx_space_status_r[7:0];
                3'd3: status_byte = rx_space_status_r[15:8];
                3'd4: status_byte = tx_level_status_r[7:0];
                3'd5: status_byte = tx_level_status_r[15:8];
                3'd6: status_byte = {6'd0, tx_underflow_r, rx_overflow_r};
                default: status_byte = 8'h01;
            endcase
        end
    endfunction

    task load_tx_fifo_byte;
        begin
            if (!tx_prefetch_valid) begin
                tx_shift <= 8'h00;
            end else begin
                tx_shift <= tx_rd_data;
            end
        end
    endtask

    always @(posedge spi_sck or posedge reset or posedge spi_cs_n) begin
        if (reset) begin
            rx_shift <= 8'd0;
            tx_shift <= 8'd0;
            bit_count <= 3'd0;
            state <= ST_IDLE;
            status_index <= 3'd0;
            len_low <= 8'd0;
            write_remaining <= 16'd0;
            read_remaining <= 16'd0;
            rx_overflow_r <= 1'b0;
            tx_underflow_r <= 1'b0;
            tx_prefetch_valid <= 1'b0;
            rx_wr_ready_r <= 1'b0;
            tx_rd_ready_r <= 1'b0;
            rx_wr_full_status_r <= 1'b0;
            tx_rd_empty_status_r <= 1'b1;
            rx_space_status_r <= 16'd0;
            tx_level_status_r <= 16'd0;
            tx_rd_en_r <= 1'b0;
        end else if (spi_cs_n) begin
            rx_shift <= 8'd0;
            tx_shift <= 8'd0;
            bit_count <= 3'd0;
            state <= ST_IDLE;
            status_index <= 3'd0;
            len_low <= 8'd0;
            write_remaining <= 16'd0;
            read_remaining <= 16'd0;
            tx_prefetch_valid <= 1'b0;
            rx_wr_ready_r <= 1'b0;
            tx_rd_ready_r <= 1'b0;
            tx_rd_en_r <= 1'b0;
        end else begin
            rx_shift <= rx_byte;
            tx_rd_en_r <= 1'b0;
            rx_wr_ready_r <= !rx_wr_full;
            tx_rd_ready_r <= !tx_rd_empty;
            rx_wr_full_status_r <= rx_wr_full;
            tx_rd_empty_status_r <= tx_rd_empty;
            rx_space_status_r <= rx_space_status_live;
            tx_level_status_r <= tx_level_status_live;

            if (bit_count != 3'd7) begin
                bit_count <= bit_count + 3'd1;
                tx_shift <= {tx_shift[6:0], 1'b0};
            end else begin
                bit_count <= 3'd0;
                case (state)
                    ST_IDLE: begin
                        case (rx_byte)
                            OP_STATUS: begin
                                state <= ST_STATUS;
                                status_index <= 3'd0;
                                tx_shift <= status_byte(3'd0);
                            end
                            OP_WRITE_RX: begin
                                state <= ST_WRITE_LEN0;
                                tx_shift <= 8'h00;
                            end
                            OP_READ_TX: begin
                                state <= ST_READ_LEN0;
                                tx_shift <= 8'h00;
                            end
                            default: begin
                                state <= ST_IDLE;
                                tx_shift <= 8'h00;
                            end
                        endcase
                    end

                    ST_STATUS: begin
                        status_index <= status_index + 3'd1;
                        tx_shift <= status_byte(status_index + 3'd1);
                    end

                    ST_WRITE_LEN0: begin
                        len_low <= rx_byte;
                        state <= ST_WRITE_LEN1;
                        tx_shift <= 8'h00;
                    end

                    ST_WRITE_LEN1: begin
                        if ({rx_byte, len_low} == 16'd0) begin
                            write_remaining <= 16'd0;
                            state <= ST_IDLE;
                        end else begin
                            write_remaining <= {rx_byte, len_low};
                            state <= ST_WRITE_DATA;
                        end
                        tx_shift <= 8'h00;
                    end

                    ST_WRITE_DATA: begin
                        if (!rx_wr_ready_r) begin
                            rx_overflow_r <= 1'b1;
                        end

                        if (write_remaining <= 16'd1) begin
                            write_remaining <= 16'd0;
                            state <= ST_IDLE;
                        end else begin
                            write_remaining <= write_remaining - 16'd1;
                        end
                        tx_shift <= 8'h00;
                    end

                    ST_READ_LEN0: begin
                        len_low <= rx_byte;
                        state <= ST_READ_LEN1;
                        tx_shift <= 8'h00;
                    end

                    ST_READ_LEN1: begin
                        if ({rx_byte, len_low} == 16'd0) begin
                            read_remaining <= 16'd0;
                            state <= ST_IDLE;
                            tx_shift <= 8'h00;
                            tx_prefetch_valid <= 1'b0;
                        end else begin
                            read_remaining <= {rx_byte, len_low};
                            state <= ST_READ_WAIT;
                            tx_shift <= 8'h00;
                            tx_prefetch_valid <= tx_rd_ready_r;
                            if (!tx_rd_ready_r) begin
                                tx_underflow_r <= 1'b1;
                            end else begin
                                tx_rd_en_r <= 1'b1;
                            end
                        end
                    end

                    ST_READ_WAIT: begin
                        load_tx_fifo_byte();
                        read_remaining <= read_remaining - 16'd1;
                        state <= ST_READ_DATA;
                        if (read_remaining > 16'd1) begin
                            tx_prefetch_valid <= tx_rd_ready_r;
                            if (!tx_rd_ready_r) begin
                                tx_underflow_r <= 1'b1;
                            end else begin
                                tx_rd_en_r <= 1'b1;
                            end
                        end else begin
                            tx_prefetch_valid <= 1'b0;
                        end
                    end

                    ST_READ_DATA: begin
                        if (read_remaining == 16'd0) begin
                            state <= ST_IDLE;
                            tx_shift <= 8'h00;
                            tx_prefetch_valid <= 1'b0;
                        end else begin
                            load_tx_fifo_byte();
                            read_remaining <= read_remaining - 16'd1;
                            if (read_remaining > 16'd1) begin
                                tx_prefetch_valid <= tx_rd_ready_r;
                                if (!tx_rd_ready_r) begin
                                    tx_underflow_r <= 1'b1;
                                end else begin
                                    tx_rd_en_r <= 1'b1;
                                end
                            end else begin
                                tx_prefetch_valid <= 1'b0;
                            end
                        end
                    end

                    default: begin
                        state <= ST_IDLE;
                        tx_shift <= 8'h00;
                    end
                endcase
            end
        end
    end
endmodule

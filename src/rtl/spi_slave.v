`timescale 1ns / 1ps

module spi_slave (
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire spi_miso_dbg,
    output wire irq
);
    localparam OP_WRITE = 8'h02;
    localparam OP_READ  = 8'h03;

    reg [2:0] bit_count;
    reg [3:0] byte_index;
    reg [7:0] rx_shift;
    reg [7:0] tx_shift;
    reg [7:0] tx_pending;
    reg [7:0] opcode;
    reg [31:0] addr_reg;

    reg [7:0] write_count;
    reg [7:0] read_count;
    reg [7:0] error_count;
    reg [7:0] last_addr_lsb;
    reg [7:0] last_write_value;
    reg [7:0] last_opcode;
    reg [7:0] scratch_reg;
    reg [31:0] scratch_addr [0:7];
    reg [7:0] scratch_value [0:7];
    reg scratch_valid [0:7];
    reg irq_toggle;
    reg miso_q;

    wire [7:0] rx_byte_next = {rx_shift[6:0], spi_mosi};

    assign spi_miso = spi_cs_n ? 1'bz : miso_q;
    assign spi_miso_dbg = miso_q;
    assign irq = irq_toggle;

    integer init_i;
    initial begin
        for (init_i = 0; init_i < 8; init_i = init_i + 1) begin
            scratch_addr[init_i] = 32'h00000000;
            scratch_value[init_i] = 8'h00;
            scratch_valid[init_i] = 1'b0;
        end
        bit_count = 3'd0;
        byte_index = 4'd0;
        rx_shift = 8'h00;
        tx_shift = 8'h00;
        tx_pending = 8'h00;
        opcode = 8'h00;
        addr_reg = 32'h00000000;
        write_count = 8'h00;
        read_count = 8'h00;
        error_count = 8'h00;
        last_addr_lsb = 8'h00;
        last_write_value = 8'h00;
        last_opcode = 8'h00;
        scratch_reg = 8'h5a;
        irq_toggle = 1'b0;
        miso_q = 1'b0;
    end

    function [7:0] read_reg8;
        input [31:0] addr;
        reg [2:0] scratch_index;
        begin
            scratch_index = addr[2:0];
            case (addr)
                32'h00000000: read_reg8 = 8'ha5;
                32'h00000001: read_reg8 = 8'h01;
                32'h00000002: read_reg8 = scratch_reg;
                32'h00000003: read_reg8 = write_count;
                32'h00000004: read_reg8 = read_count;
                32'h00000005: read_reg8 = last_addr_lsb;
                32'h00000006: read_reg8 = last_write_value;
                32'h00000007: read_reg8 = last_opcode;
                32'h00000008: read_reg8 = {7'b0, irq_toggle};
                32'h00000009: read_reg8 = error_count;
                default: begin
                    if (scratch_valid[scratch_index] && (scratch_addr[scratch_index] == addr)) begin
                        read_reg8 = scratch_value[scratch_index];
                    end else begin
                        read_reg8 = 8'h00;
                    end
                end
            endcase
        end
    endfunction

    always @(posedge spi_sck or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            bit_count <= 3'd0;
            byte_index <= 4'd0;
            rx_shift <= 8'h00;
            tx_pending <= 8'h00;
        end else begin
            rx_shift <= rx_byte_next;

            if (bit_count == 3'd7) begin
                bit_count <= 3'd0;

                case (byte_index)
                    4'd0: begin
                        opcode <= rx_byte_next;
                        last_opcode <= rx_byte_next;
                        tx_pending <= 8'h00;
                    end
                    4'd1: begin
                        addr_reg[31:24] <= rx_byte_next;
                    end
                    4'd2: begin
                        addr_reg[23:16] <= rx_byte_next;
                    end
                    4'd3: begin
                        addr_reg[15:8] <= rx_byte_next;
                    end
                    4'd4: begin
                        addr_reg[7:0] <= rx_byte_next;
                        last_addr_lsb <= rx_byte_next;
                        tx_pending <= (opcode == OP_READ) ? read_reg8({addr_reg[31:8], rx_byte_next}) : 8'h00;
                    end
                    4'd5: begin
                        if (opcode == OP_WRITE) begin
                            if (addr_reg == 32'h00000002) begin
                                scratch_reg <= rx_byte_next;
                            end else if (addr_reg > 32'h00000009) begin
                                scratch_addr[addr_reg[2:0]] <= addr_reg;
                                scratch_value[addr_reg[2:0]] <= rx_byte_next;
                                scratch_valid[addr_reg[2:0]] <= 1'b1;
                            end
                            last_write_value <= rx_byte_next;
                            write_count <= write_count + 8'd1;
                            irq_toggle <= ~irq_toggle;
                        end else if (opcode == OP_READ) begin
                            read_count <= read_count + 8'd1;
                            irq_toggle <= ~irq_toggle;
                        end else begin
                            error_count <= error_count + 8'd1;
                        end
                    end
                    default: begin
                        error_count <= error_count + 8'd1;
                    end
                endcase

                if (byte_index != 4'hf) begin
                    byte_index <= byte_index + 4'd1;
                end
            end else begin
                bit_count <= bit_count + 3'd1;
            end
        end
    end

    always @(negedge spi_sck or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            tx_shift <= 8'h00;
            miso_q <= 1'b0;
        end else if ((byte_index == 4'd5) && (bit_count == 3'd0)) begin
            tx_shift <= {tx_pending[6:0], 1'b0};
            miso_q <= tx_pending[7];
        end else if (byte_index == 4'd5) begin
            tx_shift <= {tx_shift[6:0], 1'b0};
            miso_q <= tx_shift[7];
        end else begin
            tx_shift <= 8'h00;
            miso_q <= 1'b0;
        end
    end
endmodule

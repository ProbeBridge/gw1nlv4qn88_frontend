`timescale 1ns / 1ps

module spi_reg_bridge (
    input  wire        sys_clk,
    input  wire        sys_reset,

    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output wire        spi_miso,
    output wire        spi_miso_dbg,
    output wire        irq,

    output reg         sys_wr_en,
    output reg         sys_rd_en,
    output reg  [31:0] sys_addr,
    output reg  [7:0]  sys_wdata,
    input  wire [7:0]  sys_rdata,

    output wire        dbg_spi_req_toggle,
    output reg         dbg_sys_wr_toggle,
    output reg         dbg_sys_rd_toggle
);
    localparam [7:0] OP_WRITE = 8'h02;
    localparam [7:0] OP_READ  = 8'h03;

    reg [2:0] bit_count;
    reg [3:0] byte_index;
    reg [7:0] rx_shift;
    reg [7:0] tx_shift;
    reg [7:0] opcode;
    reg [31:0] addr_reg;
    reg miso_q;
    reg irq_toggle;

    reg        spi_req_toggle;
    reg [7:0]  spi_req_opcode;
    reg [31:0] spi_req_addr;
    reg [7:0]  spi_req_wdata;
    reg        spi_ack_seen_toggle;

    reg req_meta;
    reg req_sync;
    reg req_last;
    reg rd_pending;
    reg sys_ack_toggle;
    reg [7:0] sys_resp_data;

    wire [7:0] rx_byte_next = {rx_shift[6:0], spi_mosi};
    wire [31:0] addr_next = {addr_reg[31:8], rx_byte_next};

    assign spi_miso = spi_cs_n ? 1'b1 : miso_q;
    assign spi_miso_dbg = miso_q;
    assign irq = irq_toggle;
    assign dbg_spi_req_toggle = spi_req_toggle;

    initial begin
        bit_count = 3'd0;
        byte_index = 4'd0;
        rx_shift = 8'd0;
        tx_shift = 8'd0;
        opcode = 8'd0;
        addr_reg = 32'd0;
        miso_q = 1'b1;
        irq_toggle = 1'b0;
        spi_req_toggle = 1'b0;
        spi_req_opcode = 8'd0;
        spi_req_addr = 32'd0;
        spi_req_wdata = 8'd0;
        spi_ack_seen_toggle = 1'b0;
        req_meta = 1'b0;
        req_sync = 1'b0;
        req_last = 1'b0;
        rd_pending = 1'b0;
        sys_ack_toggle = 1'b0;
        sys_resp_data = 8'd0;
        sys_wr_en = 1'b0;
        sys_rd_en = 1'b0;
        sys_addr = 32'd0;
        sys_wdata = 8'd0;
        dbg_sys_wr_toggle = 1'b0;
        dbg_sys_rd_toggle = 1'b0;
    end

    always @(posedge spi_sck or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            bit_count <= 3'd0;
            byte_index <= 4'd0;
            rx_shift <= 8'd0;
        end else begin
            rx_shift <= rx_byte_next;

            if (bit_count == 3'd7) begin
                bit_count <= 3'd0;

                case (byte_index)
                    4'd0: begin
                        opcode <= rx_byte_next;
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
                        if (opcode == OP_READ) begin
                            spi_req_opcode <= OP_READ;
                            spi_req_addr <= addr_next;
                            spi_req_wdata <= 8'd0;
                            spi_req_toggle <= ~spi_req_toggle;
                            irq_toggle <= ~irq_toggle;
                        end
                    end
                    4'd5: begin
                        if (opcode == OP_WRITE) begin
                            spi_req_opcode <= OP_WRITE;
                            spi_req_addr <= addr_reg;
                            spi_req_wdata <= rx_byte_next;
                            spi_req_toggle <= ~spi_req_toggle;
                            irq_toggle <= ~irq_toggle;
                        end
                    end
                    default: begin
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
            tx_shift <= 8'd0;
            miso_q <= 1'b1;
        end else if ((byte_index == 4'd5) && (bit_count == 3'd0)) begin
            if (sys_ack_toggle != spi_ack_seen_toggle) begin
                spi_ack_seen_toggle <= sys_ack_toggle;
                tx_shift <= {sys_resp_data[6:0], 1'b0};
                miso_q <= sys_resp_data[7];
            end else begin
                tx_shift <= 8'hdc;
                miso_q <= 1'b1;
            end
        end else if (byte_index == 4'd5) begin
            tx_shift <= {tx_shift[6:0], 1'b0};
            miso_q <= tx_shift[7];
        end else begin
            tx_shift <= 8'd0;
            miso_q <= 1'b0;
        end
    end

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            req_meta <= 1'b0;
            req_sync <= 1'b0;
            req_last <= 1'b0;
            rd_pending <= 1'b0;
            sys_ack_toggle <= 1'b0;
            sys_resp_data <= 8'd0;
            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            sys_addr <= 32'd0;
            sys_wdata <= 8'd0;
            dbg_sys_wr_toggle <= 1'b0;
            dbg_sys_rd_toggle <= 1'b0;
        end else begin
            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            req_meta <= spi_req_toggle;
            req_sync <= req_meta;

            if (rd_pending) begin
                sys_resp_data <= sys_rdata;
                sys_ack_toggle <= ~sys_ack_toggle;
                rd_pending <= 1'b0;
            end

            if (req_sync != req_last) begin
                req_last <= req_sync;
                sys_addr <= spi_req_addr;
                sys_wdata <= spi_req_wdata;
                if (spi_req_opcode == OP_WRITE) begin
                    sys_wr_en <= 1'b1;
                    dbg_sys_wr_toggle <= ~dbg_sys_wr_toggle;
                end else if (spi_req_opcode == OP_READ) begin
                    sys_rd_en <= 1'b1;
                    rd_pending <= 1'b1;
                    dbg_sys_rd_toggle <= ~dbg_sys_rd_toggle;
                end else begin
                    sys_resp_data <= 8'he0;
                    sys_ack_toggle <= ~sys_ack_toggle;
                end
            end
        end
    end
endmodule

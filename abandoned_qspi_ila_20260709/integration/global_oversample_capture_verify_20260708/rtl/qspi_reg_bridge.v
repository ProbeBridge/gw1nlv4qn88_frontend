`timescale 1ns / 1ps

module qspi_reg_bridge (
    input  wire        sys_clk,
    input  wire        sys_reset,

    input  wire        qspi_cs_n,
    input  wire        qspi_sck,
    inout  wire [3:0]  qspi_dq,
    output wire        irq,

    output reg         sys_wr_en,
    output reg         sys_rd_en,
    output reg  [31:0] sys_addr,
    output reg  [7:0]  sys_wdata,
    input  wire [7:0]  sys_rdata,

    output wire        dbg_qspi_req_toggle,
    output reg         dbg_sys_wr_toggle,
    output reg         dbg_sys_rd_toggle,
    output wire [3:0]  dbg_dq_in,
    output wire [3:0]  dbg_dq_out,
    output wire [3:0]  dbg_dq_oe,
    output wire [7:0]  dbg_opcode,
    output wire [3:0]  dbg_state
);
    localparam [7:0] OP_WRITE      = 8'h02;
    localparam [7:0] OP_READ       = 8'h03;
    localparam [7:0] OP_QUAD_WRITE = 8'h32;
    localparam [7:0] OP_QUAD_READ  = 8'h6b;

    localparam [3:0] ST_CMD_ADDR    = 4'd0;
    localparam [3:0] ST_SPI_WRITE   = 4'd1;
    localparam [3:0] ST_SPI_READ    = 4'd2;
    localparam [3:0] ST_QUAD_WRITE  = 4'd3;
    localparam [3:0] ST_QUAD_DUMMY  = 4'd4;
    localparam [3:0] ST_QUAD_READ   = 4'd5;
    localparam [3:0] ST_IGNORE      = 4'd15;

    reg [3:0] state;
    reg [2:0] bit_count;
    reg [3:0] byte_index;
    reg [7:0] rx_shift;
    reg [7:0] opcode;
    reg [31:0] addr_reg;
    reg [31:0] qwr_addr;
    reg [31:0] qrd_next_addr;
    reg [3:0] qwr_hi_nibble;
    reg qwr_low_phase;
    reg [3:0] dummy_count;
    reg qrd_drive_low_phase;

    reg [3:0] dq_out_q;
    reg [3:0] dq_oe_q;
    reg irq_toggle;

    reg wr_req_toggle;
    reg [31:0] wr_req_addr;
    reg [7:0] wr_req_data;
    reg rd_req_toggle;
    reg [31:0] rd_req_addr;

    reg wr_req_meta;
    reg wr_req_sync;
    reg wr_req_last;
    reg rd_req_meta;
    reg rd_req_sync;
    reg rd_req_last;
    reg rd_pending;
    reg rd_ack_toggle;
    reg [7:0] rd_resp_data;

    reg rd_ack_seen;
    reg [7:0] rd_byte_q;
    reg [7:0] rd_next_byte_q;
    reg rd_next_valid;

    wire [3:0] dq_in = qspi_dq;
    wire [7:0] rx_byte_next = {rx_shift[6:0], dq_in[0]};
    wire [31:0] addr_next = {addr_reg[31:8], rx_byte_next};

    assign qspi_dq[0] = dq_oe_q[0] ? dq_out_q[0] : 1'bz;
    assign qspi_dq[1] = dq_oe_q[1] ? dq_out_q[1] : 1'bz;
    assign qspi_dq[2] = dq_oe_q[2] ? dq_out_q[2] : 1'bz;
    assign qspi_dq[3] = dq_oe_q[3] ? dq_out_q[3] : 1'bz;

    assign irq = irq_toggle;
    assign dbg_qspi_req_toggle = wr_req_toggle ^ rd_req_toggle;
    assign dbg_dq_in = dq_in;
    assign dbg_dq_out = dq_out_q;
    assign dbg_dq_oe = dq_oe_q;
    assign dbg_opcode = opcode;
    assign dbg_state = state;

    initial begin
        state = ST_CMD_ADDR;
        bit_count = 3'd0;
        byte_index = 4'd0;
        rx_shift = 8'd0;
        opcode = 8'd0;
        addr_reg = 32'd0;
        qwr_addr = 32'd0;
        qrd_next_addr = 32'd0;
        qwr_hi_nibble = 4'd0;
        qwr_low_phase = 1'b0;
        dummy_count = 4'd0;
        qrd_drive_low_phase = 1'b0;
        dq_out_q = 4'd0;
        dq_oe_q = 4'd0;
        irq_toggle = 1'b0;
        wr_req_toggle = 1'b0;
        wr_req_addr = 32'd0;
        wr_req_data = 8'd0;
        rd_req_toggle = 1'b0;
        rd_req_addr = 32'd0;
        wr_req_meta = 1'b0;
        wr_req_sync = 1'b0;
        wr_req_last = 1'b0;
        rd_req_meta = 1'b0;
        rd_req_sync = 1'b0;
        rd_req_last = 1'b0;
        rd_pending = 1'b0;
        rd_ack_toggle = 1'b0;
        rd_resp_data = 8'd0;
        rd_ack_seen = 1'b0;
        rd_byte_q = 8'd0;
        rd_next_byte_q = 8'd0;
        rd_next_valid = 1'b0;
        sys_wr_en = 1'b0;
        sys_rd_en = 1'b0;
        sys_addr = 32'd0;
        sys_wdata = 8'd0;
        dbg_sys_wr_toggle = 1'b0;
        dbg_sys_rd_toggle = 1'b0;
    end

    always @(posedge qspi_sck or posedge qspi_cs_n) begin
        if (qspi_cs_n) begin
            state <= ST_CMD_ADDR;
            bit_count <= 3'd0;
            byte_index <= 4'd0;
            rx_shift <= 8'd0;
            qwr_low_phase <= 1'b0;
            dummy_count <= 4'd0;
        end else begin
            case (state)
                ST_CMD_ADDR: begin
                    rx_shift <= rx_byte_next;
                    if (bit_count == 3'd7) begin
                        bit_count <= 3'd0;
                        case (byte_index)
                            4'd0: opcode <= rx_byte_next;
                            4'd1: addr_reg[31:24] <= rx_byte_next;
                            4'd2: addr_reg[23:16] <= rx_byte_next;
                            4'd3: addr_reg[15:8] <= rx_byte_next;
                            4'd4: begin
                                addr_reg[7:0] <= rx_byte_next;
                                qwr_addr <= addr_next;
                                qrd_next_addr <= addr_next + 32'd1;
                                if (opcode == OP_READ) begin
                                    rd_req_addr <= addr_next;
                                    rd_req_toggle <= ~rd_req_toggle;
                                    irq_toggle <= ~irq_toggle;
                                    state <= ST_SPI_READ;
                                end else if (opcode == OP_WRITE) begin
                                    state <= ST_SPI_WRITE;
                                end else if (opcode == OP_QUAD_WRITE) begin
                                    state <= ST_QUAD_WRITE;
                                    qwr_low_phase <= 1'b0;
                                end else if (opcode == OP_QUAD_READ) begin
                                    rd_req_addr <= addr_next;
                                    rd_req_toggle <= ~rd_req_toggle;
                                    irq_toggle <= ~irq_toggle;
                                    state <= ST_QUAD_DUMMY;
                                    dummy_count <= 4'd0;
                                end else begin
                                    state <= ST_IGNORE;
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

                ST_SPI_WRITE: begin
                    rx_shift <= rx_byte_next;
                    if (bit_count == 3'd7) begin
                        bit_count <= 3'd0;
                        wr_req_addr <= addr_reg;
                        wr_req_data <= rx_byte_next;
                        wr_req_toggle <= ~wr_req_toggle;
                        irq_toggle <= ~irq_toggle;
                        state <= ST_IGNORE;
                    end else begin
                        bit_count <= bit_count + 3'd1;
                    end
                end

                ST_SPI_READ: begin
                    if (bit_count == 3'd7) begin
                        bit_count <= 3'd0;
                        state <= ST_IGNORE;
                    end else begin
                        bit_count <= bit_count + 3'd1;
                    end
                end

                ST_QUAD_WRITE: begin
                    if (!qwr_low_phase) begin
                        qwr_hi_nibble <= dq_in;
                        qwr_low_phase <= 1'b1;
                    end else begin
                        wr_req_addr <= qwr_addr;
                        wr_req_data <= {qwr_hi_nibble, dq_in};
                        wr_req_toggle <= ~wr_req_toggle;
                        qwr_addr <= qwr_addr + 32'd1;
                        qwr_low_phase <= 1'b0;
                        irq_toggle <= ~irq_toggle;
                    end
                end

                ST_QUAD_DUMMY: begin
                    if (dummy_count == 4'd7) begin
                        state <= ST_QUAD_READ;
                    end else begin
                        dummy_count <= dummy_count + 4'd1;
                    end
                end

                ST_QUAD_READ: begin
                    if (qrd_drive_low_phase) begin
                        rd_req_addr <= qrd_next_addr;
                        rd_req_toggle <= ~rd_req_toggle;
                        qrd_next_addr <= qrd_next_addr + 32'd1;
                        irq_toggle <= ~irq_toggle;
                    end
                end

                default: begin
                end
            endcase
        end
    end

    always @(negedge qspi_sck or posedge qspi_cs_n) begin
        if (qspi_cs_n) begin
            dq_out_q <= 4'd0;
            dq_oe_q <= 4'd0;
            rd_ack_seen <= 1'b0;
            rd_byte_q <= 8'd0;
            rd_next_byte_q <= 8'd0;
            rd_next_valid <= 1'b0;
            qrd_drive_low_phase <= 1'b0;
        end else begin
            if (rd_ack_toggle != rd_ack_seen) begin
                rd_ack_seen = rd_ack_toggle;
                if ((state == ST_QUAD_READ) && qrd_drive_low_phase) begin
                    rd_next_byte_q = rd_resp_data;
                    rd_next_valid = 1'b1;
                end else begin
                    rd_byte_q = rd_resp_data;
                end
            end

            if (state == ST_SPI_READ) begin
                dq_oe_q <= 4'b0010;
                dq_out_q <= {2'b00, rd_byte_q[7 - bit_count], 1'b0};
            end else if (state == ST_QUAD_READ) begin
                dq_oe_q <= 4'b1111;
                if (!qrd_drive_low_phase) begin
                    dq_out_q <= rd_byte_q[7:4];
                    qrd_drive_low_phase <= 1'b1;
                end else begin
                    dq_out_q <= rd_byte_q[3:0];
                    qrd_drive_low_phase <= 1'b0;
                    if (rd_next_valid) begin
                        rd_byte_q = rd_next_byte_q;
                        rd_next_valid = 1'b0;
                    end
                end
            end else begin
                dq_oe_q <= 4'b0000;
                dq_out_q <= 4'd0;
                qrd_drive_low_phase <= 1'b0;
            end
        end
    end

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            wr_req_meta <= 1'b0;
            wr_req_sync <= 1'b0;
            wr_req_last <= 1'b0;
            rd_req_meta <= 1'b0;
            rd_req_sync <= 1'b0;
            rd_req_last <= 1'b0;
            rd_pending <= 1'b0;
            rd_ack_toggle <= 1'b0;
            rd_resp_data <= 8'd0;
            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            sys_addr <= 32'd0;
            sys_wdata <= 8'd0;
            dbg_sys_wr_toggle <= 1'b0;
            dbg_sys_rd_toggle <= 1'b0;
        end else begin
            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            wr_req_meta <= wr_req_toggle;
            wr_req_sync <= wr_req_meta;
            rd_req_meta <= rd_req_toggle;
            rd_req_sync <= rd_req_meta;

            if (rd_pending) begin
                rd_resp_data <= sys_rdata;
                rd_ack_toggle <= ~rd_ack_toggle;
                rd_pending <= 1'b0;
            end

            if (wr_req_sync != wr_req_last) begin
                wr_req_last <= wr_req_sync;
                sys_addr <= wr_req_addr;
                sys_wdata <= wr_req_data;
                sys_wr_en <= 1'b1;
                dbg_sys_wr_toggle <= ~dbg_sys_wr_toggle;
            end

            if (rd_req_sync != rd_req_last) begin
                rd_req_last <= rd_req_sync;
                sys_addr <= rd_req_addr;
                sys_rd_en <= 1'b1;
                rd_pending <= 1'b1;
                dbg_sys_rd_toggle <= ~dbg_sys_rd_toggle;
            end
        end
    end
endmodule

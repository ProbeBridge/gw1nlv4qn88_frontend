`timescale 1ns / 1ps

module pb_spi_reg_bridge_20260711 (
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
    output reg  [7:0]  sys_addr,
    output reg  [7:0]  sys_wdata,
    input  wire [7:0]  sys_rdata,

    output reg         sys_burst_start,
    output reg         sys_burst_take,
    output reg         sys_burst_abort,
    output reg  [6:0]  sys_burst_length,
    input  wire [7:0]  sys_burst_data,
    input  wire        sys_burst_valid,

    output wire        dbg_spi_req_toggle,
    output reg         dbg_sys_wr_toggle,
    output reg         dbg_sys_rd_toggle
);
    localparam [7:0] OP_WRITE = 8'h02;
    localparam [7:0] OP_READ  = 8'h03;
    localparam [7:0] OP_FRAME_BURST = 8'h0b;

    // SPI is deliberately oversampled in sys_clk. Only these first-stage
    // flops receive asynchronous board inputs; the parser stays at 75 MHz.
    (* syn_keep = "true" *) reg spi_cs_meta;
    (* syn_keep = "true" *) reg spi_sck_meta;
    (* syn_keep = "true" *) reg spi_mosi_meta;
    reg spi_cs_sync;
    reg spi_sck_sync;
    reg spi_mosi_sync;
    reg spi_sck_last;

    reg [2:0] bit_count;
    reg [3:0] byte_index;
    reg [7:0] rx_shift;
    reg [7:0] tx_shift;
    reg [7:0] opcode;
    reg [7:0] addr_low;
    reg       miso_q;
    reg       irq_toggle;
    reg       spi_req_toggle;
    reg       burst_data_phase;
    reg       burst_command_active;
    reg       burst_length_received;
    reg [6:0] burst_bytes_started;

    reg       rd_pending;
    reg       rd_response_valid;
    reg [7:0] sys_resp_data;

    wire spi_sck_rise = spi_sck_sync && !spi_sck_last;
    wire spi_sck_fall = !spi_sck_sync && spi_sck_last;
    wire [7:0] rx_byte_next = {rx_shift[6:0], spi_mosi_sync};

    assign spi_miso = spi_cs_n ? 1'b1 : miso_q;
    assign spi_miso_dbg = miso_q;
    assign irq = irq_toggle;
    assign dbg_spi_req_toggle = spi_req_toggle;

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            spi_cs_meta <= 1'b1;
            spi_sck_meta <= 1'b0;
            spi_mosi_meta <= 1'b0;
            spi_cs_sync <= 1'b1;
            spi_sck_sync <= 1'b0;
            spi_mosi_sync <= 1'b0;
            spi_sck_last <= 1'b0;

            bit_count <= 3'd0;
            byte_index <= 4'd0;
            rx_shift <= 8'd0;
            tx_shift <= 8'd0;
            opcode <= 8'd0;
            addr_low <= 8'd0;
            miso_q <= 1'b1;
            irq_toggle <= 1'b0;
            spi_req_toggle <= 1'b0;
            burst_data_phase <= 1'b0;
            burst_command_active <= 1'b0;
            burst_length_received <= 1'b0;
            burst_bytes_started <= 7'd0;

            rd_pending <= 1'b0;
            rd_response_valid <= 1'b0;
            sys_resp_data <= 8'd0;
            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            sys_addr <= 8'd0;
            sys_wdata <= 8'd0;
            sys_burst_start <= 1'b0;
            sys_burst_take <= 1'b0;
            sys_burst_abort <= 1'b0;
            sys_burst_length <= 7'd0;
            dbg_sys_wr_toggle <= 1'b0;
            dbg_sys_rd_toggle <= 1'b0;
        end else begin
            spi_cs_meta <= spi_cs_n;
            spi_sck_meta <= spi_sck;
            spi_mosi_meta <= spi_mosi;
            spi_cs_sync <= spi_cs_meta;
            spi_sck_sync <= spi_sck_meta;
            spi_mosi_sync <= spi_mosi_meta;
            spi_sck_last <= spi_sck_sync;

            sys_wr_en <= 1'b0;
            sys_rd_en <= 1'b0;
            sys_burst_start <= 1'b0;
            sys_burst_take <= 1'b0;
            sys_burst_abort <= 1'b0;

            if (rd_pending) begin
                sys_resp_data <= sys_rdata;
                rd_pending <= 1'b0;
                rd_response_valid <= 1'b1;
            end

            if (spi_cs_sync) begin
                if (burst_command_active &&
                    (!burst_length_received ||
                     (sys_burst_length == 7'd0) ||
                     (burst_bytes_started != sys_burst_length))) begin
                    sys_burst_abort <= 1'b1;
                end
                bit_count <= 3'd0;
                byte_index <= 4'd0;
                rx_shift <= 8'd0;
                tx_shift <= 8'd0;
                miso_q <= 1'b1;
                rd_pending <= 1'b0;
                rd_response_valid <= 1'b0;
                burst_data_phase <= 1'b0;
                burst_command_active <= 1'b0;
                burst_length_received <= 1'b0;
                burst_bytes_started <= 7'd0;
            end else begin
                if (spi_sck_rise) begin
                    rx_shift <= rx_byte_next;

                    if (bit_count == 3'd7) begin
                        bit_count <= 3'd0;

                        case (byte_index)
                            4'd0: begin
                                opcode <= rx_byte_next;
                                if (rx_byte_next == OP_FRAME_BURST) begin
                                    sys_burst_start <= 1'b1;
                                    sys_burst_length <= 7'd0;
                                    burst_command_active <= 1'b1;
                                    burst_length_received <= 1'b0;
                                    burst_bytes_started <= 7'd0;
                                end
                            end
                            4'd4: begin
                                addr_low <= rx_byte_next;
                                if (opcode == OP_READ) begin
                                    sys_addr <= rx_byte_next;
                                    sys_wdata <= 8'd0;
                                    sys_rd_en <= 1'b1;
                                    rd_pending <= 1'b1;
                                    rd_response_valid <= 1'b0;
                                    spi_req_toggle <= ~spi_req_toggle;
                                    irq_toggle <= ~irq_toggle;
                                    dbg_sys_rd_toggle <= ~dbg_sys_rd_toggle;
                                end else if (opcode == OP_FRAME_BURST) begin
                                    burst_data_phase <= 1'b1;
                                    burst_length_received <= 1'b1;
                                    sys_burst_length <= rx_byte_next[6:0];
                                end
                            end
                            4'd5: begin
                                if (opcode == OP_WRITE) begin
                                    sys_addr <= addr_low;
                                    sys_wdata <= rx_byte_next;
                                    sys_wr_en <= 1'b1;
                                    spi_req_toggle <= ~spi_req_toggle;
                                    irq_toggle <= ~irq_toggle;
                                    dbg_sys_wr_toggle <= ~dbg_sys_wr_toggle;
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

                // Mode 0: update MISO after a detected falling SCK edge so
                // it is stable before the following physical rising edge.
                if (spi_sck_fall) begin
                    if (burst_data_phase && (bit_count == 3'd0)) begin
                        if (burst_bytes_started < sys_burst_length) begin
                            if (sys_burst_valid) begin
                                tx_shift <= {sys_burst_data[6:0], 1'b0};
                                miso_q <= sys_burst_data[7];
                            end else begin
                                tx_shift <= 8'hb8;
                                miso_q <= 1'b1;
                            end
                            sys_burst_take <= 1'b1;
                            burst_bytes_started <=
                                burst_bytes_started + 7'd1;
                        end else begin
                            tx_shift <= 8'd0;
                            miso_q <= 1'b0;
                        end
                    end else if (burst_data_phase) begin
                        tx_shift <= {tx_shift[6:0], 1'b0};
                        miso_q <= tx_shift[7];
                    end else if ((byte_index == 4'd5) && (bit_count == 3'd0)) begin
                        if (rd_response_valid) begin
                            tx_shift <= {sys_resp_data[6:0], 1'b0};
                            miso_q <= sys_resp_data[7];
                            rd_response_valid <= 1'b0;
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
            end
        end
    end
endmodule

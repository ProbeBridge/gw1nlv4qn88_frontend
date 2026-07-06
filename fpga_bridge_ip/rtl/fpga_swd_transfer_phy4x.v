`timescale 1ns/1ps

module fpga_swd_transfer_phy4x (
    input  wire       pclk,
    input  wire       reset,

    input  wire       start,
    input  wire [3:0] request,
    input  wire [31:0] write_data,
    input  wire [2:0] turnaround,
    input  wire [7:0] idle_cycles,
    input  wire       data_phase,

    input  wire       swdio_sample,
    output reg        phy_swclk_en,
    output reg        phy_swdio_drive,
    output reg        phy_swdio_oe,
    output reg [1:0]  phy_sample_sel,
    output reg        phy_calib,

    output reg        busy,
    output reg        done,
    output reg [2:0]  ack,
    output reg [3:0]  response,
    output reg [31:0] read_data,
    output reg        parity_error,
    output reg        protocol_error
);
    localparam [3:0] DAP_OK    = 4'h1;
    localparam [3:0] DAP_WAIT  = 4'h2;
    localparam [3:0] DAP_FAULT = 4'h4;
    localparam [3:0] DAP_ERROR = 4'h8;

    localparam [4:0] ST_REQ              = 5'd1;
    localparam [4:0] ST_TA_TO_TARGET     = 5'd2;
    localparam [4:0] ST_ACK              = 5'd3;
    localparam [4:0] ST_READ_DATA        = 5'd4;
    localparam [4:0] ST_READ_PARITY      = 5'd5;
    localparam [4:0] ST_READ_TA_TO_HOST  = 5'd6;
    localparam [4:0] ST_WRITE_TA_TO_HOST = 5'd7;
    localparam [4:0] ST_WRITE_BITS       = 5'd8;
    localparam [4:0] ST_WAIT_DUMMY_READ  = 5'd9;
    localparam [4:0] ST_WAIT_TA_TO_HOST  = 5'd10;
    localparam [4:0] ST_WAIT_DUMMY_WRITE = 5'd11;
    localparam [4:0] ST_PROTOCOL_BACKOFF = 5'd12;
    localparam [4:0] ST_IDLE_CYCLES      = 5'd13;

    reg [4:0] state;
    reg [5:0] bit_index;
    reg [5:0] cycle_count;
    reg [7:0] idle_count;

    reg [2:0] turnaround_r;
    reg [7:0] idle_cycles_r;
    reg data_phase_r;
    reg request_read_r;
    reg parity_calc;

    reg [7:0] tx_shift;
    reg [32:0] write_shift;

    reg [2:0] ack_next;
    reg [31:0] read_next;
    reg parity_next;

    wire request_parity = request[0] ^ request[1] ^ request[2] ^ request[3];
    wire [7:0] request_packet = {
        1'b1,
        1'b0,
        request_parity,
        request[3],
        request[2],
        request[1],
        request[0],
        1'b1
    };
    wire [2:0] turnaround_count = (turnaround_r == 3'd0) ? 3'd1 : turnaround_r;

    task issue_cycle;
        input [4:0] next_state;
        input [5:0] next_bit_index;
        input [5:0] next_cycle_count;
        input [7:0] next_idle_count;
        input       oe_value;
        input       drive_value;
        begin
            state <= next_state;
            bit_index <= next_bit_index;
            cycle_count <= next_cycle_count;
            idle_count <= next_idle_count;
            phy_swclk_en <= 1'b1;
            phy_swdio_oe <= oe_value;
            phy_swdio_drive <= drive_value;
        end
    endtask

    task finish_transfer;
        begin
            busy <= 1'b0;
            done <= 1'b1;
            phy_swclk_en <= 1'b0;
            phy_swdio_oe <= 1'b1;
            phy_swdio_drive <= 1'b1;
        end
    endtask

    task finish_or_idle;
        begin
            if (idle_cycles_r == 8'd0) begin
                finish_transfer();
            end else begin
                issue_cycle(ST_IDLE_CYCLES, 6'd0, 6'd0, idle_cycles_r, 1'b1, 1'b0);
            end
        end
    endtask

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            state <= ST_REQ;
            bit_index <= 6'd0;
            cycle_count <= 6'd0;
            idle_count <= 8'd0;
            turnaround_r <= 3'd1;
            idle_cycles_r <= 8'd0;
            data_phase_r <= 1'b0;
            request_read_r <= 1'b0;
            parity_calc <= 1'b0;
            tx_shift <= 8'd0;
            write_shift <= 33'd0;
            phy_swclk_en <= 1'b0;
            phy_swdio_drive <= 1'b1;
            phy_swdio_oe <= 1'b1;
            phy_sample_sel <= 2'd1;
            phy_calib <= 1'b0;
            busy <= 1'b0;
            done <= 1'b0;
            ack <= 3'd0;
            response <= 4'd0;
            read_data <= 32'd0;
            parity_error <= 1'b0;
            protocol_error <= 1'b0;
        end else begin
            done <= 1'b0;
            phy_calib <= 1'b0;
            phy_sample_sel <= 2'd1;

            if (!busy) begin
                phy_swclk_en <= 1'b0;
                phy_swdio_drive <= 1'b1;
                phy_swdio_oe <= 1'b1;

                if (start) begin
                    busy <= 1'b1;
                    turnaround_r <= turnaround;
                    idle_cycles_r <= idle_cycles;
                    data_phase_r <= data_phase;
                    request_read_r <= request[1];
                    tx_shift <= {1'b0, request_packet[7:1]};
                    write_shift <= {^write_data, write_data};
                    ack <= 3'd0;
                    response <= 4'd0;
                    read_data <= 32'd0;
                    parity_error <= 1'b0;
                    protocol_error <= 1'b0;
                    parity_calc <= 1'b0;
                    phy_calib <= 1'b1;
                    issue_cycle(ST_REQ, 6'd0, 6'd0, 8'd0, 1'b1, request_packet[0]);
                end
            end else begin
                case (state)
                    ST_REQ: begin
                        if (bit_index == 6'd7) begin
                            issue_cycle(ST_TA_TO_TARGET, 6'd0, {3'd0, turnaround_count}, 8'd0, 1'b0, 1'b0);
                        end else begin
                            tx_shift <= {1'b0, tx_shift[7:1]};
                            issue_cycle(ST_REQ, bit_index + 6'd1, 6'd0, 8'd0, 1'b1, tx_shift[0]);
                        end
                    end

                    ST_TA_TO_TARGET: begin
                        if (cycle_count <= 6'd1) begin
                            ack <= 3'd0;
                            issue_cycle(ST_ACK, 6'd0, 6'd0, 8'd0, 1'b0, 1'b0);
                        end else begin
                            issue_cycle(ST_TA_TO_TARGET, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_ACK: begin
                        ack_next = {swdio_sample, ack[2:1]};
                        ack <= ack_next;
                        if (bit_index == 6'd2) begin
                            if (ack_next == 3'b001) begin
                                response <= DAP_OK;
                                if (request_read_r) begin
                                    parity_calc <= 1'b0;
                                    issue_cycle(ST_READ_DATA, 6'd0, 6'd0, 8'd0, 1'b0, 1'b0);
                                end else begin
                                    issue_cycle(ST_WRITE_TA_TO_HOST, 6'd0, {3'd0, turnaround_count}, 8'd0, 1'b0, 1'b0);
                                end
                            end else if ((ack_next == 3'b010) || (ack_next == 3'b100)) begin
                                response <= {1'b0, ack_next};
                                if (data_phase_r && request_read_r) begin
                                    issue_cycle(ST_WAIT_DUMMY_READ, 6'd0, 6'd33, 8'd0, 1'b0, 1'b0);
                                end else begin
                                    issue_cycle(ST_WAIT_TA_TO_HOST, 6'd0, {3'd0, turnaround_count}, 8'd0, 1'b0, 1'b0);
                                end
                            end else begin
                                response <= {1'b0, ack_next};
                                protocol_error <= 1'b1;
                                issue_cycle(ST_PROTOCOL_BACKOFF, 6'd0, {3'd0, turnaround_count} + 6'd33, 8'd0, 1'b0, 1'b0);
                            end
                        end else begin
                            issue_cycle(ST_ACK, bit_index + 6'd1, 6'd0, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_READ_DATA: begin
                        read_next = {swdio_sample, read_data[31:1]};
                        parity_next = parity_calc ^ swdio_sample;
                        read_data <= read_next;
                        parity_calc <= parity_next;
                        if (bit_index == 6'd31) begin
                            issue_cycle(ST_READ_PARITY, 6'd0, 6'd0, 8'd0, 1'b0, 1'b0);
                        end else begin
                            issue_cycle(ST_READ_DATA, bit_index + 6'd1, 6'd0, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_READ_PARITY: begin
                        if (parity_calc ^ swdio_sample) begin
                            parity_error <= 1'b1;
                            response <= DAP_ERROR;
                        end
                        issue_cycle(ST_READ_TA_TO_HOST, 6'd0, {3'd0, turnaround_count}, 8'd0, 1'b0, 1'b0);
                    end

                    ST_READ_TA_TO_HOST: begin
                        if (cycle_count <= 6'd1) begin
                            finish_or_idle();
                        end else begin
                            issue_cycle(ST_READ_TA_TO_HOST, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_WRITE_TA_TO_HOST: begin
                        if (cycle_count <= 6'd1) begin
                            write_shift <= {1'b0, write_shift[32:1]};
                            issue_cycle(ST_WRITE_BITS, 6'd0, 6'd0, 8'd0, 1'b1, write_shift[0]);
                        end else begin
                            issue_cycle(ST_WRITE_TA_TO_HOST, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_WRITE_BITS: begin
                        if (bit_index == 6'd32) begin
                            finish_or_idle();
                        end else begin
                            write_shift <= {1'b0, write_shift[32:1]};
                            issue_cycle(ST_WRITE_BITS, bit_index + 6'd1, 6'd0, 8'd0, 1'b1, write_shift[0]);
                        end
                    end

                    ST_WAIT_DUMMY_READ: begin
                        if (cycle_count <= 6'd1) begin
                            issue_cycle(ST_WAIT_TA_TO_HOST, 6'd0, {3'd0, turnaround_count}, 8'd0, 1'b0, 1'b0);
                        end else begin
                            issue_cycle(ST_WAIT_DUMMY_READ, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_WAIT_TA_TO_HOST: begin
                        if (cycle_count <= 6'd1) begin
                            if (data_phase_r && !request_read_r) begin
                                issue_cycle(ST_WAIT_DUMMY_WRITE, 6'd0, 6'd33, 8'd0, 1'b1, 1'b0);
                            end else begin
                                finish_or_idle();
                            end
                        end else begin
                            issue_cycle(ST_WAIT_TA_TO_HOST, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_WAIT_DUMMY_WRITE: begin
                        if (cycle_count <= 6'd1) begin
                            finish_or_idle();
                        end else begin
                            issue_cycle(ST_WAIT_DUMMY_WRITE, 6'd0, cycle_count - 6'd1, 8'd0, 1'b1, 1'b0);
                        end
                    end

                    ST_PROTOCOL_BACKOFF: begin
                        if (cycle_count <= 6'd1) begin
                            finish_or_idle();
                        end else begin
                            issue_cycle(ST_PROTOCOL_BACKOFF, 6'd0, cycle_count - 6'd1, 8'd0, 1'b0, 1'b0);
                        end
                    end

                    ST_IDLE_CYCLES: begin
                        if (idle_count <= 8'd1) begin
                            finish_transfer();
                        end else begin
                            issue_cycle(ST_IDLE_CYCLES, 6'd0, 6'd0, idle_count - 8'd1, 1'b1, 1'b0);
                        end
                    end

                    default: begin
                        finish_transfer();
                    end
                endcase
            end
        end
    end
endmodule

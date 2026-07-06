`timescale 1ns/1ps

module fpga_swd_transfer #(
    parameter integer CLK_DIV_WIDTH = 16
) (
    input  wire                         clk,
    input  wire                         reset,

    input  wire                         start,
    input  wire [3:0]                   request,
    input  wire [31:0]                  write_data,
    input  wire [2:0]                   turnaround,
    input  wire [7:0]                   idle_cycles,
    input  wire                         data_phase,
    input  wire [CLK_DIV_WIDTH-1:0]     half_period,

    input  wire                         swdio_in,
    output reg                          swclk,
    output reg                          swdio_out,
    output reg                          swdio_oe,

    output reg                          busy,
    output reg                          done,
    output reg [2:0]                    ack,
    output reg [3:0]                    response,
    output reg [31:0]                   read_data,
    output reg                          parity_error,
    output reg                          protocol_error
);
    localparam [3:0] DAP_OK    = 4'h1;
    localparam [3:0] DAP_WAIT  = 4'h2;
    localparam [3:0] DAP_FAULT = 4'h4;
    localparam [3:0] DAP_ERROR = 4'h8;

    localparam [4:0] ST_IDLE               = 5'd0;
    localparam [4:0] ST_REQ                = 5'd1;
    localparam [4:0] ST_TA_TO_TARGET       = 5'd2;
    localparam [4:0] ST_ACK                = 5'd3;
    localparam [4:0] ST_ACK_DECIDE         = 5'd4;
    localparam [4:0] ST_READ_DATA          = 5'd5;
    localparam [4:0] ST_READ_PARITY        = 5'd6;
    localparam [4:0] ST_READ_TA_TO_HOST    = 5'd7;
    localparam [4:0] ST_WRITE_TA_TO_HOST   = 5'd8;
    localparam [4:0] ST_WRITE_DATA         = 5'd9;
    localparam [4:0] ST_WRITE_PARITY       = 5'd10;
    localparam [4:0] ST_WAIT_DUMMY_READ    = 5'd11;
    localparam [4:0] ST_WAIT_TA_TO_HOST    = 5'd12;
    localparam [4:0] ST_WAIT_DUMMY_WRITE   = 5'd13;
    localparam [4:0] ST_PROTOCOL_BACKOFF   = 5'd14;
    localparam [4:0] ST_IDLE_CYCLES        = 5'd15;
    localparam [4:0] ST_FINISH             = 5'd16;

    reg [4:0] state;
    reg [2:0] turnaround_r;
    reg [7:0] idle_cycles_r;
    reg data_phase_r;
    reg [3:0] request_r;
    reg [31:0] write_data_r;
    reg [CLK_DIV_WIDTH-1:0] half_period_r;

    reg [5:0] bit_index;
    reg [5:0] cycle_count;
    reg [7:0] idle_count;
    reg parity_calc;

    reg cycle_busy;
    reg cycle_phase;
    reg cycle_read;
    reg cycle_write;
    reg cycle_bit;
    reg cycle_sample;
    reg [CLK_DIV_WIDTH-1:0] div_count;

    wire request_parity = request_r[0] ^ request_r[1] ^ request_r[2] ^ request_r[3];
    wire [2:0] turnaround_count = (turnaround_r == 3'd0) ? 3'd1 : turnaround_r;

    function request_packet_bit;
        input [2:0] index;
        begin
            case (index)
                3'd0: request_packet_bit = 1'b1;
                3'd1: request_packet_bit = request_r[0];
                3'd2: request_packet_bit = request_r[1];
                3'd3: request_packet_bit = request_r[2];
                3'd4: request_packet_bit = request_r[3];
                3'd5: request_packet_bit = request_parity;
                3'd6: request_packet_bit = 1'b0;
                default: request_packet_bit = 1'b1;
            endcase
        end
    endfunction

    task start_cycle;
        input read_en;
        input write_en;
        input out_bit;
        begin
            cycle_busy <= 1'b1;
            cycle_phase <= 1'b0;
            cycle_read <= read_en;
            cycle_write <= write_en;
            cycle_bit <= out_bit;
            div_count <= half_period_r;
            swclk <= 1'b0;
            if (write_en) begin
                swdio_out <= out_bit;
            end
        end
    endtask

    task finish_transfer;
        begin
            if (idle_cycles_r == 8'd0) begin
                state <= ST_FINISH;
            end else begin
                idle_count <= idle_cycles_r;
                state <= ST_IDLE_CYCLES;
            end
        end
    endtask

    task advance_after_cycle;
        begin
            case (state)
                ST_REQ: begin
                    if (bit_index == 6'd7) begin
                        bit_index <= 6'd0;
                        cycle_count <= {3'd0, turnaround_count};
                        swdio_oe <= 1'b0;
                        state <= ST_TA_TO_TARGET;
                    end else begin
                        bit_index <= bit_index + 6'd1;
                    end
                end

                ST_TA_TO_TARGET: begin
                    if (cycle_count <= 6'd1) begin
                        bit_index <= 6'd0;
                        ack <= 3'd0;
                        state <= ST_ACK;
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_ACK: begin
                    ack[bit_index[1:0]] <= cycle_sample;
                    if (bit_index == 6'd2) begin
                        state <= ST_ACK_DECIDE;
                    end else begin
                        bit_index <= bit_index + 6'd1;
                    end
                end

                ST_READ_DATA: begin
                    read_data[bit_index[4:0]] <= cycle_sample;
                    parity_calc <= parity_calc ^ cycle_sample;
                    if (bit_index == 6'd31) begin
                        state <= ST_READ_PARITY;
                    end else begin
                        bit_index <= bit_index + 6'd1;
                    end
                end

                ST_READ_PARITY: begin
                    if (parity_calc ^ cycle_sample) begin
                        parity_error <= 1'b1;
                        response <= DAP_ERROR;
                    end
                    cycle_count <= {3'd0, turnaround_count};
                    state <= ST_READ_TA_TO_HOST;
                end

                ST_READ_TA_TO_HOST: begin
                    if (cycle_count <= 6'd1) begin
                        swdio_oe <= 1'b1;
                        swdio_out <= 1'b1;
                        finish_transfer();
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_WRITE_TA_TO_HOST: begin
                    if (cycle_count <= 6'd1) begin
                        swdio_oe <= 1'b1;
                        bit_index <= 6'd0;
                        parity_calc <= 1'b0;
                        state <= ST_WRITE_DATA;
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_WRITE_DATA: begin
                    parity_calc <= parity_calc ^ write_data_r[bit_index[4:0]];
                    if (bit_index == 6'd31) begin
                        state <= ST_WRITE_PARITY;
                    end else begin
                        bit_index <= bit_index + 6'd1;
                    end
                end

                ST_WRITE_PARITY: begin
                    finish_transfer();
                end

                ST_WAIT_DUMMY_READ: begin
                    if (cycle_count <= 6'd1) begin
                        cycle_count <= {3'd0, turnaround_count};
                        state <= ST_WAIT_TA_TO_HOST;
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_WAIT_TA_TO_HOST: begin
                    if (cycle_count <= 6'd1) begin
                        swdio_oe <= 1'b1;
                        if (data_phase_r && !request_r[1]) begin
                            cycle_count <= 6'd33;
                            swdio_out <= 1'b0;
                            state <= ST_WAIT_DUMMY_WRITE;
                        end else begin
                            swdio_out <= 1'b1;
                            finish_transfer();
                        end
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_WAIT_DUMMY_WRITE: begin
                    if (cycle_count <= 6'd1) begin
                        swdio_out <= 1'b1;
                        finish_transfer();
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_PROTOCOL_BACKOFF: begin
                    if (cycle_count <= 6'd1) begin
                        swdio_oe <= 1'b1;
                        swdio_out <= 1'b1;
                        finish_transfer();
                    end else begin
                        cycle_count <= cycle_count - 6'd1;
                    end
                end

                ST_IDLE_CYCLES: begin
                    if (idle_count <= 8'd1) begin
                        swdio_out <= 1'b1;
                        state <= ST_FINISH;
                    end else begin
                        idle_count <= idle_count - 8'd1;
                    end
                end

                default: begin
                    state <= ST_FINISH;
                end
            endcase
        end
    endtask

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            turnaround_r <= 3'd1;
            idle_cycles_r <= 8'd0;
            data_phase_r <= 1'b0;
            request_r <= 4'd0;
            write_data_r <= 32'd0;
            half_period_r <= {CLK_DIV_WIDTH{1'b0}};
            bit_index <= 6'd0;
            cycle_count <= 6'd0;
            idle_count <= 8'd0;
            parity_calc <= 1'b0;
            cycle_busy <= 1'b0;
            cycle_phase <= 1'b0;
            cycle_read <= 1'b0;
            cycle_write <= 1'b0;
            cycle_bit <= 1'b0;
            cycle_sample <= 1'b0;
            div_count <= {CLK_DIV_WIDTH{1'b0}};
            swclk <= 1'b1;
            swdio_out <= 1'b1;
            swdio_oe <= 1'b1;
            busy <= 1'b0;
            done <= 1'b0;
            ack <= 3'd0;
            response <= 4'd0;
            read_data <= 32'd0;
            parity_error <= 1'b0;
            protocol_error <= 1'b0;
        end else begin
            done <= 1'b0;

            if (cycle_busy) begin
                if (div_count != {CLK_DIV_WIDTH{1'b0}}) begin
                    div_count <= div_count - {{(CLK_DIV_WIDTH-1){1'b0}}, 1'b1};
                end else if (!cycle_phase) begin
                    if (cycle_read) begin
                        cycle_sample <= swdio_in;
                    end
                    swclk <= 1'b1;
                    cycle_phase <= 1'b1;
                    div_count <= half_period_r;
                end else begin
                    cycle_busy <= 1'b0;
                    advance_after_cycle();
                end
            end else begin
                case (state)
                    ST_IDLE: begin
                        swclk <= 1'b1;
                        swdio_out <= 1'b1;
                        swdio_oe <= 1'b1;
                        busy <= 1'b0;
                        if (start) begin
                            busy <= 1'b1;
                            request_r <= request;
                            write_data_r <= write_data;
                            turnaround_r <= turnaround;
                            idle_cycles_r <= idle_cycles;
                            data_phase_r <= data_phase;
                            half_period_r <= half_period;
                            bit_index <= 6'd0;
                            cycle_count <= 6'd0;
                            parity_calc <= 1'b0;
                            ack <= 3'd0;
                            response <= 4'd0;
                            read_data <= 32'd0;
                            parity_error <= 1'b0;
                            protocol_error <= 1'b0;
                            state <= ST_REQ;
                        end
                    end

                    ST_REQ: begin
                        swdio_oe <= 1'b1;
                        start_cycle(1'b0, 1'b1, request_packet_bit(bit_index[2:0]));
                    end

                    ST_TA_TO_TARGET: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_ACK: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b1, 1'b0, 1'b0);
                    end

                    ST_ACK_DECIDE: begin
                        if (ack == 3'b001) begin
                            response <= DAP_OK;
                            if (request_r[1]) begin
                                bit_index <= 6'd0;
                                parity_calc <= 1'b0;
                                state <= ST_READ_DATA;
                            end else begin
                                cycle_count <= {3'd0, turnaround_count};
                                state <= ST_WRITE_TA_TO_HOST;
                            end
                        end else if ((ack == 3'b010) || (ack == 3'b100)) begin
                            response <= {1'b0, ack};
                            if (data_phase_r && request_r[1]) begin
                                cycle_count <= 6'd33;
                                state <= ST_WAIT_DUMMY_READ;
                            end else begin
                                cycle_count <= {3'd0, turnaround_count};
                                state <= ST_WAIT_TA_TO_HOST;
                            end
                        end else begin
                            response <= {1'b0, ack};
                            protocol_error <= 1'b1;
                            cycle_count <= {3'd0, turnaround_count} + 6'd33;
                            state <= ST_PROTOCOL_BACKOFF;
                        end
                    end

                    ST_READ_DATA: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b1, 1'b0, 1'b0);
                    end

                    ST_READ_PARITY: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b1, 1'b0, 1'b0);
                    end

                    ST_READ_TA_TO_HOST: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_WRITE_TA_TO_HOST: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_WRITE_DATA: begin
                        swdio_oe <= 1'b1;
                        start_cycle(1'b0, 1'b1, write_data_r[bit_index[4:0]]);
                    end

                    ST_WRITE_PARITY: begin
                        swdio_oe <= 1'b1;
                        start_cycle(1'b0, 1'b1, parity_calc);
                    end

                    ST_WAIT_DUMMY_READ: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_WAIT_TA_TO_HOST: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_WAIT_DUMMY_WRITE: begin
                        swdio_oe <= 1'b1;
                        start_cycle(1'b0, 1'b1, 1'b0);
                    end

                    ST_PROTOCOL_BACKOFF: begin
                        swdio_oe <= 1'b0;
                        start_cycle(1'b0, 1'b0, 1'b0);
                    end

                    ST_IDLE_CYCLES: begin
                        swdio_oe <= 1'b1;
                        start_cycle(1'b0, 1'b1, 1'b0);
                    end

                    ST_FINISH: begin
                        swclk <= 1'b1;
                        swdio_oe <= 1'b1;
                        swdio_out <= 1'b1;
                        busy <= 1'b0;
                        done <= 1'b1;
                        state <= ST_IDLE;
                    end

                    default: begin
                        state <= ST_IDLE;
                    end
                endcase
            end
        end
    end
endmodule

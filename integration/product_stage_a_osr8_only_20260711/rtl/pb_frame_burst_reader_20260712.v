`timescale 1ns / 1ps

// Converts the 32-bit frame FIFO output into a gapless byte stream. The SPI
// bridge starts prefetching while it is still shifting the 32-bit address.
module pb_frame_burst_reader_20260712 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,

    input  wire        burst_start,
    input  wire        burst_take,
    input  wire        burst_abort,
    input  wire [6:0]  burst_length,
    output wire [7:0]  burst_data,
    output wire        burst_valid,
    output reg         underflow_seen,

    input  wire        fifo_empty,
    output reg         fifo_read_req,
    input  wire [31:0] fifo_read_word,
    input  wire        fifo_read_valid
);
    reg [31:0] current_word;
    reg [31:0] next_word;
    reg [1:0]  byte_index;
    reg        current_valid;
    reg        next_valid;
    reg        read_for_next;
    reg [6:0]  bytes_taken;

    reg [7:0] selected_byte;
    always @* begin
        case (byte_index)
            2'd0: selected_byte = current_word[7:0];
            2'd1: selected_byte = current_word[15:8];
            2'd2: selected_byte = current_word[23:16];
            default: selected_byte = current_word[31:24];
        endcase
    end
    assign burst_valid = current_valid;
    assign burst_data = selected_byte;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            current_word <= 32'd0;
            next_word <= 32'd0;
            byte_index <= 2'd0;
            current_valid <= 1'b0;
            next_valid <= 1'b0;
            read_for_next <= 1'b0;
            bytes_taken <= 7'd0;
            fifo_read_req <= 1'b0;
            underflow_seen <= 1'b0;
        end else if (clear) begin
            current_word <= 32'd0;
            next_word <= 32'd0;
            byte_index <= 2'd0;
            current_valid <= 1'b0;
            next_valid <= 1'b0;
            read_for_next <= 1'b0;
            bytes_taken <= 7'd0;
            fifo_read_req <= 1'b0;
            underflow_seen <= 1'b0;
        end else if (burst_abort) begin
            current_word <= 32'd0;
            next_word <= 32'd0;
            byte_index <= 2'd0;
            current_valid <= 1'b0;
            next_valid <= 1'b0;
            read_for_next <= 1'b0;
            bytes_taken <= 7'd0;
            fifo_read_req <= 1'b0;
            underflow_seen <= 1'b1;
        end else begin
            fifo_read_req <= 1'b0;

            if (burst_start) begin
                current_word <= 32'd0;
                next_word <= 32'd0;
                byte_index <= 2'd0;
                current_valid <= 1'b0;
                next_valid <= 1'b0;
                read_for_next <= 1'b0;
                bytes_taken <= 7'd0;
                if (!fifo_empty) begin
                    fifo_read_req <= 1'b1;
                end
            end else begin
                if (fifo_read_valid) begin
                    if (read_for_next) begin
                        next_word <= fifo_read_word;
                        next_valid <= 1'b1;
                    end else begin
                        current_word <= fifo_read_word;
                        current_valid <= 1'b1;
                        byte_index <= 2'd0;
                    end
                end

                if (burst_take) begin
                    bytes_taken <= bytes_taken + 7'd1;
                    if (!current_valid) begin
                        underflow_seen <= 1'b1;
                    end else if (byte_index == 2'd3) begin
                        byte_index <= 2'd0;
                        if (next_valid) begin
                            current_word <= next_word;
                            current_valid <= 1'b1;
                            next_valid <= 1'b0;
                        end else begin
                            current_valid <= 1'b0;
                        end
                    end else begin
                        byte_index <= byte_index + 2'd1;
                        if ((byte_index == 2'd0) && !next_valid &&
                            !read_for_next && !fifo_empty &&
                            (burst_length > (bytes_taken + 7'd4))) begin
                            fifo_read_req <= 1'b1;
                            read_for_next <= 1'b1;
                        end
                    end
                end

                if (fifo_read_valid && read_for_next) begin
                    read_for_next <= 1'b0;
                end
            end
        end
    end
endmodule

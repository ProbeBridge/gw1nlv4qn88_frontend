`timescale 1ns/1ps

module la_row128_channel_stage64 (
    input  wire         clk,
    input  wire         reset,
    output wire         row_ready,
    input  wire         row_valid,
    input  wire [5:0]   row_chunk,
    input  wire [2:0]   row_pair,
    input  wire [127:0] row_data,
    input  wire [15:0]  active_mask,
    input  wire         emit_ready,
    output reg          emit_valid,
    output reg  [5:0]   emit_chunk,
    output reg  [3:0]   emit_ch,
    output reg  [63:0]  emit_data
);
    reg        first_valid;
    reg        second_valid;
    reg [5:0]  buf_chunk;
    reg [3:0]  first_ch;
    reg [3:0]  second_ch;
    reg [63:0] first_data;
    reg [63:0] second_data;

    wire       out_can_load = !emit_valid || emit_ready;
    wire [3:0] even_ch = {row_pair, 1'b0};
    wire [3:0] odd_ch  = {row_pair, 1'b1};
    wire       want_even = active_mask[even_ch];
    wire       want_odd  = active_mask[odd_ch];

    assign row_ready = !first_valid && !second_valid;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            first_valid <= 1'b0;
            second_valid <= 1'b0;
            buf_chunk <= 6'd0;
            first_ch <= 4'd0;
            second_ch <= 4'd0;
            first_data <= 64'd0;
            second_data <= 64'd0;
            emit_valid <= 1'b0;
            emit_chunk <= 6'd0;
            emit_ch <= 4'd0;
            emit_data <= 64'd0;
        end else begin
            if (emit_valid && emit_ready) begin
                emit_valid <= 1'b0;
            end

            if (out_can_load) begin
                if (first_valid) begin
                    emit_valid <= 1'b1;
                    emit_chunk <= buf_chunk;
                    emit_ch <= first_ch;
                    emit_data <= first_data;
                    first_valid <= 1'b0;
                end else if (second_valid) begin
                    emit_valid <= 1'b1;
                    emit_chunk <= buf_chunk;
                    emit_ch <= second_ch;
                    emit_data <= second_data;
                    second_valid <= 1'b0;
                end
            end

            if (row_valid && row_ready) begin
                first_valid <= want_even;
                second_valid <= want_odd;
                buf_chunk <= row_chunk;
                first_ch <= even_ch;
                second_ch <= odd_ch;
                first_data <= row_data[63:0];
                second_data <= row_data[127:64];
            end
        end
    end
endmodule

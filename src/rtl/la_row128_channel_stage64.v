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
    reg        pend_valid;
    reg [5:0]  pend_chunk;
    reg [3:0]  pend_ch;
    reg [63:0] pend_data;

    wire       out_can_load = !emit_valid || emit_ready;
    wire [3:0] even_ch = {row_pair, 1'b0};
    wire [3:0] odd_ch  = {row_pair, 1'b1};
    wire       want_even = active_mask[even_ch];
    wire       want_odd  = active_mask[odd_ch];

    assign row_ready = !pend_valid && out_can_load;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pend_valid <= 1'b0;
            pend_chunk <= 6'd0;
            pend_ch <= 4'd0;
            pend_data <= 64'd0;
            emit_valid <= 1'b0;
            emit_chunk <= 6'd0;
            emit_ch <= 4'd0;
            emit_data <= 64'd0;
        end else begin
            if (emit_valid && emit_ready) begin
                emit_valid <= 1'b0;
            end

            if (pend_valid && out_can_load) begin
                emit_valid <= 1'b1;
                emit_chunk <= pend_chunk;
                emit_ch <= pend_ch;
                emit_data <= pend_data;
                pend_valid <= 1'b0;
            end else if (row_valid && row_ready) begin
                if (want_even) begin
                    emit_valid <= 1'b1;
                    emit_chunk <= row_chunk;
                    emit_ch <= even_ch;
                    emit_data <= row_data[63:0];
                    if (want_odd) begin
                        pend_valid <= 1'b1;
                        pend_chunk <= row_chunk;
                        pend_ch <= odd_ch;
                        pend_data <= row_data[127:64];
                    end
                end else if (want_odd) begin
                    emit_valid <= 1'b1;
                    emit_chunk <= row_chunk;
                    emit_ch <= odd_ch;
                    emit_data <= row_data[127:64];
                end
            end
        end
    end
endmodule

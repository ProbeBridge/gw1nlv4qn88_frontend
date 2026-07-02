`timescale 1ns/1ps

module la_rice_gap_candidate16 #(
    parameter integer RICE_K = 1,
    parameter integer REALTIME_WORD_BUDGET = 1,
    parameter [3:0] MODE_RICE_GAP = 4'h6
) (
    input  wire         enable,
    input  wire [7:0]   realtime_credit_words,
    input  wire [15:0]  active_mask,
    input  wire [127:0] prev_channel_major,
    input  wire [127:0] channel_major,

    output reg          candidate_valid,
    output reg          candidate_realtime_ok,
    output reg [15:0]   candidate_cost,
    output reg [31:0]   candidate_meta,
    output reg [15:0]   event_mask,
    output reg [4:0]    event_count,
    output reg [7:0]    rice_gap_bits
);
    integer i;
    reg [4:0] i_ch;
    reg [4:0] last_event_ch;
    reg [4:0] gap_value;
    reg [9:0] rice_bits_sum;
    reg [9:0] payload_bits;
    localparam [1:0] RICE_K_META = RICE_K;
    localparam [5:0] RICE_K_COST = RICE_K;

    function [5:0] rice_bits_for_gap;
        input [4:0] gap_input;
        reg [4:0] quotient;
        begin
            quotient = gap_input >> RICE_K;
            rice_bits_for_gap = {1'b0, quotient} + 6'd1 + RICE_K_COST;
        end
    endfunction

    always @* begin
        candidate_valid = enable;
        candidate_realtime_ok = 1'b0;
        candidate_cost = 16'hffff;
        candidate_meta = 32'd0;
        event_mask = 16'd0;
        event_count = 5'd0;
        rice_gap_bits = 8'd0;
        i_ch = 5'd0;
        last_event_ch = 5'd0;
        gap_value = 5'd0;
        rice_bits_sum = 10'd0;
        payload_bits = 10'd0;

        for (i = 0; i < 16; i = i + 1) begin
            i_ch = i[4:0];
            if (active_mask[i] &&
                (channel_major[i * 8 +: 8] != prev_channel_major[i * 8 +: 8])) begin
                event_mask[i] = 1'b1;
                if (event_count == 5'd0) begin
                    gap_value = i_ch;
                end else begin
                    gap_value = i_ch - last_event_ch - 5'd1;
                end
                event_count = event_count + 5'd1;
                rice_bits_sum = rice_bits_sum + {4'd0, rice_bits_for_gap(gap_value)};
                last_event_ch = i_ch;
            end
        end

        rice_gap_bits = rice_bits_sum[7:0];
        if (event_count == 5'd0) begin
            candidate_cost = 16'd0;
        end else begin
            payload_bits = 10'd16 + {2'd0, event_count, 3'd0} + rice_bits_sum;
            candidate_cost = {6'd0, ((payload_bits + 10'd15) >> 4)};
        end

        candidate_realtime_ok = candidate_valid &&
                                (candidate_cost <= ({8'd0, realtime_credit_words} +
                                                   REALTIME_WORD_BUDGET));
        candidate_meta = {
            MODE_RICE_GAP,
            event_count[3:0],
            RICE_K_META,
            rice_gap_bits[5:0],
            event_mask
        };
    end
endmodule

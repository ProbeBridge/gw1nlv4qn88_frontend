`timescale 1ns/1ps

module la_cm64_packet16 (
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [15:0] seq,
    input  wire [15:0] raw_mask,
    input  wire [7:0]  chunk_count,
    input  wire [9:0]  total_units,

    output wire        unit_ready,
    input  wire        unit_valid,
    input  wire [5:0]  unit_chunk,
    input  wire [3:0]  unit_ch,
    input  wire [63:0] unit_data,

    input  wire        out_ready,
    output reg         out_valid,
    output reg [15:0]  out_data,
    output wire        busy,
    output reg         protocol_error
);
    localparam [3:0] S_IDLE = 4'd0;
    localparam [3:0] S_H0   = 4'd1;
    localparam [3:0] S_H1   = 4'd2;
    localparam [3:0] S_H2   = 4'd3;
    localparam [3:0] S_H3   = 4'd4;
    localparam [3:0] S_H4   = 4'd5;
    localparam [3:0] S_LOAD = 4'd6;
    localparam [3:0] S_DATA = 4'd7;

    reg [3:0] state;
    reg [15:0] seq_q;
    reg [15:0] mask_q;
    reg [7:0] chunk_count_q;
    reg [9:0] units_left;
    reg [63:0] unit_q;
    reg [1:0] data_word_idx;
    reg unit_last_q;

    assign unit_ready = state == S_LOAD;
    assign busy = state != S_IDLE;

    always @* begin
        out_valid = 1'b0;
        out_data = 16'd0;
        case (state)
            S_H0: begin
                out_valid = 1'b1;
                out_data = 16'hba64;
            end
            S_H1: begin
                out_valid = 1'b1;
                out_data = seq_q;
            end
            S_H2: begin
                out_valid = 1'b1;
                out_data = mask_q;
            end
            S_H3: begin
                out_valid = 1'b1;
                out_data = {8'd0, chunk_count_q};
            end
            S_H4: begin
                out_valid = 1'b1;
                out_data = {6'd0, units_left};
            end
            S_DATA: begin
                out_valid = 1'b1;
                case (data_word_idx)
                    2'd0: out_data = unit_q[15:0];
                    2'd1: out_data = unit_q[31:16];
                    2'd2: out_data = unit_q[47:32];
                    default: out_data = unit_q[63:48];
                endcase
            end
            default: begin
                out_valid = 1'b0;
                out_data = 16'd0;
            end
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            seq_q <= 16'd0;
            mask_q <= 16'd0;
            chunk_count_q <= 8'd0;
            units_left <= 10'd0;
            unit_q <= 64'd0;
            data_word_idx <= 2'd0;
            unit_last_q <= 1'b0;
            protocol_error <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (start) begin
                        seq_q <= seq;
                        mask_q <= raw_mask;
                        chunk_count_q <= chunk_count;
                        units_left <= total_units;
                        if (total_units == 10'd0) begin
                            protocol_error <= 1'b1;
                        end
                        state <= S_H0;
                    end
                end

                S_H0: begin
                    if (out_ready) begin
                        state <= S_H1;
                    end
                end

                S_H1: begin
                    if (out_ready) begin
                        state <= S_H2;
                    end
                end

                S_H2: begin
                    if (out_ready) begin
                        state <= S_H3;
                    end
                end

                S_H3: begin
                    if (out_ready) begin
                        state <= S_H4;
                    end
                end

                S_H4: begin
                    if (out_ready) begin
                        state <= S_LOAD;
                    end
                end

                S_LOAD: begin
                    if (unit_valid) begin
                        unit_q <= unit_data;
                        data_word_idx <= 2'd0;
                        unit_last_q <= units_left == 10'd1;
                        if (units_left == 10'd0) begin
                            protocol_error <= 1'b1;
                        end else begin
                            units_left <= units_left - 10'd1;
                        end
                        state <= S_DATA;
                    end
                end

                S_DATA: begin
                    if (out_ready) begin
                        if (data_word_idx == 2'd3) begin
                            state <= unit_last_q ? S_IDLE : S_LOAD;
                        end else begin
                            data_word_idx <= data_word_idx + 2'd1;
                        end
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule

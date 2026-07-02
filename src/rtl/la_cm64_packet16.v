`timescale 1ns/1ps

module la_cm64_packet16 (
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [15:0] seq,
    input  wire [15:0] raw_mask,
    input  wire [7:0]  chunk_count,
    input  wire [9:0]  total_units,

    output reg         unit_ready,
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
    reg header_active;
    reg load_active;
    reg data_active;
    reg [79:0] header_shift;
    reg [63:0] data_shift;
    reg [2:0] header_words_left;
    reg [2:0] data_words_left;
    reg [9:0] units_left;

    wire out_slot_free = !out_valid || out_ready;
    wire [3:0] state = header_active ? 4'd1 :
                       load_active   ? 4'd6 :
                       data_active   ? 4'd7 : 4'd0;

    assign busy = header_active || load_active || data_active || out_valid;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            header_active <= 1'b0;
            load_active <= 1'b0;
            data_active <= 1'b0;
            header_shift <= 80'd0;
            data_shift <= 64'd0;
            header_words_left <= 3'd0;
            data_words_left <= 3'd0;
            units_left <= 10'd0;
            unit_ready <= 1'b0;
            out_valid <= 1'b0;
            out_data <= 16'd0;
            protocol_error <= 1'b0;
        end else begin
            if (out_valid && out_ready) begin
                out_valid <= 1'b0;
                out_data <= 16'd0;
            end

            if (!header_active && !load_active && !data_active) begin
                unit_ready <= 1'b0;
                if (start) begin
                    header_shift <= {{6'd0, total_units},
                                     {8'd0, chunk_count},
                                     raw_mask,
                                     seq,
                                     16'hba64};
                    header_words_left <= 3'd5;
                    units_left <= total_units;
                    header_active <= 1'b1;
                    if (total_units == 10'd0) begin
                        protocol_error <= 1'b1;
                    end
                end
            end

            if (header_active && out_slot_free && (header_words_left != 3'd0)) begin
                out_valid <= 1'b1;
                out_data <= header_shift[15:0];
                header_shift <= {16'd0, header_shift[79:16]};
                if (header_words_left == 3'd1) begin
                    header_words_left <= 3'd0;
                    header_active <= 1'b0;
                    load_active <= 1'b1;
                    unit_ready <= 1'b1;
                end else begin
                    header_words_left <= header_words_left - 3'd1;
                end
            end

            if (load_active) begin
                unit_ready <= 1'b1;
                if (unit_valid) begin
                    data_shift <= unit_data;
                    data_words_left <= 3'd4;
                    unit_ready <= 1'b0;
                    load_active <= 1'b0;
                    data_active <= 1'b1;
                    if (units_left == 10'd0) begin
                        protocol_error <= 1'b1;
                    end else begin
                        units_left <= units_left - 10'd1;
                    end
                end
            end

            if (data_active && out_slot_free && (data_words_left != 3'd0)) begin
                out_valid <= 1'b1;
                out_data <= data_shift[15:0];
                data_shift <= {16'd0, data_shift[63:16]};
                if (data_words_left == 3'd1) begin
                    data_words_left <= 3'd0;
                    data_active <= 1'b0;
                    if (units_left == 10'd0) begin
                        unit_ready <= 1'b0;
                    end else begin
                        load_active <= 1'b1;
                        unit_ready <= 1'b1;
                    end
                end else begin
                    data_words_left <= data_words_left - 3'd1;
                end
            end
        end
    end
endmodule

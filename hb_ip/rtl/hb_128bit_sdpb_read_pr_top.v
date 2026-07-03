`timescale 1ns/1ps

module hb_128bit_sdpb_read_pr_top (
    input  wire       wr_clk,
    input  wire       rd_clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire reset = ~reset_n;

    reg wr_en;
    reg [8:0] wr_addr;
    reg [127:0] wr_data;

    reg rd_start;
    reg rd_block_id;
    wire rd_busy;
    wire out_valid;
    wire out_first;
    wire out_last;
    wire [6:0] out_index;
    wire [127:0] out_data;
    wire out_done;

    reg wr_block_id;
    reg [6:0] wr_index;
    reg [7:0] out_sample0;
    reg [7:0] out_sample1;
    reg [7:0] out_sample2;
    reg [7:0] out_sample3;
    reg started;
    reg [15:0] burst_count;

    hb_128bit_sdpb_read #(
        .READ_MODE(1'b1)
    ) reader (
        .wr_clk(wr_clk),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_clk(rd_clk),
        .reset(reset),
        .rd_start(rd_start),
        .rd_block_id(rd_block_id),
        .rd_busy(rd_busy),
        .out_valid(out_valid),
        .out_first(out_first),
        .out_last(out_last),
        .out_index(out_index),
        .out_data(out_data),
        .out_done(out_done)
    );

    function [127:0] make_word;
        input block;
        input [6:0] index;
        input [15:0] salt;
        reg [31:0] a;
        begin
            a = {8'h69, salt[7:0], block, index};
            make_word = {
                a ^ 32'h10203040,
                a ^ 32'h55667788,
                a ^ 32'h9abcdef0,
                a ^ 32'h0f1e2d3c
            };
        end
    endfunction

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            wr_en <= 1'b0;
            wr_addr <= 9'd0;
            wr_data <= 128'd0;
            wr_block_id <= 1'b0;
            wr_index <= 7'd0;
        end else begin
            wr_en <= 1'b1;
            wr_addr <= {1'b0, wr_block_id, wr_index};
            wr_data <= make_word(wr_block_id, wr_index, {8'h00, wr_block_id, wr_index});

            if (wr_index == 7'd127) begin
                wr_index <= 7'd0;
                wr_block_id <= ~wr_block_id;
            end else begin
                wr_index <= wr_index + 7'd1;
            end
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_start <= 1'b0;
            rd_block_id <= 1'b0;
            out_sample0 <= 8'd0;
            out_sample1 <= 8'd0;
            out_sample2 <= 8'd0;
            out_sample3 <= 8'd0;
            burst_count <= 16'd0;
            started <= 1'b0;
        end else begin
            rd_start <= 1'b0;

            if (!started) begin
                rd_start <= 1'b1;
                rd_block_id <= 1'b0;
                burst_count <= burst_count + 16'd1;
                started <= 1'b1;
            end

            if (out_valid) begin
                out_sample0 <= out_sample0 ^ out_data[7:0] ^ {5'd0, out_first, out_last, out_index[0]};
                out_sample1 <= out_sample1 ^ out_data[39:32] ^ {5'd0, out_first, out_last, out_index[1]};
                out_sample2 <= out_sample2 ^ out_data[71:64] ^ {5'd0, out_first, out_last, out_index[2]};
                out_sample3 <= out_sample3 ^ out_data[103:96] ^ {5'd0, out_first, out_last, out_index[3]};
            end
        end
    end

    assign status = {
        rd_busy,
        out_valid,
        out_done,
        rd_block_id,
        out_sample3[0],
        out_sample2[0],
        out_sample1[0],
        out_sample0[0]
    };
endmodule

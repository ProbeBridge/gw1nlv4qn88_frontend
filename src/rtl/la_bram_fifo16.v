`timescale 1ns/1ps

module la_bram_fifo16 (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [15:0] wr_data,
    output wire        full,
    input  wire        rd_en,
    output wire [15:0] rd_data,
    output reg         rd_valid,
    output wire        empty,
    output reg  [9:0]  level
);
    reg [8:0] wr_ptr;
    reg [8:0] rd_ptr;
    wire [35:0] ram_rd_data;
    wire do_write = wr_en && !full;
    wire do_read = rd_en && !empty;

    assign full = level == 10'd512;
    assign empty = level == 10'd0;
    assign rd_data = ram_rd_data[15:0];

    la_board_sdp36 ram (
        .clk(clk),
        .reset(reset),
        .wr_en(do_write),
        .wr_addr(wr_ptr),
        .wr_data({20'd0, wr_data}),
        .rd_addr(rd_ptr),
        .rd_data(ram_rd_data)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_ptr <= 9'd0;
            rd_ptr <= 9'd0;
            level <= 10'd0;
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= do_read;

            if (do_write) begin
                wr_ptr <= wr_ptr + 1'b1;
            end

            if (do_read) begin
                rd_ptr <= rd_ptr + 1'b1;
            end

            case ({do_write, do_read})
                2'b10: level <= level + 1'b1;
                2'b01: level <= level - 1'b1;
                default: level <= level;
            endcase
        end
    end
endmodule

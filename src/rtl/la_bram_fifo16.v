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
    output wire [9:0]  level
);
    reg [8:0] wr_ptr;
    reg [8:0] rd_ptr;
    reg full_r;
    reg empty_r;
    wire [35:0] ram_rd_data;
    wire [8:0] wr_ptr_inc;
    wire [8:0] rd_ptr_inc;
    wire going_full;
    wire going_empty;
    wire do_write = wr_en && !full_r;
    wire do_read = rd_en && !empty_r;

    assign wr_ptr_inc = wr_ptr + 9'd1;
    assign rd_ptr_inc = rd_ptr + 9'd1;
    assign going_full = wr_ptr_inc == rd_ptr;
    assign going_empty = rd_ptr_inc == wr_ptr;
    assign full = full_r;
    assign empty = empty_r;
    assign rd_data = ram_rd_data[15:0];

`ifdef SIM
    reg [9:0] level_r;
    assign level = level_r;
`else
    assign level = 10'd0;
`endif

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
            full_r <= 1'b0;
            empty_r <= 1'b1;
            rd_valid <= 1'b0;
`ifdef SIM
            level_r <= 10'd0;
`endif
        end else begin
            rd_valid <= do_read;
            case ({do_write, do_read})
                2'b10: begin
                    wr_ptr <= wr_ptr_inc;
                    full_r <= going_full;
                    empty_r <= 1'b0;
                end
                2'b01: begin
                    rd_ptr <= rd_ptr_inc;
                    full_r <= 1'b0;
                    empty_r <= going_empty;
                end
                2'b11: begin
                    wr_ptr <= wr_ptr_inc;
                    rd_ptr <= rd_ptr_inc;
                end
                default: begin
                    wr_ptr <= wr_ptr;
                    rd_ptr <= rd_ptr;
                end
            endcase
`ifdef SIM
            case ({do_write, do_read})
                2'b10: level_r <= level_r + 10'd1;
                2'b01: level_r <= level_r - 10'd1;
                default: level_r <= level_r;
            endcase
`endif
        end
    end
endmodule

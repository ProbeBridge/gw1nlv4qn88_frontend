`timescale 1ns/1ps

module la_async_fifo_small #(
    parameter integer DATA_WIDTH = 8,
    parameter integer ADDR_BITS = 3
) (
    input  wire                  wr_clk,
    input  wire                  rd_clk,
    input  wire                  reset,
    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  full,
    input  wire                  rd_en,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output reg                   rd_valid,
    output wire                  empty
);
    reg [DATA_WIDTH-1:0] mem [0:(1 << ADDR_BITS)-1];
    reg [ADDR_BITS:0] wr_bin;
    reg [ADDR_BITS:0] wr_gray;
    reg [ADDR_BITS:0] rd_bin;
    reg [ADDR_BITS:0] rd_gray;
    reg [ADDR_BITS:0] rd_gray_wr1;
    reg [ADDR_BITS:0] rd_gray_wr2;
    reg [ADDR_BITS:0] wr_gray_rd1;
    reg [ADDR_BITS:0] wr_gray_rd2;
    reg full_r;
    reg rd_can_read;

    wire do_write = wr_en && !full_r;
    wire rd_available = (rd_gray != wr_gray_rd2);
    wire do_read = rd_en && rd_can_read;
    wire [ADDR_BITS:0] wr_bin_next = wr_bin + {{ADDR_BITS{1'b0}}, do_write};
    wire [ADDR_BITS:0] wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;
    wire [ADDR_BITS:0] rd_bin_next = rd_bin + {{ADDR_BITS{1'b0}}, do_read};
    wire [ADDR_BITS:0] rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;
    wire full_next = (wr_gray_next == {~rd_gray_wr2[ADDR_BITS:ADDR_BITS-1], rd_gray_wr2[ADDR_BITS-2:0]});

    assign full = full_r;
    assign empty = !rd_can_read;

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            wr_bin <= {ADDR_BITS+1{1'b0}};
            wr_gray <= {ADDR_BITS+1{1'b0}};
            rd_gray_wr1 <= {ADDR_BITS+1{1'b0}};
            rd_gray_wr2 <= {ADDR_BITS+1{1'b0}};
            full_r <= 1'b0;
        end else begin
            rd_gray_wr1 <= rd_gray;
            rd_gray_wr2 <= rd_gray_wr1;
            if (do_write) begin
                mem[wr_bin[ADDR_BITS-1:0]] <= wr_data;
                wr_bin <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end
            full_r <= full_next;
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_bin <= {ADDR_BITS+1{1'b0}};
            rd_gray <= {ADDR_BITS+1{1'b0}};
            wr_gray_rd1 <= {ADDR_BITS+1{1'b0}};
            wr_gray_rd2 <= {ADDR_BITS+1{1'b0}};
            rd_data <= {DATA_WIDTH{1'b0}};
            rd_valid <= 1'b0;
            rd_can_read <= 1'b0;
        end else begin
            wr_gray_rd1 <= wr_gray;
            wr_gray_rd2 <= wr_gray_rd1;
            rd_valid <= do_read;
            if (do_read) begin
                rd_data <= mem[rd_bin[ADDR_BITS-1:0]];
                rd_bin <= rd_bin_next;
                rd_gray <= rd_gray_next;
            end
            if (do_read) begin
                rd_can_read <= 1'b0;
            end else begin
                rd_can_read <= rd_available;
            end
        end
    end
endmodule

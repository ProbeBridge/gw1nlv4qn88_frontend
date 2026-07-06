`timescale 1ns/1ps

module fpga_bridge_async_fifo #(
    parameter integer DATA_WIDTH = 8,
    parameter integer ADDR_BITS = 11
) (
    input  wire                  wr_clk,
    input  wire                  rd_clk,
    input  wire                  reset,

    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  full,
    output reg  [ADDR_BITS:0]    wr_level,
    output reg  [ADDR_BITS:0]    wr_space,

    input  wire                  rd_en,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output reg                   rd_valid,
    output wire                  empty,
    output reg  [ADDR_BITS:0]    rd_level
);
`ifdef FPGA_BRIDGE_SIM_FIFO
    localparam integer DEPTH = (1 << ADDR_BITS);
    localparam [ADDR_BITS:0] DEPTH_LEVEL = (1 << ADDR_BITS);

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    reg [ADDR_BITS:0] wr_bin;
    reg [ADDR_BITS:0] wr_gray;
    reg [ADDR_BITS:0] rd_bin;
    reg [ADDR_BITS:0] rd_gray;

    reg [ADDR_BITS:0] rd_gray_wr1;
    reg [ADDR_BITS:0] rd_gray_wr2;
    reg [ADDR_BITS:0] wr_gray_rd1;
    reg [ADDR_BITS:0] wr_gray_rd2;
    reg [ADDR_BITS:0] rd_bin_wr_r;
    reg [ADDR_BITS:0] wr_bin_rd_r;
    reg full_r;
    reg empty_r;

    function [ADDR_BITS:0] bin_to_gray;
        input [ADDR_BITS:0] value;
        begin
            bin_to_gray = (value >> 1) ^ value;
        end
    endfunction

    function [ADDR_BITS:0] gray_to_bin;
        input [ADDR_BITS:0] value;
        integer i;
        begin
            gray_to_bin[ADDR_BITS] = value[ADDR_BITS];
            for (i = ADDR_BITS - 1; i >= 0; i = i - 1) begin
                gray_to_bin[i] = gray_to_bin[i + 1] ^ value[i];
            end
        end
    endfunction

    assign full = full_r;
    assign empty = empty_r;

    wire do_write = wr_en && !full_r;
    wire do_read = rd_en && !empty_r;

    wire [ADDR_BITS:0] wr_bin_next = wr_bin + {{ADDR_BITS{1'b0}}, do_write};
    wire [ADDR_BITS:0] rd_bin_next = rd_bin + {{ADDR_BITS{1'b0}}, do_read};
    wire [ADDR_BITS:0] wr_gray_next = bin_to_gray(wr_bin_next);
    wire [ADDR_BITS:0] rd_gray_next = bin_to_gray(rd_bin_next);
    wire full_next = (wr_gray_next == {~rd_gray_wr2[ADDR_BITS:ADDR_BITS-1], rd_gray_wr2[ADDR_BITS-2:0]});
    wire empty_next = (rd_gray_next == wr_gray_rd2);
    wire [ADDR_BITS:0] wr_level_next = wr_bin_next - rd_bin_wr_r;
    wire [ADDR_BITS:0] rd_level_next = wr_bin_rd_r - rd_bin_next;

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            wr_bin <= {ADDR_BITS+1{1'b0}};
            wr_gray <= {ADDR_BITS+1{1'b0}};
            rd_gray_wr1 <= {ADDR_BITS+1{1'b0}};
            rd_gray_wr2 <= {ADDR_BITS+1{1'b0}};
            rd_bin_wr_r <= {ADDR_BITS+1{1'b0}};
            wr_level <= {ADDR_BITS+1{1'b0}};
            wr_space <= DEPTH_LEVEL;
            full_r <= 1'b0;
        end else begin
            rd_gray_wr1 <= rd_gray;
            rd_gray_wr2 <= rd_gray_wr1;
            rd_bin_wr_r <= gray_to_bin(rd_gray_wr2);
            wr_level <= wr_level_next;
            wr_space <= DEPTH_LEVEL - wr_level;
            full_r <= full_next;
            if (do_write) begin
                mem[wr_bin[ADDR_BITS-1:0]] <= wr_data;
                wr_bin <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_bin <= {ADDR_BITS+1{1'b0}};
            rd_gray <= {ADDR_BITS+1{1'b0}};
            wr_gray_rd1 <= {ADDR_BITS+1{1'b0}};
            wr_gray_rd2 <= {ADDR_BITS+1{1'b0}};
            wr_bin_rd_r <= {ADDR_BITS+1{1'b0}};
            rd_level <= {ADDR_BITS+1{1'b0}};
            rd_data <= {DATA_WIDTH{1'b0}};
            rd_valid <= 1'b0;
            empty_r <= 1'b1;
        end else begin
            wr_gray_rd1 <= wr_gray;
            wr_gray_rd2 <= wr_gray_rd1;
            wr_bin_rd_r <= gray_to_bin(wr_gray_rd2);
            rd_level <= rd_level_next;
            rd_valid <= do_read;
            empty_r <= empty_next;
            if (do_read) begin
                rd_data <= mem[rd_bin[ADDR_BITS-1:0]];
                rd_bin <= rd_bin_next;
                rd_gray <= rd_gray_next;
            end
        end
    end
`else
    localparam [ADDR_BITS:0] DEPTH_LEVEL = (1 << ADDR_BITS);

    wire [ADDR_BITS:0] wnum;
    wire [ADDR_BITS:0] rnum;
    wire [DATA_WIDTH-1:0] q;
    wire full_w;
    wire empty_w;

    assign full = full_w;
    assign empty = empty_w;

    always @* begin
        wr_level = wnum;
        wr_space = DEPTH_LEVEL - wnum;
        rd_level = rnum;
        rd_data = q;
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= rd_en && !empty_w;
        end
    end

    gowin_fifo_hs_2k8 fifo_ip (
        .Data(wr_data),
        .WrReset(reset),
        .RdReset(reset),
        .WrClk(wr_clk),
        .RdClk(rd_clk),
        .WrEn(wr_en),
        .RdEn(rd_en),
        .Wnum(wnum),
        .Rnum(rnum),
        .Q(q),
        .Empty(empty_w),
        .Full(full_w)
    );
`endif
endmodule

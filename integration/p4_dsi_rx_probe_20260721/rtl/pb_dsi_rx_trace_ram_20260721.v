`timescale 1ns / 1ps

module pb_dsi_rx_trace_ram_20260721 (
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [31:0] wr_data,
    input  wire [8:0]  rd_addr,
    output wire [31:0] rd_data
);
`ifdef SIM
    reg [31:0] mem [0:511];
    reg [31:0] rd_q;
    integer i;

    initial begin
        rd_q = 32'd0;
        for (i = 0; i < 512; i = i + 1) begin
            mem[i] = 32'd0;
        end
    end

    always @(posedge wr_clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_q <= 32'd0;
        end else begin
            rd_q <= mem[rd_addr];
        end
    end

    assign rd_data = rd_q;
`else
    wire [35:0] ram_do;

    SDPX9B ram (
        .DO(ram_do),
        .DI({4'd0, wr_data}),
        .CLKA(wr_clk),
        .CEA(wr_en),
        .RESETA(reset),
        .CLKB(rd_clk),
        .CEB(1'b1),
        .RESETB(reset),
        .OCE(1'b1),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({wr_addr, 5'b00000}),
        .ADB({rd_addr, 5'b00000})
    );
    defparam ram.READ_MODE = 1'b0;
    defparam ram.BIT_WIDTH_0 = 36;
    defparam ram.BIT_WIDTH_1 = 36;
    defparam ram.BLK_SEL_0 = 3'b000;
    defparam ram.BLK_SEL_1 = 3'b000;
    defparam ram.RESET_MODE = "ASYNC";

    assign rd_data = ram_do[31:0];
`endif
endmodule

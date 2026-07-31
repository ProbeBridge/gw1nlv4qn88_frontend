`timescale 1ns / 1ps

// One Gowin BSRAM with a 512x32 write port and a 2048x8 read port.
// The byte address is {word_addr, lane}; lane 0 is wr_data[7:0].
module pb_lv9_sdpb_512x32_2048x8_20260731 (
    input  wire         wr_clk,
    input  wire         wr_en,
    input  wire [8:0]   wr_addr,
    input  wire [31:0]  wr_data,
    input  wire         rd_clk,
    input  wire         rd_reset,
    input  wire         rd_en,
    input  wire [8:0]   rd_word_addr,
    input  wire [1:0]   rd_lane,
    output wire [7:0]   rd_data
);
`ifdef SIM
    reg [31:0] mem [0:511];
    reg [7:0] rd_data_q;

    always @(posedge wr_clk) begin
        if (wr_en)
            mem[wr_addr] <= wr_data;
    end

    always @(posedge rd_clk or posedge rd_reset) begin
        if (rd_reset) begin
            rd_data_q <= 8'd0;
        end else if (rd_en) begin
            case (rd_lane)
                2'd0: rd_data_q <= mem[rd_word_addr][7:0];
                2'd1: rd_data_q <= mem[rd_word_addr][15:8];
                2'd2: rd_data_q <= mem[rd_word_addr][23:16];
                default: rd_data_q <= mem[rd_word_addr][31:24];
            endcase
        end
    end

    assign rd_data = rd_data_q;
`else
    wire [31:0] ram_do;

    SDPB ram (
        .DO(ram_do),
        .DI(wr_data),
        .CLKA(wr_clk),
        .CEA(wr_en),
        .RESETA(1'b0),
        .CLKB(rd_clk),
        .CEB(rd_en),
        .RESETB(rd_reset),
        .OCE(1'b1),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({wr_addr, 1'b0, 4'b1111}),
        .ADB({rd_word_addr, rd_lane, 3'b000})
    );
    defparam ram.READ_MODE = 1'b0;
    defparam ram.BIT_WIDTH_0 = 32;
    defparam ram.BIT_WIDTH_1 = 8;
    defparam ram.BLK_SEL_0 = 3'b000;
    defparam ram.BLK_SEL_1 = 3'b000;
    defparam ram.RESET_MODE = "ASYNC";

    assign rd_data = ram_do[7:0];
`endif
endmodule

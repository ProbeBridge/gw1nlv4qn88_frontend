`timescale 1ns/1ps

module la_board_sdp36_dc #(
    parameter READ_MODE = 1'b0
) (
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [35:0] wr_data,
    input  wire [8:0]  rd_addr,
    output wire [35:0] rd_data
);
`ifdef SIM
    reg [35:0] mem [0:511];
    reg [35:0] rd_q;
    reg [35:0] rd_pipe_q;
    integer i;

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            for (i = 0; i < 512; i = i + 1) begin
                mem[i] <= 36'd0;
            end
        end else if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
    end

    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            rd_q <= 36'd0;
            rd_pipe_q <= 36'd0;
        end else begin
            rd_q <= mem[rd_addr];
            rd_pipe_q <= rd_q;
        end
    end

    assign rd_data = READ_MODE ? rd_pipe_q : rd_q;
`else
    SDPX9B ram (
        .DO(rd_data),
        .DI(wr_data),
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
    defparam ram.READ_MODE = READ_MODE;
    defparam ram.BIT_WIDTH_0 = 36;
    defparam ram.BIT_WIDTH_1 = 36;
    defparam ram.BLK_SEL_0 = 3'b000;
    defparam ram.BLK_SEL_1 = 3'b000;
    defparam ram.RESET_MODE = "ASYNC";
`endif
endmodule

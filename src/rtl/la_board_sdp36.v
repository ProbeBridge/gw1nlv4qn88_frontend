`timescale 1ns/1ps

module la_board_sdp36 (
    input  wire        clk,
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
    integer i;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rd_q <= 36'd0;
            for (i = 0; i < 512; i = i + 1) begin
                mem[i] <= 36'd0;
            end
        end else begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            rd_q <= mem[rd_addr];
        end
    end

    assign rd_data = rd_q;
`else
    SDPX9B ram (
        .DO(rd_data),
        .DI(wr_data),
        .CLKA(clk),
        .CEA(wr_en),
        .RESETA(reset),
        .CLKB(clk),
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
`endif
endmodule

module la_board_raw_bank128 (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [127:0] wr_data,
    input  wire [8:0]  rd_addr,
    output wire [127:0] rd_data
);
    wire [35:0] rd0;
    wire [35:0] rd1;
    wire [35:0] rd2;
    wire [35:0] rd3;

    la_board_sdp36 ram0 (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[31:0]}),
        .rd_addr(rd_addr),
        .rd_data(rd0)
    );

    la_board_sdp36 ram1 (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[63:32]}),
        .rd_addr(rd_addr),
        .rd_data(rd1)
    );

    la_board_sdp36 ram2 (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[95:64]}),
        .rd_addr(rd_addr),
        .rd_data(rd2)
    );

    la_board_sdp36 ram3 (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[127:96]}),
        .rd_addr(rd_addr),
        .rd_data(rd3)
    );

    assign rd_data = {rd3[31:0], rd2[31:0], rd1[31:0], rd0[31:0]};
endmodule

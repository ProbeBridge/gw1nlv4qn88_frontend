`timescale 1ns/1ps

/*
 * hb_128bit_sdpb_read
 *
 * Four SDPX9B blocks are used as one 512 x 128-bit semi-dual-port RAM.
 * Port A is the write side. Port B is driven by a fixed 128-beat burst
 * reader. Once a read burst starts, out_valid is asserted for 128
 * consecutive rd_clk cycles after the RAM/read-output latency.
 *
 * Address map for the first product step:
 *
 *   block 0: addr 0   .. 127
 *   block 1: addr 128 .. 255
 *
 * Addresses 256..511 are physically present but unused by the ping-pong
 * reader. The caller must avoid reading and writing the same address at the
 * same time.
 */
module hb_128bit_sdpb_read #(
    parameter READ_MODE = 1'b0
) (
    input  wire         wr_clk,
    input  wire         wr_en,
    input  wire [8:0]   wr_addr,
    input  wire [127:0] wr_data,

    input  wire         rd_clk,
    input  wire         reset,
    input  wire         rd_start,
    input  wire         rd_block_id,

    output reg          rd_busy,
    output reg          out_valid,
    output reg          out_first,
    output reg          out_last,
    output reg  [6:0]   out_index,
    output reg  [127:0] out_data,
    output reg          out_done
);
    localparam integer VALID_TAP = READ_MODE ? 2 : 1;

    reg        issue_active;
    reg        issue_first;
    reg        issue_last;
    reg        rd_block_q;
    reg [6:0]  issue_index;
    reg [8:0]  rd_addr;

    reg        valid_pipe [0:2];
    reg [6:0]  index_pipe [0:2];
    reg        first_pipe [0:2];
    reg        last_pipe [0:2];

    wire [35:0] rd0;
    wire [35:0] rd1;
    wire [35:0] rd2;
    wire [35:0] rd3;
    wire [127:0] ram_rd_data = {rd3[31:0], rd2[31:0], rd1[31:0], rd0[31:0]};

    wire start_fire = rd_start;
    wire issue_fire = issue_active;
    wire issue_first_fire = issue_active && issue_first;
    wire issue_last_fire = issue_active && issue_last;
    wire [8:0] issue_addr_now = {1'b0, rd_block_q, issue_index};
    wire last_output_fire = last_pipe[VALID_TAP];

    integer i;

    hb_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram0 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[31:0]}),
        .rd_addr(rd_addr),
        .rd_data(rd0)
    );

    hb_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram1 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[63:32]}),
        .rd_addr(rd_addr),
        .rd_data(rd1)
    );

    hb_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram2 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[95:64]}),
        .rd_addr(rd_addr),
        .rd_data(rd2)
    );

    hb_sdp36_dc #(
        .READ_MODE(READ_MODE)
    ) ram3 (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({4'd0, wr_data[127:96]}),
        .rd_addr(rd_addr),
        .rd_data(rd3)
    );

    always @(posedge rd_clk) begin
        if (reset) begin
            rd_busy <= 1'b0;
            out_valid <= 1'b0;
            out_first <= 1'b0;
            out_last <= 1'b0;
            out_index <= 7'd0;
            out_data <= 128'd0;
            out_done <= 1'b0;
            issue_active <= 1'b0;
            issue_first <= 1'b0;
            issue_last <= 1'b0;
            rd_block_q <= 1'b0;
            issue_index <= 7'd0;
            rd_addr <= 9'd0;
            for (i = 0; i < 3; i = i + 1) begin
                valid_pipe[i] <= 1'b0;
                index_pipe[i] <= 7'd0;
                first_pipe[i] <= 1'b0;
                last_pipe[i] <= 1'b0;
            end
        end else begin
            out_done <= 1'b0;

            if (issue_fire) begin
                rd_addr <= issue_addr_now;
            end

            valid_pipe[0] <= issue_fire;
            index_pipe[0] <= issue_index;
            first_pipe[0] <= issue_first_fire;
            last_pipe[0] <= issue_last_fire;
            for (i = 1; i < 3; i = i + 1) begin
                valid_pipe[i] <= valid_pipe[i - 1];
                index_pipe[i] <= index_pipe[i - 1];
                first_pipe[i] <= first_pipe[i - 1];
                last_pipe[i] <= last_pipe[i - 1];
            end

            out_data <= ram_rd_data;
            out_valid <= valid_pipe[VALID_TAP];
            out_index <= index_pipe[VALID_TAP];
            out_first <= first_pipe[VALID_TAP];
            out_last <= last_output_fire;
            if (last_output_fire) begin
                out_done <= 1'b1;
            end

            if (start_fire) begin
                rd_busy <= 1'b1;
                issue_active <= 1'b1;
                issue_first <= 1'b1;
                issue_last <= 1'b0;
                rd_block_q <= rd_block_id;
            end else if (issue_fire) begin
                issue_first <= 1'b0;
                issue_last <= (issue_index == 7'd126);
                issue_index <= issue_index + 7'd1;
                if (issue_last) begin
                    issue_active <= 1'b0;
                    rd_busy <= 1'b0;
                end
            end
        end
    end
endmodule

module hb_sdp36_dc #(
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

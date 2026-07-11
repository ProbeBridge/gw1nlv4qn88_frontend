`timescale 1ns / 1ps

module pb_frame_reg_overlay_20260711 (
    input  wire        clk,
    input  wire        reset,
    input  wire        reg_wr_en,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    output reg  [7:0]  reg_rdata,
    output reg         frame_pop_req,
    output reg         frame_clear_req,

    input  wire        fifo_empty,
    input  wire        fifo_full,
    input  wire [11:0] fifo_level,
    input  wire        fifo_overflow_seen,
    input  wire        fifo_underflow_seen,
    input  wire [31:0] frame_read_word,
    input  wire        frame_read_valid,
    input  wire [15:0] frame_word_count,
    input  wire [15:0] frame_release_count,
    input  wire        frame_write_seen,
    input  wire        frame_release_seen,
    input  wire        desc_pop_seen
);
    localparam [7:0] REG_FRAME_CTRL      = 8'h34;
    localparam [7:0] REG_FRAME_STATUS    = 8'h35;
    localparam [7:0] REG_FRAME_LEVEL_L   = 8'h36;
    localparam [7:0] REG_FRAME_LEVEL_H   = 8'h37;
    localparam [7:0] REG_FRAME_WORD_B0   = 8'h38;
    localparam [7:0] REG_FRAME_WORD_B1   = 8'h39;
    localparam [7:0] REG_FRAME_WORD_B2   = 8'h3a;
    localparam [7:0] REG_FRAME_WORD_B3   = 8'h3b;
    localparam [7:0] REG_FRAME_WR_CNT_L  = 8'h3c;
    localparam [7:0] REG_FRAME_WR_CNT_H  = 8'h3d;
    localparam [7:0] REG_FRAME_REL_CNT_L = 8'h3e;
    localparam [7:0] REG_FRAME_REL_CNT_H = 8'h3f;

    always @* begin
        case (reg_addr)
            REG_FRAME_CTRL:      reg_rdata = 8'h00;
            REG_FRAME_STATUS:    reg_rdata = {frame_read_valid, desc_pop_seen, frame_release_seen, frame_write_seen, fifo_underflow_seen, fifo_overflow_seen, fifo_full, fifo_empty};
            REG_FRAME_LEVEL_L:   reg_rdata = fifo_level[7:0];
            REG_FRAME_LEVEL_H:   reg_rdata = {4'b0000, fifo_level[11:8]};
            REG_FRAME_WORD_B0:   reg_rdata = frame_read_word[7:0];
            REG_FRAME_WORD_B1:   reg_rdata = frame_read_word[15:8];
            REG_FRAME_WORD_B2:   reg_rdata = frame_read_word[23:16];
            REG_FRAME_WORD_B3:   reg_rdata = frame_read_word[31:24];
            REG_FRAME_WR_CNT_L:  reg_rdata = frame_word_count[7:0];
            REG_FRAME_WR_CNT_H:  reg_rdata = frame_word_count[15:8];
            REG_FRAME_REL_CNT_L: reg_rdata = frame_release_count[7:0];
            REG_FRAME_REL_CNT_H: reg_rdata = frame_release_count[15:8];
            default:             reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            frame_pop_req <= 1'b0;
            frame_clear_req <= 1'b0;
        end else begin
            frame_pop_req <= reg_wr_en && (reg_addr == REG_FRAME_CTRL) && reg_wdata[0];
            frame_clear_req <= reg_wr_en && (reg_addr == REG_FRAME_CTRL) && reg_wdata[1];
        end
    end
endmodule

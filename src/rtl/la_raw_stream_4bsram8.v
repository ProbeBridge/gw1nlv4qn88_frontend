`timescale 1ns/1ps

module la_raw_stream_4bsram8 #(
    parameter integer BLOCK_FRAMES = 64
) (
    input  wire         pclk,
    input  wire         reset,
    input  wire         enable,
    input  wire [127:0] channel_major,
    output reg          out_valid,
    output reg  [7:0]   out_data,
    output reg          overflow,
    output reg  [15:0]  block_seq,
    output reg          capture_active,
    output wire         stream_busy
);
    localparam [15:0] RAW_PAYLOAD_BYTES = BLOCK_FRAMES * 16;
    localparam [7:0]  BLOCK_FRAMES_BYTE = BLOCK_FRAMES;

    localparam [2:0] S_IDLE      = 3'd0;
    localparam [2:0] S_HDR       = 3'd1;
    localparam [2:0] S_SET_FRAME = 3'd2;
    localparam [2:0] S_WAIT0     = 3'd3;
    localparam [2:0] S_WAIT1     = 3'd4;
    localparam [2:0] S_EMIT      = 3'd5;

    reg wr_bank;
    reg [8:0] cap_frame;
    reg [1:0] bank_filled;
    reg [15:0] bank_seq0;
    reg [15:0] bank_seq1;

    reg ram_wr_en;
    reg [8:0] ram_wr_addr;
    reg [127:0] ram_wr_data;
    reg [8:0] ram_rd_addr;
    wire [127:0] ram_rd_data;

    reg [2:0] stream_state;
    reg stream_bank;
    reg [15:0] stream_seq;
    reg [7:0] stream_flags;
    reg [3:0] hdr_idx;
    reg [8:0] rd_frame_idx;
    reg [127:0] read_shift;
    reg [3:0] byte_idx;

    wire wr_bank_filled = wr_bank ? bank_filled[1] : bank_filled[0];
    wire start_capture = enable && !capture_active && !wr_bank_filled;
    wire cap_write = capture_active || start_capture;

    assign stream_busy = stream_state != S_IDLE;

    la_board_raw_bank128 raw_store (
        .clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(ram_rd_addr),
        .rd_data(ram_rd_data)
    );

    function [7:0] header_byte;
        input [3:0] idx;
        begin
            case (idx)
                4'd0: header_byte = 8'h55;
                4'd1: header_byte = 8'haa;
                4'd2: header_byte = 8'h4c;
                4'd3: header_byte = 8'h00;
                4'd4: header_byte = stream_seq[7:0];
                4'd5: header_byte = stream_seq[15:8];
                4'd6: header_byte = BLOCK_FRAMES_BYTE;
                4'd7: header_byte = stream_flags;
                4'd8: header_byte = RAW_PAYLOAD_BYTES[7:0];
                4'd9: header_byte = RAW_PAYLOAD_BYTES[15:8];
                default: header_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            wr_bank <= 1'b0;
            cap_frame <= 9'd0;
            bank_filled <= 2'b00;
            bank_seq0 <= 16'd0;
            bank_seq1 <= 16'd0;
            block_seq <= 16'd0;
            capture_active <= 1'b0;
            overflow <= 1'b0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 128'd0;
            ram_rd_addr <= 9'd0;
            stream_state <= S_IDLE;
            stream_bank <= 1'b0;
            stream_seq <= 16'd0;
            stream_flags <= 8'd0;
            hdr_idx <= 4'd0;
            rd_frame_idx <= 9'd0;
            read_shift <= 128'd0;
            byte_idx <= 4'd0;
            out_valid <= 1'b0;
            out_data <= 8'd0;
        end else begin
            out_valid <= 1'b0;
            out_data <= 8'd0;

            ram_wr_en <= cap_write;
            ram_wr_addr <= {wr_bank, cap_frame[7:0]};
            ram_wr_data <= channel_major;

            if (!cap_write && enable && wr_bank_filled) begin
                overflow <= 1'b1;
            end

            if (cap_write) begin
                capture_active <= 1'b1;
                if (cap_frame == (BLOCK_FRAMES - 1)) begin
                    capture_active <= 1'b0;
                    cap_frame <= 9'd0;
                    if (wr_bank) begin
                        bank_filled[1] <= 1'b1;
                        bank_seq1 <= block_seq;
                    end else begin
                        bank_filled[0] <= 1'b1;
                        bank_seq0 <= block_seq;
                    end
                    wr_bank <= ~wr_bank;
                    block_seq <= block_seq + 16'd1;
                end else begin
                    cap_frame <= cap_frame + 9'd1;
                end
            end else begin
                capture_active <= 1'b0;
                cap_frame <= 9'd0;
            end

            case (stream_state)
                S_IDLE: begin
                    if (bank_filled[0]) begin
                        stream_bank <= 1'b0;
                        stream_seq <= bank_seq0;
                        stream_flags <= {5'd0, overflow, 1'b1, 1'b0};
                        hdr_idx <= 4'd0;
                        stream_state <= S_HDR;
                    end else if (bank_filled[1]) begin
                        stream_bank <= 1'b1;
                        stream_seq <= bank_seq1;
                        stream_flags <= {5'd0, overflow, 1'b1, 1'b0};
                        hdr_idx <= 4'd0;
                        stream_state <= S_HDR;
                    end
                end

                S_HDR: begin
                    out_valid <= 1'b1;
                    out_data <= header_byte(hdr_idx);
                    if (hdr_idx == 4'd9) begin
                        rd_frame_idx <= 9'd0;
                        stream_state <= S_SET_FRAME;
                    end else begin
                        hdr_idx <= hdr_idx + 4'd1;
                    end
                end

                S_SET_FRAME: begin
                    ram_rd_addr <= {stream_bank, rd_frame_idx[7:0]};
                    stream_state <= S_WAIT0;
                end

                S_WAIT0: begin
                    stream_state <= S_WAIT1;
                end

                S_WAIT1: begin
                    read_shift <= ram_rd_data;
                    byte_idx <= 4'd0;
                    stream_state <= S_EMIT;
                end

                S_EMIT: begin
                    out_valid <= 1'b1;
                    out_data <= read_shift[7:0];
                    read_shift <= {8'd0, read_shift[127:8]};
                    if (byte_idx == 4'd15) begin
                        if (rd_frame_idx == (BLOCK_FRAMES - 1)) begin
                            if (stream_bank) begin
                                bank_filled[1] <= 1'b0;
                            end else begin
                                bank_filled[0] <= 1'b0;
                            end
                            stream_state <= S_IDLE;
                        end else begin
                            rd_frame_idx <= rd_frame_idx + 9'd1;
                            stream_state <= S_SET_FRAME;
                        end
                    end else begin
                        byte_idx <= byte_idx + 4'd1;
                    end
                end

                default: stream_state <= S_IDLE;
            endcase
        end
    end
endmodule

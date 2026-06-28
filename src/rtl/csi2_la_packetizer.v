`timescale 1ns/1ps

module csi2_la_packetizer #(
    parameter integer PAYLOAD_BYTES = 64,
    parameter [1:0]   VC            = 2'b00,
    parameter [5:0]   DATA_TYPE     = 6'h30
) (
    input  wire        byteclk,
    input  wire        reset_n,
    input  wire        start,
    input  wire [15:0] payload_word,
    input  wire        payload_valid,
    output wire        payload_ready,
    output reg         busy,
    output reg         frame_done,
    output reg         hs_clk_en,
    output reg         hs_data_en,
    output wire [7:0]  hs_clk,
    output reg  [7:0]  hs_data0,
    output reg  [7:0]  hs_data1,
    output reg  [1:0]  lp_clk_out,
    output reg  [1:0]  lp_data0_out,
    output reg  [1:0]  lp_data1_out,
    output reg  [3:0]  state_dbg
);
    localparam integer PAYLOAD_WORDS = PAYLOAD_BYTES / 2;
    localparam [15:0]  PAYLOAD_BYTES_U16 = PAYLOAD_BYTES[15:0];

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_LP01       = 4'd1;
    localparam [3:0] ST_LP00       = 4'd2;
    localparam [3:0] ST_HS_PRIME   = 4'd3;
    localparam [3:0] ST_FS0        = 4'd4;
    localparam [3:0] ST_FS1        = 4'd5;
    localparam [3:0] ST_LONG0      = 4'd6;
    localparam [3:0] ST_LONG1      = 4'd7;
    localparam [3:0] ST_PAYLOAD    = 4'd8;
    localparam [3:0] ST_CRC        = 4'd9;
    localparam [3:0] ST_FE0        = 4'd10;
    localparam [3:0] ST_FE1        = 4'd11;
    localparam [3:0] ST_HS_TAIL    = 4'd12;
    localparam [3:0] ST_DONE       = 4'd13;

    reg [3:0]  state;
    reg [7:0]  wait_count;
    reg [15:0] payload_count;
    reg [15:0] crc;
    reg [15:0] frame_number;

    wire [7:0] fs_di   = {VC, 6'h00};
    wire [7:0] fe_di   = {VC, 6'h01};
    wire [7:0] long_di = {VC, DATA_TYPE};

    wire [7:0] fs_ecc   = csi2_ecc24({frame_number[15:8], frame_number[7:0], fs_di});
    wire [7:0] fe_ecc   = csi2_ecc24({frame_number[15:8], frame_number[7:0], fe_di});
    wire [7:0] long_ecc = csi2_ecc24({PAYLOAD_BYTES_U16[15:8], PAYLOAD_BYTES_U16[7:0], long_di});
    wire [15:0] crc_next = csi2_crc16_word(crc, payload_word);

    assign hs_clk = 8'h55;
    assign payload_ready = (state == ST_PAYLOAD);

    function [7:0] csi2_ecc24;
        input [23:0] d;
        reg [7:0] e;
        begin
            e[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^ d[7] ^
                   d[10] ^ d[11] ^ d[13] ^ d[16] ^ d[20] ^
                   d[21] ^ d[22] ^ d[23];
            e[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^ d[8] ^
                   d[10] ^ d[12] ^ d[14] ^ d[17] ^ d[20] ^
                   d[21] ^ d[22] ^ d[23];
            e[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^ d[9] ^
                   d[11] ^ d[12] ^ d[15] ^ d[18] ^ d[20] ^
                   d[21] ^ d[22];
            e[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^ d[9] ^
                   d[13] ^ d[14] ^ d[15] ^ d[19] ^ d[20] ^
                   d[21] ^ d[23];
            e[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^ d[9] ^
                   d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[20] ^
                   d[22] ^ d[23];
            e[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^
                   d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^
                   d[21] ^ d[22] ^ d[23];
            e[7:6] = 2'b00;
            csi2_ecc24 = e;
        end
    endfunction

    function [15:0] csi2_crc16_byte;
        input [15:0] crc_in;
        input [7:0]  data;
        integer i;
        reg [15:0] crc_work;
        begin
            crc_work = crc_in;
            for (i = 0; i < 8; i = i + 1) begin
                if (crc_work[0] ^ data[i]) begin
                    crc_work = (crc_work >> 1) ^ 16'h8408;
                end else begin
                    crc_work = crc_work >> 1;
                end
            end
            csi2_crc16_byte = crc_work;
        end
    endfunction

    function [15:0] csi2_crc16_word;
        input [15:0] crc_in;
        input [15:0] word;
        reg [15:0] crc_mid;
        begin
            crc_mid = csi2_crc16_byte(crc_in, word[7:0]);
            csi2_crc16_word = csi2_crc16_byte(crc_mid, word[15:8]);
        end
    endfunction

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            state         <= ST_IDLE;
            wait_count    <= 8'd0;
            payload_count <= 16'd0;
            crc           <= 16'hffff;
            frame_number  <= 16'd0;
            busy          <= 1'b0;
            frame_done    <= 1'b0;
            hs_clk_en     <= 1'b0;
            hs_data_en    <= 1'b0;
            hs_data0      <= 8'h00;
            hs_data1      <= 8'h00;
            lp_clk_out    <= 2'b11;
            lp_data0_out  <= 2'b11;
            lp_data1_out  <= 2'b11;
            state_dbg     <= ST_IDLE;
        end else begin
            frame_done <= 1'b0;
            state_dbg  <= state;

            case (state)
                ST_IDLE: begin
                    busy         <= 1'b0;
                    hs_clk_en    <= 1'b0;
                    hs_data_en   <= 1'b0;
                    lp_clk_out   <= 2'b11;
                    lp_data0_out <= 2'b11;
                    lp_data1_out <= 2'b11;
                    if (start) begin
                        busy       <= 1'b1;
                        wait_count <= 8'd0;
                        state      <= ST_LP01;
                    end
                end

                ST_LP01: begin
                    busy         <= 1'b1;
                    hs_clk_en    <= 1'b0;
                    hs_data_en   <= 1'b0;
                    lp_clk_out   <= 2'b01;
                    lp_data0_out <= 2'b01;
                    lp_data1_out <= 2'b01;
                    if (wait_count == 8'd5) begin
                        wait_count <= 8'd0;
                        state      <= ST_LP00;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_LP00: begin
                    lp_clk_out   <= 2'b00;
                    lp_data0_out <= 2'b00;
                    lp_data1_out <= 2'b00;
                    if (wait_count == 8'd5) begin
                        wait_count <= 8'd0;
                        state      <= ST_HS_PRIME;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_HS_PRIME: begin
                    hs_clk_en  <= 1'b1;
                    hs_data_en <= 1'b0;
                    if (wait_count == 8'd3) begin
                        wait_count <= 8'd0;
                        state      <= ST_FS0;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_FS0: begin
                    hs_clk_en  <= 1'b1;
                    hs_data_en <= 1'b1;
                    hs_data0   <= fs_di;
                    hs_data1   <= frame_number[7:0];
                    state      <= ST_FS1;
                end

                ST_FS1: begin
                    hs_data0 <= frame_number[15:8];
                    hs_data1 <= fs_ecc;
                    state    <= ST_LONG0;
                end

                ST_LONG0: begin
                    hs_data0 <= long_di;
                    hs_data1 <= PAYLOAD_BYTES_U16[7:0];
                    crc      <= 16'hffff;
                    state    <= ST_LONG1;
                end

                ST_LONG1: begin
                    hs_data0      <= PAYLOAD_BYTES_U16[15:8];
                    hs_data1      <= long_ecc;
                    payload_count <= 16'd0;
                    state         <= ST_PAYLOAD;
                end

                ST_PAYLOAD: begin
                    if (payload_valid) begin
                        hs_data0      <= payload_word[7:0];
                        hs_data1      <= payload_word[15:8];
                        crc           <= crc_next;
                        payload_count <= payload_count + 16'd1;
                        if (payload_count == (PAYLOAD_WORDS - 1)) begin
                            state <= ST_CRC;
                        end
                    end
                end

                ST_CRC: begin
                    hs_data0 <= crc[7:0];
                    hs_data1 <= crc[15:8];
                    state    <= ST_FE0;
                end

                ST_FE0: begin
                    hs_data0 <= fe_di;
                    hs_data1 <= frame_number[7:0];
                    state    <= ST_FE1;
                end

                ST_FE1: begin
                    hs_data0 <= frame_number[15:8];
                    hs_data1 <= fe_ecc;
                    state    <= ST_HS_TAIL;
                end

                ST_HS_TAIL: begin
                    hs_data_en   <= 1'b0;
                    lp_data0_out <= 2'b11;
                    lp_data1_out <= 2'b11;
                    if (wait_count == 8'd7) begin
                        wait_count <= 8'd0;
                        state      <= ST_DONE;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_DONE: begin
                    hs_clk_en    <= 1'b0;
                    hs_data_en   <= 1'b0;
                    lp_clk_out   <= 2'b11;
                    lp_data0_out <= 2'b11;
                    lp_data1_out <= 2'b11;
                    frame_done   <= 1'b1;
                    busy         <= 1'b0;
                    frame_number <= frame_number + 16'd1;
                    state        <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

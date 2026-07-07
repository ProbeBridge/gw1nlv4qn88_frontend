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
    output reg         payload_ready,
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
    function integer clog2_int;
        input integer value;
        integer work;
        begin
            work = value - 1;
            for (clog2_int = 0; work > 0; clog2_int = clog2_int + 1) begin
                work = work >> 1;
            end
        end
    endfunction

    localparam integer PAYLOAD_WORDS = PAYLOAD_BYTES / 2;
    localparam integer PAYLOAD_COUNT_BITS = clog2_int(PAYLOAD_WORDS + 1);
    localparam [15:0]  PAYLOAD_BYTES_U16 = PAYLOAD_BYTES[15:0];
    localparam [PAYLOAD_COUNT_BITS-1:0] PAYLOAD_LAST_WORD = PAYLOAD_WORDS - 1;
    localparam [PAYLOAD_COUNT_BITS-1:0] PAYLOAD_PRELAST_WORD = PAYLOAD_WORDS - 2;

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
    reg [PAYLOAD_COUNT_BITS-1:0] payload_count;
    reg [15:0] payload_word_q;
    reg        payload_word_q_valid;
    reg [15:0] crc;
    reg [15:0] frame_number;
    reg [15:0] frame_number_tx;
    reg [7:0]  fs_ecc_q;
    reg [7:0]  fe_ecc_q;
    reg [7:0]  long_ecc_q;
    reg        hs_data_en_i;
    reg [7:0]  hs_data0_i;
    reg [7:0]  hs_data1_i;

    wire [7:0] fs_di   = {VC, 6'h00};
    wire [7:0] fe_di   = {VC, 6'h01};
    wire [7:0] long_di = {VC, DATA_TYPE};

    wire [15:0] crc_next = csi2_crc16_word_parallel(crc, payload_word_q);
    wire payload_accept = payload_ready && payload_valid;

    assign hs_clk = 8'h55;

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

    function [15:0] csi2_crc16_word_parallel;
        input [15:0] crc_in;
        input [15:0] word;
        begin
            csi2_crc16_word_parallel[0] = crc_in[4] ^ crc_in[5] ^ crc_in[8] ^ crc_in[12] ^ word[4] ^ word[5] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[1] = crc_in[5] ^ crc_in[6] ^ crc_in[9] ^ crc_in[13] ^ word[5] ^ word[6] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[2] = crc_in[6] ^ crc_in[7] ^ crc_in[10] ^ crc_in[14] ^ word[6] ^ word[7] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[3] = crc_in[0] ^ crc_in[7] ^ crc_in[8] ^ crc_in[11] ^ crc_in[15] ^ word[0] ^ word[7] ^ word[8] ^ word[11] ^ word[15];
            csi2_crc16_word_parallel[4] = crc_in[0] ^ crc_in[1] ^ crc_in[4] ^ crc_in[5] ^ crc_in[9] ^ word[0] ^ word[1] ^ word[4] ^ word[5] ^ word[9];
            csi2_crc16_word_parallel[5] = crc_in[1] ^ crc_in[2] ^ crc_in[5] ^ crc_in[6] ^ crc_in[10] ^ word[1] ^ word[2] ^ word[5] ^ word[6] ^ word[10];
            csi2_crc16_word_parallel[6] = crc_in[0] ^ crc_in[2] ^ crc_in[3] ^ crc_in[6] ^ crc_in[7] ^ crc_in[11] ^ word[0] ^ word[2] ^ word[3] ^ word[6] ^ word[7] ^ word[11];
            csi2_crc16_word_parallel[7] = crc_in[0] ^ crc_in[1] ^ crc_in[3] ^ crc_in[4] ^ crc_in[7] ^ crc_in[8] ^ crc_in[12] ^ word[0] ^ word[1] ^ word[3] ^ word[4] ^ word[7] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[8] = crc_in[0] ^ crc_in[1] ^ crc_in[2] ^ crc_in[4] ^ crc_in[5] ^ crc_in[8] ^ crc_in[9] ^ crc_in[13] ^ word[0] ^ word[1] ^ word[2] ^ word[4] ^ word[5] ^ word[8] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[9] = crc_in[1] ^ crc_in[2] ^ crc_in[3] ^ crc_in[5] ^ crc_in[6] ^ crc_in[9] ^ crc_in[10] ^ crc_in[14] ^ word[1] ^ word[2] ^ word[3] ^ word[5] ^ word[6] ^ word[9] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[10] = crc_in[2] ^ crc_in[3] ^ crc_in[4] ^ crc_in[6] ^ crc_in[7] ^ crc_in[10] ^ crc_in[11] ^ crc_in[15] ^ word[2] ^ word[3] ^ word[4] ^ word[6] ^ word[7] ^ word[10] ^ word[11] ^ word[15];
            csi2_crc16_word_parallel[11] = crc_in[0] ^ crc_in[3] ^ crc_in[7] ^ crc_in[11] ^ word[0] ^ word[3] ^ word[7] ^ word[11];
            csi2_crc16_word_parallel[12] = crc_in[0] ^ crc_in[1] ^ crc_in[4] ^ crc_in[8] ^ crc_in[12] ^ word[0] ^ word[1] ^ word[4] ^ word[8] ^ word[12];
            csi2_crc16_word_parallel[13] = crc_in[1] ^ crc_in[2] ^ crc_in[5] ^ crc_in[9] ^ crc_in[13] ^ word[1] ^ word[2] ^ word[5] ^ word[9] ^ word[13];
            csi2_crc16_word_parallel[14] = crc_in[2] ^ crc_in[3] ^ crc_in[6] ^ crc_in[10] ^ crc_in[14] ^ word[2] ^ word[3] ^ word[6] ^ word[10] ^ word[14];
            csi2_crc16_word_parallel[15] = crc_in[3] ^ crc_in[4] ^ crc_in[7] ^ crc_in[11] ^ crc_in[15] ^ word[3] ^ word[4] ^ word[7] ^ word[11] ^ word[15];
        end
    endfunction

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            state         <= ST_IDLE;
            wait_count    <= 8'd0;
            payload_count <= {PAYLOAD_COUNT_BITS{1'b0}};
            payload_word_q <= 16'd0;
            payload_word_q_valid <= 1'b0;
            crc           <= 16'hffff;
            frame_number  <= 16'd0;
            frame_number_tx <= 16'd0;
            fs_ecc_q      <= 8'd0;
            fe_ecc_q      <= 8'd0;
            long_ecc_q    <= 8'd0;
            hs_data_en_i  <= 1'b0;
            hs_data0_i    <= 8'h00;
            hs_data1_i    <= 8'h00;
            payload_ready <= 1'b0;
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
            hs_data0   <= hs_data0_i;
            hs_data1   <= hs_data1_i;
            hs_data_en <= hs_data_en_i;
            hs_data_en_i <= 1'b0;
            payload_ready <= 1'b0;

            case (state)
                ST_IDLE: begin
                    busy         <= 1'b0;
                    hs_clk_en    <= 1'b0;
                    lp_clk_out   <= 2'b11;
                    lp_data0_out <= 2'b11;
                    lp_data1_out <= 2'b11;
                    if (start) begin
                        busy       <= 1'b1;
                        wait_count <= 8'd0;
                        frame_number_tx <= frame_number;
                        frame_number <= frame_number + 16'd1;
                        fs_ecc_q   <= csi2_ecc24({frame_number[15:8], frame_number[7:0], fs_di});
                        fe_ecc_q   <= csi2_ecc24({frame_number[15:8], frame_number[7:0], fe_di});
                        long_ecc_q <= csi2_ecc24({PAYLOAD_BYTES_U16[15:8], PAYLOAD_BYTES_U16[7:0], long_di});
                        state      <= ST_LP01;
                    end
                end

                ST_LP01: begin
                    busy         <= 1'b1;
                    hs_clk_en    <= 1'b0;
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
                    if (wait_count == 8'd3) begin
                        wait_count <= 8'd0;
                        state      <= ST_FS0;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_FS0: begin
                    hs_clk_en  <= 1'b1;
                    hs_data_en_i <= 1'b1;
                    hs_data0_i   <= fs_di;
                    hs_data1_i   <= frame_number_tx[7:0];
                    state      <= ST_FS1;
                end

                ST_FS1: begin
                    hs_data_en_i <= 1'b1;
                    hs_data0_i <= frame_number_tx[15:8];
                    hs_data1_i <= fs_ecc_q;
                    state    <= ST_LONG0;
                end

                ST_LONG0: begin
                    hs_data_en_i <= 1'b1;
                    hs_data0_i <= long_di;
                    hs_data1_i <= PAYLOAD_BYTES_U16[7:0];
                    crc      <= 16'hffff;
                    payload_ready <= 1'b1;
                    state    <= ST_LONG1;
                end

                ST_LONG1: begin
                    hs_data_en_i  <= 1'b1;
                    hs_data0_i    <= PAYLOAD_BYTES_U16[15:8];
                    hs_data1_i    <= long_ecc_q;
                    payload_count <= {PAYLOAD_COUNT_BITS{1'b0}};
                    if (payload_accept) begin
                        payload_word_q       <= payload_word;
                        payload_word_q_valid <= 1'b1;
                        payload_ready        <= (PAYLOAD_WORDS > 1);
                    end else begin
                        payload_word_q_valid <= 1'b0;
                        payload_ready        <= 1'b1;
                    end
                    state         <= ST_PAYLOAD;
                end

                ST_PAYLOAD: begin
                    if (payload_word_q_valid) begin
                        hs_data_en_i  <= 1'b1;
                        hs_data0_i    <= payload_word_q[7:0];
                        hs_data1_i    <= payload_word_q[15:8];
                        crc           <= crc_next;
                        payload_count <= payload_count + 1'b1;
                        if (payload_count == PAYLOAD_LAST_WORD) begin
                            payload_word_q_valid <= 1'b0;
                            state                <= ST_CRC;
                        end else if (payload_accept) begin
                            payload_word_q       <= payload_word;
                            payload_word_q_valid <= 1'b1;
                            payload_ready        <= (payload_count != PAYLOAD_PRELAST_WORD);
                        end else begin
                            payload_word_q_valid <= 1'b0;
                            payload_ready        <= 1'b1;
                        end
                    end else if (payload_accept) begin
                        payload_word_q       <= payload_word;
                        payload_word_q_valid <= 1'b1;
                        payload_ready        <= (payload_count != PAYLOAD_LAST_WORD);
                    end else begin
                        payload_ready        <= 1'b1;
                    end
                end

                ST_CRC: begin
                    hs_data_en_i <= 1'b1;
                    hs_data0_i   <= crc[7:0];
                    hs_data1_i   <= crc[15:8];
                    state        <= ST_FE0;
                end

                ST_FE0: begin
                    hs_data_en_i <= 1'b1;
                    hs_data0_i   <= fe_di;
                    hs_data1_i   <= frame_number_tx[7:0];
                    state        <= ST_FE1;
                end

                ST_FE1: begin
                    hs_data_en_i <= 1'b1;
                    hs_data0_i   <= frame_number_tx[15:8];
                    hs_data1_i   <= fe_ecc_q;
                    state        <= ST_HS_TAIL;
                end

                ST_HS_TAIL: begin
                    if (wait_count == 8'd0) begin
                        lp_data0_out <= 2'b00;
                        lp_data1_out <= 2'b00;
                    end else begin
                        lp_data0_out <= 2'b11;
                        lp_data1_out <= 2'b11;
                    end
                    payload_word_q_valid <= 1'b0;
                    if (wait_count == 8'd7) begin
                        wait_count <= 8'd0;
                        state      <= ST_DONE;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end

                ST_DONE: begin
                    hs_clk_en    <= 1'b0;
                    lp_clk_out   <= 2'b11;
                    lp_data0_out <= 2'b11;
                    lp_data1_out <= 2'b11;
                    frame_done   <= 1'b1;
                    busy         <= 1'b0;
                    state        <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

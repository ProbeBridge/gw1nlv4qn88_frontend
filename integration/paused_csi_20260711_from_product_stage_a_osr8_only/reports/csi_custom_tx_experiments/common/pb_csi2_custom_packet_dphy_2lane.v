`timescale 1ns / 1ps

// Fixed-function CSI-2 TX formatter for VC0 RAW8 over two byte-striped lanes.
// The low-level serializer sees one complete, independently framed D-PHY HS
// burst per CSI-2 packet. The forwarded clock remains in HS for the frame.
module pb_csi2_custom_packet_dphy_2lane #(
    parameter integer PAYLOAD_BYTES       = 1920,
    parameter integer LINES_PER_FRAME     = 546,
    parameter integer LPX_CYCLES          = 5,
    parameter integer HS_PREP_CYCLES      = 5,
    parameter integer HS_ZERO_CYCLES      = 20,
    parameter integer CLK_PREP_CYCLES     = 5,
    parameter integer CLK_ZERO_CYCLES     = 15,
    parameter integer HS_TRAIL_CYCLES     = 10,
    parameter integer HS_EXIT_CYCLES      = 10,
    parameter [1:0]   VC                  = 2'b00,
    parameter [5:0]   DATA_TYPE           = 6'h2a
) (
    input  wire        byteclk,
    input  wire        reset_n,
    input  wire        start,
    input  wire [7:0]  packet_gap_cycles,

    input  wire [15:0] payload_word,
    input  wire        payload_valid,
    output reg         payload_ready,
    output reg         payload_line_start,
    output reg         payload_underflow,

    output reg         busy,
    output reg         frame_done,
    output reg  [15:0] frame_number,
    output reg  [9:0]  line_number,
    output reg  [4:0]  state_dbg,

    output reg         hs_clk_en,
    output reg         hs_data_en,
    output wire [7:0]  hs_clk_data,
    output reg  [7:0]  hs_data0,
    output reg  [7:0]  hs_data1,
    output reg  [1:0]  lp_clk_out,
    output reg  [1:0]  lp_data_out
);
    localparam integer PAYLOAD_WORDS = PAYLOAD_BYTES / 2;
    localparam [15:0] PAYLOAD_BYTES_U16 = PAYLOAD_BYTES;
    localparam [15:0] PAYLOAD_LAST_WORD = PAYLOAD_WORDS - 1;

    localparam [1:0] PKT_FS  = 2'd0;
    localparam [1:0] PKT_RAW = 2'd1;
    localparam [1:0] PKT_FE  = 2'd2;

    localparam [4:0] ST_IDLE        = 5'd0;
    localparam [4:0] ST_CLK_LPX     = 5'd1;
    localparam [4:0] ST_CLK_PREP    = 5'd2;
    localparam [4:0] ST_CLK_ZERO    = 5'd3;
    localparam [4:0] ST_DATA_LPX    = 5'd4;
    localparam [4:0] ST_DATA_PREP   = 5'd5;
    localparam [4:0] ST_DATA_ZERO   = 5'd6;
    localparam [4:0] ST_SYNC        = 5'd7;
    localparam [4:0] ST_HEADER0     = 5'd8;
    localparam [4:0] ST_HEADER1     = 5'd9;
    localparam [4:0] ST_PAYLOAD     = 5'd10;
    localparam [4:0] ST_CRC         = 5'd11;
    localparam [4:0] ST_TRAIL       = 5'd12;
    localparam [4:0] ST_DATA_EXIT   = 5'd13;
    localparam [4:0] ST_PACKET_GAP  = 5'd14;
    localparam [4:0] ST_LINE_START  = 5'd15;
    localparam [4:0] ST_PREFETCH    = 5'd16;
    localparam [4:0] ST_CLK_TRAIL   = 5'd17;
    localparam [4:0] ST_CLK_EXIT    = 5'd18;
    localparam [4:0] ST_DONE        = 5'd19;

    reg [4:0]  state;
    reg [7:0]  wait_count;
    reg [1:0]  packet_kind;
    reg [15:0] payload_index;
    reg [15:0] payload_q;
    reg [15:0] crc;
    reg [7:0]  fs_ecc;
    reg [7:0]  fe_ecc;
    reg [7:0]  raw_ecc;
    reg [7:0]  trail0;
    reg [7:0]  trail1;

    wire [7:0] fs_di  = {VC, 6'h00};
    wire [7:0] fe_di  = {VC, 6'h01};
    wire [7:0] raw_di = {VC, DATA_TYPE};
    wire [15:0] crc_next = csi2_crc16_word_parallel(crc, payload_q);

    // Hold HS-0 through T_CLK-ZERO, then start the forwarded clock without
    // dropping hs_clk_en between packets in the frame.
    assign hs_clk_data = (state == ST_CLK_ZERO || state == ST_CLK_TRAIL) ?
                         8'h00 : 8'haa;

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

    always @* begin
        state_dbg = state;
        payload_ready = 1'b0;
        payload_line_start = 1'b0;
        hs_clk_en = 1'b0;
        hs_data_en = 1'b0;
        hs_data0 = 8'h00;
        hs_data1 = 8'h00;
        lp_clk_out = 2'b11;
        lp_data_out = 2'b11;

        case (state)
            ST_CLK_LPX: begin
                lp_clk_out = 2'b01;
            end
            ST_CLK_PREP: begin
                lp_clk_out = 2'b00;
            end
            ST_CLK_ZERO: begin
                hs_clk_en = 1'b1;
            end
            ST_DATA_LPX: begin
                hs_clk_en = 1'b1;
                lp_data_out = 2'b01;
            end
            ST_DATA_PREP: begin
                hs_clk_en = 1'b1;
                lp_data_out = 2'b00;
            end
            ST_DATA_ZERO: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
            end
            ST_SYNC: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                hs_data0 = 8'hb8;
                hs_data1 = 8'hb8;
            end
            ST_HEADER0: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                case (packet_kind)
                    PKT_FS: begin
                        hs_data0 = fs_di;
                        hs_data1 = frame_number[7:0];
                    end
                    PKT_FE: begin
                        hs_data0 = fe_di;
                        hs_data1 = frame_number[7:0];
                    end
                    default: begin
                        hs_data0 = raw_di;
                        hs_data1 = PAYLOAD_BYTES_U16[7:0];
                    end
                endcase
            end
            ST_HEADER1: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                case (packet_kind)
                    PKT_FS: begin
                        hs_data0 = frame_number[15:8];
                        hs_data1 = fs_ecc;
                    end
                    PKT_FE: begin
                        hs_data0 = frame_number[15:8];
                        hs_data1 = fe_ecc;
                    end
                    default: begin
                        hs_data0 = PAYLOAD_BYTES_U16[15:8];
                        hs_data1 = raw_ecc;
                    end
                endcase
            end
            ST_PAYLOAD: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                hs_data0 = payload_q[7:0];
                hs_data1 = payload_q[15:8];
                payload_ready = (payload_index != PAYLOAD_LAST_WORD);
            end
            ST_CRC: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                hs_data0 = crc[7:0];
                hs_data1 = crc[15:8];
            end
            ST_TRAIL: begin
                hs_clk_en = 1'b1;
                hs_data_en = 1'b1;
                hs_data0 = trail0;
                hs_data1 = trail1;
            end
            ST_DATA_EXIT, ST_PACKET_GAP, ST_LINE_START, ST_PREFETCH: begin
                hs_clk_en = 1'b1;
                if (state == ST_LINE_START) begin
                    payload_line_start = 1'b1;
                end
                if (state == ST_PREFETCH) begin
                    payload_ready = 1'b1;
                end
            end
            ST_CLK_TRAIL: begin
                hs_clk_en = 1'b1;
            end
            default: begin
            end
        endcase

        // The board combines separate LP and TLVDS pins through the D-PHY
        // resistor network. Keep the LP drivers at LP00 while the matching
        // HS driver is enabled; return to LP11 only after HS is disabled.
        if (hs_clk_en) begin
            lp_clk_out = 2'b00;
        end
        if (hs_data_en) begin
            lp_data_out = 2'b00;
        end
    end

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            state <= ST_IDLE;
            wait_count <= 8'd0;
            packet_kind <= PKT_FS;
            payload_index <= 16'd0;
            payload_q <= 16'd0;
            crc <= 16'hffff;
            fs_ecc <= 8'd0;
            fe_ecc <= 8'd0;
            raw_ecc <= 8'd0;
            trail0 <= 8'h00;
            trail1 <= 8'h00;
            busy <= 1'b0;
            frame_done <= 1'b0;
            frame_number <= 16'd1;
            line_number <= 10'd0;
            payload_underflow <= 1'b0;
        end else begin
            frame_done <= 1'b0;
            case (state)
                ST_IDLE: begin
                    busy <= 1'b0;
                    wait_count <= 8'd0;
                    if (start) begin
                        busy <= 1'b1;
                        packet_kind <= PKT_FS;
                        line_number <= 10'd0;
                        payload_underflow <= 1'b0;
                        fs_ecc <= csi2_ecc24({frame_number[15:8],
                                              frame_number[7:0], fs_di});
                        fe_ecc <= csi2_ecc24({frame_number[15:8],
                                              frame_number[7:0], fe_di});
                        raw_ecc <= csi2_ecc24({PAYLOAD_BYTES_U16[15:8],
                                               PAYLOAD_BYTES_U16[7:0], raw_di});
                        state <= ST_CLK_LPX;
                    end
                end
                ST_CLK_LPX: begin
                    if (wait_count == (LPX_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_CLK_PREP;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_CLK_PREP: begin
                    if (wait_count == (CLK_PREP_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_CLK_ZERO;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_CLK_ZERO: begin
                    if (wait_count == (CLK_ZERO_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_DATA_LPX;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_DATA_LPX: begin
                    if (wait_count == (LPX_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_DATA_PREP;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_DATA_PREP: begin
                    if (wait_count == (HS_PREP_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_DATA_ZERO;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_DATA_ZERO: begin
                    if (wait_count == (HS_ZERO_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_SYNC;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_SYNC: begin
                    state <= ST_HEADER0;
                end
                ST_HEADER0: begin
                    state <= ST_HEADER1;
                end
                ST_HEADER1: begin
                    if (packet_kind == PKT_RAW) begin
                        payload_index <= 16'd0;
                        crc <= 16'hffff;
                        state <= ST_PAYLOAD;
                    end else begin
                        trail0 <= hs_data0[7] ? 8'h00 : 8'hff;
                        trail1 <= hs_data1[7] ? 8'h00 : 8'hff;
                        wait_count <= 8'd0;
                        state <= ST_TRAIL;
                    end
                end
                ST_PAYLOAD: begin
                    crc <= crc_next;
                    if (payload_index == PAYLOAD_LAST_WORD) begin
                        state <= ST_CRC;
                    end else begin
                        payload_index <= payload_index + 16'd1;
                        if (payload_valid) begin
                            payload_q <= payload_word;
                        end else begin
                            payload_q <= 16'd0;
                            payload_underflow <= 1'b1;
                        end
                    end
                end
                ST_CRC: begin
                    trail0 <= hs_data0[7] ? 8'h00 : 8'hff;
                    trail1 <= hs_data1[7] ? 8'h00 : 8'hff;
                    wait_count <= 8'd0;
                    state <= ST_TRAIL;
                end
                ST_TRAIL: begin
                    if (wait_count == (HS_TRAIL_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_DATA_EXIT;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_DATA_EXIT: begin
                    if (wait_count == (HS_EXIT_CYCLES - 1)) begin
                        wait_count <= packet_gap_cycles;
                        if (packet_kind == PKT_FE && packet_gap_cycles == 0) begin
                            state <= ST_CLK_TRAIL;
                        end else if (packet_gap_cycles == 0) begin
                            if (packet_kind == PKT_FS) begin
                                packet_kind <= PKT_RAW;
                                state <= ST_LINE_START;
                            end else if (line_number == (LINES_PER_FRAME - 1)) begin
                                packet_kind <= PKT_FE;
                                state <= ST_DATA_LPX;
                            end else begin
                                line_number <= line_number + 10'd1;
                                state <= ST_LINE_START;
                            end
                        end else begin
                            state <= ST_PACKET_GAP;
                        end
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_PACKET_GAP: begin
                    if (wait_count == 8'd1) begin
                        wait_count <= 8'd0;
                        if (packet_kind == PKT_FE) begin
                            state <= ST_CLK_TRAIL;
                        end else if (packet_kind == PKT_FS) begin
                            packet_kind <= PKT_RAW;
                            state <= ST_LINE_START;
                        end else if (line_number == (LINES_PER_FRAME - 1)) begin
                            packet_kind <= PKT_FE;
                            state <= ST_DATA_LPX;
                        end else begin
                            line_number <= line_number + 10'd1;
                            state <= ST_LINE_START;
                        end
                    end else begin
                        wait_count <= wait_count - 8'd1;
                    end
                end
                ST_LINE_START: begin
                    state <= ST_PREFETCH;
                end
                ST_PREFETCH: begin
                    if (payload_valid) begin
                        payload_q <= payload_word;
                        state <= ST_DATA_LPX;
                    end
                end
                ST_CLK_TRAIL: begin
                    if (wait_count == (HS_TRAIL_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_CLK_EXIT;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_CLK_EXIT: begin
                    if (wait_count == (HS_EXIT_CYCLES - 1)) begin
                        wait_count <= 8'd0;
                        state <= ST_DONE;
                    end else begin
                        wait_count <= wait_count + 8'd1;
                    end
                end
                ST_DONE: begin
                    busy <= 1'b0;
                    frame_done <= 1'b1;
                    frame_number <= frame_number + 16'd1;
                    state <= ST_IDLE;
                end
                default: begin
                    state <= ST_IDLE;
                    busy <= 1'b0;
                end
            endcase
        end
    end
endmodule

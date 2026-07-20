`timescale 1ns / 1ps

// Fixed-function CSI-2 TX formatter for VC0 RAW8 over two byte-striped lanes.
// The low-level serializer sees one complete, independently framed D-PHY HS
// burst per CSI-2 packet. The forwarded clock remains in HS for the frame.
// Timing candidate: protocol/state/output logic is kept identical to F5B.
// Only the CRC feedback cone is rewritten as a two-level LUT4 matrix with a
// separate synchronous seed/clock-enable register process.
module pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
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
    output wire        payload_ready,
    output wire        payload_line_start,
    output reg         payload_underflow,

    output reg         busy,
    output reg         frame_done,
    output reg  [15:0] frame_number,
    output reg  [9:0]  line_number,
    output wire [4:0]  state_dbg,

    output wire        hs_clk_en,
    output wire        hs_data_en,
    output wire [7:0]  hs_clk_data,
    output wire [7:0]  hs_data0,
    output wire [7:0]  hs_data1,
    output wire [1:0]  lp_clk_out,
    output wire [1:0]  lp_data_out
);
    localparam integer PAYLOAD_WORDS = PAYLOAD_BYTES / 2;
    localparam [15:0] PAYLOAD_BYTES_U16 = PAYLOAD_BYTES;
    localparam [9:0] PAYLOAD_LAST_WORD = PAYLOAD_WORDS - 1;
    localparam [9:0] LINE_PENULT = (LINES_PER_FRAME > 1) ?
                                   (LINES_PER_FRAME - 2) : 0;

    localparam [1:0] PKT_FS  = 2'd0;
    localparam [1:0] PKT_RAW = 2'd1;
    localparam [1:0] PKT_FE  = 2'd2;

    localparam integer ST_IDLE        = 0;
    localparam integer ST_CLK_LPX     = 1;
    localparam integer ST_CLK_PREP    = 2;
    localparam integer ST_CLK_ZERO    = 3;
    localparam integer ST_DATA_LPX    = 4;
    localparam integer ST_DATA_PREP   = 5;
    localparam integer ST_DATA_ZERO   = 6;
    localparam integer ST_SYNC        = 7;
    localparam integer ST_HEADER0     = 8;
    localparam integer ST_HEADER1     = 9;
    localparam integer ST_PAYLOAD     = 10;
    localparam integer ST_CRC         = 11;
    localparam integer ST_TRAIL       = 12;
    localparam integer ST_DATA_EXIT   = 13;
    localparam integer ST_PACKET_GAP  = 14;
    localparam integer ST_LINE_START  = 15;
    localparam integer ST_PREFETCH    = 16;
    localparam integer ST_CLK_TRAIL   = 17;
    localparam integer ST_CLK_EXIT    = 18;
    localparam integer ST_DONE        = 19;

    reg [19:0] state;
    reg [4:0]  clk_lpx_count;
    reg [4:0]  clk_prep_count;
    reg [4:0]  clk_zero_count;
    reg [4:0]  data_lpx_count;
    reg [4:0]  data_prep_count;
    reg [4:0]  data_zero_count;
    reg [4:0]  data_trail_count;
    reg [4:0]  data_exit_count;
    reg        data_exit_last_q;
    reg [4:0]  clk_trail_count;
    reg [4:0]  clk_exit_count;
    reg [1:0]  packet_kind;
    reg        raw_header_pending;
    reg [9:0]  payload_index;
    reg [15:0] payload_q;
    reg        payload_ready_q;
    reg [15:0] crc;
    reg [7:0]  fs_ecc;
    reg [7:0]  fe_ecc;
    reg [7:0]  raw_ecc;
    reg [7:0]  trail0;
    reg [7:0]  trail1;
    reg        line_last_q;

    wire [7:0] fs_di  = {VC, 6'h00};
    wire [7:0] fe_di  = {VC, 6'h01};
    wire [7:0] raw_di = {VC, DATA_TYPE};
    // First-level terms use at most four raw inputs, so each pair maps to one
    // LUT4. The second-level equations below consume at most four terms.
    // Keep these boundaries: materializing crc^payload_q first would add a
    // third LUT level for the eight-term result bits.
    (* syn_keep = 1 *) wire crc_p_4_5 =
        crc[4] ^ payload_q[4] ^ crc[5] ^ payload_q[5];
    (* syn_keep = 1 *) wire crc_p_8_12 =
        crc[8] ^ payload_q[8] ^ crc[12] ^ payload_q[12];
    (* syn_keep = 1 *) wire crc_p_5_6 =
        crc[5] ^ payload_q[5] ^ crc[6] ^ payload_q[6];
    (* syn_keep = 1 *) wire crc_p_9_13 =
        crc[9] ^ payload_q[9] ^ crc[13] ^ payload_q[13];
    (* syn_keep = 1 *) wire crc_p_6_7 =
        crc[6] ^ payload_q[6] ^ crc[7] ^ payload_q[7];
    (* syn_keep = 1 *) wire crc_p_10_14 =
        crc[10] ^ payload_q[10] ^ crc[14] ^ payload_q[14];
    (* syn_keep = 1 *) wire crc_p_0_7 =
        crc[0] ^ payload_q[0] ^ crc[7] ^ payload_q[7];
    (* syn_keep = 1 *) wire crc_p_8_11 =
        crc[8] ^ payload_q[8] ^ crc[11] ^ payload_q[11];
    (* syn_keep = 1 *) wire crc_p_0_1 =
        crc[0] ^ payload_q[0] ^ crc[1] ^ payload_q[1];
    (* syn_keep = 1 *) wire crc_p_1_2 =
        crc[1] ^ payload_q[1] ^ crc[2] ^ payload_q[2];
    (* syn_keep = 1 *) wire crc_p_0_2 =
        crc[0] ^ payload_q[0] ^ crc[2] ^ payload_q[2];
    (* syn_keep = 1 *) wire crc_p_3_6 =
        crc[3] ^ payload_q[3] ^ crc[6] ^ payload_q[6];
    (* syn_keep = 1 *) wire crc_p_7_11 =
        crc[7] ^ payload_q[7] ^ crc[11] ^ payload_q[11];
    (* syn_keep = 1 *) wire crc_p_3_4 =
        crc[3] ^ payload_q[3] ^ crc[4] ^ payload_q[4];
    (* syn_keep = 1 *) wire crc_p_7_8 =
        crc[7] ^ payload_q[7] ^ crc[8] ^ payload_q[8];
    (* syn_keep = 1 *) wire crc_p_2_4 =
        crc[2] ^ payload_q[2] ^ crc[4] ^ payload_q[4];
    (* syn_keep = 1 *) wire crc_p_5_8 =
        crc[5] ^ payload_q[5] ^ crc[8] ^ payload_q[8];
    (* syn_keep = 1 *) wire crc_p_3_5 =
        crc[3] ^ payload_q[3] ^ crc[5] ^ payload_q[5];
    (* syn_keep = 1 *) wire crc_p_6_9 =
        crc[6] ^ payload_q[6] ^ crc[9] ^ payload_q[9];
    (* syn_keep = 1 *) wire crc_p_2_3 =
        crc[2] ^ payload_q[2] ^ crc[3] ^ payload_q[3];
    (* syn_keep = 1 *) wire crc_p_4_6 =
        crc[4] ^ payload_q[4] ^ crc[6] ^ payload_q[6];
    (* syn_keep = 1 *) wire crc_p_7_10 =
        crc[7] ^ payload_q[7] ^ crc[10] ^ payload_q[10];
    (* syn_keep = 1 *) wire crc_p_11_15 =
        crc[11] ^ payload_q[11] ^ crc[15] ^ payload_q[15];
    (* syn_keep = 1 *) wire crc_p_0_3 =
        crc[0] ^ payload_q[0] ^ crc[3] ^ payload_q[3];
    (* syn_keep = 1 *) wire crc_p_4_8 =
        crc[4] ^ payload_q[4] ^ crc[8] ^ payload_q[8];
    (* syn_keep = 1 *) wire crc_p_5_9 =
        crc[5] ^ payload_q[5] ^ crc[9] ^ payload_q[9];
    (* syn_keep = 1 *) wire crc_p_6_10 =
        crc[6] ^ payload_q[6] ^ crc[10] ^ payload_q[10];

    (* syn_keep = 1 *) wire crc_m_9 = crc[9] ^ payload_q[9];
    (* syn_keep = 1 *) wire crc_m_10 = crc[10] ^ payload_q[10];
    (* syn_keep = 1 *) wire crc_m_12 = crc[12] ^ payload_q[12];
    (* syn_keep = 1 *) wire crc_m_13 = crc[13] ^ payload_q[13];
    (* syn_keep = 1 *) wire crc_m_14 = crc[14] ^ payload_q[14];
    (* syn_keep = 1 *) wire crc_m_15 = crc[15] ^ payload_q[15];

    wire [15:0] crc_next;
    assign crc_next[0] = crc_p_4_5 ^ crc_p_8_12;
    assign crc_next[1] = crc_p_5_6 ^ crc_p_9_13;
    assign crc_next[2] = crc_p_6_7 ^ crc_p_10_14;
    assign crc_next[3] = crc_p_0_7 ^ crc_p_8_11 ^ crc_m_15;
    assign crc_next[4] = crc_p_0_1 ^ crc_p_4_5 ^ crc_m_9;
    assign crc_next[5] = crc_p_1_2 ^ crc_p_5_6 ^ crc_m_10;
    assign crc_next[6] = crc_p_0_2 ^ crc_p_3_6 ^ crc_p_7_11;
    assign crc_next[7] = crc_p_0_1 ^ crc_p_3_4 ^ crc_p_7_8 ^ crc_m_12;
    assign crc_next[8] = crc_p_0_1 ^ crc_p_2_4 ^ crc_p_5_8 ^
                         crc_p_9_13;
    assign crc_next[9] = crc_p_1_2 ^ crc_p_3_5 ^ crc_p_6_9 ^
                         crc_p_10_14;
    assign crc_next[10] = crc_p_2_3 ^ crc_p_4_6 ^ crc_p_7_10 ^
                          crc_p_11_15;
    assign crc_next[11] = crc_p_0_3 ^ crc_p_7_11;
    assign crc_next[12] = crc_p_0_1 ^ crc_p_4_8 ^ crc_m_12;
    assign crc_next[13] = crc_p_1_2 ^ crc_p_5_9 ^ crc_m_13;
    assign crc_next[14] = crc_p_2_3 ^ crc_p_6_10 ^ crc_m_14;
    assign crc_next[15] = crc_p_3_4 ^ crc_p_7_11 ^ crc_m_15;

    wire [7:0] header0_data0 = (packet_kind == PKT_FS) ? fs_di :
                               (packet_kind == PKT_FE) ? fe_di : raw_di;
    wire [7:0] header0_data1 = (packet_kind == PKT_RAW) ?
                               PAYLOAD_BYTES_U16[7:0] : frame_number[7:0];
    wire [7:0] header1_data0 = (packet_kind == PKT_RAW) ?
                               PAYLOAD_BYTES_U16[15:8] : frame_number[15:8];
    wire [7:0] header1_data1 = (packet_kind == PKT_FS) ? fs_ecc :
                               (packet_kind == PKT_FE) ? fe_ecc : raw_ecc;

    // The one-hot state bits are also the output predecode. The parallel
    // masks keep state-to-serializer paths shallow and avoid a wide binary
    // state decoder in front of the shell's bundle register.
    assign state_dbg[0] = state[ST_CLK_LPX] | state[ST_CLK_ZERO] |
                          state[ST_DATA_PREP] | state[ST_SYNC] |
                          state[ST_HEADER1] | state[ST_CRC] |
                          state[ST_DATA_EXIT] | state[ST_LINE_START] |
                          state[ST_CLK_TRAIL] | state[ST_DONE];
    assign state_dbg[1] = state[ST_CLK_PREP] | state[ST_CLK_ZERO] |
                          state[ST_DATA_ZERO] | state[ST_SYNC] |
                          state[ST_PAYLOAD] | state[ST_CRC] |
                          state[ST_PACKET_GAP] | state[ST_LINE_START] |
                          state[ST_CLK_EXIT] | state[ST_DONE];
    assign state_dbg[2] = state[ST_DATA_LPX] | state[ST_DATA_PREP] |
                          state[ST_DATA_ZERO] | state[ST_SYNC] |
                          state[ST_TRAIL] | state[ST_DATA_EXIT] |
                          state[ST_PACKET_GAP] | state[ST_LINE_START];
    assign state_dbg[3] = state[ST_HEADER0] | state[ST_HEADER1] |
                          state[ST_PAYLOAD] | state[ST_CRC] |
                          state[ST_TRAIL] | state[ST_DATA_EXIT] |
                          state[ST_PACKET_GAP] | state[ST_LINE_START];
    assign state_dbg[4] = state[ST_PREFETCH] | state[ST_CLK_TRAIL] |
                          state[ST_CLK_EXIT] | state[ST_DONE];

    // Registered one-cycle look-ahead keeps the payload source handshake out
    // of the payload_index timing cone. It is high for the initial prefetch
    // and for every payload beat that must fetch the following beat.
    assign payload_ready = payload_ready_q;
    assign payload_line_start = state[ST_LINE_START];

    assign hs_clk_en = ~(state[ST_IDLE] | state[ST_CLK_LPX] |
                         state[ST_CLK_PREP] | state[ST_PACKET_GAP] |
                         state[ST_CLK_EXIT] | state[ST_DONE]);
    assign hs_data_en = state[ST_DATA_ZERO] | state[ST_SYNC] |
                        state[ST_HEADER0] | state[ST_HEADER1] |
                        state[ST_PAYLOAD] | state[ST_CRC] |
                        state[ST_TRAIL];

    // Hold HS-0 through T_CLK-ZERO, then start the forwarded clock without
    // dropping hs_clk_en between packets in the frame.
    assign hs_clk_data = (state[ST_CLK_ZERO] || state[ST_CLK_TRAIL]) ?
                         8'h00 : 8'haa;

    assign hs_data0 = ({8{state[ST_SYNC]}} & 8'hb8) |
                      ({8{state[ST_HEADER0]}} & header0_data0) |
                      ({8{state[ST_HEADER1]}} & header1_data0) |
                      ({8{state[ST_PAYLOAD]}} & payload_q[7:0]) |
                      ({8{state[ST_CRC]}} & crc[7:0]) |
                      ({8{state[ST_TRAIL]}} & trail0);
    assign hs_data1 = ({8{state[ST_SYNC]}} & 8'hb8) |
                      ({8{state[ST_HEADER0]}} & header0_data1) |
                      ({8{state[ST_HEADER1]}} & header1_data1) |
                      ({8{state[ST_PAYLOAD]}} & payload_q[15:8]) |
                      ({8{state[ST_CRC]}} & crc[15:8]) |
                      ({8{state[ST_TRAIL]}} & trail1);

    assign lp_clk_out[0] = ~(hs_clk_en | state[ST_CLK_PREP]);
    assign lp_clk_out[1] = ~(hs_clk_en | state[ST_CLK_LPX] |
                             state[ST_CLK_PREP]);
    assign lp_data_out[0] = ~(hs_data_en | state[ST_DATA_PREP]);
    assign lp_data_out[1] = ~(hs_data_en | state[ST_DATA_LPX] |
                              state[ST_DATA_PREP]);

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

    wire packet_is_fs = packet_kind == PKT_FS;
    wire packet_is_raw = packet_kind == PKT_RAW;
    wire packet_is_fe = packet_kind == PKT_FE;
    wire payload_last = payload_index == PAYLOAD_LAST_WORD;
    wire clk_lpx_done = clk_lpx_count == (LPX_CYCLES - 1);
    wire clk_prep_done = clk_prep_count == (CLK_PREP_CYCLES - 1);
    wire clk_zero_done = clk_zero_count == (CLK_ZERO_CYCLES - 1);
    wire data_lpx_done = data_lpx_count == (LPX_CYCLES - 1);
    wire data_prep_done = data_prep_count == (HS_PREP_CYCLES - 1);
    wire data_zero_done = data_zero_count == (HS_ZERO_CYCLES - 1);
    wire data_trail_done = data_trail_count == (HS_TRAIL_CYCLES - 1);
    wire data_exit_last_next = data_exit_count == (HS_EXIT_CYCLES - 2);
    wire clk_trail_done = clk_trail_count == (HS_TRAIL_CYCLES - 1);
    wire clk_wait_exit_done = clk_exit_count == (HS_EXIT_CYCLES - 1);
    wire data_exit_done = state[ST_DATA_EXIT] && data_exit_last_q;

    // LINE_START exists only before a RAW packet. Carry that fact in a local
    // bit so packet_kind and its decoder stay out of the CRC register cone.
    wire crc_seed = state[ST_HEADER1] && raw_header_pending;
    always @(posedge byteclk) begin
        if (!reset_n || crc_seed)
            crc <= 16'hffff;
        else if (state[ST_PAYLOAD])
            crc <= crc_next;
    end

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n)
            raw_header_pending <= 1'b0;
        else if (state[ST_LINE_START])
            raw_header_pending <= 1'b1;
        else if (state[ST_HEADER1])
            raw_header_pending <= 1'b0;
    end

    wire [19:0] state_next;
    assign state_next[ST_IDLE] = (state[ST_IDLE] && !start) |
                                 state[ST_DONE];
    assign state_next[ST_CLK_LPX] = (state[ST_IDLE] && start) |
                                    (state[ST_CLK_LPX] &&
                                     !clk_lpx_done);
    assign state_next[ST_CLK_PREP] =
        (state[ST_CLK_LPX] && clk_lpx_done) |
        (state[ST_CLK_PREP] && !clk_prep_done);
    assign state_next[ST_CLK_ZERO] =
        (state[ST_CLK_PREP] && clk_prep_done) |
        (state[ST_CLK_ZERO] && !clk_zero_done);
    assign state_next[ST_DATA_LPX] =
        (state[ST_CLK_ZERO] && clk_zero_done) |
        (state[ST_DATA_LPX] && !data_lpx_done) |
        (state[ST_PREFETCH] && payload_valid) |
        (data_exit_done && packet_is_raw && line_last_q);
    assign state_next[ST_DATA_PREP] =
        (state[ST_DATA_LPX] && data_lpx_done) |
        (state[ST_DATA_PREP] && !data_prep_done);
    assign state_next[ST_DATA_ZERO] =
        (state[ST_DATA_PREP] && data_prep_done) |
        (state[ST_DATA_ZERO] && !data_zero_done);
    assign state_next[ST_SYNC] = state[ST_DATA_ZERO] &&
                                 data_zero_done;
    assign state_next[ST_HEADER0] = state[ST_SYNC];
    assign state_next[ST_HEADER1] = state[ST_HEADER0];
    assign state_next[ST_PAYLOAD] =
        (state[ST_HEADER1] && packet_is_raw) |
        (state[ST_PAYLOAD] && !payload_last);
    assign state_next[ST_CRC] = state[ST_PAYLOAD] && payload_last;
    assign state_next[ST_TRAIL] =
        (state[ST_HEADER1] && !packet_is_raw) | state[ST_CRC] |
        (state[ST_TRAIL] && !data_trail_done);
    assign state_next[ST_DATA_EXIT] =
        (state[ST_TRAIL] && data_trail_done) |
        (state[ST_DATA_EXIT] && !data_exit_done);
    assign state_next[ST_PACKET_GAP] = 1'b0;
    assign state_next[ST_LINE_START] = data_exit_done &&
        (packet_is_fs | (packet_is_raw && !line_last_q));
    assign state_next[ST_PREFETCH] = state[ST_LINE_START] |
        (state[ST_PREFETCH] && !payload_valid);
    assign state_next[ST_CLK_TRAIL] =
        (data_exit_done && packet_is_fe) |
        (state[ST_CLK_TRAIL] && !clk_trail_done);
    assign state_next[ST_CLK_EXIT] =
        (state[ST_CLK_TRAIL] && clk_trail_done) |
        (state[ST_CLK_EXIT] && !clk_wait_exit_done);
    assign state_next[ST_DONE] = state[ST_CLK_EXIT] &&
                                 clk_wait_exit_done;

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            state <= 20'b1 << ST_IDLE;
        end else begin
            state <= state_next;
        end
    end

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            clk_lpx_count <= 5'd0;
            clk_prep_count <= 5'd0;
            clk_zero_count <= 5'd0;
            data_lpx_count <= 5'd0;
            data_prep_count <= 5'd0;
            data_zero_count <= 5'd0;
            data_trail_count <= 5'd0;
            data_exit_count <= 5'd0;
            data_exit_last_q <= 1'b0;
            clk_trail_count <= 5'd0;
            clk_exit_count <= 5'd0;
        end else begin
            clk_lpx_count <= (state[ST_CLK_LPX] && !clk_lpx_done) ?
                             clk_lpx_count + 5'd1 : 5'd0;
            clk_prep_count <= (state[ST_CLK_PREP] && !clk_prep_done) ?
                              clk_prep_count + 5'd1 : 5'd0;
            clk_zero_count <= (state[ST_CLK_ZERO] && !clk_zero_done) ?
                              clk_zero_count + 5'd1 : 5'd0;
            data_lpx_count <= (state[ST_DATA_LPX] && !data_lpx_done) ?
                              data_lpx_count + 5'd1 : 5'd0;
            data_prep_count <= (state[ST_DATA_PREP] && !data_prep_done) ?
                               data_prep_count + 5'd1 : 5'd0;
            data_zero_count <= (state[ST_DATA_ZERO] && !data_zero_done) ?
                               data_zero_count + 5'd1 : 5'd0;
            data_trail_count <= (state[ST_TRAIL] && !data_trail_done) ?
                                data_trail_count + 5'd1 : 5'd0;
            data_exit_count <=
                (state[ST_DATA_EXIT] && !data_exit_done) ?
                data_exit_count + 5'd1 : 5'd0;
            data_exit_last_q <= state[ST_DATA_EXIT] &&
                                data_exit_last_next;
            clk_trail_count <=
                (state[ST_CLK_TRAIL] && !clk_trail_done) ?
                clk_trail_count + 5'd1 : 5'd0;
            clk_exit_count <=
                (state[ST_CLK_EXIT] && !clk_wait_exit_done) ?
                clk_exit_count + 5'd1 : 5'd0;
        end
    end

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            packet_kind <= PKT_FS;
            payload_index <= 10'd0;
            payload_q <= 16'd0;
            payload_ready_q <= 1'b0;
            fs_ecc <= 8'd0;
            fe_ecc <= 8'd0;
            raw_ecc <= 8'd0;
            trail0 <= 8'h00;
            trail1 <= 8'h00;
            busy <= 1'b0;
            frame_done <= 1'b0;
            frame_number <= 16'd1;
            line_number <= 10'd0;
            line_last_q <= (LINES_PER_FRAME == 1);
            payload_underflow <= 1'b0;
        end else begin
            frame_done <= state[ST_DONE];

            // Drive ready for the upcoming cycle. PAYLOAD_LAST_WORD - 1 is
            // the final cycle that consumes a new input beat; the following
            // cycle emits that beat and must not advance the source again.
            if (state[ST_LINE_START]) begin
                payload_ready_q <= 1'b1;
            end else if (state[ST_PREFETCH]) begin
                payload_ready_q <= !payload_valid;
            end else if (state[ST_HEADER1] && packet_is_raw) begin
                payload_ready_q <= (PAYLOAD_LAST_WORD != 10'd0);
            end else if (state[ST_PAYLOAD]) begin
                if (payload_index == (PAYLOAD_LAST_WORD - 10'd1))
                    payload_ready_q <= 1'b0;
            end else begin
                payload_ready_q <= 1'b0;
            end

            if (state[ST_IDLE] && start) begin
                busy <= 1'b1;
                packet_kind <= PKT_FS;
                line_number <= 10'd0;
                line_last_q <= (LINES_PER_FRAME == 1);
                payload_underflow <= 1'b0;
                fs_ecc <= csi2_ecc24({frame_number[15:8],
                                      frame_number[7:0], fs_di});
                fe_ecc <= csi2_ecc24({frame_number[15:8],
                                      frame_number[7:0], fe_di});
                raw_ecc <= csi2_ecc24({PAYLOAD_BYTES_U16[15:8],
                                       PAYLOAD_BYTES_U16[7:0], raw_di});
            end else if (state[ST_DONE]) begin
                busy <= 1'b0;
            end

            if (data_exit_done && packet_is_fs) begin
                packet_kind <= PKT_RAW;
            end else if (data_exit_done && packet_is_raw && line_last_q) begin
                packet_kind <= PKT_FE;
            end

            if (state[ST_HEADER1] && packet_is_raw) begin
                payload_index <= 10'd0;
            end else if (state[ST_PAYLOAD]) begin
                // Keep the low-to-high carry out of the ten-bit feedback
                // cone. The high half advances only on a registered low-half
                // wrap; the value after the final beat remains don't-care.
                payload_index[4:0] <= payload_index[4:0] + 5'd1;
                if (&payload_index[4:0])
                    payload_index[9:5] <= payload_index[9:5] + 5'd1;
            end

            // The final payload prefetch is intentionally ignored by ST_CRC.
            if (state[ST_PAYLOAD]) begin
                payload_q <= payload_valid ? payload_word : 16'd0;
            end else if (state[ST_PREFETCH] && payload_valid) begin
                payload_q <= payload_word;
            end

            if ((state[ST_HEADER1] && !packet_is_raw) || state[ST_CRC]) begin
                trail0 <= hs_data0[7] ? 8'h00 : 8'hff;
                trail1 <= hs_data1[7] ? 8'h00 : 8'hff;
            end

            if (data_exit_done && packet_is_raw && !line_last_q) begin
                line_number <= line_number + 10'd1;
                line_last_q <= (line_number == LINE_PENULT);
            end
            if (state[ST_PAYLOAD] && payload_ready_q && !payload_valid) begin
                payload_underflow <= 1'b1;
            end
            if (state[ST_DONE]) begin
                frame_number <= frame_number + 16'd1;
            end
        end
    end
endmodule

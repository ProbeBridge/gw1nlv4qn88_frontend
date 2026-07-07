`timescale 1ns/1ps

module hb_r800_r640_ch4_raw_stats_ring #(
    parameter integer GROUP_ID = 0,
    parameter integer RLE_MARGIN_U32 = 0,
    parameter integer DESC_FIFO_ADDR_BITS = 5,
    parameter integer REL_FIFO_ADDR_BITS = 3,
    parameter integer SYNC_FIFOS = 0
) (
    input  wire        wr_clk,
    input  wire        enc_clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_en,
    input  wire        in_valid,
    input  wire [7:0]  in_ch0,
    input  wire [7:0]  in_ch1,
    input  wire [7:0]  in_ch2,
    input  wire [7:0]  in_ch3,

    input  wire        rel_wr_en,
    input  wire [1:0]  rel_ch,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,

    input  wire        desc_rd_en,
    output wire [63:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,
    output wire        desc_full,

    input  wire [8:0]  raw_rd_addr,
    output wire [35:0] raw_rd_data,

    output reg         overflow,
    output reg  [15:0] blocks_committed
);
    localparam integer WRQ_DEPTH = 8;

    function [1:0] first_free_slot;
        input [3:0] bits;
        begin
            if (bits[0]) begin
                first_free_slot = 2'd0;
            end else if (bits[1]) begin
                first_free_slot = 2'd1;
            end else if (bits[2]) begin
                first_free_slot = 2'd2;
            end else begin
                first_free_slot = 2'd3;
            end
        end
    endfunction

    function [8:0] raw_addr;
        input [1:0] local_ch;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {local_ch, slot, idx};
        end
    endfunction

    function [31:0] pack_byte;
        input [31:0] old_pack;
        input [1:0]  phase_i;
        input [7:0]  byte_i;
        begin
            case (phase_i)
                2'd0: pack_byte = {24'd0, byte_i};
                2'd1: pack_byte = old_pack | {16'd0, byte_i, 8'd0};
                2'd2: pack_byte = old_pack | {8'd0, byte_i, 16'd0};
                default: pack_byte = old_pack | {byte_i, 24'd0};
            endcase
        end
    endfunction

    function [63:0] make_desc;
        input [1:0] local_ch;
        input [1:0] slot;
        input [7:0] seq;
        input [7:0] run_count;
        reg [8:0]  rle_payload_u32;
        reg [8:0]  payload_u32;
        reg [15:0] payload_bytes;
        reg        mode_rle;
        reg [3:0]  global_ch;
        begin
            rle_payload_u32 = ({1'b0, run_count} + 9'd1) >> 1;
            mode_rle = (rle_payload_u32 + RLE_MARGIN_U32) < 9'd32;
            payload_u32 = mode_rle ? rle_payload_u32 : 9'd32;
            payload_bytes = mode_rle ? ({8'd0, run_count} << 1) : 16'd128;
            global_ch = (GROUP_ID * 4) + local_ch;
            make_desc = {global_ch, seq, slot, mode_rle, run_count,
                         payload_u32, payload_bytes, 16'd0};
        end
    endfunction

    wire reset_i = reset || clear;

    reg [3:0] free0;
    reg [3:0] free1;
    reg [3:0] free2;
    reg [3:0] free3;
    reg [1:0] slot0;
    reg [1:0] slot1;
    reg [1:0] slot2;
    reg [1:0] slot3;
    reg [7:0] seq0;
    reg [7:0] seq1;
    reg [7:0] seq2;
    reg [7:0] seq3;

    reg        block_active;
    reg [1:0] phase;
    reg [4:0] u32_idx;
    reg [31:0] pack0;
    reg [31:0] pack1;
    reg [31:0] pack2;
    reg [31:0] pack3;
    reg [7:0] last0;
    reg [7:0] last1;
    reg [7:0] last2;
    reg [7:0] last3;
    reg [7:0] run0;
    reg [7:0] run1;
    reg [7:0] run2;
    reg [7:0] run3;

    reg [8:0]  wrq_addr [0:WRQ_DEPTH-1];
    reg [35:0] wrq_data [0:WRQ_DEPTH-1];
    reg [2:0]  wrq_rd_ptr;
    reg [2:0]  wrq_wr_ptr;
    reg [3:0]  wrq_level;
    reg        raw_wr_en;
    reg [8:0]  raw_wr_addr;
    reg [35:0] raw_wr_data;

    reg [63:0] desc_pending0;
    reg [63:0] desc_pending1;
    reg [63:0] desc_pending2;
    reg [63:0] desc_pending3;
    reg [2:0]  desc_emit_count;
    reg [1:0]  desc_emit_index;
    reg        desc_wr_en;
    reg [63:0] desc_wr_data;

    wire [31:0] pack_next0 = pack_byte(pack0, phase, in_ch0);
    wire [31:0] pack_next1 = pack_byte(pack1, phase, in_ch1);
    wire [31:0] pack_next2 = pack_byte(pack2, phase, in_ch2);
    wire [31:0] pack_next3 = pack_byte(pack3, phase, in_ch3);
    wire first_byte = !block_active;
    wire [7:0] run_next0 = first_byte ? 8'd1 : run0 + {7'd0, (in_ch0 != last0)};
    wire [7:0] run_next1 = first_byte ? 8'd1 : run1 + {7'd0, (in_ch1 != last1)};
    wire [7:0] run_next2 = first_byte ? 8'd1 : run2 + {7'd0, (in_ch2 != last2)};
    wire [7:0] run_next3 = first_byte ? 8'd1 : run3 + {7'd0, (in_ch3 != last3)};
    wire have_free = |free0 && |free1 && |free2 && |free3;
    wire wrq_has_space4 = (wrq_level <= 4'd4);
    wire enqueue_words = capture_en && in_valid && (block_active || have_free) &&
                         (phase == 2'd3) && wrq_has_space4;
    wire wrq_deq = (wrq_level != 4'd0);

    wire [3:0] rel_data;
    wire       rel_empty;
    reg        rel_rd_en;
    wire       rel_rd_valid;

    generate
        if (SYNC_FIFOS == 2) begin : gen_one_entry_fifos
            reg [3:0]  rel_buf_data;
            reg        rel_buf_valid;
            reg [63:0] desc_buf_data;
            reg        desc_buf_valid;
            reg [63:0] desc_rd_data_r;
            reg        desc_rd_valid_r;

            assign rel_full = 1'b0;
            assign rel_empty = !rel_buf_valid;
            assign rel_data = rel_buf_data;
            assign rel_rd_valid = rel_rd_en && rel_buf_valid;
            assign desc_full = desc_buf_valid && !(desc_rd_en && desc_buf_valid);
            assign desc_empty = !desc_buf_valid;
            assign desc_rd_data = desc_rd_data_r;
            assign desc_rd_valid = desc_rd_valid_r;

            always @(posedge wr_clk or posedge reset_i) begin
                if (reset_i) begin
                    rel_buf_data <= 4'd0;
                    rel_buf_valid <= 1'b0;
                    desc_buf_data <= 64'd0;
                    desc_buf_valid <= 1'b0;
                    desc_rd_data_r <= 64'd0;
                    desc_rd_valid_r <= 1'b0;
                end else begin
                    desc_rd_valid_r <= 1'b0;
                    if (rel_wr_en) begin
                        rel_buf_data <= {rel_ch, rel_slot};
                        rel_buf_valid <= 1'b1;
                    end else if (rel_rd_en && rel_buf_valid) begin
                        rel_buf_valid <= 1'b0;
                    end

                    if (desc_rd_en && desc_buf_valid) begin
                        desc_rd_data_r <= desc_buf_data;
                        desc_rd_valid_r <= 1'b1;
                        desc_buf_valid <= 1'b0;
                    end
                    if (desc_wr_en && (!desc_buf_valid || (desc_rd_en && desc_buf_valid))) begin
                        desc_buf_data <= desc_wr_data;
                        desc_buf_valid <= 1'b1;
                    end
                end
            end
        end else if (SYNC_FIFOS != 0) begin : gen_sync_fifos
            la_sync_fifo_small #(
                .DATA_WIDTH(4),
                .ADDR_BITS(3)
            ) release_fifo (
                .clk(wr_clk),
                .reset(reset_i),
                .wr_en(rel_wr_en),
                .wr_data({rel_ch, rel_slot}),
                .full(rel_full),
                .rd_en(rel_rd_en),
                .rd_data(rel_data),
                .rd_valid(rel_rd_valid),
                .empty(rel_empty)
            );

            la_sync_fifo_small #(
                .DATA_WIDTH(64),
                .ADDR_BITS(3)
            ) desc_fifo (
                .clk(wr_clk),
                .reset(reset_i),
                .wr_en(desc_wr_en),
                .wr_data(desc_wr_data),
                .full(desc_full),
                .rd_en(desc_rd_en),
                .rd_data(desc_rd_data),
                .rd_valid(desc_rd_valid),
                .empty(desc_empty)
            );
        end else begin : gen_async_fifos
            la_async_fifo_small #(
                .DATA_WIDTH(4),
                .ADDR_BITS(REL_FIFO_ADDR_BITS)
            ) release_fifo (
                .wr_clk(enc_clk),
                .rd_clk(wr_clk),
                .reset(reset_i),
                .wr_en(rel_wr_en),
                .wr_data({rel_ch, rel_slot}),
                .full(rel_full),
                .rd_en(rel_rd_en),
                .rd_data(rel_data),
                .rd_valid(rel_rd_valid),
                .empty(rel_empty)
            );

            la_async_fifo_small #(
                .DATA_WIDTH(64),
                .ADDR_BITS(DESC_FIFO_ADDR_BITS)
            ) desc_fifo (
                .wr_clk(wr_clk),
                .rd_clk(enc_clk),
                .reset(reset_i),
                .wr_en(desc_wr_en),
                .wr_data(desc_wr_data),
                .full(desc_full),
                .rd_en(desc_rd_en),
                .rd_data(desc_rd_data),
                .rd_valid(desc_rd_valid),
                .empty(desc_empty)
            );
        end
    endgenerate

    la_board_sdp36_dc #(
        .READ_MODE(1'b1)
    ) raw_ring (
        .wr_clk(wr_clk),
        .rd_clk(enc_clk),
        .reset(reset_i),
        .wr_en(raw_wr_en),
        .wr_addr(raw_wr_addr),
        .wr_data(raw_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data)
    );

    integer i;
    always @(posedge wr_clk or posedge reset_i) begin
        if (reset_i) begin
            free0 <= 4'b1111;
            free1 <= 4'b1111;
            free2 <= 4'b1111;
            free3 <= 4'b1111;
            slot0 <= 2'd0;
            slot1 <= 2'd0;
            slot2 <= 2'd0;
            slot3 <= 2'd0;
            seq0 <= 8'd0;
            seq1 <= 8'd0;
            seq2 <= 8'd0;
            seq3 <= 8'd0;
            block_active <= 1'b0;
            phase <= 2'd0;
            u32_idx <= 5'd0;
            pack0 <= 32'd0;
            pack1 <= 32'd0;
            pack2 <= 32'd0;
            pack3 <= 32'd0;
            last0 <= 8'd0;
            last1 <= 8'd0;
            last2 <= 8'd0;
            last3 <= 8'd0;
            run0 <= 8'd0;
            run1 <= 8'd0;
            run2 <= 8'd0;
            run3 <= 8'd0;
            wrq_rd_ptr <= 3'd0;
            wrq_wr_ptr <= 3'd0;
            wrq_level <= 4'd0;
            raw_wr_en <= 1'b0;
            raw_wr_addr <= 9'd0;
            raw_wr_data <= 36'd0;
            desc_pending0 <= 64'd0;
            desc_pending1 <= 64'd0;
            desc_pending2 <= 64'd0;
            desc_pending3 <= 64'd0;
            desc_emit_count <= 3'd0;
            desc_emit_index <= 2'd0;
            desc_wr_en <= 1'b0;
            desc_wr_data <= 64'd0;
            rel_rd_en <= 1'b0;
            overflow <= 1'b0;
            blocks_committed <= 16'd0;
            for (i = 0; i < WRQ_DEPTH; i = i + 1) begin
                wrq_addr[i] <= 9'd0;
                wrq_data[i] <= 36'd0;
            end
        end else begin
            raw_wr_en <= 1'b0;
            desc_wr_en <= 1'b0;
            rel_rd_en <= !rel_empty;

            if (rel_rd_valid) begin
                case (rel_data[3:2])
                    2'd0: free0[rel_data[1:0]] <= 1'b1;
                    2'd1: free1[rel_data[1:0]] <= 1'b1;
                    2'd2: free2[rel_data[1:0]] <= 1'b1;
                    default: free3[rel_data[1:0]] <= 1'b1;
                endcase
            end

            if (desc_emit_count != 3'd0) begin
                if (!desc_full) begin
                    desc_wr_en <= 1'b1;
                    case (desc_emit_index)
                        2'd0: desc_wr_data <= desc_pending0;
                        2'd1: desc_wr_data <= desc_pending1;
                        2'd2: desc_wr_data <= desc_pending2;
                        default: desc_wr_data <= desc_pending3;
                    endcase
                    desc_emit_count <= desc_emit_count - 1'b1;
                    desc_emit_index <= desc_emit_index + 1'b1;
                end
            end

            if (wrq_deq) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= wrq_addr[wrq_rd_ptr];
                raw_wr_data <= wrq_data[wrq_rd_ptr];
                wrq_rd_ptr <= wrq_rd_ptr + 1'b1;
            end

            if (capture_en && in_valid) begin
                if (!block_active) begin
                    if (have_free) begin
                        slot0 <= first_free_slot(free0);
                        slot1 <= first_free_slot(free1);
                        slot2 <= first_free_slot(free2);
                        slot3 <= first_free_slot(free3);
                        free0[first_free_slot(free0)] <= 1'b0;
                        free1[first_free_slot(free1)] <= 1'b0;
                        free2[first_free_slot(free2)] <= 1'b0;
                        free3[first_free_slot(free3)] <= 1'b0;
                        block_active <= 1'b1;
                        phase <= 2'd1;
                        u32_idx <= 5'd0;
                        pack0 <= pack_next0;
                        pack1 <= pack_next1;
                        pack2 <= pack_next2;
                        pack3 <= pack_next3;
                        run0 <= 8'd1;
                        run1 <= 8'd1;
                        run2 <= 8'd1;
                        run3 <= 8'd1;
                        last0 <= in_ch0;
                        last1 <= in_ch1;
                        last2 <= in_ch2;
                        last3 <= in_ch3;
                    end else begin
                        overflow <= 1'b1;
                    end
                end else begin
                    if (phase == 2'd3 && !wrq_has_space4) begin
                        overflow <= 1'b1;
                    end else begin
                        pack0 <= pack_next0;
                        pack1 <= pack_next1;
                        pack2 <= pack_next2;
                        pack3 <= pack_next3;
                        run0 <= run_next0;
                        run1 <= run_next1;
                        run2 <= run_next2;
                        run3 <= run_next3;
                        last0 <= in_ch0;
                        last1 <= in_ch1;
                        last2 <= in_ch2;
                        last3 <= in_ch3;

                        if (phase == 2'd3) begin
                            wrq_addr[wrq_wr_ptr] <= raw_addr(2'd0, slot0, u32_idx);
                            wrq_data[wrq_wr_ptr] <= {4'd0, pack_next0};
                            wrq_addr[wrq_wr_ptr + 3'd1] <= raw_addr(2'd1, slot1, u32_idx);
                            wrq_data[wrq_wr_ptr + 3'd1] <= {4'd0, pack_next1};
                            wrq_addr[wrq_wr_ptr + 3'd2] <= raw_addr(2'd2, slot2, u32_idx);
                            wrq_data[wrq_wr_ptr + 3'd2] <= {4'd0, pack_next2};
                            wrq_addr[wrq_wr_ptr + 3'd3] <= raw_addr(2'd3, slot3, u32_idx);
                            wrq_data[wrq_wr_ptr + 3'd3] <= {4'd0, pack_next3};
                            wrq_wr_ptr <= wrq_wr_ptr + 3'd4;

                            if (u32_idx == 5'd31) begin
                                if (desc_emit_count != 3'd0) begin
                                    overflow <= 1'b1;
                                end else begin
                                    desc_pending0 <= make_desc(2'd0, slot0, seq0, run_next0);
                                    desc_pending1 <= make_desc(2'd1, slot1, seq1, run_next1);
                                    desc_pending2 <= make_desc(2'd2, slot2, seq2, run_next2);
                                    desc_pending3 <= make_desc(2'd3, slot3, seq3, run_next3);
                                    desc_emit_count <= 3'd4;
                                    desc_emit_index <= 2'd0;
                                    seq0 <= seq0 + 1'b1;
                                    seq1 <= seq1 + 1'b1;
                                    seq2 <= seq2 + 1'b1;
                                    seq3 <= seq3 + 1'b1;
                                    blocks_committed <= blocks_committed + 1'b1;
                                end
                                block_active <= 1'b0;
                                phase <= 2'd0;
                                u32_idx <= 5'd0;
                            end else begin
                                phase <= 2'd0;
                                u32_idx <= u32_idx + 1'b1;
                            end
                        end else begin
                            phase <= phase + 1'b1;
                        end
                    end
                end
            end

            case ({enqueue_words, wrq_deq})
                2'b10: wrq_level <= wrq_level + 4'd4;
                2'b11: wrq_level <= wrq_level + 4'd3;
                2'b01: wrq_level <= wrq_level - 1'b1;
                default: wrq_level <= wrq_level;
            endcase
        end
    end
endmodule

module hb_frame_fifo_readable #(
    parameter integer DEPTH_BITS = 10,
    parameter integer ALMOST_FULL_RESERVE_U32 = 34,
    parameter integer STORE_TAGS = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,
    input  wire        commit_en,
    input  wire [8:0]  commit_u32,
    output wire        full,
    output wire        almost_full,
    output wire        empty,
    output reg  [DEPTH_BITS:0] used_u32,
    output reg  [15:0] frames_committed,
    output reg         write_blocked,
    input  wire        rd_en,
    output reg         rd_valid,
    output reg  [3:0]  rd_tag,
    output reg  [31:0] rd_data
);
    localparam integer DEPTH_U32 = (1 << DEPTH_BITS);
    localparam integer AF_LEVEL = DEPTH_U32 - ALMOST_FULL_RESERVE_U32;
    localparam [DEPTH_BITS:0] DEPTH_U32_W = DEPTH_U32;
    localparam [DEPTH_BITS:0] AF_LEVEL_W = AF_LEVEL;

    reg [31:0] mem_data [0:DEPTH_U32-1];
    reg [3:0]  mem_tag  [0:DEPTH_U32-1];
    reg [DEPTH_BITS-1:0] wr_ptr;
    reg [DEPTH_BITS-1:0] rd_ptr;
    reg [DEPTH_BITS:0] readable_u32;

    wire do_write = wr_en && !full;
    wire do_read = rd_en && !empty;

    assign full = (used_u32 == DEPTH_U32_W);
    assign almost_full = (used_u32 >= AF_LEVEL_W);
    assign empty = (readable_u32 == {DEPTH_BITS+1{1'b0}});

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_ptr <= {DEPTH_BITS{1'b0}};
            rd_ptr <= {DEPTH_BITS{1'b0}};
            used_u32 <= {DEPTH_BITS+1{1'b0}};
            readable_u32 <= {DEPTH_BITS+1{1'b0}};
            frames_committed <= 16'd0;
            write_blocked <= 1'b0;
            rd_valid <= 1'b0;
            rd_tag <= 4'd0;
            rd_data <= 32'd0;
        end else begin
            rd_valid <= do_read;
            if (do_write) begin
                mem_data[wr_ptr] <= wr_data;
                if (STORE_TAGS != 0) begin
                    mem_tag[wr_ptr] <= wr_tag;
                end
                wr_ptr <= wr_ptr + 1'b1;
            end
            if (wr_en && full) begin
                write_blocked <= 1'b1;
            end
            if (do_read) begin
                rd_data <= mem_data[rd_ptr];
                if (STORE_TAGS != 0) begin
                    rd_tag <= mem_tag[rd_ptr];
                end else begin
                    rd_tag <= 4'd0;
                end
                rd_ptr <= rd_ptr + 1'b1;
            end
            case ({do_write, do_read})
                2'b10: used_u32 <= used_u32 + 1'b1;
                2'b01: used_u32 <= used_u32 - 1'b1;
                default: used_u32 <= used_u32;
            endcase
            if (commit_en) begin
                frames_committed <= frames_committed + 1'b1;
            end
            case ({commit_en, do_read})
                2'b10: readable_u32 <= readable_u32 + commit_u32;
                2'b11: readable_u32 <= readable_u32 + commit_u32 - 1'b1;
                2'b01: readable_u32 <= readable_u32 - 1'b1;
                default: readable_u32 <= readable_u32;
            endcase
        end
    end
endmodule

module hb_r800_r640_direct_encoder8 #(
    parameter integer ENCODER_ID = 0
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        enable,
    input  wire [7:0]  channel_enable_mask,

    output reg         desc0_rd_en,
    input  wire [63:0] desc0_rd_data,
    input  wire        desc0_rd_valid,
    input  wire        desc0_empty,
    output reg         desc1_rd_en,
    input  wire [63:0] desc1_rd_data,
    input  wire        desc1_rd_valid,
    input  wire        desc1_empty,

    output reg  [8:0]  raw0_rd_addr,
    input  wire [35:0] raw0_rd_data,
    output reg  [8:0]  raw1_rd_addr,
    input  wire [35:0] raw1_rd_data,

    output reg         rel0_wr_en,
    output reg  [1:0]  rel0_ch,
    output reg  [1:0]  rel0_slot,
    output reg         rel1_wr_en,
    output reg  [1:0]  rel1_ch,
    output reg  [1:0]  rel1_slot,

    input  wire        fifo_almost_full,
    input  wire        fifo_empty,
    output reg         fifo_wr_en,
    output reg  [3:0]  fifo_wr_tag,
    output reg  [31:0] fifo_wr_data,
    output reg         frame_commit_en,
    output reg  [8:0]  frame_commit_u32,

    output reg         capture_stop_req,
    output reg  [15:0] frames_encoded,
    output reg  [15:0] raw_frames,
    output reg  [15:0] rle_frames,
    output reg  [15:0] skipped_disabled,
    output reg  [15:0] error_frames
);
    localparam [3:0] TAG_HEADER = 4'd0;
    localparam [3:0] TAG_RAW    = 4'd1;
    localparam [3:0] TAG_RLE    = 4'd2;
    localparam [3:0] TAG_ERROR  = 4'd15;

    localparam [3:0] FRAME_NORMAL = 4'd1;
    localparam [3:0] FRAME_ERROR  = 4'd15;

    localparam [4:0] ST_IDLE         = 5'd0;
    localparam [4:0] ST_WAIT_DESC    = 5'd1;
    localparam [4:0] ST_CHECK        = 5'd2;
    localparam [4:0] ST_HDR0         = 5'd3;
    localparam [4:0] ST_HDR1         = 5'd4;
    localparam [4:0] ST_RAW_ADDR     = 5'd5;
    localparam [4:0] ST_RAW_WAIT     = 5'd6;
    localparam [4:0] ST_RLE_ADDR     = 5'd7;
    localparam [4:0] ST_RLE_WAIT     = 5'd8;
    localparam [4:0] ST_RLE_BYTE     = 5'd9;
    localparam [4:0] ST_RLE_FINAL    = 5'd10;
    localparam [4:0] ST_RLE_FLUSH    = 5'd11;
    localparam [4:0] ST_COMMIT       = 5'd12;
    localparam [4:0] ST_SKIP_RELEASE = 5'd13;
    localparam [4:0] ST_WAIT_DRAIN   = 5'd14;
    localparam [4:0] ST_ERR0         = 5'd15;
    localparam [4:0] ST_ERR1         = 5'd16;
    localparam [4:0] ST_ERR_COMMIT   = 5'd17;

    function [8:0] raw_addr;
        input [1:0] local_ch;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {local_ch, slot, idx};
        end
    endfunction

    function [31:0] make_hdr0;
        input [3:0] frame_type;
        input [3:0] ch;
        input       mode_rle;
        input [8:0] payload_u32;
        begin
            make_hdr0 = {8'ha5, frame_type, ch, mode_rle, 6'd0, payload_u32};
        end
    endfunction

    function [15:0] make_token;
        input [7:0] value;
        input [7:0] len;
        begin
            make_token = {value, len - 1'b1};
        end
    endfunction

    function [7:0] byte_at;
        input [31:0] data;
        input [1:0] idx;
        begin
            case (idx)
                2'd0: byte_at = data[7:0];
                2'd1: byte_at = data[15:8];
                2'd2: byte_at = data[23:16];
                default: byte_at = data[31:24];
            endcase
        end
    endfunction

    reg [4:0]  state;
    reg        desc_sel;
    reg [63:0] desc_q;
    reg [3:0]  desc_ch;
    reg [7:0]  desc_seq;
    reg [1:0]  desc_slot;
    reg        desc_mode_rle;
    reg [7:0]  desc_run_count;
    reg [8:0]  desc_payload_u32;
    reg [15:0] desc_payload_bytes;
    reg [4:0]  read_idx;
    reg [2:0]  wait_count;
    reg [31:0] raw_u32_q;
    reg [1:0]  rle_byte_idx;
    reg        rle_started;
    reg [7:0]  rle_value;
    reg [7:0]  rle_len;
    reg        token_half_valid;
    reg [15:0] token_half;
    reg [8:0]  payload_u32_written;

    wire [2:0] local_ch8 = desc_ch[2:0];
    wire group_sel = desc_ch[2];
    wire [31:0] selected_raw_u32 = group_sel ? raw1_rd_data[31:0] : raw0_rd_data[31:0];
    wire [7:0] current_rle_byte = byte_at(raw_u32_q, rle_byte_idx);
    wire current_channel_enabled = channel_enable_mask[local_ch8];
    wire [63:0] desc_mux = desc_sel ? desc1_rd_data : desc0_rd_data;

    task release_current_slot;
        begin
            if (group_sel) begin
                rel1_wr_en <= 1'b1;
                rel1_ch <= desc_ch[1:0];
                rel1_slot <= desc_slot;
            end else begin
                rel0_wr_en <= 1'b1;
                rel0_ch <= desc_ch[1:0];
                rel0_slot <= desc_slot;
            end
        end
    endtask

    task emit_token;
        input [15:0] token_i;
        begin
            if (token_half_valid) begin
                fifo_wr_en <= 1'b1;
                fifo_wr_tag <= TAG_RLE;
                fifo_wr_data <= {token_i, token_half};
                token_half_valid <= 1'b0;
                payload_u32_written <= payload_u32_written + 1'b1;
            end else begin
                token_half <= token_i;
                token_half_valid <= 1'b1;
            end
        end
    endtask

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            desc_sel <= 1'b0;
            desc_q <= 64'd0;
            desc_ch <= 4'd0;
            desc_seq <= 8'd0;
            desc_slot <= 2'd0;
            desc_mode_rle <= 1'b0;
            desc_run_count <= 8'd0;
            desc_payload_u32 <= 9'd0;
            desc_payload_bytes <= 16'd0;
            desc0_rd_en <= 1'b0;
            desc1_rd_en <= 1'b0;
            raw0_rd_addr <= 9'd0;
            raw1_rd_addr <= 9'd0;
            rel0_wr_en <= 1'b0;
            rel0_ch <= 2'd0;
            rel0_slot <= 2'd0;
            rel1_wr_en <= 1'b0;
            rel1_ch <= 2'd0;
            rel1_slot <= 2'd0;
            fifo_wr_en <= 1'b0;
            fifo_wr_tag <= 4'd0;
            fifo_wr_data <= 32'd0;
            frame_commit_en <= 1'b0;
            frame_commit_u32 <= 9'd0;
            capture_stop_req <= 1'b0;
            frames_encoded <= 16'd0;
            raw_frames <= 16'd0;
            rle_frames <= 16'd0;
            skipped_disabled <= 16'd0;
            error_frames <= 16'd0;
            read_idx <= 5'd0;
            wait_count <= 3'd0;
            raw_u32_q <= 32'd0;
            rle_byte_idx <= 2'd0;
            rle_started <= 1'b0;
            rle_value <= 8'd0;
            rle_len <= 8'd0;
            token_half_valid <= 1'b0;
            token_half <= 16'd0;
            payload_u32_written <= 9'd0;
        end else begin
            desc0_rd_en <= 1'b0;
            desc1_rd_en <= 1'b0;
            rel0_wr_en <= 1'b0;
            rel1_wr_en <= 1'b0;
            fifo_wr_en <= 1'b0;
            fifo_wr_tag <= 4'd0;
            fifo_wr_data <= 32'd0;
            frame_commit_en <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (enable) begin
                        if (!desc0_empty) begin
                            desc_sel <= 1'b0;
                            desc0_rd_en <= 1'b1;
                            state <= ST_WAIT_DESC;
                        end else if (!desc1_empty) begin
                            desc_sel <= 1'b1;
                            desc1_rd_en <= 1'b1;
                            state <= ST_WAIT_DESC;
                        end
                    end
                end

                ST_WAIT_DESC: begin
                    if ((!desc_sel && desc0_rd_valid) || (desc_sel && desc1_rd_valid)) begin
                        desc_q <= desc_mux;
                        desc_ch <= desc_mux[63:60];
                        desc_seq <= desc_mux[59:52];
                        desc_slot <= desc_mux[51:50];
                        desc_mode_rle <= desc_mux[49];
                        desc_run_count <= desc_mux[48:41];
                        desc_payload_u32 <= desc_mux[40:32];
                        desc_payload_bytes <= desc_mux[31:16];
                        state <= ST_CHECK;
                    end
                end

                ST_CHECK: begin
                    if (!current_channel_enabled) begin
                        release_current_slot;
                        skipped_disabled <= skipped_disabled + 1'b1;
                        state <= ST_IDLE;
                    end else if (fifo_almost_full) begin
                        capture_stop_req <= 1'b1;
                        release_current_slot;
                        state <= ST_WAIT_DRAIN;
                    end else begin
                        state <= ST_HDR0;
                    end
                end

                ST_HDR0: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_HEADER;
                    fifo_wr_data <= make_hdr0(FRAME_NORMAL, desc_ch, desc_mode_rle,
                                               desc_payload_u32);
                    state <= ST_HDR1;
                end

                ST_HDR1: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_HEADER;
                    fifo_wr_data <= {desc_seq, desc_run_count, desc_payload_bytes};
                    read_idx <= 5'd0;
                    payload_u32_written <= 9'd0;
                    token_half_valid <= 1'b0;
                    token_half <= 16'd0;
                    rle_started <= 1'b0;
                    if (desc_mode_rle) begin
                        state <= ST_RLE_ADDR;
                    end else begin
                        state <= ST_RAW_ADDR;
                    end
                end

                ST_RAW_ADDR: begin
                    if (group_sel) begin
                        raw1_rd_addr <= raw_addr(desc_ch[1:0], desc_slot, read_idx);
                    end else begin
                        raw0_rd_addr <= raw_addr(desc_ch[1:0], desc_slot, read_idx);
                    end
                    wait_count <= 3'd3;
                    state <= ST_RAW_WAIT;
                end

                ST_RAW_WAIT: begin
                    if (wait_count != 3'd0) begin
                        wait_count <= wait_count - 1'b1;
                    end else begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_RAW;
                        fifo_wr_data <= selected_raw_u32;
                        payload_u32_written <= payload_u32_written + 1'b1;
                        if (read_idx == 5'd31) begin
                            state <= ST_COMMIT;
                        end else begin
                            read_idx <= read_idx + 1'b1;
                            state <= ST_RAW_ADDR;
                        end
                    end
                end

                ST_RLE_ADDR: begin
                    if (group_sel) begin
                        raw1_rd_addr <= raw_addr(desc_ch[1:0], desc_slot, read_idx);
                    end else begin
                        raw0_rd_addr <= raw_addr(desc_ch[1:0], desc_slot, read_idx);
                    end
                    wait_count <= 3'd3;
                    state <= ST_RLE_WAIT;
                end

                ST_RLE_WAIT: begin
                    if (wait_count != 3'd0) begin
                        wait_count <= wait_count - 1'b1;
                    end else begin
                        raw_u32_q <= selected_raw_u32;
                        rle_byte_idx <= 2'd0;
                        state <= ST_RLE_BYTE;
                    end
                end

                ST_RLE_BYTE: begin
                    if (!rle_started) begin
                        rle_started <= 1'b1;
                        rle_value <= current_rle_byte;
                        rle_len <= 8'd1;
                    end else if (current_rle_byte == rle_value && rle_len != 8'd128) begin
                        rle_len <= rle_len + 1'b1;
                    end else begin
                        emit_token(make_token(rle_value, rle_len));
                        rle_value <= current_rle_byte;
                        rle_len <= 8'd1;
                    end

                    if (rle_byte_idx == 2'd3) begin
                        if (read_idx == 5'd31) begin
                            state <= ST_RLE_FINAL;
                        end else begin
                            read_idx <= read_idx + 1'b1;
                            state <= ST_RLE_ADDR;
                        end
                    end
                    rle_byte_idx <= rle_byte_idx + 1'b1;
                end

                ST_RLE_FINAL: begin
                    emit_token(make_token(rle_value, rle_len));
                    state <= ST_RLE_FLUSH;
                end

                ST_RLE_FLUSH: begin
                    if (token_half_valid) begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_RLE;
                        fifo_wr_data <= {16'd0, token_half};
                        token_half_valid <= 1'b0;
                        payload_u32_written <= payload_u32_written + 1'b1;
                    end
                    state <= ST_COMMIT;
                end

                ST_COMMIT: begin
`ifdef SIM
                    if (payload_u32_written != desc_payload_u32) begin
                        $display("DBG encoder%0d payload mismatch ch=%0d mode=%0d run=%0d predicted=%0d written=%0d",
                                 ENCODER_ID, desc_ch, desc_mode_rle,
                                 desc_run_count, desc_payload_u32,
                                 payload_u32_written);
                    end
`endif
                    frame_commit_en <= 1'b1;
                    frame_commit_u32 <= 9'd2 + desc_payload_u32;
                    release_current_slot;
                    frames_encoded <= frames_encoded + 1'b1;
                    if (desc_mode_rle) begin
                        rle_frames <= rle_frames + 1'b1;
                    end else begin
                        raw_frames <= raw_frames + 1'b1;
                    end
                    state <= ST_IDLE;
                end

                ST_WAIT_DRAIN: begin
                    if (fifo_empty) begin
                        state <= ST_ERR0;
                    end
                end

                ST_ERR0: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_HEADER;
                    fifo_wr_data <= make_hdr0(FRAME_ERROR, desc_ch, 1'b0, 9'd0);
                    state <= ST_ERR1;
                end

                ST_ERR1: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_tag <= TAG_ERROR;
                    fifo_wr_data <= {desc_seq, 8'hf0, 16'd0};
                    state <= ST_ERR_COMMIT;
                end

                ST_ERR_COMMIT: begin
                    frame_commit_en <= 1'b1;
                    frame_commit_u32 <= 9'd2;
                    error_frames <= error_frames + 1'b1;
                    frames_encoded <= frames_encoded + 1'b1;
                    state <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

module hb_csi_frame_fifo_arb_probe (
    input  wire        clk,
    input  wire        reset,
    input  wire        enable,

    output reg         fifo0_rd_en,
    input  wire        fifo0_empty,
    input  wire        fifo0_rd_valid,
    input  wire [3:0]  fifo0_rd_tag,
    input  wire [31:0] fifo0_rd_data,

    output reg         fifo1_rd_en,
    input  wire        fifo1_empty,
    input  wire        fifo1_rd_valid,
    input  wire [3:0]  fifo1_rd_tag,
    input  wire [31:0] fifo1_rd_data,

    output reg         packet_start,
    output reg         packet_done,
    output reg  [15:0] packet_payload_bytes,
    output reg  [3:0]  packet_channel,
    output reg  [3:0]  packet_frame_type,
    output reg         packet_mode_rle,
    output reg  [15:0] packets_sent,
    output reg  [15:0] rle_packets,
    output reg  [15:0] raw_packets,
    output reg  [15:0] error_packets
);
    localparam [2:0] ST_IDLE      = 3'd0;
    localparam [2:0] ST_HDR0_WAIT = 3'd1;
    localparam [2:0] ST_HDR1_REQ  = 3'd2;
    localparam [2:0] ST_HDR1_WAIT = 3'd3;
    localparam [2:0] ST_PAY_REQ   = 3'd4;
    localparam [2:0] ST_PAY_WAIT  = 3'd5;
    localparam [2:0] ST_DONE      = 3'd6;

    reg [2:0] state;
    reg       sel;
    reg [8:0] storage_u32;
    reg [8:0] payload_seen;
    reg [31:0] hdr0_q;
    reg [31:0] hdr1_q;

    wire selected_valid = sel ? fifo1_rd_valid : fifo0_rd_valid;
    wire [31:0] selected_data = sel ? fifo1_rd_data : fifo0_rd_data;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            sel <= 1'b0;
            fifo0_rd_en <= 1'b0;
            fifo1_rd_en <= 1'b0;
            packet_start <= 1'b0;
            packet_done <= 1'b0;
            packet_payload_bytes <= 16'd0;
            packet_channel <= 4'd0;
            packet_frame_type <= 4'd0;
            packet_mode_rle <= 1'b0;
            packets_sent <= 16'd0;
            rle_packets <= 16'd0;
            raw_packets <= 16'd0;
            error_packets <= 16'd0;
            storage_u32 <= 9'd0;
            payload_seen <= 9'd0;
            hdr0_q <= 32'd0;
            hdr1_q <= 32'd0;
        end else begin
            fifo0_rd_en <= 1'b0;
            fifo1_rd_en <= 1'b0;
            packet_start <= 1'b0;
            packet_done <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (enable) begin
                        if (!fifo0_empty) begin
                            sel <= 1'b0;
                            fifo0_rd_en <= 1'b1;
                            state <= ST_HDR0_WAIT;
                        end else if (!fifo1_empty) begin
                            sel <= 1'b1;
                            fifo1_rd_en <= 1'b1;
                            state <= ST_HDR0_WAIT;
                        end
                    end
                end

                ST_HDR0_WAIT: begin
                    if (selected_valid) begin
                        hdr0_q <= selected_data;
                        packet_frame_type <= selected_data[23:20];
                        packet_channel <= selected_data[19:16];
                        packet_mode_rle <= selected_data[15];
                        storage_u32 <= selected_data[8:0];
                        state <= ST_HDR1_REQ;
                    end
                end

                ST_HDR1_REQ: begin
                    if (sel) begin
                        fifo1_rd_en <= 1'b1;
                    end else begin
                        fifo0_rd_en <= 1'b1;
                    end
                    state <= ST_HDR1_WAIT;
                end

                ST_HDR1_WAIT: begin
                    if (selected_valid) begin
                        hdr1_q <= selected_data;
                        packet_payload_bytes <= selected_data[15:0] + 16'd8;
                        packet_start <= 1'b1;
                        payload_seen <= 9'd0;
                        if (storage_u32 == 9'd0) begin
                            state <= ST_DONE;
                        end else begin
                            state <= ST_PAY_REQ;
                        end
                    end
                end

                ST_PAY_REQ: begin
                    if (sel) begin
                        fifo1_rd_en <= 1'b1;
                    end else begin
                        fifo0_rd_en <= 1'b1;
                    end
                    state <= ST_PAY_WAIT;
                end

                ST_PAY_WAIT: begin
                    if (selected_valid) begin
                        payload_seen <= payload_seen + 1'b1;
                        if (payload_seen + 1'b1 == storage_u32) begin
                            state <= ST_DONE;
                        end else begin
                            state <= ST_PAY_REQ;
                        end
                    end
                end

                ST_DONE: begin
                    packet_done <= 1'b1;
                    packets_sent <= packets_sent + 1'b1;
                    if (packet_frame_type == 4'd15) begin
                        error_packets <= error_packets + 1'b1;
                    end else if (packet_mode_rle) begin
                        rle_packets <= rle_packets + 1'b1;
                    end else begin
                        raw_packets <= raw_packets + 1'b1;
                    end
                    state <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule

module hb_r800_r640_direct_pipeline_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire reset = !reset_n;
    wire capture_en = 1'b1;

    function [7:0] pattern_byte;
        input [3:0] ch;
        input [7:0] idx;
        begin
            case (ch[1:0])
                2'd0: pattern_byte = {4'h1, ch};
                2'd1: pattern_byte = {ch, idx[6:3]};
                2'd2: pattern_byte = idx[0] ? 8'h55 : 8'haa;
                default: pattern_byte = {ch, idx[4:1]};
            endcase
        end
    endfunction

    reg [7:0] sample_idx;
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            sample_idx <= 8'd0;
        end else begin
            sample_idx <= sample_idx + 1'b1;
        end
    end

    wire [63:0] desc0_data;
    wire [63:0] desc1_data;
    wire [63:0] desc2_data;
    wire [63:0] desc3_data;
    wire desc0_valid;
    wire desc1_valid;
    wire desc2_valid;
    wire desc3_valid;
    wire desc0_empty;
    wire desc1_empty;
    wire desc2_empty;
    wire desc3_empty;
    wire enc0_desc0_rd_en;
    wire enc0_desc1_rd_en;
    wire enc1_desc0_rd_en;
    wire enc1_desc1_rd_en;

    wire [8:0] raw0_rd_addr;
    wire [8:0] raw1_rd_addr;
    wire [8:0] raw2_rd_addr;
    wire [8:0] raw3_rd_addr;
    wire [35:0] raw0_rd_data;
    wire [35:0] raw1_rd_data;
    wire [35:0] raw2_rd_data;
    wire [35:0] raw3_rd_data;

    wire rel0_wr_en;
    wire rel1_wr_en;
    wire rel2_wr_en;
    wire rel3_wr_en;
    wire [1:0] rel0_ch;
    wire [1:0] rel1_ch;
    wire [1:0] rel2_ch;
    wire [1:0] rel3_ch;
    wire [1:0] rel0_slot;
    wire [1:0] rel1_slot;
    wire [1:0] rel2_slot;
    wire [1:0] rel3_slot;
    wire g0_overflow;
    wire g1_overflow;
    wire g2_overflow;
    wire g3_overflow;

    hb_r800_r640_ch4_raw_stats_ring #(
        .GROUP_ID(0),
        .DESC_FIFO_ADDR_BITS(3),
        .REL_FIFO_ADDR_BITS(2),
        .SYNC_FIFOS(2)
    ) group0 (
        .wr_clk(clk),
        .enc_clk(clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(1'b1),
        .in_ch0(pattern_byte(4'd0, sample_idx)),
        .in_ch1(pattern_byte(4'd1, sample_idx)),
        .in_ch2(pattern_byte(4'd2, sample_idx)),
        .in_ch3(pattern_byte(4'd3, sample_idx)),
        .rel_wr_en(rel0_wr_en),
        .rel_ch(rel0_ch),
        .rel_slot(rel0_slot),
        .rel_full(),
        .desc_rd_en(enc0_desc0_rd_en),
        .desc_rd_data(desc0_data),
        .desc_rd_valid(desc0_valid),
        .desc_empty(desc0_empty),
        .desc_full(),
        .raw_rd_addr(raw0_rd_addr),
        .raw_rd_data(raw0_rd_data),
        .overflow(g0_overflow),
        .blocks_committed()
    );

    hb_r800_r640_ch4_raw_stats_ring #(
        .GROUP_ID(1),
        .DESC_FIFO_ADDR_BITS(3),
        .REL_FIFO_ADDR_BITS(2),
        .SYNC_FIFOS(2)
    ) group1 (
        .wr_clk(clk),
        .enc_clk(clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(1'b1),
        .in_ch0(pattern_byte(4'd4, sample_idx)),
        .in_ch1(pattern_byte(4'd5, sample_idx)),
        .in_ch2(pattern_byte(4'd6, sample_idx)),
        .in_ch3(pattern_byte(4'd7, sample_idx)),
        .rel_wr_en(rel1_wr_en),
        .rel_ch(rel1_ch),
        .rel_slot(rel1_slot),
        .rel_full(),
        .desc_rd_en(enc0_desc1_rd_en),
        .desc_rd_data(desc1_data),
        .desc_rd_valid(desc1_valid),
        .desc_empty(desc1_empty),
        .desc_full(),
        .raw_rd_addr(raw1_rd_addr),
        .raw_rd_data(raw1_rd_data),
        .overflow(g1_overflow),
        .blocks_committed()
    );

    hb_r800_r640_ch4_raw_stats_ring #(
        .GROUP_ID(2),
        .DESC_FIFO_ADDR_BITS(3),
        .REL_FIFO_ADDR_BITS(2),
        .SYNC_FIFOS(2)
    ) group2 (
        .wr_clk(clk),
        .enc_clk(clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(1'b1),
        .in_ch0(pattern_byte(4'd8, sample_idx)),
        .in_ch1(pattern_byte(4'd9, sample_idx)),
        .in_ch2(pattern_byte(4'd10, sample_idx)),
        .in_ch3(pattern_byte(4'd11, sample_idx)),
        .rel_wr_en(rel2_wr_en),
        .rel_ch(rel2_ch),
        .rel_slot(rel2_slot),
        .rel_full(),
        .desc_rd_en(enc1_desc0_rd_en),
        .desc_rd_data(desc2_data),
        .desc_rd_valid(desc2_valid),
        .desc_empty(desc2_empty),
        .desc_full(),
        .raw_rd_addr(raw2_rd_addr),
        .raw_rd_data(raw2_rd_data),
        .overflow(g2_overflow),
        .blocks_committed()
    );

    hb_r800_r640_ch4_raw_stats_ring #(
        .GROUP_ID(3),
        .DESC_FIFO_ADDR_BITS(3),
        .REL_FIFO_ADDR_BITS(2),
        .SYNC_FIFOS(2)
    ) group3 (
        .wr_clk(clk),
        .enc_clk(clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(1'b1),
        .in_ch0(pattern_byte(4'd12, sample_idx)),
        .in_ch1(pattern_byte(4'd13, sample_idx)),
        .in_ch2(pattern_byte(4'd14, sample_idx)),
        .in_ch3(pattern_byte(4'd15, sample_idx)),
        .rel_wr_en(rel3_wr_en),
        .rel_ch(rel3_ch),
        .rel_slot(rel3_slot),
        .rel_full(),
        .desc_rd_en(enc1_desc1_rd_en),
        .desc_rd_data(desc3_data),
        .desc_rd_valid(desc3_valid),
        .desc_empty(desc3_empty),
        .desc_full(),
        .raw_rd_addr(raw3_rd_addr),
        .raw_rd_data(raw3_rd_data),
        .overflow(g3_overflow),
        .blocks_committed()
    );

    wire fifo0_wr_en;
    wire [3:0] fifo0_wr_tag;
    wire [31:0] fifo0_wr_data;
    wire fifo0_commit_en;
    wire [8:0] fifo0_commit_u32;
    wire fifo0_almost_full;
    wire fifo0_empty;
    wire fifo0_rd_en;
    wire fifo0_rd_valid;
    wire [3:0] fifo0_rd_tag;
    wire [31:0] fifo0_rd_data;
    wire [9:0] fifo0_used;

    wire fifo1_wr_en;
    wire [3:0] fifo1_wr_tag;
    wire [31:0] fifo1_wr_data;
    wire fifo1_commit_en;
    wire [8:0] fifo1_commit_u32;
    wire fifo1_almost_full;
    wire fifo1_empty;
    wire fifo1_rd_en;
    wire fifo1_rd_valid;
    wire [3:0] fifo1_rd_tag;
    wire [31:0] fifo1_rd_data;
    wire [9:0] fifo1_used;

    wire enc0_stop_req;
    wire enc1_stop_req;
    wire [15:0] enc0_frames;
    wire [15:0] enc1_frames;
    wire [15:0] packets_sent;

    hb_r800_r640_direct_encoder8 #(.ENCODER_ID(0)) encoder0 (
        .clk(clk),
        .reset(reset),
        .enable(1'b1),
        .channel_enable_mask(8'hff),
        .desc0_rd_en(enc0_desc0_rd_en),
        .desc0_rd_data(desc0_data),
        .desc0_rd_valid(desc0_valid),
        .desc0_empty(desc0_empty),
        .desc1_rd_en(enc0_desc1_rd_en),
        .desc1_rd_data(desc1_data),
        .desc1_rd_valid(desc1_valid),
        .desc1_empty(desc1_empty),
        .raw0_rd_addr(raw0_rd_addr),
        .raw0_rd_data(raw0_rd_data),
        .raw1_rd_addr(raw1_rd_addr),
        .raw1_rd_data(raw1_rd_data),
        .rel0_wr_en(rel0_wr_en),
        .rel0_ch(rel0_ch),
        .rel0_slot(rel0_slot),
        .rel1_wr_en(rel1_wr_en),
        .rel1_ch(rel1_ch),
        .rel1_slot(rel1_slot),
        .fifo_almost_full(fifo0_almost_full),
        .fifo_empty(fifo0_empty),
        .fifo_wr_en(fifo0_wr_en),
        .fifo_wr_tag(fifo0_wr_tag),
        .fifo_wr_data(fifo0_wr_data),
        .frame_commit_en(fifo0_commit_en),
        .frame_commit_u32(fifo0_commit_u32),
        .capture_stop_req(enc0_stop_req),
        .frames_encoded(enc0_frames),
        .raw_frames(),
        .rle_frames(),
        .skipped_disabled(),
        .error_frames()
    );

    hb_r800_r640_direct_encoder8 #(.ENCODER_ID(1)) encoder1 (
        .clk(clk),
        .reset(reset),
        .enable(1'b1),
        .channel_enable_mask(8'hff),
        .desc0_rd_en(enc1_desc0_rd_en),
        .desc0_rd_data(desc2_data),
        .desc0_rd_valid(desc2_valid),
        .desc0_empty(desc2_empty),
        .desc1_rd_en(enc1_desc1_rd_en),
        .desc1_rd_data(desc3_data),
        .desc1_rd_valid(desc3_valid),
        .desc1_empty(desc3_empty),
        .raw0_rd_addr(raw2_rd_addr),
        .raw0_rd_data(raw2_rd_data),
        .raw1_rd_addr(raw3_rd_addr),
        .raw1_rd_data(raw3_rd_data),
        .rel0_wr_en(rel2_wr_en),
        .rel0_ch(rel2_ch),
        .rel0_slot(rel2_slot),
        .rel1_wr_en(rel3_wr_en),
        .rel1_ch(rel3_ch),
        .rel1_slot(rel3_slot),
        .fifo_almost_full(fifo1_almost_full),
        .fifo_empty(fifo1_empty),
        .fifo_wr_en(fifo1_wr_en),
        .fifo_wr_tag(fifo1_wr_tag),
        .fifo_wr_data(fifo1_wr_data),
        .frame_commit_en(fifo1_commit_en),
        .frame_commit_u32(fifo1_commit_u32),
        .capture_stop_req(enc1_stop_req),
        .frames_encoded(enc1_frames),
        .raw_frames(),
        .rle_frames(),
        .skipped_disabled(),
        .error_frames()
    );

    hb_frame_fifo_readable #(
        .DEPTH_BITS(9),
        .ALMOST_FULL_RESERVE_U32(34),
        .STORE_TAGS(0)
    ) frame_fifo0 (
        .clk(clk),
        .reset(reset),
        .wr_en(fifo0_wr_en),
        .wr_tag(fifo0_wr_tag),
        .wr_data(fifo0_wr_data),
        .commit_en(fifo0_commit_en),
        .commit_u32(fifo0_commit_u32),
        .full(),
        .almost_full(fifo0_almost_full),
        .empty(fifo0_empty),
        .used_u32(fifo0_used),
        .frames_committed(),
        .write_blocked(),
        .rd_en(fifo0_rd_en),
        .rd_valid(fifo0_rd_valid),
        .rd_tag(fifo0_rd_tag),
        .rd_data(fifo0_rd_data)
    );

    hb_frame_fifo_readable #(
        .DEPTH_BITS(9),
        .ALMOST_FULL_RESERVE_U32(34),
        .STORE_TAGS(0)
    ) frame_fifo1 (
        .clk(clk),
        .reset(reset),
        .wr_en(fifo1_wr_en),
        .wr_tag(fifo1_wr_tag),
        .wr_data(fifo1_wr_data),
        .commit_en(fifo1_commit_en),
        .commit_u32(fifo1_commit_u32),
        .full(),
        .almost_full(fifo1_almost_full),
        .empty(fifo1_empty),
        .used_u32(fifo1_used),
        .frames_committed(),
        .write_blocked(),
        .rd_en(fifo1_rd_en),
        .rd_valid(fifo1_rd_valid),
        .rd_tag(fifo1_rd_tag),
        .rd_data(fifo1_rd_data)
    );

    hb_csi_frame_fifo_arb_probe csi_arb (
        .clk(clk),
        .reset(reset),
        .enable(1'b1),
        .fifo0_rd_en(fifo0_rd_en),
        .fifo0_empty(fifo0_empty),
        .fifo0_rd_valid(fifo0_rd_valid),
        .fifo0_rd_tag(fifo0_rd_tag),
        .fifo0_rd_data(fifo0_rd_data),
        .fifo1_rd_en(fifo1_rd_en),
        .fifo1_empty(fifo1_empty),
        .fifo1_rd_valid(fifo1_rd_valid),
        .fifo1_rd_tag(fifo1_rd_tag),
        .fifo1_rd_data(fifo1_rd_data),
        .packet_start(),
        .packet_done(),
        .packet_payload_bytes(),
        .packet_channel(),
        .packet_frame_type(),
        .packet_mode_rle(),
        .packets_sent(packets_sent),
        .rle_packets(),
        .raw_packets(),
        .error_packets()
    );

    assign status[0] = ^enc0_frames;
    assign status[1] = ^enc1_frames;
    assign status[2] = ^packets_sent;
    assign status[3] = enc0_stop_req | enc1_stop_req;
    assign status[4] = g0_overflow | g1_overflow | g2_overflow | g3_overflow;
    assign status[5] = fifo0_almost_full | fifo1_almost_full;
    assign status[6] = |fifo0_used;
    assign status[7] = |fifo1_used;
endmodule

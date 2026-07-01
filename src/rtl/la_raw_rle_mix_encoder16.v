`timescale 1ns/1ps

module la_raw_rle_mix_encoder16 #(
    parameter integer BLOCK_FRAMES = 64,
    parameter integer RLE_MARGIN_WORDS = 4,
    parameter integer FORCE_RAW_ONLY = 0,
    parameter integer DESC_SYNC = 0
) (
    input  wire         cap_clk,
    input  wire         enc_clk,
    input  wire         out_clk,
    input  wire         reset,
    input  wire         enable,
    input  wire         force_raw,
    input  wire [127:0] channel_major,
    input  wire         test_mode,
    output reg          out_valid,
    output reg  [15:0]  out_data,
    output wire         overflow,
    output reg  [15:0]  block_seq,
    output reg          capture_active,
    output wire         encoder_busy,
    output wire [9:0]   out_fifo_level
);
    localparam integer UNIT_COUNT = BLOCK_FRAMES / 2;
    localparam [7:0] TYPE_RAW16 = 8'h03;
    localparam [7:0] TYPE_MIX16 = 8'h04;
    localparam [7:0] TYPE_OVERFLOW16 = 8'h7f;
    localparam [15:0] RAW_PAYLOAD_WORDS = UNIT_COUNT * 16;
    localparam [7:0] BLOCK_FRAMES_BYTE = BLOCK_FRAMES;
    localparam [15:0] UNIT_COUNT_WORD = UNIT_COUNT;
    localparam integer SLOT_COUNT = 8;
    localparam integer SLOT_BITS = 3;
    localparam integer SLOT_FRAME_BITS = 6;
    localparam integer DESC_FIFO_WIDTH = SLOT_BITS + 16 + 16 + 8;
    localparam [SLOT_FRAME_BITS-1:0] BLOCK_LAST_FRAME = BLOCK_FRAMES - 1;

    localparam [5:0] E_IDLE            = 6'd0;
    localparam [5:0] E_SUM             = 6'd1;
    localparam [5:0] E_SUM_COST        = 6'd2;
    localparam [5:0] E_SUM_ACC         = 6'd3;
    localparam [5:0] E_SUM_COMMIT      = 6'd4;
    localparam [5:0] E_HDR0            = 6'd5;
    localparam [5:0] E_HDR1            = 6'd6;
    localparam [5:0] E_HDR2            = 6'd7;
    localparam [5:0] E_HDR3            = 6'd8;
    localparam [5:0] E_HDR4            = 6'd9;
    localparam [5:0] E_RAW_RD0         = 6'd10;
    localparam [5:0] E_RAW_WAIT0       = 6'd11;
    localparam [5:0] E_RAW_LATCH0      = 6'd12;
    localparam [5:0] E_RAW_WAIT1       = 6'd13;
    localparam [5:0] E_RAW_LATCH1      = 6'd14;
    localparam [5:0] E_RAW_LOAD        = 6'd15;
    localparam [5:0] E_RAW_EMIT        = 6'd16;
    localparam [5:0] E_MIX_MASK        = 6'd17;
    localparam [5:0] E_MIX_NEXT_CH     = 6'd18;
    localparam [5:0] E_RLE_RD0         = 6'd19;
    localparam [5:0] E_RLE_WAIT0       = 6'd20;
    localparam [5:0] E_RLE_LATCH0      = 6'd21;
    localparam [5:0] E_RLE_WAIT1       = 6'd22;
    localparam [5:0] E_RLE_LATCH1      = 6'd23;
    localparam [5:0] E_RLE_SEL64       = 6'd24;
    localparam [5:0] E_RLE_SEL32       = 6'd25;
    localparam [5:0] E_RLE_SEL16       = 6'd26;
    localparam [5:0] E_RLE_COUNT       = 6'd27;
    localparam [5:0] E_RLE_LEN         = 6'd28;
    localparam [5:0] E_RLE_VALUE       = 6'd29;
    localparam [5:0] E_CH_RAW_RD0      = 6'd30;
    localparam [5:0] E_CH_RAW_WAIT0    = 6'd31;
    localparam [5:0] E_CH_RAW_LATCH0   = 6'd32;
    localparam [5:0] E_CH_RAW_WAIT1    = 6'd33;
    localparam [5:0] E_CH_RAW_LATCH1   = 6'd34;
    localparam [5:0] E_CH_RAW_SEL64    = 6'd35;
    localparam [5:0] E_CH_RAW_SEL32    = 6'd36;
    localparam [5:0] E_CH_RAW_SEL16    = 6'd37;
    localparam [5:0] E_CH_RAW_EMIT     = 6'd38;
    localparam [5:0] E_OVF_HDR0        = 6'd39;
    localparam [5:0] E_OVF_HDR1        = 6'd40;
    localparam [5:0] E_OVF_HDR2        = 6'd41;
    localparam [5:0] E_OVF_HDR3        = 6'd42;
    localparam [5:0] E_OVF_HDR4        = 6'd43;
    localparam [5:0] E_SUM_SEQ_WAIT    = 6'd44;
    localparam [5:0] E_SUM_SEQ_COMMIT  = 6'd45;
    localparam [5:0] E_FIRST_WAIT0     = 6'd46;
    localparam [5:0] E_FIRST_LATCH0    = 6'd47;
    localparam [5:0] E_FIRST_WAIT1     = 6'd48;
    localparam [5:0] E_FIRST_LATCH1    = 6'd49;

    wire [7:0] in_byte [0:15];
    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : gen_in_byte
            assign in_byte[gi] = channel_major[gi * 8 +: 8];
        end
    endgenerate

    reg [SLOT_BITS-1:0] wr_slot;
    reg [3:0] free_count;
    reg [SLOT_FRAME_BITS-1:0] cap_frame;
    reg [7:0] unit_low_byte [0:15];
    reg [15:0] first_unit [0:15];
    reg [15:0] const_mask;
    reg cap_pair_valid;
    reg cap_write_r;
    reg start_capture_r;
    reg ram_wr_en;
    reg [8:0] ram_wr_addr;
    reg [127:0] ram_wr_data;
    reg flush_valid;
    reg [SLOT_BITS-1:0] flush_slot;
    reg [15:0] flush_seq;
    integer cap_ch;

    wire [8:0] raw_wr_addr = {wr_slot, cap_frame};
    wire [8:0] raw_rd_addr = {enc_slot, rd_addr_r[SLOT_FRAME_BITS-1:0]};
    wire [127:0] raw_rdata;
    wire force_raw_effective = force_raw || (FORCE_RAW_ONLY != 0);
    reg capture_overflow;
    reg stream_overflow;
    assign overflow = capture_overflow || stream_overflow;

    wire cap_write = cap_write_r;
    wire capture_last_frame = cap_write && (cap_frame == BLOCK_LAST_FRAME);
    wire wr_slot_free = free_count != 4'd0;
    wire any_slot_pending = (free_count != 4'd8) || flush_valid;
    wire start_capture_cond = enable && !capture_overflow && !cap_write_r && !start_capture_r && !flush_valid && wr_slot_free && !desc_fifo_full &&
                         (!test_mode || !any_slot_pending);
    wire start_capture_pulse = start_capture_r;
    wire cap_write_next = (cap_write && !capture_last_frame) || start_capture_r;

    wire [7:0] desc_flags_data = {5'd0, capture_overflow, test_mode, 1'b0};
    wire [DESC_FIFO_WIDTH-1:0] desc_fifo_wr_data =
        {desc_flags_data, flush_seq, const_mask, flush_slot};
    reg desc_fifo_wr_en_r;
    reg [DESC_FIFO_WIDTH-1:0] desc_fifo_wr_data_r;
    wire [DESC_FIFO_WIDTH-1:0] desc_fifo_rd_data;
    wire [SLOT_BITS-1:0] desc_rd_slot = desc_fifo_rd_data[SLOT_BITS-1:0];
    wire [15:0] desc_rd_mask = desc_fifo_rd_data[SLOT_BITS +: 16];
    wire [15:0] desc_rd_seq = desc_fifo_rd_data[SLOT_BITS + 16 +: 16];
    wire [7:0] desc_rd_flags = desc_fifo_rd_data[SLOT_BITS + 32 +: 8];
    wire desc_fifo_full;
    wire desc_fifo_empty;
    wire desc_fifo_rd_valid;
    reg desc_fifo_rd_en;
    reg done_toggle_enc;
    reg done_toggle_cap1;
    reg done_toggle_cap2;
    reg done_toggle_cap3;
    wire done_credit_event = done_toggle_cap2 ^ done_toggle_cap3;
    reg capture_overflow_enc1;
    reg capture_overflow_enc2;

    la_board_raw_bank128_dc raw_pingpong (
        .wr_clk(cap_clk),
        .rd_clk(enc_clk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rdata)
    );

    generate
        if (DESC_SYNC != 0) begin : gen_desc_sync_fifo
            la_sync_fifo_small #(
                .DATA_WIDTH(DESC_FIFO_WIDTH),
                .ADDR_BITS(3)
            ) desc_fifo (
                .clk(cap_clk),
                .reset(reset),
                .wr_en(desc_fifo_wr_en_r),
                .wr_data(desc_fifo_wr_data_r),
                .full(desc_fifo_full),
                .rd_en(desc_fifo_rd_en),
                .rd_data(desc_fifo_rd_data),
                .rd_valid(desc_fifo_rd_valid),
                .empty(desc_fifo_empty)
            );
        end else begin : gen_desc_async_fifo
            la_async_fifo_small #(
                .DATA_WIDTH(DESC_FIFO_WIDTH),
                .ADDR_BITS(3)
            ) desc_fifo (
                .wr_clk(cap_clk),
                .rd_clk(enc_clk),
                .reset(reset),
                .wr_en(desc_fifo_wr_en_r),
                .wr_data(desc_fifo_wr_data_r),
                .full(desc_fifo_full),
                .rd_en(desc_fifo_rd_en),
                .rd_data(desc_fifo_rd_data),
                .rd_valid(desc_fifo_rd_valid),
                .empty(desc_fifo_empty)
            );
        end
    endgenerate

    reg [5:0] enc_state;
    reg [SLOT_BITS-1:0] enc_slot;
    reg enc_mode_rle;
    reg [15:0] enc_rle_mask;
    reg [15:0] enc_seq;
    reg [7:0] enc_flags;
    reg [15:0] enc_payload_words;
    reg [8:0] rd_addr_r;
    reg [5:0] raw_unit_idx;
    reg [3:0] raw_word_idx;
    reg [127:0] frame0_q;
    reg [127:0] frame1_q;
    reg [127:0] frame0_shift;
    reg [127:0] frame1_shift;
    reg raw_shift_load;
    reg raw_shift_step;
    reg raw_shift_step2;
    reg [3:0] scan_ch;
    reg scan_ch_is_rle;
    reg scan_ch_last;
    reg [15:0] scan_rle_shift;
    reg [5:0] scan_unit_idx;
    reg [63:0] sel0_half;
    reg [63:0] sel1_half;
    reg [31:0] sel0_word;
    reg [31:0] sel1_word;
    reg [15:0] sel0_pair;
    reg [15:0] sel1_pair;
    reg [15:0] selected_unit;
    reg overflow_frame_sent;
    reg [63:0] raw_ch_list;
    reg [4:0] raw_ch_count;
    reg [4:0] raw_issue_count;
    reg [4:0] raw_emit_count;
    reg [4:0] raw_issue_remaining;
    reg [4:0] raw_emit_remaining;
    reg raw_pipe_valid0;
    reg raw_pipe_valid1;
    reg raw_pipe_valid2;
    reg [3:0] raw_sel_ch0;
    reg [1:0] raw_sel_byte_idx;
    reg [1:0] raw_pair_count;
    reg [3:0] raw_pair_ch0;
    reg [3:0] raw_pair_ch1;
    reg [1:0] raw_pair_byte_idx0;
    reg [1:0] raw_pair_byte_idx1;
    reg raw_pair_unit_done;
    reg [31:0] sel0_word_b;
    reg [31:0] sel1_word_b;

    wire [3:0] scan_ch_next = scan_ch + 4'd1;
    wire scan_ch_next_last = (scan_ch == 4'd14);
    wire [5:0] raw_unit_next = raw_unit_idx + 6'd1;
    wire raw_unit_last = (raw_unit_idx == (UNIT_COUNT - 1));
    wire [5:0] scan_unit_next = scan_unit_idx + 6'd1;
    wire scan_unit_last = (scan_unit_idx == (UNIT_COUNT - 1));
    wire raw_word_last = ({1'b0, raw_word_idx} + 5'd1) == raw_ch_count;
    wire raw_issue_valid = raw_issue_remaining != 5'd0;
    wire raw_emit_last = raw_emit_remaining == 5'd1;
    wire [15:0] enc_payload_scan_next =
        enc_payload_words + (scan_rle_shift[0] ? 16'd3 : UNIT_COUNT_WORD);
    wire enc_payload_mix_candidate =
        !force_raw_effective && ((enc_payload_words + RLE_MARGIN_WORDS) < RAW_PAYLOAD_WORDS);

    assign encoder_busy = (enc_state != E_IDLE) || !desc_fifo_empty;

    reg [1:0] emit_count;
    reg [15:0] emit_word0;
    reg [15:0] emit_word1;
    reg pack_half_valid;
    reg [15:0] pack_half_word;
    reg pack_fifo_wr_en;
    reg [33:0] pack_fifo_wr_data;
    wire pack_fifo_full;
    wire pack_fifo_empty;
    wire [33:0] pack_fifo_rd_data;
    wire pack_fifo_rd_valid;
    reg pack_fifo_rd_en;
    reg pack_rd_pending;
    reg pack_second_valid;
    reg [15:0] pack_second_word;

    assign out_fifo_level = 10'd0;

    la_async_fifo_small #(
        .DATA_WIDTH(34),
        .ADDR_BITS(3)
    ) out_fifo (
        .wr_clk(enc_clk),
        .rd_clk(out_clk),
        .reset(reset),
        .wr_en(pack_fifo_wr_en),
        .wr_data(pack_fifo_wr_data),
        .full(pack_fifo_full),
        .rd_en(pack_fifo_rd_en),
        .rd_data(pack_fifo_rd_data),
        .rd_valid(pack_fifo_rd_valid),
        .empty(pack_fifo_empty)
    );

    task write_fifo_word;
        input [15:0] word;
        input [5:0] next_state;
        begin
            emit_count <= 2'd1;
            emit_word0 <= word;
            enc_state <= next_state;
        end
    endtask

    task write_fifo_pair;
        input [15:0] word0;
        input [15:0] word1;
        input [5:0] next_state;
        begin
            emit_count <= 2'd2;
            emit_word0 <= word0;
            emit_word1 <= word1;
            enc_state <= next_state;
        end
    endtask

    function [7:0] frame_byte;
        input [127:0] frame;
        input [3:0] ch;
        begin
            case (ch)
                4'd0: frame_byte = frame[7:0];
                4'd1: frame_byte = frame[15:8];
                4'd2: frame_byte = frame[23:16];
                4'd3: frame_byte = frame[31:24];
                4'd4: frame_byte = frame[39:32];
                4'd5: frame_byte = frame[47:40];
                4'd6: frame_byte = frame[55:48];
                4'd7: frame_byte = frame[63:56];
                4'd8: frame_byte = frame[71:64];
                4'd9: frame_byte = frame[79:72];
                4'd10: frame_byte = frame[87:80];
                4'd11: frame_byte = frame[95:88];
                4'd12: frame_byte = frame[103:96];
                4'd13: frame_byte = frame[111:104];
                4'd14: frame_byte = frame[119:112];
                default: frame_byte = frame[127:120];
            endcase
        end
    endfunction

    function [31:0] frame_word32;
        input [127:0] frame;
        input [1:0] group;
        begin
            case (group)
                2'd0: frame_word32 = frame[31:0];
                2'd1: frame_word32 = frame[63:32];
                2'd2: frame_word32 = frame[95:64];
                default: frame_word32 = frame[127:96];
            endcase
        end
    endfunction

    function [15:0] select_word_from_32;
        input [31:0] frame0_word;
        input [31:0] frame1_word;
        input [1:0] byte_idx;
        begin
            case (byte_idx)
                2'd0: select_word_from_32 = {frame1_word[7:0], frame0_word[7:0]};
                2'd1: select_word_from_32 = {frame1_word[15:8], frame0_word[15:8]};
                2'd2: select_word_from_32 = {frame1_word[23:16], frame0_word[23:16]};
                default: select_word_from_32 = {frame1_word[31:24], frame0_word[31:24]};
            endcase
        end
    endfunction

    function [3:0] raw_list_ch;
        input [63:0] list;
        input [3:0] idx;
        begin
            case (idx)
                4'd0: raw_list_ch = list[3:0];
                4'd1: raw_list_ch = list[7:4];
                4'd2: raw_list_ch = list[11:8];
                4'd3: raw_list_ch = list[15:12];
                4'd4: raw_list_ch = list[19:16];
                4'd5: raw_list_ch = list[23:20];
                4'd6: raw_list_ch = list[27:24];
                4'd7: raw_list_ch = list[31:28];
                4'd8: raw_list_ch = list[35:32];
                4'd9: raw_list_ch = list[39:36];
                4'd10: raw_list_ch = list[43:40];
                4'd11: raw_list_ch = list[47:44];
                4'd12: raw_list_ch = list[51:48];
                4'd13: raw_list_ch = list[55:52];
                4'd14: raw_list_ch = list[59:56];
                default: raw_list_ch = list[63:60];
            endcase
        end
    endfunction

    function [63:0] raw_list_put;
        input [63:0] list;
        input [4:0] idx;
        input [3:0] ch;
        begin
            raw_list_put = list;
            case (idx)
                5'd0: raw_list_put[3:0] = ch;
                5'd1: raw_list_put[7:4] = ch;
                5'd2: raw_list_put[11:8] = ch;
                5'd3: raw_list_put[15:12] = ch;
                5'd4: raw_list_put[19:16] = ch;
                5'd5: raw_list_put[23:20] = ch;
                5'd6: raw_list_put[27:24] = ch;
                5'd7: raw_list_put[31:28] = ch;
                5'd8: raw_list_put[35:32] = ch;
                5'd9: raw_list_put[39:36] = ch;
                5'd10: raw_list_put[43:40] = ch;
                5'd11: raw_list_put[47:44] = ch;
                5'd12: raw_list_put[51:48] = ch;
                5'd13: raw_list_put[55:52] = ch;
                5'd14: raw_list_put[59:56] = ch;
                default: raw_list_put[63:60] = ch;
            endcase
        end
    endfunction

    task finish_slot;
        begin
            done_toggle_enc <= ~done_toggle_enc;
            enc_state <= E_IDLE;
        end
    endtask

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            frame0_shift <= 128'd0;
            frame1_shift <= 128'd0;
        end else if (raw_shift_load) begin
            frame0_shift <= frame0_q;
            frame1_shift <= frame1_q;
        end else if (raw_shift_step2) begin
            frame0_shift <= {16'd0, frame0_shift[127:16]};
            frame1_shift <= {16'd0, frame1_shift[127:16]};
        end else if (raw_shift_step) begin
            frame0_shift <= {8'd0, frame0_shift[127:8]};
            frame1_shift <= {8'd0, frame1_shift[127:8]};
        end
    end

    always @(posedge out_clk or posedge reset) begin
        if (reset) begin
            out_valid <= 1'b0;
            out_data <= 16'd0;
            pack_fifo_rd_en <= 1'b0;
            pack_rd_pending <= 1'b0;
            pack_second_valid <= 1'b0;
            pack_second_word <= 16'd0;
        end else begin
            out_valid <= 1'b0;
            pack_fifo_rd_en <= 1'b0;

            if (pack_second_valid) begin
                out_valid <= 1'b1;
                out_data <= pack_second_word;
                pack_second_valid <= 1'b0;
                if (!pack_fifo_empty) begin
                    pack_fifo_rd_en <= 1'b1;
                    pack_rd_pending <= 1'b1;
                end
            end else if (pack_fifo_rd_valid) begin
                out_valid <= 1'b1;
                out_data <= pack_fifo_rd_data[15:0];
                pack_rd_pending <= 1'b0;
                if (pack_fifo_rd_data[33:32] == 2'd2) begin
                    pack_second_valid <= 1'b1;
                    pack_second_word <= pack_fifo_rd_data[31:16];
                end else if (!pack_fifo_empty) begin
                    pack_fifo_rd_en <= 1'b1;
                    pack_rd_pending <= 1'b1;
                end
            end else if (!pack_rd_pending && !pack_fifo_empty) begin
                pack_fifo_rd_en <= 1'b1;
                pack_rd_pending <= 1'b1;
            end
        end
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            wr_slot <= {SLOT_BITS{1'b0}};
            free_count <= 4'd8;
            cap_frame <= {SLOT_FRAME_BITS{1'b0}};
            block_seq <= 16'd0;
            capture_overflow <= 1'b0;
            capture_active <= 1'b0;
            const_mask <= 16'd0;
            cap_pair_valid <= 1'b0;
            cap_write_r <= 1'b0;
            start_capture_r <= 1'b0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 128'd0;
            flush_valid <= 1'b0;
            flush_slot <= {SLOT_BITS{1'b0}};
            flush_seq <= 16'd0;
            desc_fifo_wr_en_r <= 1'b0;
            desc_fifo_wr_data_r <= {DESC_FIFO_WIDTH{1'b0}};
            done_toggle_cap1 <= 1'b0;
            done_toggle_cap2 <= 1'b0;
            done_toggle_cap3 <= 1'b0;
            for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                unit_low_byte[cap_ch] <= 8'd0;
                first_unit[cap_ch] <= 16'd0;
            end
        end else begin
            desc_fifo_wr_en_r <= 1'b0;
            desc_fifo_wr_data_r <= desc_fifo_wr_data;
            start_capture_r <= start_capture_cond;
            done_toggle_cap1 <= done_toggle_enc;
            done_toggle_cap2 <= done_toggle_cap1;
            done_toggle_cap3 <= done_toggle_cap2;

            cap_write_r <= cap_write_next;
            ram_wr_en <= cap_write;
            ram_wr_addr <= raw_wr_addr;
            ram_wr_data <= channel_major;

            if (enable && !cap_write_r && !flush_valid && (!wr_slot_free || desc_fifo_full) && !test_mode) begin
                capture_overflow <= 1'b1;
            end

            if (flush_valid) begin
                if (desc_fifo_full) begin
                    capture_overflow <= 1'b1;
                end else begin
                    desc_fifo_wr_en_r <= 1'b1;
                end
                flush_valid <= 1'b0;
            end

            if (cap_write) begin
                capture_active <= 1'b1;
                if (cap_frame == {SLOT_FRAME_BITS{1'b0}}) begin
                    const_mask <= 16'hffff;
                    cap_pair_valid <= 1'b0;
                end

                if (!cap_frame[0]) begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        unit_low_byte[cap_ch] <= in_byte[cap_ch];
                    end
                end else begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        if (!cap_pair_valid) begin
                            first_unit[cap_ch] <= {in_byte[cap_ch], unit_low_byte[cap_ch]};
                        end else if ({in_byte[cap_ch], unit_low_byte[cap_ch]} != first_unit[cap_ch]) begin
                            const_mask[cap_ch] <= 1'b0;
                        end
                    end
                    cap_pair_valid <= 1'b1;
                end

                if (cap_frame == BLOCK_LAST_FRAME) begin
                    capture_active <= 1'b0;
                    cap_frame <= {SLOT_FRAME_BITS{1'b0}};
                    flush_valid <= 1'b1;
                    flush_slot <= wr_slot;
                    flush_seq <= block_seq;
                    wr_slot <= wr_slot + 1'b1;
                    block_seq <= block_seq + 16'd1;
                end else begin
                    cap_frame <= cap_frame + 1'b1;
                end
            end else begin
                capture_active <= 1'b0;
                cap_frame <= {SLOT_FRAME_BITS{1'b0}};
                cap_pair_valid <= 1'b0;
            end

            case ({start_capture_pulse, done_credit_event})
                2'b10: free_count <= free_count - 4'd1;
                2'b01: begin
                    if (free_count != 4'd8) begin
                        free_count <= free_count + 4'd1;
                    end
                end
                default: free_count <= free_count;
            endcase
        end
    end

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            enc_state <= E_IDLE;
            enc_slot <= {SLOT_BITS{1'b0}};
            enc_mode_rle <= 1'b0;
            enc_rle_mask <= 16'd0;
            enc_seq <= 16'd0;
            enc_flags <= 8'd0;
            enc_payload_words <= 16'd0;
            rd_addr_r <= 9'd0;
            raw_unit_idx <= 6'd0;
            raw_word_idx <= 4'd0;
            frame0_q <= 128'd0;
            frame1_q <= 128'd0;
            raw_shift_load <= 1'b0;
            raw_shift_step <= 1'b0;
            raw_shift_step2 <= 1'b0;
            scan_ch <= 4'd0;
            scan_ch_is_rle <= 1'b0;
            scan_ch_last <= 1'b0;
            scan_rle_shift <= 16'd0;
            scan_unit_idx <= 6'd0;
            sel0_half <= 64'd0;
            sel1_half <= 64'd0;
            sel0_word <= 32'd0;
            sel1_word <= 32'd0;
            sel0_pair <= 16'd0;
            sel1_pair <= 16'd0;
            selected_unit <= 16'd0;
            overflow_frame_sent <= 1'b0;
            raw_ch_list <= 64'd0;
            raw_ch_count <= 5'd0;
            raw_issue_count <= 5'd0;
            raw_emit_count <= 5'd0;
            raw_issue_remaining <= 5'd0;
            raw_emit_remaining <= 5'd0;
            raw_pipe_valid0 <= 1'b0;
            raw_pipe_valid1 <= 1'b0;
            raw_pipe_valid2 <= 1'b0;
            raw_sel_ch0 <= 4'd0;
            raw_sel_byte_idx <= 2'd0;
            raw_pair_count <= 2'd0;
            raw_pair_ch0 <= 4'd0;
            raw_pair_ch1 <= 4'd0;
            raw_pair_byte_idx0 <= 2'd0;
            raw_pair_byte_idx1 <= 2'd0;
            raw_pair_unit_done <= 1'b0;
            sel0_word_b <= 32'd0;
            sel1_word_b <= 32'd0;
            desc_fifo_rd_en <= 1'b0;
            done_toggle_enc <= 1'b0;
            emit_count <= 2'd0;
            emit_word0 <= 16'd0;
            emit_word1 <= 16'd0;
            pack_half_valid <= 1'b0;
            pack_half_word <= 16'd0;
            pack_fifo_wr_en <= 1'b0;
            pack_fifo_wr_data <= 34'd0;
            stream_overflow <= 1'b0;
            capture_overflow_enc1 <= 1'b0;
            capture_overflow_enc2 <= 1'b0;
        end else begin
            capture_overflow_enc1 <= capture_overflow;
            capture_overflow_enc2 <= capture_overflow_enc1;
            pack_fifo_wr_en <= 1'b0;
            if (emit_count == 2'd2) begin
                if (pack_fifo_full) begin
                    stream_overflow <= 1'b1;
                end else if (pack_half_valid) begin
                    pack_fifo_wr_en <= 1'b1;
                    pack_fifo_wr_data <= {2'd2, emit_word0, pack_half_word};
                    pack_half_word <= emit_word1;
                    pack_half_valid <= 1'b1;
                end else begin
                    pack_fifo_wr_en <= 1'b1;
                    pack_fifo_wr_data <= {2'd2, emit_word1, emit_word0};
                    pack_half_valid <= 1'b0;
                end
            end else if (emit_count == 2'd1) begin
                if (pack_half_valid) begin
                    if (pack_fifo_full) begin
                        stream_overflow <= 1'b1;
                    end else begin
                        pack_fifo_wr_en <= 1'b1;
                        pack_fifo_wr_data <= {2'd2, emit_word0, pack_half_word};
                    end
                    pack_half_valid <= 1'b0;
                end else begin
                    pack_half_valid <= 1'b1;
                    pack_half_word <= emit_word0;
                end
            end else if (pack_half_valid && (enc_state == E_IDLE)) begin
                if (pack_fifo_full) begin
                    stream_overflow <= 1'b1;
                end else begin
                    pack_fifo_wr_en <= 1'b1;
                    pack_fifo_wr_data <= {2'd1, 16'd0, pack_half_word};
                end
                pack_half_valid <= 1'b0;
            end
            emit_count <= 2'd0;
            raw_shift_load <= 1'b0;
            raw_shift_step <= 1'b0;
            raw_shift_step2 <= 1'b0;
            desc_fifo_rd_en <= 1'b0;

            if (stream_overflow) begin
                enc_state <= E_IDLE;
            end else begin
            case (enc_state)
                E_IDLE: begin
                    if (!desc_fifo_empty) begin
                        desc_fifo_rd_en <= 1'b1;
                        enc_state <= E_SUM;
                    end else if (capture_overflow_enc2 && !overflow_frame_sent) begin
                        enc_seq <= block_seq;
                        enc_flags <= {5'd0, 1'b1, test_mode, 1'b0};
                        enc_state <= E_OVF_HDR0;
                        overflow_frame_sent <= 1'b1;
                    end
                end

                E_SUM: begin
                    if (desc_fifo_rd_valid) begin
                        enc_slot <= desc_rd_slot;
                        enc_seq <= desc_rd_seq;
                        enc_flags <= desc_rd_flags;
                        enc_rle_mask <= desc_rd_mask;
                        raw_ch_count <= 5'd0;
                        raw_ch_list <= 64'd0;
                        scan_ch <= 4'd0;
                        scan_rle_shift <= desc_rd_mask;
                        enc_payload_words <= 16'd1;
                    enc_state <= E_SUM_ACC;
                    end
                end

                E_SUM_ACC: begin
                    if (!scan_rle_shift[0]) begin
                        raw_ch_list <= {raw_ch_list[59:0], scan_ch};
                        raw_ch_count <= raw_ch_count + 5'd1;
                    end
                    enc_payload_words <= enc_payload_scan_next;
                    if (scan_ch == 4'd15) begin
                        enc_state <= E_SUM_COST;
                    end else begin
                        scan_ch <= scan_ch_next;
                        scan_rle_shift <= {1'b0, scan_rle_shift[15:1]};
                    end
                end

                E_SUM_COST: begin
                    enc_mode_rle <= enc_payload_mix_candidate;
                    if (!enc_payload_mix_candidate) begin
                        enc_payload_words <= RAW_PAYLOAD_WORDS;
                    end
                    enc_state <= E_SUM_COMMIT;
                end

                E_SUM_COMMIT: begin
                    if (enc_mode_rle) begin
                        rd_addr_r <= 9'd0;
                        enc_state <= E_FIRST_WAIT0;
                    end else begin
                        enc_state <= E_HDR0;
                    end
                end

                E_FIRST_WAIT0: enc_state <= E_FIRST_LATCH0;

                E_FIRST_LATCH0: begin
                    frame0_q <= raw_rdata;
                    rd_addr_r <= 9'd1;
                    enc_state <= E_FIRST_WAIT1;
                end

                E_FIRST_WAIT1: enc_state <= E_FIRST_LATCH1;

                E_FIRST_LATCH1: begin
                    frame1_q <= raw_rdata;
                    enc_state <= E_HDR0;
                end

                E_OVF_HDR0: write_fifo_pair(16'haa55, {TYPE_OVERFLOW16, 8'h4c}, E_OVF_HDR2);
                E_OVF_HDR1: enc_state <= E_OVF_HDR2;
                E_OVF_HDR2: write_fifo_pair(enc_seq, {enc_flags, 8'd0}, E_OVF_HDR4);
                E_OVF_HDR3: enc_state <= E_OVF_HDR4;
                E_OVF_HDR4: write_fifo_word(16'd0, E_IDLE);

                E_HDR0: write_fifo_pair(16'haa55, {enc_mode_rle ? TYPE_MIX16 : TYPE_RAW16, 8'h4c}, E_HDR2);
                E_HDR1: enc_state <= E_HDR2;
                E_HDR2: write_fifo_pair(enc_seq, {enc_flags, BLOCK_FRAMES_BYTE}, E_HDR4);
                E_HDR3: enc_state <= E_HDR4;
                E_HDR4: begin
                    write_fifo_word({enc_payload_words[14:0], 1'b0}, enc_mode_rle ? E_MIX_MASK : E_RAW_RD0);
                    raw_unit_idx <= 6'd0;
                    raw_word_idx <= 4'd0;
                    scan_ch <= 4'd0;
                    scan_ch_is_rle <= enc_rle_mask[0];
                    scan_ch_last <= 1'b0;
                    scan_rle_shift <= enc_rle_mask;
                end

                E_RAW_RD0: begin
                    rd_addr_r <= {raw_unit_idx, 1'b0};
                    enc_state <= E_RAW_WAIT0;
                end

                E_RAW_WAIT0: enc_state <= E_RAW_LATCH0;

                E_RAW_LATCH0: begin
                    frame0_q <= raw_rdata;
                    rd_addr_r <= {raw_unit_idx, 1'b1};
                    enc_state <= E_RAW_WAIT1;
                end

                E_RAW_WAIT1: enc_state <= E_RAW_LATCH1;

                E_RAW_LATCH1: begin
                    frame1_q <= raw_rdata;
                    raw_shift_load <= 1'b1;
                    enc_state <= E_RAW_LOAD;
                end

                E_RAW_LOAD: begin
                    raw_word_idx <= 4'd0;
                    raw_shift_step2 <= 1'b1;
                    enc_state <= E_RAW_EMIT;
                end

                E_RAW_EMIT: begin
                    emit_count <= 2'd2;
                    emit_word0 <= {frame1_shift[7:0], frame0_shift[7:0]};
                    emit_word1 <= {frame1_shift[15:8], frame0_shift[15:8]};
                    if (raw_word_idx >= 4'd14) begin
                        if (raw_unit_last) begin
                            finish_slot();
                        end else begin
                            raw_unit_idx <= raw_unit_next;
                            enc_state <= E_RAW_RD0;
                        end
                    end else begin
                        raw_word_idx <= raw_word_idx + 4'd2;
                        raw_shift_step2 <= 1'b1;
                    end
                end

                E_MIX_MASK: begin
                    write_fifo_word(enc_rle_mask, E_MIX_NEXT_CH);
                    scan_ch <= 4'd0;
                    scan_ch_is_rle <= enc_rle_mask[0];
                    scan_ch_last <= 1'b0;
                    scan_rle_shift <= enc_rle_mask;
                end

                E_MIX_NEXT_CH: begin
                    if (scan_ch_is_rle) begin
                        enc_state <= E_RLE_RD0;
                    end else if (scan_ch_last) begin
                        scan_unit_idx <= 6'd0;
                        raw_word_idx <= 4'd0;
                        if (raw_ch_count == 5'd0) begin
                            finish_slot();
                        end else begin
                            enc_state <= E_CH_RAW_RD0;
                        end
                    end else begin
                        scan_ch <= scan_ch_next;
                        scan_rle_shift <= {1'b0, scan_rle_shift[15:1]};
                        scan_ch_is_rle <= scan_rle_shift[1];
                        scan_ch_last <= scan_ch_next_last;
                        enc_state <= E_MIX_NEXT_CH;
                    end
                end

                E_RLE_RD0: begin
                    selected_unit <= {frame_byte(frame1_q, scan_ch), frame_byte(frame0_q, scan_ch)};
                    write_fifo_pair(16'd1, UNIT_COUNT_WORD, E_RLE_VALUE);
                end

                E_RLE_COUNT: begin
                    write_fifo_word(16'd1, E_RLE_LEN);
                end

                E_RLE_LEN: write_fifo_word(UNIT_COUNT_WORD, E_RLE_VALUE);

                E_RLE_VALUE: begin
                    emit_count <= 2'd1;
                    emit_word0 <= selected_unit;
                    if (scan_ch_last) begin
                        scan_unit_idx <= 6'd0;
                        raw_word_idx <= 4'd0;
                        if (raw_ch_count == 5'd0) begin
                            finish_slot();
                        end else begin
                            enc_state <= E_CH_RAW_RD0;
                        end
                    end else begin
                        scan_ch <= scan_ch_next;
                        scan_rle_shift <= {1'b0, scan_rle_shift[15:1]};
                        scan_ch_is_rle <= scan_rle_shift[1];
                        scan_ch_last <= scan_ch_next_last;
                        enc_state <= E_MIX_NEXT_CH;
                    end
                end

                E_CH_RAW_RD0: begin
                    rd_addr_r <= {scan_unit_idx, 1'b0};
                    enc_state <= E_CH_RAW_WAIT0;
                end

                E_CH_RAW_WAIT0: enc_state <= E_CH_RAW_LATCH0;

                E_CH_RAW_LATCH0: begin
                    frame0_q <= raw_rdata;
                    rd_addr_r <= {scan_unit_idx, 1'b1};
                    enc_state <= E_CH_RAW_WAIT1;
                end

                E_CH_RAW_WAIT1: enc_state <= E_CH_RAW_LATCH1;

                E_CH_RAW_LATCH1: begin
                    frame1_q <= raw_rdata;
                    raw_issue_count <= raw_ch_count - 5'd1;
                    raw_emit_count <= 5'd0;
                    raw_emit_remaining <= raw_ch_count;
                    enc_state <= E_CH_RAW_SEL64;
                end

                E_CH_RAW_SEL64: begin
                    if (raw_emit_remaining >= 5'd2) begin
                        raw_pair_count <= 2'd2;
                        raw_pair_ch0 <= raw_list_ch(raw_ch_list, raw_issue_count[3:0]);
                        raw_pair_ch1 <= raw_list_ch(raw_ch_list, raw_issue_count[3:0] - 4'd1);
                        raw_pair_unit_done <= (raw_emit_remaining == 5'd2);
                    end else begin
                        raw_pair_count <= 2'd1;
                        raw_pair_ch0 <= raw_list_ch(raw_ch_list, raw_issue_count[3:0]);
                        raw_pair_ch1 <= 4'd0;
                        raw_pair_unit_done <= 1'b1;
                    end
                    enc_state <= E_CH_RAW_SEL32;
                end

                E_CH_RAW_SEL32: begin
                    raw_pair_byte_idx0 <= raw_pair_ch0[1:0];
                    raw_pair_byte_idx1 <= raw_pair_ch1[1:0];
                    sel0_word <= frame_word32(frame0_q, raw_pair_ch0[3:2]);
                    sel1_word <= frame_word32(frame1_q, raw_pair_ch0[3:2]);
                    sel0_word_b <= frame_word32(frame0_q, raw_pair_ch1[3:2]);
                    sel1_word_b <= frame_word32(frame1_q, raw_pair_ch1[3:2]);
                    enc_state <= E_CH_RAW_SEL16;
                end

                E_CH_RAW_SEL16: begin
                    emit_count <= raw_pair_count;
                    emit_word0 <= select_word_from_32(sel0_word, sel1_word, raw_pair_byte_idx0);
                    emit_word1 <= select_word_from_32(sel0_word_b, sel1_word_b, raw_pair_byte_idx1);
                    if (raw_pair_unit_done) begin
                        if (scan_unit_last) begin
                            finish_slot();
                        end else begin
                            scan_unit_idx <= scan_unit_next;
                            enc_state <= E_CH_RAW_RD0;
                        end
                    end else begin
                        raw_issue_count <= raw_issue_count - {3'd0, raw_pair_count};
                        raw_emit_remaining <= raw_emit_remaining - {3'd0, raw_pair_count};
                        enc_state <= E_CH_RAW_SEL64;
                    end
                end

                E_CH_RAW_EMIT: begin
                    enc_state <= E_CH_RAW_SEL64;
                end

                default: enc_state <= E_IDLE;
            endcase
            end
        end
    end
endmodule

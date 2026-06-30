`timescale 1ns/1ps

module la_raw_rle_mix_encoder16 #(
    parameter integer BLOCK_FRAMES = 64,
    parameter integer RLE_MARGIN_WORDS = 4,
    parameter integer FORCE_RAW_ONLY = 0
) (
    input  wire         pclk,
    input  wire         reset,
    input  wire         enable,
    input  wire         force_raw,
    input  wire [127:0] channel_major,
    input  wire         test_mode,
    output wire         out_valid,
    output wire [15:0]  out_data,
    output wire         overflow,
    output reg  [15:0]  block_seq,
    output reg          capture_active,
    output wire         encoder_busy,
    output wire [9:0]   out_fifo_level
);
    localparam integer UNIT_COUNT = BLOCK_FRAMES / 2;
    localparam [7:0] TYPE_RAW16 = 8'h03;
    localparam [7:0] TYPE_MIX16 = 8'h04;
    localparam [15:0] RAW_PAYLOAD_WORDS = UNIT_COUNT * 16;
    localparam [7:0] BLOCK_FRAMES_BYTE = BLOCK_FRAMES;
    localparam [15:0] UNIT_COUNT_WORD = UNIT_COUNT;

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

    wire [7:0] in_byte [0:15];
    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : gen_in_byte
            assign in_byte[gi] = channel_major[gi * 8 +: 8];
        end
    endgenerate

    reg wr_bank;
    reg pending_valid;
    reg pending_bank;
    reg [15:0] pending_seq;
    reg [8:0] cap_frame;
    reg [7:0] unit_low_byte [0:15];
    reg [15:0] first_unit [0:15];
    reg [15:0] const_mask;
    reg [15:0] pending_const_mask;
    reg cap_write_r;
    reg ram_wr_en;
    reg [8:0] ram_wr_addr;
    reg [127:0] ram_wr_data;
    reg flush_valid;
    reg flush_bank;
    reg [15:0] flush_seq;
    integer cap_ch;

    wire [8:0] raw_wr_addr = {wr_bank, cap_frame[7:0]};
    wire [8:0] raw_rd_addr = {enc_bank, rd_addr_r[7:0]};
    wire [127:0] raw_rdata;
    wire bank0_busy;
    wire bank1_busy;
    wire wr_bank_free;
    wire force_raw_effective = force_raw || (FORCE_RAW_ONLY != 0);
    wire capture_last_frame = capture_active && (cap_frame == (BLOCK_FRAMES - 1));
    reg capture_overflow;
    reg stream_overflow;
    assign overflow = capture_overflow || stream_overflow;

    wire start_capture = enable && !overflow && !capture_active && !flush_valid && wr_bank_free &&
                         (!test_mode || (!pending_valid && !encoder_busy));
    wire cap_write_next = (capture_active && !capture_last_frame) || start_capture;
    wire cap_write = cap_write_r;
    wire pending_take;

    la_board_raw_bank128 raw_pingpong (
        .clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rdata)
    );

    (* syn_encoding = "onehot" *) reg [5:0] enc_state /* synthesis syn_encoding = "onehot" */;
    reg enc_bank;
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
    reg [15:0] sum_pair_counts;
    reg [11:0] sum_quad_counts;
    reg [7:0] sum_oct_counts;

    wire [3:0] scan_ch_next = scan_ch + 4'd1;
    wire scan_ch_next_last = (scan_ch == 4'd14);
    wire [5:0] raw_unit_next = raw_unit_idx + 6'd1;
    wire raw_unit_last = (raw_unit_idx == (UNIT_COUNT - 1));
    wire [5:0] scan_unit_next = scan_unit_idx + 6'd1;
    wire scan_unit_last = (scan_unit_idx == (UNIT_COUNT - 1));
    wire [4:0] summary_const_count = {1'b0, sum_oct_counts[3:0]} + {1'b0, sum_oct_counts[7:4]};
    wire [15:0] summary_mix_payload_words = mix_payload_words_from_count(summary_const_count);
    wire summary_use_mix = !force_raw_effective &&
                           ((summary_mix_payload_words + RLE_MARGIN_WORDS) < RAW_PAYLOAD_WORDS);

    assign encoder_busy = enc_state != E_IDLE;
    assign pending_take = (enc_state == E_IDLE) && pending_valid;
    assign bank0_busy = (pending_valid && !pending_bank) || (encoder_busy && !enc_bank) ||
                        (flush_valid && !flush_bank);
    assign bank1_busy = (pending_valid && pending_bank) || (encoder_busy && enc_bank) ||
                        (flush_valid && flush_bank);
    assign wr_bank_free = wr_bank ? !bank1_busy : !bank0_busy;

    reg fifo_wr_en;
    reg [17:0] fifo_wr_data;
    wire fifo_full;
    wire fifo_almost_full;
    wire fifo_empty;
    wire [17:0] fifo_rd_data;
    wire fifo_rd_valid;
    wire fifo_rd_en = !fifo_empty;

    assign out_valid = fifo_rd_valid;
    assign out_data = fifo_rd_data[15:0];

    la_sync_fifo18 #(
        .ALMOST_FULL_LEVEL(480)
    ) out_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(fifo_wr_en),
        .wr_data(fifo_wr_data),
        .rd_en(fifo_rd_en),
        .rd_data(fifo_rd_data),
        .rd_valid(fifo_rd_valid),
        .full(fifo_full),
        .almost_full(fifo_almost_full),
        .empty(fifo_empty),
        .level(out_fifo_level)
    );

    function [15:0] mix_payload_words_from_count;
        input [4:0] const_count;
        begin
            case (const_count)
                5'd0:  mix_payload_words_from_count = 16'd1 + RAW_PAYLOAD_WORDS;
                5'd1:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 15 + 16'd3;
                5'd2:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 14 + 16'd6;
                5'd3:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 13 + 16'd9;
                5'd4:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 12 + 16'd12;
                5'd5:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 11 + 16'd15;
                5'd6:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 10 + 16'd18;
                5'd7:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 9 + 16'd21;
                5'd8:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 8 + 16'd24;
                5'd9:  mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 7 + 16'd27;
                5'd10: mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 6 + 16'd30;
                5'd11: mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 5 + 16'd33;
                5'd12: mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 4 + 16'd36;
                5'd13: mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 3 + 16'd39;
                5'd14: mix_payload_words_from_count = 16'd1 + UNIT_COUNT * 2 + 16'd42;
                5'd15: mix_payload_words_from_count = 16'd1 + UNIT_COUNT + 16'd45;
                default: mix_payload_words_from_count = 16'd1 + 16'd48;
            endcase
        end
    endfunction

    task write_fifo_word;
        input [15:0] word;
        input [5:0] next_state;
        begin
            fifo_wr_en <= 1'b1;
            fifo_wr_data <= {2'b00, word};
            enc_state <= next_state;
        end
    endtask

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            frame0_shift <= 128'd0;
            frame1_shift <= 128'd0;
        end else if (raw_shift_load) begin
            frame0_shift <= frame0_q;
            frame1_shift <= frame1_q;
        end else if (raw_shift_step) begin
            frame0_shift <= {8'd0, frame0_shift[127:8]};
            frame1_shift <= {8'd0, frame1_shift[127:8]};
        end
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            wr_bank <= 1'b0;
            pending_valid <= 1'b0;
            pending_bank <= 1'b0;
            pending_seq <= 16'd0;
            cap_frame <= 9'd0;
            block_seq <= 16'd0;
            capture_overflow <= 1'b0;
            capture_active <= 1'b0;
            const_mask <= 16'd0;
            pending_const_mask <= 16'd0;
            cap_write_r <= 1'b0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 128'd0;
            flush_valid <= 1'b0;
            flush_bank <= 1'b0;
            flush_seq <= 16'd0;
            for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                unit_low_byte[cap_ch] <= 8'd0;
                first_unit[cap_ch] <= 16'd0;
            end
        end else begin
            if (pending_take) begin
                pending_valid <= 1'b0;
            end

            cap_write_r <= cap_write_next;
            ram_wr_en <= cap_write;
            ram_wr_addr <= raw_wr_addr;
            ram_wr_data <= channel_major;

            if (!cap_write && !wr_bank_free && !test_mode) begin
                capture_overflow <= 1'b1;
            end

            if (flush_valid) begin
                pending_const_mask <= const_mask;
                if (pending_valid && !pending_take) begin
                    capture_overflow <= 1'b1;
                end else begin
                    pending_valid <= 1'b1;
                    pending_bank <= flush_bank;
                    pending_seq <= flush_seq;
                end
                flush_valid <= 1'b0;
            end

            if (cap_write) begin
                capture_active <= 1'b1;
                if (cap_frame == 9'd0) begin
                    const_mask <= 16'hffff;
                end

                if (!cap_frame[0]) begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        unit_low_byte[cap_ch] <= in_byte[cap_ch];
                    end
                end else begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        if (cap_frame == 9'd1) begin
                            first_unit[cap_ch] <= {in_byte[cap_ch], unit_low_byte[cap_ch]};
                        end else if ({in_byte[cap_ch], unit_low_byte[cap_ch]} != first_unit[cap_ch]) begin
                            const_mask[cap_ch] <= 1'b0;
                        end
                    end
                end

                if (cap_frame == (BLOCK_FRAMES - 1)) begin
                    capture_active <= 1'b0;
                    cap_frame <= 9'd0;
                    flush_valid <= 1'b1;
                    flush_bank <= wr_bank;
                    flush_seq <= block_seq;
                    wr_bank <= ~wr_bank;
                    block_seq <= block_seq + 16'd1;
                end else begin
                    cap_frame <= cap_frame + 9'd1;
                end
            end else begin
                capture_active <= 1'b0;
                cap_frame <= 9'd0;
            end
        end
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            enc_state <= E_IDLE;
            enc_bank <= 1'b0;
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
            sum_pair_counts <= 16'd0;
            sum_quad_counts <= 12'd0;
            sum_oct_counts <= 8'd0;
            fifo_wr_en <= 1'b0;
            fifo_wr_data <= 18'd0;
            stream_overflow <= 1'b0;
        end else begin
            fifo_wr_en <= 1'b0;
            fifo_wr_data <= 18'd0;
            raw_shift_load <= 1'b0;
            raw_shift_step <= 1'b0;

            if (fifo_almost_full) begin
                stream_overflow <= 1'b1;
            end

            if (stream_overflow) begin
                enc_state <= E_IDLE;
            end else begin
            case (enc_state)
                E_IDLE: begin
                    if (pending_valid) begin
                        enc_bank <= pending_bank;
                        enc_seq <= pending_seq;
                        enc_flags <= {5'd0, overflow, test_mode, 1'b0};
                        enc_rle_mask <= pending_const_mask;
                        enc_state <= E_SUM;
                    end
                end

                E_SUM: begin
                    sum_pair_counts[1:0]   <= pending_const_mask[0]  + pending_const_mask[1];
                    sum_pair_counts[3:2]   <= pending_const_mask[2]  + pending_const_mask[3];
                    sum_pair_counts[5:4]   <= pending_const_mask[4]  + pending_const_mask[5];
                    sum_pair_counts[7:6]   <= pending_const_mask[6]  + pending_const_mask[7];
                    sum_pair_counts[9:8]   <= pending_const_mask[8]  + pending_const_mask[9];
                    sum_pair_counts[11:10] <= pending_const_mask[10] + pending_const_mask[11];
                    sum_pair_counts[13:12] <= pending_const_mask[12] + pending_const_mask[13];
                    sum_pair_counts[15:14] <= pending_const_mask[14] + pending_const_mask[15];
                    enc_state <= E_SUM_COST;
                end

                E_SUM_COST: begin
                    sum_quad_counts[2:0]  <= sum_pair_counts[1:0]   + sum_pair_counts[3:2];
                    sum_quad_counts[5:3]  <= sum_pair_counts[5:4]   + sum_pair_counts[7:6];
                    sum_quad_counts[8:6]  <= sum_pair_counts[9:8]   + sum_pair_counts[11:10];
                    sum_quad_counts[11:9] <= sum_pair_counts[13:12] + sum_pair_counts[15:14];
                    enc_state <= E_SUM_ACC;
                end

                E_SUM_ACC: begin
                    sum_oct_counts[3:0] <= sum_quad_counts[2:0] + sum_quad_counts[5:3];
                    sum_oct_counts[7:4] <= sum_quad_counts[8:6] + sum_quad_counts[11:9];
                    enc_state <= E_SUM_COMMIT;
                end

                E_SUM_COMMIT: begin
                    if (summary_use_mix) begin
                        enc_mode_rle <= 1'b1;
                        enc_payload_words <= summary_mix_payload_words;
                    end else begin
                        enc_mode_rle <= 1'b0;
                        enc_payload_words <= RAW_PAYLOAD_WORDS;
                    end
                    enc_state <= E_HDR0;
                end

                E_HDR0: write_fifo_word(16'haa55, E_HDR1);
                E_HDR1: write_fifo_word({enc_mode_rle ? TYPE_MIX16 : TYPE_RAW16, 8'h4c}, E_HDR2);
                E_HDR2: write_fifo_word(enc_seq, E_HDR3);
                E_HDR3: write_fifo_word({enc_flags, BLOCK_FRAMES_BYTE}, E_HDR4);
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
                    raw_shift_step <= 1'b1;
                    enc_state <= E_RAW_EMIT;
                end

                E_RAW_EMIT: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_data <= {2'b00, frame1_shift[7:0], frame0_shift[7:0]};
                    if (raw_word_idx == 4'd15) begin
                        if (raw_unit_last) begin
                            enc_state <= E_IDLE;
                        end else begin
                            raw_unit_idx <= raw_unit_next;
                            enc_state <= E_RAW_RD0;
                        end
                    end else begin
                        raw_word_idx <= raw_word_idx + 4'd1;
                        raw_shift_step <= 1'b1;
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
                    end else begin
                        scan_unit_idx <= 6'd0;
                        enc_state <= E_CH_RAW_RD0;
                    end
                end

                E_RLE_RD0: begin
                    rd_addr_r <= 9'd0;
                    enc_state <= E_RLE_WAIT0;
                end

                E_RLE_WAIT0: enc_state <= E_RLE_LATCH0;

                E_RLE_LATCH0: begin
                    frame0_q <= raw_rdata;
                    rd_addr_r <= 9'd1;
                    enc_state <= E_RLE_WAIT1;
                end

                E_RLE_WAIT1: enc_state <= E_RLE_LATCH1;

                E_RLE_LATCH1: begin
                    frame1_q <= raw_rdata;
                    enc_state <= E_RLE_SEL64;
                end

                E_RLE_SEL64: begin
                    sel0_half <= scan_ch[3] ? frame0_q[127:64] : frame0_q[63:0];
                    sel1_half <= scan_ch[3] ? frame1_q[127:64] : frame1_q[63:0];
                    enc_state <= E_RLE_SEL32;
                end

                E_RLE_SEL32: begin
                    sel0_word <= scan_ch[2] ? sel0_half[63:32] : sel0_half[31:0];
                    sel1_word <= scan_ch[2] ? sel1_half[63:32] : sel1_half[31:0];
                    enc_state <= E_RLE_SEL16;
                end

                E_RLE_SEL16: begin
                    sel0_pair <= scan_ch[1] ? sel0_word[31:16] : sel0_word[15:0];
                    sel1_pair <= scan_ch[1] ? sel1_word[31:16] : sel1_word[15:0];
                    enc_state <= E_RLE_COUNT;
                end

                E_RLE_COUNT: begin
                    selected_unit <= {scan_ch[0] ? sel1_pair[15:8] : sel1_pair[7:0],
                                      scan_ch[0] ? sel0_pair[15:8] : sel0_pair[7:0]};
                    write_fifo_word(16'd1, E_RLE_LEN);
                end

                E_RLE_LEN: write_fifo_word(UNIT_COUNT_WORD, E_RLE_VALUE);

                E_RLE_VALUE: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_data <= {2'b00, selected_unit};
                    if (scan_ch_last) begin
                        enc_state <= E_IDLE;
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
                    enc_state <= E_CH_RAW_SEL64;
                end

                E_CH_RAW_SEL64: begin
                    sel0_half <= scan_ch[3] ? frame0_q[127:64] : frame0_q[63:0];
                    sel1_half <= scan_ch[3] ? frame1_q[127:64] : frame1_q[63:0];
                    enc_state <= E_CH_RAW_SEL32;
                end

                E_CH_RAW_SEL32: begin
                    sel0_word <= scan_ch[2] ? sel0_half[63:32] : sel0_half[31:0];
                    sel1_word <= scan_ch[2] ? sel1_half[63:32] : sel1_half[31:0];
                    enc_state <= E_CH_RAW_SEL16;
                end

                E_CH_RAW_SEL16: begin
                    sel0_pair <= scan_ch[1] ? sel0_word[31:16] : sel0_word[15:0];
                    sel1_pair <= scan_ch[1] ? sel1_word[31:16] : sel1_word[15:0];
                    enc_state <= E_CH_RAW_EMIT;
                end

                E_CH_RAW_EMIT: begin
                    fifo_wr_en <= 1'b1;
                    fifo_wr_data <= {2'b00,
                        scan_ch[0] ? sel1_pair[15:8] : sel1_pair[7:0],
                        scan_ch[0] ? sel0_pair[15:8] : sel0_pair[7:0]};
                    if (scan_unit_last) begin
                        if (scan_ch_last) begin
                            enc_state <= E_IDLE;
                        end else begin
                            scan_ch <= scan_ch_next;
                            scan_rle_shift <= {1'b0, scan_rle_shift[15:1]};
                            scan_ch_is_rle <= scan_rle_shift[1];
                            scan_ch_last <= scan_ch_next_last;
                            enc_state <= E_MIX_NEXT_CH;
                        end
                    end else begin
                        scan_unit_idx <= scan_unit_next;
                        enc_state <= E_CH_RAW_RD0;
                    end
                end

                default: enc_state <= E_IDLE;
            endcase
            end
        end
    end
endmodule

`timescale 1ns/1ps

module la_edge_count_tracker #(
    parameter integer EDGE_LIMIT = 8
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire       enable,
    input  wire [4:0] frame_idx,
    input  wire [7:0] sample_byte,
    output reg        init_bit,
    output reg        raw_candidate,
    output reg [3:0]  edge_count
);
    localparam [3:0] EDGE_LIMIT_COUNT = EDGE_LIMIT;

    reg last_bit_capture;
    reg stage_valid;
    reg stage_frame0;
    reg [7:0] stage_sample;
    reg stage_prev_last;
    reg [7:0] edge_mask;
    reg [3:0] edge_pop;
    integer k;

    always @* begin
        edge_mask[0] = stage_frame0 ? 1'b0 : (stage_sample[0] ^ stage_prev_last);
        for (k = 1; k < 8; k = k + 1) begin
            edge_mask[k] = stage_sample[k] ^ stage_sample[k - 1];
        end
        edge_pop = 4'd0;
        for (k = 0; k < 8; k = k + 1) begin
            edge_pop = edge_pop + edge_mask[k];
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            init_bit <= 1'b0;
            raw_candidate <= 1'b0;
            edge_count <= 4'd0;
            last_bit_capture <= 1'b0;
            stage_valid <= 1'b0;
            stage_frame0 <= 1'b0;
            stage_sample <= 8'd0;
            stage_prev_last <= 1'b0;
        end else if (clear) begin
            init_bit <= 1'b0;
            raw_candidate <= 1'b0;
            edge_count <= 4'd0;
            last_bit_capture <= 1'b0;
            stage_valid <= 1'b0;
            stage_frame0 <= 1'b0;
            stage_sample <= 8'd0;
            stage_prev_last <= 1'b0;
        end else begin
            if (stage_valid) begin
                if (stage_frame0) begin
                    init_bit <= stage_sample[0];
                end
                if (!raw_candidate) begin
                    if ((edge_count + edge_pop) > EDGE_LIMIT_COUNT) begin
                        raw_candidate <= 1'b1;
                        edge_count <= EDGE_LIMIT_COUNT;
                    end else begin
                        edge_count <= edge_count + edge_pop;
                    end
                end
            end

            if (enable) begin
                stage_valid <= 1'b1;
                stage_frame0 <= (frame_idx == 5'd0);
                stage_sample <= sample_byte;
                stage_prev_last <= last_bit_capture;
                last_bit_capture <= sample_byte[7];
            end else begin
                stage_valid <= 1'b0;
            end
        end
    end
endmodule

module la_tile_hybrid_encoder16 #(
    parameter integer TILE_FRAMES = 32,
    parameter integer EDGE_LIMIT = 8
) (
    input  wire         clk,
    input  wire         reset,
    input  wire         enable,
    input  wire         fixed2_mode,
    input  wire [3:0]   fixed_ch0,
    input  wire [3:0]   fixed_ch1,
    input  wire [15:0]  fixed_mask,
    input  wire [127:0] channel_major,
    input  wire         out_ready,
    output wire         out_valid,
    output wire [15:0]  out_data,
    output wire         overflow,
    output wire         capture_active,
    output wire         encoder_busy,
    output reg  [15:0]  tile_seq,
    output wire [9:0]   out_fifo_level
);
    localparam integer EDGE_COUNT_BITS = 16 * 4;
    localparam [15:0] TILE_FRAMES_WORD = TILE_FRAMES;

    localparam [15:0] TOK_TILE       = 16'h7a10;
    localparam [15:0] TOK_TILE_END   = 16'h7a1e;
    localparam [15:0] TOK_FIXED_SYNC = 16'hf0b2;
    localparam [15:0] TOK_FIXED      = 16'hf101;
    localparam [15:0] TOK_FIXED_END  = 16'hf0e0;

    localparam [4:0] PKT_IDLE      = 5'd0;
    localparam [4:0] PKT_HEADER    = 5'd1;
    localparam [4:0] PKT_DESC      = 5'd2;
    localparam [4:0] PKT_EDGE_CH   = 5'd3;
    localparam [4:0] PKT_EDGE_REQ  = 5'd4;
    localparam [4:0] PKT_EDGE_WAIT = 5'd5;
    localparam [4:0] PKT_EDGE_SCAN = 5'd6;
    localparam [4:0] PKT_RAW_REQ   = 5'd7;
    localparam [4:0] PKT_RAW_WAIT  = 5'd8;
    localparam [4:0] PKT_RAW_EMIT  = 5'd9;
    localparam [4:0] PKT_DONE      = 5'd10;
    localparam [4:0] PKT_EDGE_LATCH = 5'd11;
    localparam [4:0] PKT_EDGE_EMIT = 5'd12;
    localparam [4:0] PKT_RAW_LATCH = 5'd13;
    localparam [4:0] PKT_EDGE_BYTE = 5'd14;

    localparam [1:0] FIX_IDLE    = 2'd0;
    localparam [1:0] FIX_HEADER  = 2'd1;
    localparam [1:0] FIX_PAYLOAD = 2'd2;
    localparam [1:0] FIX_END     = 2'd3;

    reg [3:0] cap_tile;
    reg [4:0] cap_frame;
    reg       cap_slot;
    reg       cap_bank;
    reg       finalize_pending;
    reg       finalize_bank;
    reg       finalize_slot;
    reg [3:0] finalize_tile;
    reg [15:0] finalize_seq;
    reg capture_overflow;
    reg fixed_overflow;

    wire [15:0] tracker_init_bits0;
    wire [15:0] tracker_raw_ch_mask0;
    wire [EDGE_COUNT_BITS-1:0] tracker_edge_count0;
    wire [15:0] tracker_init_bits1;
    wire [15:0] tracker_raw_ch_mask1;
    wire [EDGE_COUNT_BITS-1:0] tracker_edge_count1;
    wire tracker_clear0 = finalize_pending && !finalize_bank && !fixed2_mode;
    wire tracker_clear1 = finalize_pending &&  finalize_bank && !fixed2_mode;

    reg [1:0] desc_valid;
    reg [3:0] desc_tile0;
    reg [3:0] desc_tile1;
    reg [15:0] desc_seq0;
    reg [15:0] desc_seq1;
    reg [3:0] desc_raw_group_mask0;
    reg [3:0] desc_raw_group_mask1;
    reg [15:0] desc_edge_ch_mask0;
    reg [15:0] desc_edge_ch_mask1;
    reg [15:0] desc_init_bits0;
    reg [15:0] desc_init_bits1;
    reg [EDGE_COUNT_BITS-1:0] desc_edge_count0;
    reg [EDGE_COUNT_BITS-1:0] desc_edge_count1;

    reg enc_slot;
    reg [4:0] pkt_state;
    reg [3:0] hdr_idx;
    reg [4:0] desc_ch;
    reg [4:0] edge_ch;
    reg [4:0] edge_frame;
    reg [2:0] edge_bit;
    reg [3:0] edge_emit_count;
    reg [3:0] edge_target_count;
    reg [7:0] edge_byte;
    reg [31:0] edge_group_word;
    reg edge_prev_bit;
    reg edge_seen_q;
    reg [4:0] edge_seen_frame;
    reg [2:0] edge_seen_bit;
    reg [4:0] raw_frame;
    reg [2:0] raw_group;
    reg       raw_half;
    reg [3:0] enc_tile;
    reg [15:0] enc_seq;
    reg [3:0] enc_raw_group_mask;
    reg [15:0] enc_edge_ch_mask;
    reg [15:0] enc_init_bits;
    reg [EDGE_COUNT_BITS-1:0] enc_edge_count;
    reg desc_clear;
    reg desc_clear_slot;

    reg [1:0] fixed_state;
    reg [2:0] fixed_hdr_idx;
    reg fixed_enable_q;

    reg [8:0] raw_rd_addr;
    wire [127:0] raw_rd_data;
    reg [127:0] raw_rd_data_q;
    wire cap_wr_en = enable && !fixed2_mode && !overflow;
    wire cap_tile_end = cap_wr_en && (cap_frame == (TILE_FRAMES - 1));
    wire [8:0] raw_wr_addr = {cap_tile, cap_frame};

    reg pkt_fifo_wr_en;
    reg [15:0] pkt_fifo_wr_data;
    reg fixed_fifo_wr_en;
    reg [15:0] fixed_fifo_wr_data;
    wire fifo_wr_en = fixed2_mode ? fixed_fifo_wr_en : pkt_fifo_wr_en;
    wire [15:0] fifo_wr_data = fixed2_mode ? fixed_fifo_wr_data : pkt_fifo_wr_data;
    wire fifo_full;
    wire fifo_empty;
    wire fifo_rd_valid;
    wire fifo_rd_en = out_ready && !fifo_empty;
    reg pkt_fifo_credit;
    wire pkt_fifo_ready = pkt_fifo_credit;

    assign capture_active = fixed2_mode ? (fixed_state == FIX_PAYLOAD) : cap_wr_en;
    assign encoder_busy = (pkt_state != PKT_IDLE) || (desc_valid != 2'b00) ||
                          finalize_pending || (fixed_state != FIX_IDLE) ||
                          !fifo_empty || fifo_rd_valid;
    assign out_valid = fifo_rd_valid;
    assign overflow = capture_overflow || fixed_overflow;

    genvar gch;
    generate
        for (gch = 0; gch < 16; gch = gch + 1) begin : gen_tracker
            wire tr0_init;
            wire tr0_raw;
            wire [3:0] tr0_count;
            wire tr1_init;
            wire tr1_raw;
            wire [3:0] tr1_count;

            la_edge_count_tracker #(
                .EDGE_LIMIT(EDGE_LIMIT)
            ) tracker0 (
                .clk(clk),
                .reset(reset),
                .clear(tracker_clear0),
                .enable(cap_wr_en && !cap_bank),
                .frame_idx(cap_frame),
                .sample_byte(channel_major[gch * 8 +: 8]),
                .init_bit(tr0_init),
                .raw_candidate(tr0_raw),
                .edge_count(tr0_count)
            );

            la_edge_count_tracker #(
                .EDGE_LIMIT(EDGE_LIMIT)
            ) tracker1 (
                .clk(clk),
                .reset(reset),
                .clear(tracker_clear1),
                .enable(cap_wr_en && cap_bank),
                .frame_idx(cap_frame),
                .sample_byte(channel_major[gch * 8 +: 8]),
                .init_bit(tr1_init),
                .raw_candidate(tr1_raw),
                .edge_count(tr1_count)
            );

            assign tracker_init_bits0[gch] = tr0_init;
            assign tracker_raw_ch_mask0[gch] = tr0_raw;
            assign tracker_edge_count0[gch * 4 +: 4] = tr0_count;
            assign tracker_init_bits1[gch] = tr1_init;
            assign tracker_raw_ch_mask1[gch] = tr1_raw;
            assign tracker_edge_count1[gch * 4 +: 4] = tr1_count;
        end
    endgenerate

    wire [3:0] tracker_raw_group_mask0 = {
        |tracker_raw_ch_mask0[15:12],
        |tracker_raw_ch_mask0[11:8],
        |tracker_raw_ch_mask0[7:4],
        |tracker_raw_ch_mask0[3:0]
    };
    wire [15:0] tracker_edge_ch_mask0 = {
        {4{~tracker_raw_group_mask0[3]}},
        {4{~tracker_raw_group_mask0[2]}},
        {4{~tracker_raw_group_mask0[1]}},
        {4{~tracker_raw_group_mask0[0]}}
    };
    wire [3:0] tracker_raw_group_mask1 = {
        |tracker_raw_ch_mask1[15:12],
        |tracker_raw_ch_mask1[11:8],
        |tracker_raw_ch_mask1[7:4],
        |tracker_raw_ch_mask1[3:0]
    };
    wire [15:0] tracker_edge_ch_mask1 = {
        {4{~tracker_raw_group_mask1[3]}},
        {4{~tracker_raw_group_mask1[2]}},
        {4{~tracker_raw_group_mask1[1]}},
        {4{~tracker_raw_group_mask1[0]}}
    };
    wire [15:0] finalize_tracker_init_bits = finalize_bank ? tracker_init_bits1 : tracker_init_bits0;
    wire [3:0] finalize_tracker_raw_group_mask = finalize_bank ? tracker_raw_group_mask1 : tracker_raw_group_mask0;
    wire [15:0] finalize_tracker_edge_ch_mask = finalize_bank ? tracker_edge_ch_mask1 : tracker_edge_ch_mask0;
    wire [EDGE_COUNT_BITS-1:0] finalize_tracker_edge_count = finalize_bank ? tracker_edge_count1 : tracker_edge_count0;

    la_board_raw_bank128 raw_ring (
        .clk(clk),
        .reset(reset),
        .wr_en(cap_wr_en),
        .wr_addr(raw_wr_addr),
        .wr_data(channel_major),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data)
    );

    la_bram_fifo16 out_fifo (
        .clk(clk),
        .reset(reset),
        .wr_en(fifo_wr_en),
        .wr_data(fifo_wr_data),
        .full(fifo_full),
        .rd_en(fifo_rd_en),
        .rd_data(out_data),
        .rd_valid(fifo_rd_valid),
        .empty(fifo_empty),
        .level(out_fifo_level)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pkt_fifo_credit <= 1'b1;
        end else begin
            pkt_fifo_credit <= (out_fifo_level < 10'd508);
        end
    end

    function [7:0] byte_at;
        input [127:0] data;
        input [3:0] index;
        begin
            byte_at = data[index * 8 +: 8];
        end
    endfunction

    function [3:0] count_at;
        input [EDGE_COUNT_BITS-1:0] counts;
        input [3:0] ch;
        begin
            count_at = counts[ch * 4 +: 4];
        end
    endfunction

    function group_raw;
        input [3:0] raw_mask;
        input [3:0] ch;
        begin
            group_raw = raw_mask[ch[3:2]];
        end
    endfunction

    function [31:0] raw_group_word;
        input [127:0] data;
        input [1:0] group;
        begin
            raw_group_word = data[group * 32 +: 32];
        end
    endfunction

    wire [3:0] desc_ch_count = count_at(enc_edge_count, desc_ch[3:0]);
    wire desc_ch_raw = group_raw(enc_raw_group_mask, desc_ch[3:0]);
    wire [15:0] enc_edge_count_nonzero;
    wire [31:0] selected_raw_group_word = raw_group_word(raw_rd_data_q, raw_group[1:0]);
    wire edge_seen = ((edge_frame == 5'd0) && (edge_bit == 3'd0)) ? 1'b0 :
                     ((edge_bit == 3'd0) ? (edge_byte[0] ^ edge_prev_bit) :
                      (edge_byte[edge_bit] ^ edge_byte[edge_bit - 1'b1]));
    wire [15:0] enc_edge_work_mask = enc_edge_ch_mask & enc_edge_count_nonzero;

    genvar ech;
    generate
        for (ech = 0; ech < 16; ech = ech + 1) begin : gen_edge_count_nonzero
            assign enc_edge_count_nonzero[ech] = |enc_edge_count[ech * 4 +: 4];
        end
    endgenerate

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            cap_tile <= 4'd0;
            cap_frame <= 5'd0;
            cap_slot <= 1'b0;
            cap_bank <= 1'b0;
            finalize_pending <= 1'b0;
            finalize_bank <= 1'b0;
            finalize_slot <= 1'b0;
            finalize_tile <= 4'd0;
            finalize_seq <= 16'd0;
            capture_overflow <= 1'b0;
            desc_valid <= 2'b00;
            desc_tile0 <= 4'd0;
            desc_tile1 <= 4'd0;
            desc_seq0 <= 16'd0;
            desc_seq1 <= 16'd0;
            desc_raw_group_mask0 <= 4'd0;
            desc_raw_group_mask1 <= 4'd0;
            desc_edge_ch_mask0 <= 16'd0;
            desc_edge_ch_mask1 <= 16'd0;
            desc_init_bits0 <= 16'd0;
            desc_init_bits1 <= 16'd0;
            desc_edge_count0 <= {EDGE_COUNT_BITS{1'b0}};
            desc_edge_count1 <= {EDGE_COUNT_BITS{1'b0}};
            tile_seq <= 16'd0;
        end else if (!fixed2_mode) begin
            if (desc_clear) begin
                desc_valid[desc_clear_slot] <= 1'b0;
            end

            if (finalize_pending) begin
                if (desc_valid[finalize_slot] && !(desc_clear && (desc_clear_slot == finalize_slot))) begin
                    capture_overflow <= 1'b1;
                end else begin
                    if (finalize_slot == 1'b0) begin
                        desc_tile0 <= finalize_tile;
                        desc_seq0 <= finalize_seq;
                        desc_raw_group_mask0 <= finalize_tracker_raw_group_mask;
                        desc_edge_ch_mask0 <= finalize_tracker_edge_ch_mask;
                        desc_init_bits0 <= finalize_tracker_init_bits;
                        desc_edge_count0 <= finalize_tracker_edge_count;
                    end else begin
                        desc_tile1 <= finalize_tile;
                        desc_seq1 <= finalize_seq;
                        desc_raw_group_mask1 <= finalize_tracker_raw_group_mask;
                        desc_edge_ch_mask1 <= finalize_tracker_edge_ch_mask;
                        desc_init_bits1 <= finalize_tracker_init_bits;
                        desc_edge_count1 <= finalize_tracker_edge_count;
                    end
                    desc_valid[finalize_slot] <= 1'b1;
                end
                finalize_pending <= 1'b0;
            end

            if (cap_wr_en) begin
                if (cap_tile_end) begin
                    cap_frame <= 5'd0;
                    finalize_pending <= 1'b1;
                    finalize_bank <= cap_bank;
                    finalize_slot <= cap_slot;
                    finalize_tile <= cap_tile;
                    finalize_seq <= tile_seq;
                    cap_bank <= ~cap_bank;
                    cap_slot <= ~cap_slot;
                    cap_tile <= cap_tile + 1'b1;
                    tile_seq <= tile_seq + 1'b1;
                end else begin
                    cap_frame <= cap_frame + 1'b1;
                end
            end
        end
    end

    wire enc_slot_valid = desc_valid[enc_slot];
    wire [3:0] selected_desc_tile = enc_slot ? desc_tile1 : desc_tile0;
    wire [15:0] selected_desc_seq = enc_slot ? desc_seq1 : desc_seq0;
    wire [3:0] selected_desc_raw_group_mask = enc_slot ? desc_raw_group_mask1 : desc_raw_group_mask0;
    wire [15:0] selected_desc_edge_ch_mask = enc_slot ? desc_edge_ch_mask1 : desc_edge_ch_mask0;
    wire [15:0] selected_desc_init_bits = enc_slot ? desc_init_bits1 : desc_init_bits0;
    wire [EDGE_COUNT_BITS-1:0] selected_desc_edge_count = enc_slot ? desc_edge_count1 : desc_edge_count0;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            enc_slot <= 1'b0;
            pkt_state <= PKT_IDLE;
            hdr_idx <= 4'd0;
            desc_ch <= 5'd0;
            edge_ch <= 5'd0;
            edge_frame <= 5'd0;
            edge_bit <= 3'd0;
            edge_emit_count <= 4'd0;
            edge_target_count <= 4'd0;
            edge_byte <= 8'd0;
            edge_group_word <= 32'd0;
            edge_prev_bit <= 1'b0;
            edge_seen_q <= 1'b0;
            edge_seen_frame <= 5'd0;
            edge_seen_bit <= 3'd0;
            raw_frame <= 5'd0;
            raw_group <= 3'd0;
            raw_half <= 1'b0;
            enc_tile <= 4'd0;
            enc_seq <= 16'd0;
            enc_raw_group_mask <= 4'd0;
            enc_edge_ch_mask <= 16'd0;
            enc_init_bits <= 16'd0;
            enc_edge_count <= {EDGE_COUNT_BITS{1'b0}};
            raw_rd_addr <= 9'd0;
            raw_rd_data_q <= 128'd0;
            pkt_fifo_wr_en <= 1'b0;
            pkt_fifo_wr_data <= 16'd0;
            desc_clear <= 1'b0;
            desc_clear_slot <= 1'b0;
        end else begin
            pkt_fifo_wr_en <= 1'b0;
            pkt_fifo_wr_data <= 16'd0;
            desc_clear <= 1'b0;
            desc_clear_slot <= 1'b0;

            if (!fixed2_mode) begin
                case (pkt_state)
                    PKT_IDLE: begin
                        if (enc_slot_valid) begin
                            enc_tile <= selected_desc_tile;
                            enc_seq <= selected_desc_seq;
                            enc_raw_group_mask <= selected_desc_raw_group_mask;
                            enc_edge_ch_mask <= selected_desc_edge_ch_mask;
                            enc_init_bits <= selected_desc_init_bits;
                            enc_edge_count <= selected_desc_edge_count;
                            hdr_idx <= 4'd0;
                            pkt_state <= PKT_HEADER;
                        end
                    end

                    PKT_HEADER: begin
                        case (hdr_idx)
                            4'd0: pkt_fifo_wr_data <= TOK_TILE;
                            4'd1: pkt_fifo_wr_data <= enc_seq;
                            4'd2: pkt_fifo_wr_data <= {8'h20, enc_raw_group_mask, 4'd0};
                            4'd3: pkt_fifo_wr_data <= enc_edge_ch_mask;
                            4'd4: pkt_fifo_wr_data <= enc_init_bits;
                            default: pkt_fifo_wr_data <= TOK_TILE_END;
                        endcase
                        if (pkt_fifo_ready) begin
                            pkt_fifo_wr_en <= 1'b1;
                            if (hdr_idx == 4'd5) begin
                                desc_ch <= 5'd0;
                                pkt_state <= PKT_DESC;
                            end else begin
                                hdr_idx <= hdr_idx + 1'b1;
                            end
                        end
                    end

                    PKT_DESC: begin
                        pkt_fifo_wr_data <= {
                            1'b1,
                            3'b000,
                            desc_ch[3:0],
                            desc_ch_raw,
                            enc_init_bits[desc_ch[3:0]],
                            2'b00,
                            desc_ch_count
                        };
                        if (pkt_fifo_ready) begin
                            pkt_fifo_wr_en <= 1'b1;
                            if (desc_ch == 5'd15) begin
                                edge_ch <= 5'd0;
                                pkt_state <= PKT_EDGE_CH;
                            end else begin
                                desc_ch <= desc_ch + 1'b1;
                            end
                        end
                    end

                    PKT_EDGE_CH: begin
                        if (edge_ch == 5'd16) begin
                            raw_frame <= 5'd0;
                            raw_group <= 3'd0;
                            raw_half <= 1'b0;
                            pkt_state <= PKT_RAW_REQ;
                        end else if (!enc_edge_work_mask[edge_ch[3:0]]) begin
                            edge_ch <= edge_ch + 1'b1;
                        end else begin
                            edge_frame <= 5'd0;
                            edge_bit <= 3'd0;
                            edge_emit_count <= 4'd0;
                            edge_target_count <= count_at(enc_edge_count, edge_ch[3:0]);
                            edge_prev_bit <= enc_init_bits[edge_ch[3:0]];
                            raw_rd_addr <= {enc_tile, 5'd0};
                            pkt_state <= PKT_EDGE_WAIT;
                        end
                    end

                    PKT_EDGE_REQ: begin
                        raw_rd_addr <= {enc_tile, edge_frame};
                        pkt_state <= PKT_EDGE_WAIT;
                    end

                    PKT_EDGE_WAIT: begin
                        pkt_state <= PKT_EDGE_LATCH;
                    end

                    PKT_EDGE_LATCH: begin
                        edge_group_word <= raw_group_word(raw_rd_data, edge_ch[3:2]);
                        pkt_state <= PKT_EDGE_BYTE;
                    end

                    PKT_EDGE_BYTE: begin
                        case (edge_ch[1:0])
                            2'd0: edge_byte <= edge_group_word[7:0];
                            2'd1: edge_byte <= edge_group_word[15:8];
                            2'd2: edge_byte <= edge_group_word[23:16];
                            default: edge_byte <= edge_group_word[31:24];
                        endcase
                        edge_bit <= 3'd0;
                        pkt_state <= PKT_EDGE_SCAN;
                    end

                    PKT_EDGE_SCAN: begin
                        edge_seen_q <= edge_seen;
                        edge_seen_frame <= edge_frame;
                        edge_seen_bit <= edge_bit;
                        pkt_state <= PKT_EDGE_EMIT;
                    end

                    PKT_EDGE_EMIT: begin
                        if (edge_seen_q) begin
                            pkt_fifo_wr_data <= {2'b01, 2'b00, edge_ch[3:0], edge_seen_frame, edge_seen_bit};
                            if (pkt_fifo_ready) begin
                                pkt_fifo_wr_en <= 1'b1;
                                edge_emit_count <= edge_emit_count + 1'b1;
                                if ((edge_emit_count + 1'b1) >= edge_target_count) begin
                                    edge_ch <= edge_ch + 1'b1;
                                    pkt_state <= PKT_EDGE_CH;
                                end else if (edge_seen_bit == 3'd7) begin
                                    edge_prev_bit <= edge_byte[7];
                                    if (edge_frame == (TILE_FRAMES - 1)) begin
                                        edge_ch <= edge_ch + 1'b1;
                                        pkt_state <= PKT_EDGE_CH;
                                    end else begin
                                        edge_frame <= edge_frame + 1'b1;
                                        pkt_state <= PKT_EDGE_REQ;
                                    end
                                end else begin
                                    edge_bit <= edge_bit + 1'b1;
                                    pkt_state <= PKT_EDGE_SCAN;
                                end
                            end
                        end else if (edge_seen_bit == 3'd7) begin
                            edge_prev_bit <= edge_byte[7];
                            if (edge_frame == (TILE_FRAMES - 1)) begin
                                edge_ch <= edge_ch + 1'b1;
                                pkt_state <= PKT_EDGE_CH;
                            end else begin
                                edge_frame <= edge_frame + 1'b1;
                                pkt_state <= PKT_EDGE_REQ;
                            end
                        end else begin
                            edge_bit <= edge_bit + 1'b1;
                            pkt_state <= PKT_EDGE_SCAN;
                        end
                    end

                    PKT_RAW_REQ: begin
                        if (enc_raw_group_mask == 4'd0) begin
                            pkt_state <= PKT_DONE;
                        end else begin
                            raw_rd_addr <= {enc_tile, raw_frame};
                            pkt_state <= PKT_RAW_WAIT;
                        end
                    end

                    PKT_RAW_WAIT: begin
                        pkt_state <= PKT_RAW_LATCH;
                    end

                    PKT_RAW_LATCH: begin
                        raw_rd_data_q <= raw_rd_data;
                        raw_group <= 3'd0;
                        raw_half <= 1'b0;
                        pkt_state <= PKT_RAW_EMIT;
                    end

                    PKT_RAW_EMIT: begin
                        if (raw_group == 3'd4) begin
                            if (raw_frame == (TILE_FRAMES - 1)) begin
                                pkt_state <= PKT_DONE;
                            end else begin
                                raw_frame <= raw_frame + 1'b1;
                                pkt_state <= PKT_RAW_REQ;
                            end
                        end else if (!enc_raw_group_mask[raw_group[1:0]]) begin
                            raw_group <= raw_group + 1'b1;
                            raw_half <= 1'b0;
                        end else begin
                            pkt_fifo_wr_data <= raw_half ? selected_raw_group_word[31:16] : selected_raw_group_word[15:0];
                            if (pkt_fifo_ready) begin
                                pkt_fifo_wr_en <= 1'b1;
                                if (raw_half) begin
                                    raw_half <= 1'b0;
                                    raw_group <= raw_group + 1'b1;
                                end else begin
                                    raw_half <= 1'b1;
                                end
                            end
                        end
                    end

                    PKT_DONE: begin
                        desc_clear <= 1'b1;
                        desc_clear_slot <= enc_slot;
                        enc_slot <= ~enc_slot;
                        pkt_state <= PKT_IDLE;
                    end

                    default: begin
                        pkt_state <= PKT_IDLE;
                    end
                endcase
            end
        end
    end

    wire [7:0] fixed_byte0 = byte_at(channel_major, fixed_ch0);
    wire [7:0] fixed_byte1 = byte_at(channel_major, fixed_ch1);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            fixed_state <= FIX_IDLE;
            fixed_hdr_idx <= 3'd0;
            fixed_enable_q <= 1'b0;
            fixed_fifo_wr_en <= 1'b0;
            fixed_fifo_wr_data <= 16'd0;
            fixed_overflow <= 1'b0;
        end else begin
            fixed_enable_q <= enable;
            fixed_fifo_wr_en <= 1'b0;
            fixed_fifo_wr_data <= 16'd0;

            if (!fixed2_mode) begin
                fixed_state <= FIX_IDLE;
                fixed_hdr_idx <= 3'd0;
            end else begin
                case (fixed_state)
                    FIX_IDLE: begin
                        if (enable) begin
                            fixed_hdr_idx <= 3'd0;
                            fixed_state <= FIX_HEADER;
                        end
                    end

                    FIX_HEADER: begin
                        if (!fifo_full) begin
                            fixed_fifo_wr_en <= 1'b1;
                            case (fixed_hdr_idx)
                                3'd0: fixed_fifo_wr_data <= TOK_FIXED_SYNC;
                                3'd1: fixed_fifo_wr_data <= TOK_FIXED;
                                3'd2: fixed_fifo_wr_data <= fixed_mask;
                                default: fixed_fifo_wr_data <= TILE_FRAMES_WORD;
                            endcase
                            if (fixed_hdr_idx == 3'd3) begin
                                fixed_state <= FIX_PAYLOAD;
                            end else begin
                                fixed_hdr_idx <= fixed_hdr_idx + 1'b1;
                            end
                        end
                    end

                    FIX_PAYLOAD: begin
                        if (!enable && fixed_enable_q) begin
                            fixed_state <= FIX_END;
                        end else if (enable) begin
                            if (fifo_full) begin
                                fixed_overflow <= 1'b1;
                            end else begin
                                fixed_fifo_wr_en <= 1'b1;
                                fixed_fifo_wr_data <= {fixed_byte1, fixed_byte0};
                            end
                        end
                    end

                    FIX_END: begin
                        if (!fifo_full) begin
                            fixed_fifo_wr_en <= 1'b1;
                            fixed_fifo_wr_data <= TOK_FIXED_END;
                            fixed_state <= FIX_IDLE;
                        end
                    end
                endcase
            end
        end
    end
endmodule

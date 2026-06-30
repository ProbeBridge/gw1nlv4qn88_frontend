`timescale 1ns/1ps

module la_raw_rle_mix_encoder8 #(
    parameter integer BLOCK_FRAMES = 64,
    parameter integer RLE_MARGIN_BYTES = 8,
    parameter integer FORCE_RAW_ONLY = 0
) (
    input  wire        pclk,
    input  wire        reset,
    input  wire        enable,
    input  wire        force_raw,
    input  wire [127:0] channel_major,
    input  wire        test_mode,
    output reg         out_valid,
    output reg  [7:0]  out_data,
    output reg         overflow,
    output reg  [15:0] block_seq,
    output reg         capture_active,
    output wire        encoder_busy
);
    localparam [15:0] RAW_PAYLOAD_BYTES = BLOCK_FRAMES * 16;
    localparam [7:0]  BLOCK_FRAMES_BYTE = BLOCK_FRAMES;
    localparam [15:0] RAW_CH_BYTES = BLOCK_FRAMES;

    localparam [4:0] E_IDLE           = 5'd0;
    localparam [4:0] E_SUM            = 5'd1;
    localparam [4:0] E_SUM_COST       = 5'd2;
    localparam [4:0] E_SUM_ACC        = 5'd3;
    localparam [4:0] E_SUM_COMMIT     = 5'd4;
    localparam [4:0] E_HDR            = 5'd5;
    localparam [4:0] E_RAW_SET        = 5'd6;
    localparam [4:0] E_RAW_WAIT       = 5'd7;
    localparam [4:0] E_RAW_WAIT2      = 5'd8;
    localparam [4:0] E_RAW_EMIT       = 5'd9;
    localparam [4:0] E_MIX_MASK0      = 5'd10;
    localparam [4:0] E_MIX_MASK1      = 5'd11;
    localparam [4:0] E_MIX_NEXT_CH    = 5'd12;
    localparam [4:0] E_MIX_COUNT_LOAD = 5'd13;
    localparam [4:0] E_MIX_RLE_COUNT  = 5'd14;
    localparam [4:0] E_RLE_CONST_LEN  = 5'd15;
    localparam [4:0] E_RLE_CONST_VALUE = 5'd16;
    localparam [4:0] E_RLE_UNUSED0    = 5'd17;
    localparam [4:0] E_RLE_UNUSED1    = 5'd18;
    localparam [4:0] E_RLE_UNUSED2    = 5'd19;
    localparam [4:0] E_RLE_UNUSED3    = 5'd20;
    localparam [4:0] E_RLE_UNUSED4    = 5'd21;
    localparam [4:0] E_CH_RAW_SET     = 5'd22;
    localparam [4:0] E_CH_RAW_WAIT    = 5'd23;
    localparam [4:0] E_CH_RAW_WAIT2   = 5'd24;
    localparam [4:0] E_CH_RAW_SEL32   = 5'd25;
    localparam [4:0] E_CH_RAW_SEL16   = 5'd26;
    localparam [4:0] E_CH_RAW_EMIT    = 5'd27;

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
    reg [7:0] prev_byte [0:15];
    reg [15:0] const_mask;
    reg [15:0] pending_const_mask;
    integer cap_ch;

    wire [8:0] raw_wr_addr;
    wire [8:0] raw_rd_addr;
    wire [127:0] raw_rdata;
    wire [127:0] enc_rdata;

    wire cap_write;
    wire cap_write_next;
    wire capture_last_frame;
    wire bank0_busy;
    wire bank1_busy;
    wire wr_bank_free;
    wire force_raw_effective;
    reg cap_write_r;
    reg ram_wr_en;
    reg [8:0] ram_wr_addr;
    reg [127:0] ram_wr_data;

    reg flush_valid;
    reg flush_bank;
    reg [15:0] flush_seq;

    reg [4:0] enc_state;
    reg enc_bank;
    reg enc_mode_rle;
    reg [15:0] enc_rle_mask;
    reg [15:0] enc_seq;
    reg [7:0] enc_flags;
    reg [15:0] enc_payload_len;
    reg [3:0] hdr_idx;
    reg [8:0] raw_frame_idx;
    reg [3:0] raw_byte_idx;
    reg [127:0] raw_shift;
    reg [63:0] ch_raw_half;
    reg [31:0] ch_raw_word;
    reg [15:0] ch_raw_pair;
    reg [3:0] scan_ch;
    reg [7:0] rle_record_count;
    reg [7:0] rle_const_value;
    reg [8:0] rd_addr_r;
    reg [3:0] sum_idx;
    reg [15:0] sum_records;
    reg sum_use_rle_r;
    reg [15:0] sum_next_records_r;

    assign encoder_busy = enc_state != E_IDLE;
    assign raw_wr_addr = {wr_bank, cap_frame[7:0]};
    assign raw_rd_addr = {enc_bank, rd_addr_r[7:0]};
    assign enc_rdata = raw_rdata;
    assign bank0_busy = (pending_valid && !pending_bank) || (encoder_busy && !enc_bank) ||
                        (flush_valid && !flush_bank);
    assign bank1_busy = (pending_valid && pending_bank) || (encoder_busy && enc_bank) ||
                        (flush_valid && flush_bank);
    assign wr_bank_free = wr_bank ? !bank1_busy : !bank0_busy;
    assign force_raw_effective = force_raw || (FORCE_RAW_ONLY != 0);
    assign capture_last_frame = capture_active && (cap_frame == (BLOCK_FRAMES - 1));

    wire start_capture = enable && !capture_active && !flush_valid && wr_bank_free &&
                         (!test_mode || (!pending_valid && !encoder_busy));
    assign cap_write_next = (capture_active && !capture_last_frame) || start_capture;
    assign cap_write = cap_write_r;

    la_board_raw_bank128 raw_pingpong (
        .clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rdata)
    );

    wire pending_take = (enc_state == E_IDLE) && pending_valid;

    function [7:0] header_byte;
        input [3:0] idx;
        begin
            case (idx)
                4'd0: header_byte = 8'h55;
                4'd1: header_byte = 8'haa;
                4'd2: header_byte = 8'h4c;
                4'd3: header_byte = enc_mode_rle ? 8'h02 : 8'h00;
                4'd4: header_byte = enc_seq[7:0];
                4'd5: header_byte = enc_seq[15:8];
                4'd6: header_byte = BLOCK_FRAMES_BYTE;
                4'd7: header_byte = enc_flags;
                4'd8: header_byte = enc_payload_len[7:0];
                4'd9: header_byte = enc_payload_len[15:8];
                default: header_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            wr_bank <= 1'b0;
            pending_valid <= 1'b0;
            pending_bank <= 1'b0;
            pending_seq <= 16'd0;
            cap_frame <= 9'd0;
            block_seq <= 16'd0;
            overflow <= 1'b0;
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
                prev_byte[cap_ch] <= 8'd0;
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
                overflow <= 1'b1;
            end

            if (flush_valid) begin
                pending_const_mask <= const_mask;
                if (pending_valid && !pending_take) begin
                    overflow <= 1'b1;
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
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        prev_byte[cap_ch] <= in_byte[cap_ch];
                    end
                end else begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        if (in_byte[cap_ch] != prev_byte[cap_ch]) begin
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
            enc_payload_len <= 16'd0;
            hdr_idx <= 4'd0;
            raw_frame_idx <= 9'd0;
            raw_byte_idx <= 4'd0;
            raw_shift <= 128'd0;
            ch_raw_half <= 64'd0;
            ch_raw_word <= 32'd0;
            ch_raw_pair <= 16'd0;
            scan_ch <= 4'd0;
            rle_record_count <= 8'd0;
            rle_const_value <= 8'd0;
            rd_addr_r <= 9'd0;
            sum_idx <= 4'd0;
            sum_records <= 16'd0;
            sum_use_rle_r <= 1'b0;
            sum_next_records_r <= 16'd0;
            out_valid <= 1'b0;
            out_data <= 8'd0;
        end else begin
            out_valid <= 1'b0;
            out_data <= 8'd0;

            case (enc_state)
                E_IDLE: begin
                    if (pending_valid) begin
                        enc_bank <= pending_bank;
                        enc_seq <= pending_seq;
                        enc_flags <= {5'd0, overflow, test_mode, 1'b0};
                        sum_idx <= 4'd0;
                        sum_records <= 16'd2;
                        enc_rle_mask <= 16'd0;
                        enc_state <= E_SUM;
                    end
                end

                E_SUM: begin
                    sum_use_rle_r <= pending_const_mask[sum_idx];
                    enc_state <= E_SUM_ACC;
                end

                E_SUM_COST: begin
                    enc_state <= E_SUM_ACC;
                end

                E_SUM_ACC: begin
                    if (sum_use_rle_r) begin
                        sum_next_records_r <= sum_records + 16'd3;
                    end else begin
                        sum_next_records_r <= sum_records + RAW_CH_BYTES;
                    end
                    enc_state <= E_SUM_COMMIT;
                end

                E_SUM_COMMIT: begin
                    enc_rle_mask[sum_idx] <= sum_use_rle_r;
                    if (sum_idx == 4'd15) begin
                        if (force_raw_effective) begin
                            enc_mode_rle <= 1'b0;
                            enc_payload_len <= RAW_PAYLOAD_BYTES;
                        end else if ((sum_next_records_r + RLE_MARGIN_BYTES) < RAW_PAYLOAD_BYTES) begin
                            enc_mode_rle <= 1'b1;
                            enc_payload_len <= sum_next_records_r;
                        end else begin
                            enc_mode_rle <= 1'b0;
                            enc_payload_len <= RAW_PAYLOAD_BYTES;
                        end
                        hdr_idx <= 4'd0;
                        enc_state <= E_HDR;
                    end else begin
                        sum_records <= sum_next_records_r;
                        sum_idx <= sum_idx + 4'd1;
                        enc_state <= E_SUM;
                    end
                end

                E_HDR: begin
                    out_valid <= 1'b1;
                    out_data <= header_byte(hdr_idx);
                    if (hdr_idx == 4'd9) begin
                        if (enc_mode_rle) begin
                            scan_ch <= 4'd0;
                            enc_state <= E_MIX_MASK0;
                        end else begin
                            raw_frame_idx <= 9'd0;
                            enc_state <= E_RAW_SET;
                        end
                    end else begin
                        hdr_idx <= hdr_idx + 4'd1;
                    end
                end

                E_MIX_MASK0: begin
                    out_valid <= 1'b1;
                    out_data <= enc_rle_mask[7:0];
                    enc_state <= E_MIX_MASK1;
                end

                E_MIX_MASK1: begin
                    out_valid <= 1'b1;
                    out_data <= enc_rle_mask[15:8];
                    scan_ch <= 4'd0;
                    enc_state <= E_MIX_NEXT_CH;
                end

                E_MIX_NEXT_CH: begin
                    if (enc_rle_mask[scan_ch]) begin
                        enc_state <= E_MIX_COUNT_LOAD;
                    end else begin
                        raw_frame_idx <= 9'd0;
                        enc_state <= E_CH_RAW_SET;
                    end
                end

                E_MIX_COUNT_LOAD: begin
                    rle_record_count <= 8'd1;
                    rd_addr_r <= 9'd0;
                    enc_state <= E_RLE_UNUSED0;
                end

                E_RLE_UNUSED0: begin
                    enc_state <= E_RLE_UNUSED1;
                end

                E_RLE_UNUSED1: begin
                    ch_raw_half <= scan_ch[3] ? enc_rdata[127:64] : enc_rdata[63:0];
                    enc_state <= E_RLE_UNUSED2;
                end

                E_RLE_UNUSED2: begin
                    ch_raw_word <= scan_ch[2] ? ch_raw_half[63:32] : ch_raw_half[31:0];
                    enc_state <= E_RLE_UNUSED3;
                end

                E_RLE_UNUSED3: begin
                    ch_raw_pair <= scan_ch[1] ? ch_raw_word[31:16] : ch_raw_word[15:0];
                    enc_state <= E_RLE_UNUSED4;
                end

                E_RLE_UNUSED4: begin
                    rle_const_value <= scan_ch[0] ? ch_raw_pair[15:8] : ch_raw_pair[7:0];
                    enc_state <= E_MIX_RLE_COUNT;
                end

                E_MIX_RLE_COUNT: begin
                    out_valid <= 1'b1;
                    out_data <= rle_record_count;
                    enc_state <= E_RLE_CONST_LEN;
                end

                E_RLE_CONST_LEN: begin
                    out_valid <= 1'b1;
                    out_data <= BLOCK_FRAMES_BYTE;
                    enc_state <= E_RLE_CONST_VALUE;
                end

                E_RLE_CONST_VALUE: begin
                    out_valid <= 1'b1;
                    out_data <= rle_const_value;
                    if (scan_ch == 4'd15) begin
                        enc_state <= E_IDLE;
                    end else begin
                        scan_ch <= scan_ch + 4'd1;
                        enc_state <= E_MIX_NEXT_CH;
                    end
                end

                E_RAW_SET: begin
                    rd_addr_r <= raw_frame_idx;
                    enc_state <= E_RAW_WAIT;
                end

                E_RAW_WAIT: begin
                    enc_state <= E_RAW_WAIT2;
                end

                E_RAW_WAIT2: begin
                    raw_shift <= enc_rdata;
                    raw_byte_idx <= 4'd0;
                    enc_state <= E_RAW_EMIT;
                end

                E_RAW_EMIT: begin
                    out_valid <= 1'b1;
                    out_data <= raw_shift[7:0];
                    raw_shift <= {8'd0, raw_shift[127:8]};
                    if (raw_byte_idx == 4'd15) begin
                        if (raw_frame_idx == (BLOCK_FRAMES - 1)) begin
                            enc_state <= E_IDLE;
                        end else begin
                            raw_frame_idx <= raw_frame_idx + 9'd1;
                            enc_state <= E_RAW_SET;
                        end
                    end else begin
                        raw_byte_idx <= raw_byte_idx + 4'd1;
                    end
                end

                E_CH_RAW_SET: begin
                    rd_addr_r <= raw_frame_idx;
                    enc_state <= E_CH_RAW_WAIT;
                end

                E_CH_RAW_WAIT: begin
                    enc_state <= E_CH_RAW_WAIT2;
                end

                E_CH_RAW_WAIT2: begin
                    ch_raw_half <= scan_ch[3] ? enc_rdata[127:64] : enc_rdata[63:0];
                    enc_state <= E_CH_RAW_SEL32;
                end

                E_CH_RAW_SEL32: begin
                    ch_raw_word <= scan_ch[2] ? ch_raw_half[63:32] : ch_raw_half[31:0];
                    enc_state <= E_CH_RAW_SEL16;
                end

                E_CH_RAW_SEL16: begin
                    ch_raw_pair <= scan_ch[1] ? ch_raw_word[31:16] : ch_raw_word[15:0];
                    enc_state <= E_CH_RAW_EMIT;
                end

                E_CH_RAW_EMIT: begin
                    out_valid <= 1'b1;
                    out_data <= scan_ch[0] ? ch_raw_pair[15:8] : ch_raw_pair[7:0];
                    if (raw_frame_idx == (BLOCK_FRAMES - 1)) begin
                        if (scan_ch == 4'd15) begin
                            enc_state <= E_IDLE;
                        end else begin
                            scan_ch <= scan_ch + 4'd1;
                            enc_state <= E_MIX_NEXT_CH;
                        end
                    end else begin
                        raw_frame_idx <= raw_frame_idx + 9'd1;
                        enc_state <= E_CH_RAW_SET;
                    end
                end

                default: enc_state <= E_IDLE;
            endcase
        end
    end
endmodule

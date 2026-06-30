`timescale 1ns/1ps

module la_raw_rle_mix_encoder8 #(
    parameter integer BLOCK_FRAMES = 64,
    parameter integer RLE_MARGIN_BYTES = 8
) (
    input  wire        pclk,
    input  wire        reset,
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

    localparam [4:0] E_IDLE           = 5'd0;
    localparam [4:0] E_HDR            = 5'd1;
    localparam [4:0] E_RAW_SET        = 5'd2;
    localparam [4:0] E_RAW_WAIT       = 5'd3;
    localparam [4:0] E_RAW_EMIT       = 5'd4;
    localparam [4:0] E_RLE_INIT_SET   = 5'd5;
    localparam [4:0] E_RLE_INIT_WAIT  = 5'd6;
    localparam [4:0] E_RLE_SCAN_SET   = 5'd7;
    localparam [4:0] E_RLE_SCAN_WAIT  = 5'd8;
    localparam [4:0] E_RLE_EMIT0      = 5'd9;
    localparam [4:0] E_RLE_EMIT1      = 5'd10;
    localparam [4:0] E_RLE_EMIT2      = 5'd11;
    localparam [4:0] E_RAW_WAIT2      = 5'd12;
    localparam [4:0] E_RLE_INIT_WAIT2 = 5'd13;
    localparam [4:0] E_RLE_SCAN_WAIT2 = 5'd14;
    localparam [4:0] E_SUM            = 5'd15;
    localparam [4:0] E_RLE_INIT_LATCH = 5'd16;
    localparam [4:0] E_RLE_SCAN_EVAL  = 5'd17;

    localparam [1:0] POST_SCAN          = 2'd0;
    localparam [1:0] POST_NEXT_CH       = 2'd1;
    localparam [1:0] POST_FINAL_CURRENT = 2'd2;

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
    reg [7:0] run_len [0:15];
    reg [7:0] record_count_ch [0:15];
    reg [7:0] pending_count_ch [0:15];
    integer cap_ch;
    wire change_flag [0:15];
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : gen_change_flag
            assign change_flag[gi] = (in_byte[gi] != prev_byte[gi]) || (run_len[gi] == 8'hff);
        end
    endgenerate

    wire [8:0] raw_rd_addr;
    wire [127:0] raw0_rdata;
    wire [127:0] raw1_rdata;
    wire [127:0] enc_rdata;

    wire cap_write;
    wire bank0_busy;
    wire bank1_busy;
    wire wr_bank_free;

    reg [4:0] enc_state;
    reg enc_bank;
    reg enc_mode_rle;
    reg [15:0] enc_seq;
    reg [7:0] enc_flags;
    reg [15:0] enc_payload_len;
    reg [3:0] hdr_idx;
    reg [8:0] raw_frame_idx;
    reg [3:0] raw_byte_idx;
    reg [127:0] read_frame;
    reg [3:0] scan_ch;
    reg [8:0] scan_frame_idx;
    reg [7:0] scan_byte;
    reg [7:0] run_value;
    reg [7:0] rle_run_len;
    reg [3:0] emit_ch;
    reg [7:0] emit_len;
    reg [7:0] emit_value;
    reg [1:0] post_emit;
    reg [8:0] rd_addr_r;
    reg [3:0] sum_idx;
    reg [15:0] sum_records;

    assign encoder_busy = enc_state != E_IDLE;
    assign raw_rd_addr = rd_addr_r;
    assign enc_rdata = enc_bank ? raw1_rdata : raw0_rdata;
    assign bank0_busy = (pending_valid && !pending_bank) || (encoder_busy && !enc_bank);
    assign bank1_busy = (pending_valid && pending_bank) || (encoder_busy && enc_bank);
    assign wr_bank_free = wr_bank ? !bank1_busy : !bank0_busy;

    wire start_capture = !capture_active && wr_bank_free &&
                         (!test_mode || (!pending_valid && !encoder_busy));
    assign cap_write = capture_active || start_capture;

    la_board_raw_bank128 raw0 (
        .clk(pclk),
        .reset(reset),
        .wr_en(cap_write && !wr_bank),
        .wr_addr(cap_frame),
        .wr_data(channel_major),
        .rd_addr(raw_rd_addr),
        .rd_data(raw0_rdata)
    );

    la_board_raw_bank128 raw1 (
        .clk(pclk),
        .reset(reset),
        .wr_en(cap_write && wr_bank),
        .wr_addr(cap_frame),
        .wr_data(channel_major),
        .rd_addr(raw_rd_addr),
        .rd_data(raw1_rdata)
    );

    wire pending_take = (enc_state == E_IDLE) && pending_valid;

    function [7:0] frame_byte;
        input [127:0] frame;
        input [3:0] idx;
        begin
            frame_byte = frame[idx * 8 +: 8];
        end
    endfunction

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
            for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                prev_byte[cap_ch] <= 8'd0;
                run_len[cap_ch] <= 8'd0;
                record_count_ch[cap_ch] <= 8'd0;
                pending_count_ch[cap_ch] <= 8'd0;
            end
        end else begin
            if (pending_take) begin
                pending_valid <= 1'b0;
            end

            if (!cap_write && !wr_bank_free && !test_mode) begin
                overflow <= 1'b1;
            end

            if (cap_write) begin
                capture_active <= 1'b1;

                if (cap_frame == 9'd0) begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        prev_byte[cap_ch] <= in_byte[cap_ch];
                        run_len[cap_ch] <= 8'd1;
                        record_count_ch[cap_ch] <= 8'd1;
                    end
                end else begin
                    for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                        if (!change_flag[cap_ch]) begin
                            run_len[cap_ch] <= run_len[cap_ch] + 8'd1;
                        end else begin
                            prev_byte[cap_ch] <= in_byte[cap_ch];
                            run_len[cap_ch] <= 8'd1;
                            record_count_ch[cap_ch] <= record_count_ch[cap_ch] + 8'd1;
                        end
                    end
                end

                if (cap_frame == (BLOCK_FRAMES - 1)) begin
                    capture_active <= 1'b0;
                    cap_frame <= 9'd0;
                    wr_bank <= ~wr_bank;
                    block_seq <= block_seq + 16'd1;
                    if (pending_valid && !pending_take) begin
                        overflow <= 1'b1;
                    end else begin
                        pending_valid <= 1'b1;
                        pending_bank <= wr_bank;
                        pending_seq <= block_seq;
                        for (cap_ch = 0; cap_ch < 16; cap_ch = cap_ch + 1) begin
                            if (cap_frame == 9'd0) begin
                                pending_count_ch[cap_ch] <= 8'd1;
                            end else begin
                                pending_count_ch[cap_ch] <= record_count_ch[cap_ch] + {7'd0, change_flag[cap_ch]};
                            end
                        end
                    end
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
            enc_seq <= 16'd0;
            enc_flags <= 8'd0;
            enc_payload_len <= 16'd0;
            hdr_idx <= 4'd0;
            raw_frame_idx <= 9'd0;
            raw_byte_idx <= 4'd0;
            read_frame <= 128'd0;
            scan_ch <= 4'd0;
            scan_frame_idx <= 9'd0;
            scan_byte <= 8'd0;
            run_value <= 8'd0;
            rle_run_len <= 8'd0;
            emit_ch <= 4'd0;
            emit_len <= 8'd0;
            emit_value <= 8'd0;
            post_emit <= POST_SCAN;
            rd_addr_r <= 9'd0;
            sum_idx <= 4'd0;
            sum_records <= 16'd0;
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
                        sum_records <= 16'd0;
                        enc_state <= E_SUM;
                    end
                end

                E_SUM: begin
                    if (sum_idx == 4'd15) begin
                        if (((sum_records + {8'd0, pending_count_ch[15]}) * 16'd3 + RLE_MARGIN_BYTES) < RAW_PAYLOAD_BYTES) begin
                            enc_mode_rle <= 1'b1;
                            enc_payload_len <= (sum_records + {8'd0, pending_count_ch[15]}) * 16'd3;
                        end else begin
                            enc_mode_rle <= 1'b0;
                            enc_payload_len <= RAW_PAYLOAD_BYTES;
                        end
                        hdr_idx <= 4'd0;
                        enc_state <= E_HDR;
                    end else begin
                        sum_records <= sum_records + {8'd0, pending_count_ch[sum_idx]};
                        sum_idx <= sum_idx + 4'd1;
                    end
                end

                E_HDR: begin
                    out_valid <= 1'b1;
                    out_data <= header_byte(hdr_idx);
                    if (hdr_idx == 4'd9) begin
                        if (enc_mode_rle) begin
                            scan_ch <= 4'd0;
                            enc_state <= E_RLE_INIT_SET;
                        end else begin
                            raw_frame_idx <= 9'd0;
                            enc_state <= E_RAW_SET;
                        end
                    end else begin
                        hdr_idx <= hdr_idx + 4'd1;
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
                    read_frame <= enc_rdata;
                    raw_byte_idx <= 4'd0;
                    enc_state <= E_RAW_EMIT;
                end

                E_RAW_EMIT: begin
                    out_valid <= 1'b1;
                    out_data <= frame_byte(read_frame, raw_byte_idx);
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

                E_RLE_INIT_SET: begin
                    rd_addr_r <= 9'd0;
                    enc_state <= E_RLE_INIT_WAIT;
                end

                E_RLE_INIT_WAIT: begin
                    enc_state <= E_RLE_INIT_WAIT2;
                end

                E_RLE_INIT_WAIT2: begin
                    scan_byte <= frame_byte(enc_rdata, scan_ch);
                    enc_state <= E_RLE_INIT_LATCH;
                end

                E_RLE_INIT_LATCH: begin
                    run_value <= scan_byte;
                    rle_run_len <= 8'd1;
                    scan_frame_idx <= 9'd1;
                    if (BLOCK_FRAMES == 1) begin
                        emit_ch <= scan_ch;
                        emit_len <= 8'd1;
                        emit_value <= scan_byte;
                        post_emit <= POST_NEXT_CH;
                        enc_state <= E_RLE_EMIT0;
                    end else begin
                        enc_state <= E_RLE_SCAN_SET;
                    end
                end

                E_RLE_SCAN_SET: begin
                    rd_addr_r <= scan_frame_idx;
                    enc_state <= E_RLE_SCAN_WAIT;
                end

                E_RLE_SCAN_WAIT: begin
                    enc_state <= E_RLE_SCAN_WAIT2;
                end

                E_RLE_SCAN_WAIT2: begin
                    scan_byte <= frame_byte(enc_rdata, scan_ch);
                    enc_state <= E_RLE_SCAN_EVAL;
                end

                E_RLE_SCAN_EVAL: begin
                    if (scan_byte == run_value && rle_run_len != 8'hff) begin
                        if (scan_frame_idx == (BLOCK_FRAMES - 1)) begin
                            emit_ch <= scan_ch;
                            emit_len <= rle_run_len + 8'd1;
                            emit_value <= run_value;
                            post_emit <= POST_NEXT_CH;
                            enc_state <= E_RLE_EMIT0;
                        end else begin
                            rle_run_len <= rle_run_len + 8'd1;
                            scan_frame_idx <= scan_frame_idx + 9'd1;
                            enc_state <= E_RLE_SCAN_SET;
                        end
                    end else begin
                        emit_ch <= scan_ch;
                        emit_len <= rle_run_len;
                        emit_value <= run_value;
                        run_value <= scan_byte;
                        rle_run_len <= 8'd1;
                        if (scan_frame_idx == (BLOCK_FRAMES - 1)) begin
                            post_emit <= POST_FINAL_CURRENT;
                        end else begin
                            scan_frame_idx <= scan_frame_idx + 9'd1;
                            post_emit <= POST_SCAN;
                        end
                        enc_state <= E_RLE_EMIT0;
                    end
                end

                E_RLE_EMIT0: begin
                    out_valid <= 1'b1;
                    out_data <= {4'd0, emit_ch};
                    enc_state <= E_RLE_EMIT1;
                end

                E_RLE_EMIT1: begin
                    out_valid <= 1'b1;
                    out_data <= emit_len;
                    enc_state <= E_RLE_EMIT2;
                end

                E_RLE_EMIT2: begin
                    out_valid <= 1'b1;
                    out_data <= emit_value;
                    case (post_emit)
                        POST_SCAN: begin
                            enc_state <= E_RLE_SCAN_SET;
                        end
                        POST_NEXT_CH: begin
                            if (scan_ch == 4'd15) begin
                                enc_state <= E_IDLE;
                            end else begin
                                scan_ch <= scan_ch + 4'd1;
                                enc_state <= E_RLE_INIT_SET;
                            end
                        end
                        POST_FINAL_CURRENT: begin
                            emit_ch <= scan_ch;
                            emit_len <= 8'd1;
                            emit_value <= run_value;
                            post_emit <= POST_NEXT_CH;
                            enc_state <= E_RLE_EMIT0;
                        end
                        default: enc_state <= E_IDLE;
                    endcase
                end

                default: enc_state <= E_IDLE;
            endcase
        end
    end
endmodule

`timescale 1ns/1ps

module tb_hb_r800_r640_direct_pipeline;
    reg enc_clk = 1'b0;
    reg r800_pclk = 1'b0;
    reg r640_pclk = 1'b0;
    reg reset = 1'b1;
    reg capture_en = 1'b0;

    always #5 enc_clk = ~enc_clk;
    always #5 r800_pclk = ~r800_pclk;
    always #6.25 r640_pclk = ~r640_pclk;

    function [7:0] pattern_byte;
        input [3:0] ch;
        input [7:0] idx;
        begin
            case (ch)
                4'd0: pattern_byte = 8'h11;
                4'd1: pattern_byte = (idx < 8'd32) ? 8'h21 :
                                      (idx < 8'd64) ? 8'h22 :
                                      (idx < 8'd96) ? 8'h23 : 8'h24;
                4'd2: pattern_byte = idx[0] ? 8'h55 : 8'haa;
                4'd3: pattern_byte = 8'h30 + idx[6:4];
                4'd4: pattern_byte = (idx < 8'd64) ? 8'h41 : 8'h42;
                4'd5: pattern_byte = idx[0] ? 8'h5a : 8'ha5;
                4'd6: pattern_byte = 8'h66;
                4'd7: pattern_byte = 8'h70 + idx[6:2];
                4'd8: pattern_byte = 8'h88;
                4'd9: pattern_byte = idx[0] ? 8'h99 : 8'h19;
                4'd10: pattern_byte = 8'ha0 + idx[6:5];
                4'd11: pattern_byte = 8'hb0 + idx[6:3];
                4'd12: pattern_byte = 8'hcc;
                4'd13: pattern_byte = idx[0] ? 8'hd1 : 8'hd2;
                4'd14: pattern_byte = 8'he0 + idx[6:1];
                default: pattern_byte = 8'hff;
            endcase
        end
    endfunction

    reg [7:0] g0_idx;
    reg [7:0] g1_idx;
    reg [7:0] g2_idx;
    reg [7:0] g3_idx;
    reg       g0_valid;
    reg       g1_valid;
    reg       g2_valid;
    reg       g3_valid;
    reg [7:0] g0_ch0;
    reg [7:0] g0_ch1;
    reg [7:0] g0_ch2;
    reg [7:0] g0_ch3;
    reg [7:0] g1_ch0;
    reg [7:0] g1_ch1;
    reg [7:0] g1_ch2;
    reg [7:0] g1_ch3;
    reg [7:0] g2_ch0;
    reg [7:0] g2_ch1;
    reg [7:0] g2_ch2;
    reg [7:0] g2_ch3;
    reg [7:0] g3_ch0;
    reg [7:0] g3_ch1;
    reg [7:0] g3_ch2;
    reg [7:0] g3_ch3;

    always @(posedge r800_pclk or posedge reset) begin
        if (reset) begin
            g0_idx <= 8'd0;
            g0_valid <= 1'b0;
            g0_ch0 <= 8'd0;
            g0_ch1 <= 8'd0;
            g0_ch2 <= 8'd0;
            g0_ch3 <= 8'd0;
        end else if (capture_en && g0_idx < 8'd128) begin
            g0_valid <= 1'b1;
            g0_ch0 <= pattern_byte(4'd0, g0_idx);
            g0_ch1 <= pattern_byte(4'd1, g0_idx);
            g0_ch2 <= pattern_byte(4'd2, g0_idx);
            g0_ch3 <= pattern_byte(4'd3, g0_idx);
            g0_idx <= g0_idx + 1'b1;
        end else begin
            g0_valid <= 1'b0;
        end
    end

    always @(posedge r640_pclk or posedge reset) begin
        if (reset) begin
            g1_idx <= 8'd0;
            g2_idx <= 8'd0;
            g3_idx <= 8'd0;
            g1_valid <= 1'b0;
            g2_valid <= 1'b0;
            g3_valid <= 1'b0;
            g1_ch0 <= 8'd0;
            g1_ch1 <= 8'd0;
            g1_ch2 <= 8'd0;
            g1_ch3 <= 8'd0;
            g2_ch0 <= 8'd0;
            g2_ch1 <= 8'd0;
            g2_ch2 <= 8'd0;
            g2_ch3 <= 8'd0;
            g3_ch0 <= 8'd0;
            g3_ch1 <= 8'd0;
            g3_ch2 <= 8'd0;
            g3_ch3 <= 8'd0;
        end else begin
            if (capture_en && g1_idx < 8'd128) begin
                g1_valid <= 1'b1;
                g1_ch0 <= pattern_byte(4'd4, g1_idx);
                g1_ch1 <= pattern_byte(4'd5, g1_idx);
                g1_ch2 <= pattern_byte(4'd6, g1_idx);
                g1_ch3 <= pattern_byte(4'd7, g1_idx);
                g1_idx <= g1_idx + 1'b1;
            end else begin
                g1_valid <= 1'b0;
            end

            if (capture_en && g2_idx < 8'd128) begin
                g2_valid <= 1'b1;
                g2_ch0 <= pattern_byte(4'd8, g2_idx);
                g2_ch1 <= pattern_byte(4'd9, g2_idx);
                g2_ch2 <= pattern_byte(4'd10, g2_idx);
                g2_ch3 <= pattern_byte(4'd11, g2_idx);
                g2_idx <= g2_idx + 1'b1;
            end else begin
                g2_valid <= 1'b0;
            end

            if (capture_en && g3_idx < 8'd128) begin
                g3_valid <= 1'b1;
                g3_ch0 <= pattern_byte(4'd12, g3_idx);
                g3_ch1 <= pattern_byte(4'd13, g3_idx);
                g3_ch2 <= pattern_byte(4'd14, g3_idx);
                g3_ch3 <= pattern_byte(4'd15, g3_idx);
                g3_idx <= g3_idx + 1'b1;
            end else begin
                g3_valid <= 1'b0;
            end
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
    wire desc0_full;
    wire desc1_full;
    wire desc2_full;
    wire desc3_full;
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
    wire [15:0] g0_blocks;
    wire [15:0] g1_blocks;
    wire [15:0] g2_blocks;
    wire [15:0] g3_blocks;

    hb_r800_r640_ch4_raw_stats_ring #(.GROUP_ID(0)) group0 (
        .wr_clk(r800_pclk),
        .enc_clk(enc_clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(g0_valid),
        .in_ch0(g0_ch0),
        .in_ch1(g0_ch1),
        .in_ch2(g0_ch2),
        .in_ch3(g0_ch3),
        .rel_wr_en(rel0_wr_en),
        .rel_ch(rel0_ch),
        .rel_slot(rel0_slot),
        .rel_full(),
        .desc_rd_en(enc0_desc0_rd_en),
        .desc_rd_data(desc0_data),
        .desc_rd_valid(desc0_valid),
        .desc_empty(desc0_empty),
        .desc_full(desc0_full),
        .raw_rd_addr(raw0_rd_addr),
        .raw_rd_data(raw0_rd_data),
        .overflow(g0_overflow),
        .blocks_committed(g0_blocks)
    );

    hb_r800_r640_ch4_raw_stats_ring #(.GROUP_ID(1)) group1 (
        .wr_clk(r640_pclk),
        .enc_clk(enc_clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(g1_valid),
        .in_ch0(g1_ch0),
        .in_ch1(g1_ch1),
        .in_ch2(g1_ch2),
        .in_ch3(g1_ch3),
        .rel_wr_en(rel1_wr_en),
        .rel_ch(rel1_ch),
        .rel_slot(rel1_slot),
        .rel_full(),
        .desc_rd_en(enc0_desc1_rd_en),
        .desc_rd_data(desc1_data),
        .desc_rd_valid(desc1_valid),
        .desc_empty(desc1_empty),
        .desc_full(desc1_full),
        .raw_rd_addr(raw1_rd_addr),
        .raw_rd_data(raw1_rd_data),
        .overflow(g1_overflow),
        .blocks_committed(g1_blocks)
    );

    hb_r800_r640_ch4_raw_stats_ring #(.GROUP_ID(2)) group2 (
        .wr_clk(r640_pclk),
        .enc_clk(enc_clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(g2_valid),
        .in_ch0(g2_ch0),
        .in_ch1(g2_ch1),
        .in_ch2(g2_ch2),
        .in_ch3(g2_ch3),
        .rel_wr_en(rel2_wr_en),
        .rel_ch(rel2_ch),
        .rel_slot(rel2_slot),
        .rel_full(),
        .desc_rd_en(enc1_desc0_rd_en),
        .desc_rd_data(desc2_data),
        .desc_rd_valid(desc2_valid),
        .desc_empty(desc2_empty),
        .desc_full(desc2_full),
        .raw_rd_addr(raw2_rd_addr),
        .raw_rd_data(raw2_rd_data),
        .overflow(g2_overflow),
        .blocks_committed(g2_blocks)
    );

    hb_r800_r640_ch4_raw_stats_ring #(.GROUP_ID(3)) group3 (
        .wr_clk(r640_pclk),
        .enc_clk(enc_clk),
        .reset(reset),
        .clear(1'b0),
        .capture_en(capture_en),
        .in_valid(g3_valid),
        .in_ch0(g3_ch0),
        .in_ch1(g3_ch1),
        .in_ch2(g3_ch2),
        .in_ch3(g3_ch3),
        .rel_wr_en(rel3_wr_en),
        .rel_ch(rel3_ch),
        .rel_slot(rel3_slot),
        .rel_full(),
        .desc_rd_en(enc1_desc1_rd_en),
        .desc_rd_data(desc3_data),
        .desc_rd_valid(desc3_valid),
        .desc_empty(desc3_empty),
        .desc_full(desc3_full),
        .raw_rd_addr(raw3_rd_addr),
        .raw_rd_data(raw3_rd_data),
        .overflow(g3_overflow),
        .blocks_committed(g3_blocks)
    );

    wire fifo0_wr_en;
    wire [3:0] fifo0_wr_tag;
    wire [31:0] fifo0_wr_data;
    wire fifo0_commit_en;
    wire [8:0] fifo0_commit_u32;
    wire fifo0_full;
    wire fifo0_almost_full;
    wire fifo0_empty;
    wire [10:0] fifo0_used;
    wire [15:0] fifo0_frames_committed;
    wire fifo0_write_blocked;
    wire fifo0_rd_en;
    wire fifo0_rd_valid;
    wire [3:0] fifo0_rd_tag;
    wire [31:0] fifo0_rd_data;

    wire fifo1_wr_en;
    wire [3:0] fifo1_wr_tag;
    wire [31:0] fifo1_wr_data;
    wire fifo1_commit_en;
    wire [8:0] fifo1_commit_u32;
    wire fifo1_full;
    wire fifo1_almost_full;
    wire fifo1_empty;
    wire [10:0] fifo1_used;
    wire [15:0] fifo1_frames_committed;
    wire fifo1_write_blocked;
    wire fifo1_rd_en;
    wire fifo1_rd_valid;
    wire [3:0] fifo1_rd_tag;
    wire [31:0] fifo1_rd_data;

    wire enc0_stop_req;
    wire [15:0] enc0_frames;
    wire [15:0] enc0_raw_frames;
    wire [15:0] enc0_rle_frames;
    wire [15:0] enc0_skipped;
    wire [15:0] enc0_errors;

    hb_r800_r640_direct_encoder8 #(.ENCODER_ID(0)) encoder0 (
        .clk(enc_clk),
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
        .raw_frames(enc0_raw_frames),
        .rle_frames(enc0_rle_frames),
        .skipped_disabled(enc0_skipped),
        .error_frames(enc0_errors)
    );

    wire enc1_stop_req;
    wire [15:0] enc1_frames;
    wire [15:0] enc1_raw_frames;
    wire [15:0] enc1_rle_frames;
    wire [15:0] enc1_skipped;
    wire [15:0] enc1_errors;

    hb_r800_r640_direct_encoder8 #(.ENCODER_ID(1)) encoder1 (
        .clk(enc_clk),
        .reset(reset),
        .enable(1'b1),
        .channel_enable_mask(8'b11011011),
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
        .raw_frames(enc1_raw_frames),
        .rle_frames(enc1_rle_frames),
        .skipped_disabled(enc1_skipped),
        .error_frames(enc1_errors)
    );

    hb_frame_fifo_readable #(
        .DEPTH_BITS(10),
        .ALMOST_FULL_RESERVE_U32(34)
    ) frame_fifo0 (
        .clk(enc_clk),
        .reset(reset),
        .wr_en(fifo0_wr_en),
        .wr_tag(fifo0_wr_tag),
        .wr_data(fifo0_wr_data),
        .commit_en(fifo0_commit_en),
        .commit_u32(fifo0_commit_u32),
        .full(fifo0_full),
        .almost_full(fifo0_almost_full),
        .empty(fifo0_empty),
        .used_u32(fifo0_used),
        .frames_committed(fifo0_frames_committed),
        .write_blocked(fifo0_write_blocked),
        .rd_en(fifo0_rd_en),
        .rd_valid(fifo0_rd_valid),
        .rd_tag(fifo0_rd_tag),
        .rd_data(fifo0_rd_data)
    );

    hb_frame_fifo_readable #(
        .DEPTH_BITS(10),
        .ALMOST_FULL_RESERVE_U32(34)
    ) frame_fifo1 (
        .clk(enc_clk),
        .reset(reset),
        .wr_en(fifo1_wr_en),
        .wr_tag(fifo1_wr_tag),
        .wr_data(fifo1_wr_data),
        .commit_en(fifo1_commit_en),
        .commit_u32(fifo1_commit_u32),
        .full(fifo1_full),
        .almost_full(fifo1_almost_full),
        .empty(fifo1_empty),
        .used_u32(fifo1_used),
        .frames_committed(fifo1_frames_committed),
        .write_blocked(fifo1_write_blocked),
        .rd_en(fifo1_rd_en),
        .rd_valid(fifo1_rd_valid),
        .rd_tag(fifo1_rd_tag),
        .rd_data(fifo1_rd_data)
    );

    wire packet_start;
    wire packet_done;
    wire [15:0] packet_payload_bytes;
    wire [3:0] packet_channel;
    wire [3:0] packet_frame_type;
    wire packet_mode_rle;
    wire [15:0] packets_sent;
    wire [15:0] arb_rle_packets;
    wire [15:0] arb_raw_packets;
    wire [15:0] arb_error_packets;

    hb_csi_frame_fifo_arb_probe csi_arb (
        .clk(enc_clk),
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
        .packet_start(packet_start),
        .packet_done(packet_done),
        .packet_payload_bytes(packet_payload_bytes),
        .packet_channel(packet_channel),
        .packet_frame_type(packet_frame_type),
        .packet_mode_rle(packet_mode_rle),
        .packets_sent(packets_sent),
        .rle_packets(arb_rle_packets),
        .raw_packets(arb_raw_packets),
        .error_packets(arb_error_packets)
    );

    integer errors;
    reg saw_ch0_odd_bytes;
    reg saw_ch1_multi_run_tokens;
    reg saw_ch2_raw_bytes;
    reg saw_fifo1_packet;

    task check;
        input condition;
        input [255:0] msg;
        begin
            if (!condition) begin
                $display("FAIL %0s", msg);
                errors = errors + 1;
            end
        end
    endtask

    reg [1:0] mon0_state;
    reg [1:0] mon1_state;
    reg [3:0] mon0_ch;
    reg [3:0] mon1_ch;
    reg       mon0_mode;
    reg       mon1_mode;
    reg [8:0] mon0_payload_u32;
    reg [8:0] mon1_payload_u32;
    reg [8:0] mon0_payload_seen;
    reg [8:0] mon1_payload_seen;

    task monitor_frame_fifo;
        input        valid;
        input [3:0]  tag;
        input [31:0] data;
        inout [1:0]  mon_state;
        inout [3:0]  mon_ch;
        inout        mon_mode;
        inout [8:0]  mon_payload_u32;
        inout [8:0]  mon_payload_seen;
        begin
            if (valid) begin
                case (mon_state)
                    2'd0: begin
                        check(tag == 4'd0, "frame header0 tag");
                        check(data[31:24] == 8'ha5, "frame magic");
                        mon_ch = data[19:16];
                        mon_mode = data[15];
                        mon_payload_u32 = data[8:0];
                        mon_payload_seen = 9'd0;
                        mon_state = 2'd1;
                    end
                    2'd1: begin
                        check(tag == 4'd0, "frame header1 tag");
                        if (mon_ch == 4'd0) begin
                            check(data[23:16] == 8'd1, "ch0 run_count");
                            check(data[15:0] == 16'd2, "ch0 valid RLE bytes");
                        end
                        if (mon_ch == 4'd1) begin
                            check(data[23:16] == 8'd4, "ch1 run_count");
                            check(data[15:0] == 16'd8, "ch1 valid RLE bytes");
                        end
                        if (mon_ch == 4'd2) begin
                            check(!mon_mode, "ch2 raw mode");
                            check(data[15:0] == 16'd128, "ch2 raw bytes");
                        end
                        if (mon_payload_u32 == 9'd0) begin
                            mon_state = 2'd0;
                        end else begin
                            mon_state = 2'd2;
                        end
                    end
                    default: begin
                        if (mon_mode) begin
                            if (tag != 4'd2) begin
                                if (errors < 10) begin
                                    $display("DBG bad rle tag ch=%0d seen=%0d/%0d tag=%0d data=%08x",
                                             mon_ch, mon_payload_seen,
                                             mon_payload_u32, tag, data);
                                end
                                check(1'b0, "rle payload tag");
                            end
                        end else begin
                            if (tag != 4'd1) begin
                                if (errors < 10) begin
                                    $display("DBG bad raw tag ch=%0d seen=%0d/%0d tag=%0d data=%08x",
                                             mon_ch, mon_payload_seen,
                                             mon_payload_u32, tag, data);
                                end
                                check(1'b0, "raw payload tag");
                            end
                        end
                        if (mon_ch == 4'd0 && mon_payload_seen == 9'd0) begin
                            check(data == 32'h0000117f, "ch0 odd token packing");
                            saw_ch0_odd_bytes = 1'b1;
                        end
                        if (mon_ch == 4'd1 && mon_payload_seen == 9'd0) begin
                            check(data == 32'h221f211f, "ch1 first packed token pair");
                        end
                        if (mon_ch == 4'd1 && mon_payload_seen == 9'd1) begin
                            check(data == 32'h241f231f, "ch1 second packed token pair");
                            saw_ch1_multi_run_tokens = 1'b1;
                        end
                        if (mon_payload_seen == mon_payload_u32 - 1'b1) begin
                            mon_state = 2'd0;
                        end
                        mon_payload_seen = mon_payload_seen + 1'b1;
                    end
                endcase
            end
        end
    endtask

    always @(posedge enc_clk) begin
        if (!reset) begin
            monitor_frame_fifo(fifo0_rd_valid, fifo0_rd_tag, fifo0_rd_data,
                               mon0_state, mon0_ch, mon0_mode,
                               mon0_payload_u32, mon0_payload_seen);
            monitor_frame_fifo(fifo1_rd_valid, fifo1_rd_tag, fifo1_rd_data,
                               mon1_state, mon1_ch, mon1_mode,
                               mon1_payload_u32, mon1_payload_seen);
            if (packet_start && packet_channel == 4'd0 && packet_payload_bytes == 16'd10) begin
                saw_ch0_odd_bytes <= 1'b1;
            end
            if (packet_start && packet_channel == 4'd2 && packet_payload_bytes == 16'd136) begin
                saw_ch2_raw_bytes <= 1'b1;
            end
            if (packet_start && packet_channel >= 4'd8) begin
                saw_fifo1_packet <= 1'b1;
            end
        end
    end

    reg ov_enable;
    reg ov_desc_empty;
    reg ov_desc_valid;
    reg [63:0] ov_desc_data;
    wire ov_desc_rd_en;
    reg ov_af;
    reg ov_empty;
    wire ov_wr_en;
    wire [3:0] ov_wr_tag;
    wire [31:0] ov_wr_data;
    wire ov_commit_en;
    wire [8:0] ov_commit_u32;
    wire ov_stop_req;
    wire [15:0] ov_frames;
    wire [15:0] ov_errors;
    integer ov_error_writes;

    hb_r800_r640_direct_encoder8 #(.ENCODER_ID(9)) overflow_encoder (
        .clk(enc_clk),
        .reset(reset),
        .enable(ov_enable),
        .channel_enable_mask(8'hff),
        .desc0_rd_en(ov_desc_rd_en),
        .desc0_rd_data(ov_desc_data),
        .desc0_rd_valid(ov_desc_valid),
        .desc0_empty(ov_desc_empty),
        .desc1_rd_en(),
        .desc1_rd_data(64'd0),
        .desc1_rd_valid(1'b0),
        .desc1_empty(1'b1),
        .raw0_rd_addr(),
        .raw0_rd_data(36'd0),
        .raw1_rd_addr(),
        .raw1_rd_data(36'd0),
        .rel0_wr_en(),
        .rel0_ch(),
        .rel0_slot(),
        .rel1_wr_en(),
        .rel1_ch(),
        .rel1_slot(),
        .fifo_almost_full(ov_af),
        .fifo_empty(ov_empty),
        .fifo_wr_en(ov_wr_en),
        .fifo_wr_tag(ov_wr_tag),
        .fifo_wr_data(ov_wr_data),
        .frame_commit_en(ov_commit_en),
        .frame_commit_u32(ov_commit_u32),
        .capture_stop_req(ov_stop_req),
        .frames_encoded(ov_frames),
        .raw_frames(),
        .rle_frames(),
        .skipped_disabled(),
        .error_frames(ov_errors)
    );

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            ov_desc_valid <= 1'b0;
            ov_desc_empty <= 1'b1;
            ov_desc_data <= 64'd0;
            ov_error_writes <= 0;
        end else begin
            ov_desc_valid <= 1'b0;
            if (ov_enable && ov_desc_rd_en && !ov_desc_empty) begin
                ov_desc_valid <= 1'b1;
                ov_desc_empty <= 1'b1;
                ov_desc_data <= {4'd0, 8'h55, 2'd0, 1'b0, 8'd128,
                                 9'd32, 16'd128, 16'd0};
            end
            if (ov_wr_en) begin
                ov_error_writes <= ov_error_writes + 1;
            end
        end
    end

    initial begin
        errors = 0;
        saw_ch0_odd_bytes = 1'b0;
        saw_ch1_multi_run_tokens = 1'b0;
        saw_ch2_raw_bytes = 1'b0;
        saw_fifo1_packet = 1'b0;
        mon0_state = 2'd0;
        mon1_state = 2'd0;
        mon0_ch = 4'd0;
        mon1_ch = 4'd0;
        mon0_mode = 1'b0;
        mon1_mode = 1'b0;
        mon0_payload_u32 = 9'd0;
        mon1_payload_u32 = 9'd0;
        mon0_payload_seen = 9'd0;
        mon1_payload_seen = 9'd0;
        ov_enable = 1'b0;
        ov_af = 1'b1;
        ov_empty = 1'b0;

        repeat (12) @(posedge enc_clk);
        reset = 1'b0;
        repeat (4) @(posedge enc_clk);
        capture_en = 1'b1;

        wait (packets_sent == 16'd14);
        repeat (30) @(posedge enc_clk);

        check(g0_blocks == 16'd1, "group0 committed one block");
        check(g1_blocks == 16'd1, "group1 committed one block");
        check(g2_blocks == 16'd1, "group2 committed one block");
        check(g3_blocks == 16'd1, "group3 committed one block");
        check(!g0_overflow && !g1_overflow && !g2_overflow && !g3_overflow,
              "no collector overflow");
        check(enc0_frames == 16'd8, "encoder0 frame count");
        check(enc1_frames == 16'd6, "encoder1 enabled frame count");
        check(enc1_skipped == 16'd2, "encoder1 skipped disabled channels");
        check(enc0_raw_frames + enc1_raw_frames == 16'd4, "total raw frames");
        check(enc0_rle_frames + enc1_rle_frames == 16'd10, "total rle frames");
        check(fifo0_frames_committed == 16'd8, "fifo0 committed frames");
        check(fifo1_frames_committed == 16'd6, "fifo1 committed frames");
        check(packets_sent == 16'd14, "CSI arbiter sent all frames");
        check(arb_raw_packets == 16'd4, "CSI raw packet count");
        check(arb_rle_packets == 16'd10, "CSI rle packet count");
        check(arb_error_packets == 16'd0, "CSI no error packet in normal path");
        check(saw_ch0_odd_bytes, "odd RLE token valid byte count");
        check(saw_ch1_multi_run_tokens, "multi-run RLE token packing");
        check(saw_ch2_raw_bytes, "raw packet byte count");
        check(saw_fifo1_packet, "CSI arbiter reads encoder1 without waiting for encoder0");
        check(!fifo0_write_blocked && !fifo1_write_blocked, "no frame FIFO write block");

        ov_desc_empty = 1'b0;
        ov_enable = 1'b1;
        wait (ov_stop_req);
        repeat (8) @(posedge enc_clk);
        ov_empty = 1'b1;
        ov_af = 1'b0;
        wait (ov_errors == 16'd1);
        repeat (8) @(posedge enc_clk);
        check(ov_frames == 16'd1, "overflow encoder committed error frame");
        check(ov_error_writes == 2, "overflow error frame is two u32 headers");
        check(ov_commit_en == 1'b0 || ov_commit_u32 == 9'd2, "overflow commit size observed");

        if (errors == 0) begin
            $display("PASS tb_hb_r800_r640_direct_pipeline frames=%0d raw=%0d rle=%0d packets=%0d",
                     enc0_frames + enc1_frames,
                     enc0_raw_frames + enc1_raw_frames,
                     enc0_rle_frames + enc1_rle_frames,
                     packets_sent);
        end else begin
            $display("FAIL tb_hb_r800_r640_direct_pipeline errors=%0d", errors);
            $fatal;
        end
        $finish;
    end

    initial begin
        #200000;
        $display("FAIL timeout packets=%0d enc0=%0d enc1=%0d gblocks=%0d/%0d/%0d/%0d fifo_used=%0d/%0d empty=%0b/%0b arb_state=%0d sel=%0d storage=%0d seen=%0d hdr0=%08x hdr1=%08x",
                 packets_sent, enc0_frames, enc1_frames,
                 g0_blocks, g1_blocks, g2_blocks, g3_blocks,
                 fifo0_used, fifo1_used, fifo0_empty, fifo1_empty,
                 csi_arb.state, csi_arb.sel, csi_arb.storage_u32,
                 csi_arb.payload_seen, csi_arb.hdr0_q, csi_arb.hdr1_q);
        $fatal;
    end
endmodule

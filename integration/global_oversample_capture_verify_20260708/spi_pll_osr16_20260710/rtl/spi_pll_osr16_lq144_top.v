`timescale 1ns/1ps

module hb_osr8_filter_only_20260710 #(
    parameter INITIAL_FILTERED = 1'b0
) (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] ides_byte,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [6:0] pack_q;
    reg [2:0] phase_q;
    reg       last_filtered;
    reg       stage_valid;
    reg       stage_bit;

    wire [1:0] sum01 = {1'b0, ides_byte[0]} + {1'b0, ides_byte[1]};
    wire [1:0] sum23 = {1'b0, ides_byte[2]} + {1'b0, ides_byte[3]};
    wire [1:0] sum45 = {1'b0, ides_byte[4]} + {1'b0, ides_byte[5]};
    wire [1:0] sum67 = {1'b0, ides_byte[6]} + {1'b0, ides_byte[7]};
    wire [2:0] sum03 = {1'b0, sum01} + {1'b0, sum23};
    wire [2:0] sum47 = {1'b0, sum45} + {1'b0, sum67};
    wire [3:0] sum08 = {1'b0, sum03} + {1'b0, sum47};
    wire       gt4 = sum08[3] || (sum08[2] && (sum08[1] || sum08[0]));
    wire       lt4 = !sum08[3] && !sum08[2];
    wire       bit_next = gt4 ? 1'b1 : (lt4 ? 1'b0 : last_filtered);

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            pack_q <= 7'd0;
            phase_q <= 3'd0;
            last_filtered <= INITIAL_FILTERED;
            stage_valid <= 1'b0;
            stage_bit <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                pack_q <= 7'd0;
                phase_q <= 3'd0;
                last_filtered <= INITIAL_FILTERED;
                stage_valid <= 1'b0;
                stage_bit <= 1'b0;
                byte_out <= 8'd0;
            end else if (in_valid) begin
                stage_valid <= 1'b1;
                stage_bit <= bit_next;
                last_filtered <= bit_next;

                if (stage_valid) begin
                    case (phase_q)
                    3'd0: begin pack_q[0] <= stage_bit; phase_q <= 3'd1; end
                    3'd1: begin pack_q[1] <= stage_bit; phase_q <= 3'd2; end
                    3'd2: begin pack_q[2] <= stage_bit; phase_q <= 3'd3; end
                    3'd3: begin pack_q[3] <= stage_bit; phase_q <= 3'd4; end
                    3'd4: begin pack_q[4] <= stage_bit; phase_q <= 3'd5; end
                    3'd5: begin pack_q[5] <= stage_bit; phase_q <= 3'd6; end
                    3'd6: begin pack_q[6] <= stage_bit; phase_q <= 3'd7; end
                    default: begin
                        byte_out <= {stage_bit, pack_q};
                        byte_valid <= 1'b1;
                        phase_q <= 3'd0;
                    end
                    endcase
                end
            end else begin
                stage_valid <= 1'b0;
            end
        end
    end
endmodule

module hb_byte_block_stat128_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       byte_valid,
    input  wire [7:0] byte_in,
    output reg  [7:0] block_seq,
    output reg        block_valid,
    output reg  [7:0] run_count_out,
    output reg  [8:0] rle_payload_bytes,
    output reg  [8:0] selected_payload_bytes,
    output reg        mode_rle,
    output reg  [7:0] last_byte_out,
    output reg  [6:0] live_byte_count
);
    reg       byte_valid_q;
    reg [7:0] byte_q;
    reg       stage_valid;
    reg [7:0] stage_byte;
    reg       stage_is_first;
    reg       stage_is_last;
    reg       stage_new_run;
    reg [7:0] prev_byte;
    reg [7:0] run_count;
    reg       finalize_pending;

    wire       is_first_byte = (live_byte_count == 7'd0);
    wire       is_last_byte = (live_byte_count == 7'd127);
    wire [7:0] run_count_next = stage_is_first ? 8'd1 : (run_count + {7'd0, stage_new_run});
    wire [8:0] rle_bytes_from_latched_run = {run_count_out, 1'b0};
    wire       mode_rle_from_latched_run = (rle_bytes_from_latched_run < 9'd128);
    wire [8:0] selected_bytes_from_latched_run =
        mode_rle_from_latched_run ? rle_bytes_from_latched_run : 9'd128;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            block_seq <= 8'd0;
            block_valid <= 1'b0;
            run_count_out <= 8'd0;
            rle_payload_bytes <= 9'd0;
            selected_payload_bytes <= 9'd0;
            mode_rle <= 1'b0;
            last_byte_out <= 8'd0;
            live_byte_count <= 7'd0;
            byte_valid_q <= 1'b0;
            byte_q <= 8'd0;
            stage_valid <= 1'b0;
            stage_byte <= 8'd0;
            stage_is_first <= 1'b0;
            stage_is_last <= 1'b0;
            stage_new_run <= 1'b0;
            prev_byte <= 8'd0;
            run_count <= 8'd0;
            finalize_pending <= 1'b0;
        end else if (clear) begin
            block_seq <= 8'd0;
            block_valid <= 1'b0;
            run_count_out <= 8'd0;
            rle_payload_bytes <= 9'd0;
            selected_payload_bytes <= 9'd0;
            mode_rle <= 1'b0;
            last_byte_out <= 8'd0;
            live_byte_count <= 7'd0;
            byte_valid_q <= 1'b0;
            byte_q <= 8'd0;
            stage_valid <= 1'b0;
            stage_byte <= 8'd0;
            stage_is_first <= 1'b0;
            stage_is_last <= 1'b0;
            stage_new_run <= 1'b0;
            prev_byte <= 8'd0;
            run_count <= 8'd0;
            finalize_pending <= 1'b0;
        end else begin
            byte_valid_q <= byte_valid;
            byte_q <= byte_in;

            stage_valid <= byte_valid_q;
            if (byte_valid_q) begin
                stage_byte <= byte_q;
                stage_is_first <= is_first_byte;
                stage_is_last <= is_last_byte;
                stage_new_run <= is_first_byte || (byte_q != prev_byte);
                prev_byte <= byte_q;
                if (is_last_byte) begin
                    live_byte_count <= 7'd0;
                end else begin
                    live_byte_count <= live_byte_count + 7'd1;
                end
            end

            if (finalize_pending) begin
                rle_payload_bytes <= rle_bytes_from_latched_run;
                selected_payload_bytes <= selected_bytes_from_latched_run;
                mode_rle <= mode_rle_from_latched_run;
                block_valid <= 1'b1;
                finalize_pending <= 1'b0;
            end

            if (stage_valid) begin
            if (stage_is_last) begin
                block_seq <= block_seq + 8'd1;
                run_count_out <= run_count_next;
                last_byte_out <= stage_byte;
                run_count <= 8'd0;
                finalize_pending <= 1'b1;
            end else begin
                run_count <= run_count_next;
            end
            end
        end
    end
endmodule

module hb_spi_frame_fifo_20260710 #(
    parameter integer ALMOST_FULL_RESERVE_WORDS = 66
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,
    input  wire        pop_req,
    output reg         pop_valid,
    output reg  [3:0]  pop_tag,
    output reg  [31:0] pop_data,
    output wire [9:0]  used_words,
    output wire        empty,
    output wire        full,
    output wire        almost_full,
    output reg  [15:0] words_written,
    output reg  [15:0] words_popped,
    output reg         write_blocked
);
    localparam [9:0] ALMOST_FULL_RESERVE_WORDS_10 = ALMOST_FULL_RESERVE_WORDS;
    localparam [9:0] ALMOST_FULL_USED = 10'd512 - ALMOST_FULL_RESERVE_WORDS_10;

    reg [8:0] wr_addr;
    reg [8:0] rd_addr;
    reg [9:0] used_q;
    wire [35:0] rd_word;
    wire wr_fire = wr_en && !full;
    wire pop_fire = pop_req && !empty;

    assign used_words = used_q;
    assign empty = (used_q == 10'd0);
    assign full = (used_q == 10'd512);
    assign almost_full = (used_q >= ALMOST_FULL_USED);

    la_board_sdp36_dc #(
        .READ_MODE(1'b1)
    ) frame_ram (
        .wr_clk(clk),
        .rd_clk(clk),
        .reset(reset),
        .wr_en(wr_fire),
        .wr_addr(wr_addr),
        .wr_data({wr_tag, wr_data}),
        .rd_addr(rd_addr),
        .rd_data(rd_word)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_addr <= 9'd0;
            rd_addr <= 9'd0;
            used_q <= 10'd0;
            pop_valid <= 1'b0;
            pop_tag <= 4'd0;
            pop_data <= 32'd0;
            words_written <= 16'd0;
            words_popped <= 16'd0;
            write_blocked <= 1'b0;
        end else begin
            if (pop_fire) begin
                pop_valid <= 1'b1;
                pop_tag <= rd_word[35:32];
                pop_data <= rd_word[31:0];
                words_popped <= words_popped + 16'd1;
            end

            if (wr_en && full) begin
                write_blocked <= 1'b1;
            end

            if (wr_fire) begin
                wr_addr <= wr_addr + 9'd1;
                words_written <= words_written + 16'd1;
            end

            if (pop_fire) begin
                rd_addr <= rd_addr + 9'd1;
            end

            case ({wr_fire, pop_fire})
                2'b10: used_q <= used_q + 10'd1;
                2'b01: used_q <= used_q - 10'd1;
                default: used_q <= used_q;
            endcase

        end
    end
endmodule

module hb_replay16_frame_encoder_20260710 (
    input  wire        clk,
    input  wire        reset,
    input  wire        enable,

    output reg  [3:0]  desc_rd_en,
    input  wire [63:0] desc0_data,
    input  wire [63:0] desc1_data,
    input  wire [63:0] desc2_data,
    input  wire [63:0] desc3_data,
    input  wire [3:0]  desc_valid,
    input  wire [3:0]  desc_empty,

    output reg  [8:0]  raw0_rd_addr,
    output reg  [8:0]  raw1_rd_addr,
    output reg  [8:0]  raw2_rd_addr,
    output reg  [8:0]  raw3_rd_addr,
    input  wire [35:0] raw0_rd_data,
    input  wire [35:0] raw1_rd_data,
    input  wire [35:0] raw2_rd_data,
    input  wire [35:0] raw3_rd_data,

    output reg  [3:0]  rel_wr_en,
    output reg  [1:0]  rel0_ch,
    output reg  [1:0]  rel1_ch,
    output reg  [1:0]  rel2_ch,
    output reg  [1:0]  rel3_ch,
    output reg  [1:0]  rel0_slot,
    output reg  [1:0]  rel1_slot,
    output reg  [1:0]  rel2_slot,
    output reg  [1:0]  rel3_slot,

    input  wire        fifo_full,
    input  wire        fifo_almost_full,
    output reg         fifo_wr_en,
    output reg  [3:0]  fifo_wr_tag,
    output reg  [31:0] fifo_wr_data,

    output reg         busy,
    output reg  [15:0] frames_encoded,
    output reg         overflow_error,
    output reg         capture_stop_req
);
    localparam [4:0] S_IDLE       = 5'd0;
    localparam [4:0] S_WAIT_DESC  = 5'd1;
    localparam [4:0] S_HEADER     = 5'd2;
    localparam [4:0] S_RAW_INIT   = 5'd3;
    localparam [4:0] S_RAW        = 5'd4;
    localparam [4:0] S_RLE_INIT   = 5'd5;
    localparam [4:0] S_RLE_READ   = 5'd6;
    localparam [4:0] S_RLE_WAIT0  = 5'd7;
    localparam [4:0] S_RLE_WAIT1  = 5'd8;
    localparam [4:0] S_RLE_WAIT2  = 5'd9;
    localparam [4:0] S_RLE_BYTE   = 5'd10;
    localparam [4:0] S_RLE_EMIT   = 5'd11;
    localparam [4:0] S_RLE_FINAL  = 5'd12;
    localparam [4:0] S_RELEASE    = 5'd13;

    localparam [3:0] TAG_HEADER = 4'hf;
    localparam [3:0] TAG_RAW    = 4'h1;
    localparam [3:0] TAG_RLE    = 4'h2;

    reg [4:0] state;
    reg [1:0] desc_group;
    reg [1:0] desc_local_ch;
    reg [3:0] desc_global_ch;
    reg [1:0] desc_slot;
    reg [7:0] desc_seq;
    reg       desc_mode_rle;
    reg [7:0] desc_run_count;
    reg [8:0] payload_words;

    reg [5:0] raw_issue_idx;
    reg [5:0] raw_write_left;
    reg [2:0] raw_valid_pipe;

    reg [5:0] rle_read_idx;
    reg [1:0] rle_byte_phase;
    reg [7:0] rle_bytes_seen;
    reg [31:0] rle_word;
    reg [7:0] run_value;
    reg [7:0] run_len;
    reg       pending_token_valid;
    reg [15:0] pending_token;
    reg [15:0] emit_token;
    reg        emit_final;
    reg [4:0]  emit_return_state;

    wire [3:0] desc_available = ~desc_empty;
    wire [63:0] selected_desc =
        (desc_group == 2'd0) ? desc0_data :
        (desc_group == 2'd1) ? desc1_data :
        (desc_group == 2'd2) ? desc2_data : desc3_data;
    wire selected_desc_valid = desc_valid[desc_group];
    wire [31:0] selected_raw_data =
        (desc_group == 2'd0) ? raw0_rd_data[31:0] :
        (desc_group == 2'd1) ? raw1_rd_data[31:0] :
        (desc_group == 2'd2) ? raw2_rd_data[31:0] : raw3_rd_data[31:0];
    wire [8:0] rle_payload_words =
        {1'b0, desc_run_count[7:1]} + {8'd0, desc_run_count[0]};

    function [31:0] make_header;
        input [3:0] ch;
        input [7:0] seq;
        input mode_rle;
        input [8:0] words;
        input [1:0] slot;
        begin
            make_header = {8'hfb, ch, seq, mode_rle, words, slot};
        end
    endfunction

    function [7:0] byte_at;
        input [31:0] word;
        input [1:0] phase;
        begin
            case (phase)
                2'd0: byte_at = word[7:0];
                2'd1: byte_at = word[15:8];
                2'd2: byte_at = word[23:16];
                default: byte_at = word[31:24];
            endcase
        end
    endfunction

    task set_raw_addr;
        input [1:0] group_id;
        input [1:0] local_ch;
        input [1:0] slot;
        input [4:0] word_idx;
        reg [8:0] addr;
        begin
            addr = {local_ch, slot, word_idx};
            case (group_id)
                2'd0: raw0_rd_addr <= addr;
                2'd1: raw1_rd_addr <= addr;
                2'd2: raw2_rd_addr <= addr;
                default: raw3_rd_addr <= addr;
            endcase
        end
    endtask

    task release_desc_slot;
        begin
            case (desc_group)
                2'd0: begin rel_wr_en[0] <= 1'b1; rel0_ch <= desc_local_ch; rel0_slot <= desc_slot; end
                2'd1: begin rel_wr_en[1] <= 1'b1; rel1_ch <= desc_local_ch; rel1_slot <= desc_slot; end
                2'd2: begin rel_wr_en[2] <= 1'b1; rel2_ch <= desc_local_ch; rel2_slot <= desc_slot; end
                default: begin rel_wr_en[3] <= 1'b1; rel3_ch <= desc_local_ch; rel3_slot <= desc_slot; end
            endcase
        end
    endtask

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            desc_rd_en <= 4'd0;
            raw0_rd_addr <= 9'd0;
            raw1_rd_addr <= 9'd0;
            raw2_rd_addr <= 9'd0;
            raw3_rd_addr <= 9'd0;
            rel_wr_en <= 4'd0;
            rel0_ch <= 2'd0;
            rel1_ch <= 2'd0;
            rel2_ch <= 2'd0;
            rel3_ch <= 2'd0;
            rel0_slot <= 2'd0;
            rel1_slot <= 2'd0;
            rel2_slot <= 2'd0;
            rel3_slot <= 2'd0;
            fifo_wr_en <= 1'b0;
            fifo_wr_tag <= 4'd0;
            fifo_wr_data <= 32'd0;
            busy <= 1'b0;
            frames_encoded <= 16'd0;
            overflow_error <= 1'b0;
            capture_stop_req <= 1'b0;
            desc_group <= 2'd0;
            desc_local_ch <= 2'd0;
            desc_global_ch <= 4'd0;
            desc_slot <= 2'd0;
            desc_seq <= 8'd0;
            desc_mode_rle <= 1'b0;
            desc_run_count <= 8'd0;
            payload_words <= 9'd0;
            raw_issue_idx <= 6'd0;
            raw_write_left <= 6'd0;
            raw_valid_pipe <= 3'd0;
            rle_read_idx <= 6'd0;
            rle_byte_phase <= 2'd0;
            rle_bytes_seen <= 8'd0;
            rle_word <= 32'd0;
            run_value <= 8'd0;
            run_len <= 8'd0;
            pending_token_valid <= 1'b0;
            pending_token <= 16'd0;
            emit_token <= 16'd0;
            emit_final <= 1'b0;
            emit_return_state <= S_IDLE;
        end else begin
            desc_rd_en <= 4'd0;
            rel_wr_en <= 4'd0;
            fifo_wr_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    raw_valid_pipe <= 3'd0;
                    if (enable && (desc_available != 4'd0)) begin
                        if (fifo_full || fifo_almost_full) begin
                            overflow_error <= 1'b1;
                            capture_stop_req <= 1'b1;
                        end else begin
                            busy <= 1'b1;
                            if (desc_available[0]) begin
                                desc_group <= 2'd0;
                                desc_rd_en <= 4'b0001;
                            end else if (desc_available[1]) begin
                                desc_group <= 2'd1;
                                desc_rd_en <= 4'b0010;
                            end else if (desc_available[2]) begin
                                desc_group <= 2'd2;
                                desc_rd_en <= 4'b0100;
                            end else begin
                                desc_group <= 2'd3;
                                desc_rd_en <= 4'b1000;
                            end
                            state <= S_WAIT_DESC;
                        end
                    end
                end

                S_WAIT_DESC: begin
                    busy <= 1'b1;
                    if (selected_desc_valid) begin
                        desc_local_ch <= selected_desc[59:58];
                        desc_global_ch <= {selected_desc[61:60], selected_desc[59:58]};
                        desc_slot <= selected_desc[57:56];
                        desc_seq <= selected_desc[55:48];
                        desc_mode_rle <= selected_desc[47];
                        desc_run_count <= selected_desc[46:39];
                        payload_words <= selected_desc[47] ?
                            ({1'b0, selected_desc[46:40]} + {8'd0, selected_desc[39]}) :
                            9'd32;
                        state <= S_HEADER;
                    end
                end

                S_HEADER: begin
                    if (fifo_full || fifo_almost_full) begin
                        overflow_error <= 1'b1;
                        capture_stop_req <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_HEADER;
                        fifo_wr_data <= make_header(desc_global_ch, desc_seq, desc_mode_rle,
                                                    payload_words, desc_slot);
                        state <= desc_mode_rle ? S_RLE_INIT : S_RAW_INIT;
                    end
                end

                S_RAW_INIT: begin
                    raw_issue_idx <= 6'd0;
                    raw_write_left <= 6'd32;
                    raw_valid_pipe <= 3'd0;
                    state <= S_RAW;
                end

                S_RAW: begin
                    if (fifo_full) begin
                        overflow_error <= 1'b1;
                        capture_stop_req <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        if (raw_issue_idx < 6'd32) begin
                            set_raw_addr(desc_group, desc_local_ch, desc_slot, raw_issue_idx[4:0]);
                            raw_issue_idx <= raw_issue_idx + 6'd1;
                            raw_valid_pipe <= {raw_valid_pipe[1:0], 1'b1};
                        end else begin
                            raw_valid_pipe <= {raw_valid_pipe[1:0], 1'b0};
                        end

                        if (raw_valid_pipe[2]) begin
                            fifo_wr_en <= 1'b1;
                            fifo_wr_tag <= TAG_RAW;
                            fifo_wr_data <= selected_raw_data;
                            raw_write_left <= raw_write_left - 6'd1;
                            if (raw_write_left == 6'd1) begin
                                release_desc_slot();
                                frames_encoded <= frames_encoded + 16'd1;
                                state <= S_IDLE;
                            end
                        end
                    end
                end

                S_RLE_INIT: begin
                    rle_read_idx <= 6'd0;
                    rle_byte_phase <= 2'd0;
                    rle_bytes_seen <= 8'd0;
                    run_value <= 8'd0;
                    run_len <= 8'd0;
                    pending_token_valid <= 1'b0;
                    pending_token <= 16'd0;
                    state <= S_RLE_READ;
                end

                S_RLE_READ: begin
                    set_raw_addr(desc_group, desc_local_ch, desc_slot, rle_read_idx[4:0]);
                    rle_read_idx <= rle_read_idx + 6'd1;
                    state <= S_RLE_WAIT0;
                end

                S_RLE_WAIT0: state <= S_RLE_WAIT1;
                S_RLE_WAIT1: state <= S_RLE_WAIT2;
                S_RLE_WAIT2: begin
                    rle_word <= selected_raw_data;
                    rle_byte_phase <= 2'd0;
                    state <= S_RLE_BYTE;
                end

                S_RLE_BYTE: begin
                    if (rle_bytes_seen == 8'd0) begin
                        run_value <= byte_at(rle_word, rle_byte_phase);
                        run_len <= 8'd1;
                        rle_bytes_seen <= 8'd1;
                        if (rle_byte_phase == 2'd3) begin
                            rle_byte_phase <= 2'd0;
                            state <= S_RLE_READ;
                        end else begin
                            rle_byte_phase <= rle_byte_phase + 2'd1;
                        end
                    end else if (byte_at(rle_word, rle_byte_phase) != run_value) begin
                        emit_token <= {run_len, run_value};
                        emit_final <= 1'b0;
                        run_value <= byte_at(rle_word, rle_byte_phase);
                        run_len <= 8'd1;
                        rle_bytes_seen <= rle_bytes_seen + 8'd1;
                        if (rle_byte_phase == 2'd3) begin
                            rle_byte_phase <= 2'd0;
                            emit_return_state <= (rle_bytes_seen == 8'd127) ? S_RLE_FINAL : S_RLE_READ;
                        end else begin
                            rle_byte_phase <= rle_byte_phase + 2'd1;
                            emit_return_state <= (rle_bytes_seen == 8'd127) ? S_RLE_FINAL : S_RLE_BYTE;
                        end
                        state <= S_RLE_EMIT;
                    end else begin
                        run_len <= run_len + 8'd1;
                        rle_bytes_seen <= rle_bytes_seen + 8'd1;
                        if (rle_bytes_seen == 8'd127) begin
                            state <= S_RLE_FINAL;
                        end else if (rle_byte_phase == 2'd3) begin
                            rle_byte_phase <= 2'd0;
                            state <= S_RLE_READ;
                        end else begin
                            rle_byte_phase <= rle_byte_phase + 2'd1;
                        end
                    end
                end

                S_RLE_FINAL: begin
                    emit_token <= {run_len, run_value};
                    emit_final <= 1'b1;
                    emit_return_state <= S_RELEASE;
                    state <= S_RLE_EMIT;
                end

                S_RLE_EMIT: begin
                    if (fifo_full) begin
                        overflow_error <= 1'b1;
                        capture_stop_req <= 1'b1;
                        state <= S_IDLE;
                    end else if (emit_final && !pending_token_valid) begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_RLE;
                        fifo_wr_data <= {16'd0, emit_token};
                        pending_token_valid <= 1'b0;
                        state <= S_RELEASE;
                    end else if (pending_token_valid) begin
                        fifo_wr_en <= 1'b1;
                        fifo_wr_tag <= TAG_RLE;
                        fifo_wr_data <= {emit_token, pending_token};
                        pending_token_valid <= 1'b0;
                        state <= emit_final ? S_RELEASE : emit_return_state;
                    end else begin
                        pending_token <= emit_token;
                        pending_token_valid <= 1'b1;
                        state <= emit_return_state;
                    end
                end

                S_RELEASE: begin
                    release_desc_slot();
                    frames_encoded <= frames_encoded + 16'd1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

module spi_pll_osr16_lq144_top #(
    parameter [7:0] FW_VERSION = 8'h68,
    parameter integer CLKOUTD_SDIV = 4,
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000,
    parameter integer FRAME_FIFO_RESERVE_WORDS = 33,
    parameter integer ENABLE_SPI_STATS = 0
) (
    input  wire osc_50m,
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30,
    output wire dbg_pin38,
    output wire dbg_pin39,
    output wire dbg_pin40,
    output wire dbg_pin41,
    output wire dbg_pin42,
    output wire dbg_pin43,
    output wire dbg_pin44,
    output wire dbg_pin45
);
    localparam [7:0] CLKOUTD_SDIV_U8 = CLKOUTD_SDIV;
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;

    wire sys_clk = osc_50m;

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = |por_shift;

    reg        clk_enable;
    reg [15:0] pll_reset_count;
    reg [16:0] lock_stable_count;
    reg [5:0]  pll_idsel;
    reg [5:0]  pll_fbdsel;
    reg [5:0]  pll_odsel;

    wire pll_reset = sys_reset || !clk_enable || (pll_reset_count != 16'd0);
    wire pll_clkout;
    wire pll_clkoutd;
    wire pll_lock;
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES_U17);
    wire clock_ready = clk_enable && pll_lock && lock_stable && !pll_reset;

    gowin_rpll_50m_dyn_id_fbd_sdiv2 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(CLKOUTD_SDIV)
    ) u_sample_rpll (
        .clkin(sys_clk),
        .reset(pll_reset),
        .idsel(pll_idsel),
        .fbdsel(pll_fbdsel),
        .odsel(pll_odsel),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

    wire capture_fclk = pll_clkout;
    wire capture_pclk = pll_clkoutd;

    wire        bus_wr_en;
    wire        bus_rd_en;
    wire [7:0]  bus_addr;
    wire [7:0]  bus_wdata;
    reg  [7:0]  bus_rdata;
    wire        spi_miso_dbg;
    wire        dbg_spi_req_toggle;
    wire        dbg_sys_wr_toggle;
    wire        dbg_sys_rd_toggle;

    spi_reg_bridge u_spi_reg_bridge (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq),
        .sys_wr_en(bus_wr_en),
        .sys_rd_en(bus_rd_en),
        .sys_addr(bus_addr),
        .sys_wdata(bus_wdata),
        .sys_rdata(bus_rdata),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    reg [7:0]  scratch;
    reg [7:0]  write_count;
    reg [7:0]  read_count;
    reg [7:0]  last_addr;
    reg [7:0]  last_wdata;
    reg [7:0]  config_tag;
    reg [31:0] target_rate_hz_shadow;
    reg [31:0] ides_fclk_hz_shadow;
    reg [31:0] pclk_hz_shadow;
    reg [31:0] pll_clkout_hz_shadow;

    reg        osr_enable_sys;
    reg [1:0]  osr_mode_sys;
    reg [15:0] channel_enable_sys;
    reg [1:0]  stat_pattern_sys;
    reg [7:0]  osr_status1;
    reg        frame_fifo0_pop_req_sys;
    reg        frame_fifo1_pop_req_sys;
    reg        frame_fifo_clear_req_sys;
    reg        frame_fifo_sel_sys;
    wire       encoder_capture_stop_req;

    function osr_mode_is_supported;
        input [1:0] mode;
        begin
            osr_mode_is_supported = (mode == 2'd0) || (mode == 2'd3);
        end
    endfunction

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            clk_enable <= 1'b0;
            pll_reset_count <= RESET_HOLD_CYCLES_U16;
            lock_stable_count <= 17'd0;
            pll_idsel <= 6'd63;
            pll_fbdsel <= 6'd56;
            pll_odsel <= 6'b111111;
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            config_tag <= 8'd0;
            target_rate_hz_shadow <= 32'd0;
            ides_fclk_hz_shadow <= 32'd0;
            pclk_hz_shadow <= 32'd0;
            pll_clkout_hz_shadow <= 32'd0;
            osr_enable_sys <= 1'b0;
            osr_mode_sys <= 2'd0;
            channel_enable_sys <= 16'hffff;
            stat_pattern_sys <= 2'd0;
            osr_status1 <= 8'd0;
            frame_fifo0_pop_req_sys <= 1'b0;
            frame_fifo1_pop_req_sys <= 1'b0;
            frame_fifo_clear_req_sys <= 1'b0;
            frame_fifo_sel_sys <= 1'b0;
        end else begin
            frame_fifo0_pop_req_sys <= 1'b0;
            frame_fifo1_pop_req_sys <= 1'b0;
            frame_fifo_clear_req_sys <= 1'b0;

            if (pll_reset_count != 16'd0) begin
                pll_reset_count <= pll_reset_count - 16'd1;
            end

            if (pll_reset || !pll_lock) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end

            if (encoder_capture_stop_req) begin
                osr_enable_sys <= 1'b0;
                osr_status1[2] <= 1'b1;
            end

            if (bus_rd_en) begin
                read_count <= read_count + 8'd1;
                last_addr <= bus_addr;
            end

            if (bus_wr_en) begin
                write_count <= write_count + 8'd1;
                last_addr <= bus_addr;
                last_wdata <= bus_wdata;
                case (bus_addr)
                    8'h02: scratch <= bus_wdata;
                    8'h20: begin
                        clk_enable <= bus_wdata[0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                        if (!bus_wdata[0]) begin
                            osr_enable_sys <= 1'b0;
                        end
                    end
                    8'h22: config_tag <= bus_wdata;
                    8'h24: target_rate_hz_shadow[7:0] <= bus_wdata;
                    8'h25: target_rate_hz_shadow[15:8] <= bus_wdata;
                    8'h26: target_rate_hz_shadow[23:16] <= bus_wdata;
                    8'h27: target_rate_hz_shadow[31:24] <= bus_wdata;
                    8'h28: ides_fclk_hz_shadow[7:0] <= bus_wdata;
                    8'h29: ides_fclk_hz_shadow[15:8] <= bus_wdata;
                    8'h2a: ides_fclk_hz_shadow[23:16] <= bus_wdata;
                    8'h2b: ides_fclk_hz_shadow[31:24] <= bus_wdata;
                    8'h2c: pclk_hz_shadow[7:0] <= bus_wdata;
                    8'h2d: pclk_hz_shadow[15:8] <= bus_wdata;
                    8'h2e: pclk_hz_shadow[23:16] <= bus_wdata;
                    8'h2f: pclk_hz_shadow[31:24] <= bus_wdata;
                    8'h30: begin
                        pll_idsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h31: begin
                        pll_fbdsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h33: begin
                        pll_odsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h34: begin
                        if (bus_wdata[0]) begin
                            pll_reset_count <= RESET_HOLD_CYCLES_U16;
                        end
                    end
                    8'h38: pll_clkout_hz_shadow[7:0] <= bus_wdata;
                    8'h39: pll_clkout_hz_shadow[15:8] <= bus_wdata;
                    8'h3a: pll_clkout_hz_shadow[23:16] <= bus_wdata;
                    8'h3b: pll_clkout_hz_shadow[31:24] <= bus_wdata;
                    8'h40: begin
                        if (!bus_wdata[0]) begin
                            osr_enable_sys <= 1'b0;
                        end else if (clock_ready &&
                                     osr_mode_is_supported(bus_wdata[2:1]) &&
                                     (channel_enable_sys != 16'd0)) begin
                            osr_mode_sys <= bus_wdata[2:1];
                            osr_enable_sys <= 1'b1;
                        end else begin
                            osr_status1[0] <= 1'b1;
                            osr_enable_sys <= 1'b0;
                        end
                    end
                    8'h41: begin
                        if (!osr_enable_sys) begin
                            channel_enable_sys[7:0] <= bus_wdata;
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    8'h42: begin
                        if (!osr_enable_sys) begin
                            channel_enable_sys[15:8] <= bus_wdata;
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    8'h45: osr_status1 <= osr_status1 & ~bus_wdata;
                    8'h46: begin
                        if (!osr_enable_sys) begin
                            stat_pattern_sys <= bus_wdata[1:0];
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    8'h60: begin
                        frame_fifo_sel_sys <= bus_wdata[2];
                        frame_fifo0_pop_req_sys <= bus_wdata[0] && !bus_wdata[2];
                        frame_fifo1_pop_req_sys <= bus_wdata[0] && bus_wdata[2];
                        frame_fifo_clear_req_sys <= bus_wdata[1];
                        if (bus_wdata[1]) begin
                            osr_enable_sys <= 1'b0;
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

   reg        osr_enable_meta;
   reg        osr_enable_pclk;
   reg        osr_active_d;
   reg [1:0]  osr_mode_pclk;
   reg [1:0]  stat_pattern_pclk;
   reg [7:0]  stat_pattern_index;
   reg        stat_pattern_reset_pclk;
   reg [15:0] lane_active_pclk;
   reg [7:0]  pclk_count;
   reg [7:0]  ch0_byte_count;
   reg         ch0_valid_toggle;
    wire [31:0] total_byte_count_shadow = {20'd0, ch0_byte_count, 4'd0};

    wire osr_start_edge = osr_enable_pclk && !osr_active_d;
    wire osr_stop_edge = !osr_enable_pclk && osr_active_d;
   wire osr_active_pclk = |lane_active_pclk;
   wire [15:0] lane_valid;
   wire [127:0] lane_byte_flat;
   wire [15:0] ring_valid;
   wire [127:0] ring_byte_flat;
   wire [127:0] stat_block_seq_flat;
    wire [15:0]  stat_block_valid;
    wire [127:0] stat_run_count_flat;
    wire [127:0] stat_rle_payload_low_flat;
    wire [15:0]  stat_rle_payload_high;
    wire [127:0] stat_selected_payload_low_flat;
    wire [15:0]  stat_selected_payload_high;
    wire [15:0]  stat_mode_rle;
    wire [127:0] stat_last_byte_flat;
    wire [111:0] stat_live_count_flat;

    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_lane
            localparam integer KIND = gi % 4;
            wire [7:0] pattern_byte =
                (KIND == 0) ? 8'hff :
                (KIND == 1) ? 8'h00 :
                (KIND == 2) ? 8'h0f : 8'hf0;

            wire osr8_valid;
            wire [7:0] osr8_byte;
            reg [1:0] lane_mode_q /* synthesis syn_keep=1 syn_preserve=1 */;
            reg [1:0] lane_stat_pattern_q /* synthesis syn_keep=1 syn_preserve=1 */;
            reg       lane_stat_clear_q /* synthesis syn_keep=1 syn_preserve=1 */;
            wire bypass_selected = (lane_mode_q == 2'd0);
            wire lane_enabled = lane_active_pclk[gi] && !stat_pattern_reset_pclk;
            wire stat_valid = bypass_selected ? 1'b1 : osr8_valid;
            wire [7:0] lane_selected_byte = bypass_selected ? pattern_byte : osr8_byte;
            wire [7:0] stat_test_byte =
                (KIND == 0) ? 8'hff :
                (KIND == 1) ? (stat_pattern_index[6] ? 8'hff : 8'h00) :
                (KIND == 2) ? (stat_pattern_index[0] ? 8'h55 : 8'haa) :
                              (stat_pattern_index[1] ? 8'hf0 : 8'h0f);
            wire [7:0] stat_selected_byte =
                (lane_stat_pattern_q == 2'd1) ? stat_test_byte : lane_selected_byte;

            always @(posedge capture_pclk or posedge sys_reset) begin
                if (sys_reset) begin
                    lane_mode_q <= 2'd0;
                    lane_stat_pattern_q <= 2'd0;
                    lane_stat_clear_q <= 1'b0;
                end else if (osr_start_edge) begin
                    lane_mode_q <= osr_mode_sys;
                    lane_stat_pattern_q <= stat_pattern_sys;
                    lane_stat_clear_q <= 1'b1;
                end else begin
                    lane_stat_clear_q <= 1'b0;
                end
            end

            hb_osr8_filter_only_20260710 #(
                .INITIAL_FILTERED((KIND == 2) ? 1'b1 : 1'b0)
            ) u_osr8 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(lane_stat_clear_q),
                .in_valid(1'b1),
                .ides_byte(pattern_byte),
                .byte_valid(osr8_valid),
                .byte_out(osr8_byte)
            );

            assign lane_valid[gi] = lane_enabled && (bypass_selected ? 1'b1 : osr8_valid);
            assign lane_byte_flat[(gi*8)+:8] = lane_selected_byte;
            assign ring_valid[gi] = lane_enabled && stat_valid;
            assign ring_byte_flat[(gi*8)+:8] = stat_selected_byte;

            if (ENABLE_SPI_STATS != 0) begin : g_spi_stat
                wire [8:0] stat_rle_payload_bytes;
                wire [8:0] stat_selected_payload_bytes;
                wire [6:0] stat_live_byte_count;

                hb_byte_block_stat128_20260710 u_stat (
                    .pclk(capture_pclk),
                    .reset(sys_reset),
                    .clear(lane_stat_clear_q),
                    .byte_valid(lane_enabled && stat_valid),
                    .byte_in(stat_selected_byte),
                    .block_seq(stat_block_seq_flat[(gi*8)+:8]),
                    .block_valid(stat_block_valid[gi]),
                    .run_count_out(stat_run_count_flat[(gi*8)+:8]),
                    .rle_payload_bytes(stat_rle_payload_bytes),
                    .selected_payload_bytes(stat_selected_payload_bytes),
                    .mode_rle(stat_mode_rle[gi]),
                    .last_byte_out(stat_last_byte_flat[(gi*8)+:8]),
                    .live_byte_count(stat_live_byte_count)
                );
                assign stat_rle_payload_low_flat[(gi*8)+:8] = stat_rle_payload_bytes[7:0];
                assign stat_rle_payload_high[gi] = stat_rle_payload_bytes[8];
                assign stat_selected_payload_low_flat[(gi*8)+:8] = stat_selected_payload_bytes[7:0];
                assign stat_selected_payload_high[gi] = stat_selected_payload_bytes[8];
                assign stat_live_count_flat[(gi*7)+:7] = stat_live_byte_count;
            end else begin : g_no_spi_stat
                assign stat_block_seq_flat[(gi*8)+:8] = 8'd0;
                assign stat_block_valid[gi] = 1'b0;
                assign stat_run_count_flat[(gi*8)+:8] = 8'd0;
                assign stat_rle_payload_low_flat[(gi*8)+:8] = 8'd0;
                assign stat_rle_payload_high[gi] = 1'b0;
                assign stat_selected_payload_low_flat[(gi*8)+:8] = 8'd0;
                assign stat_selected_payload_high[gi] = 1'b0;
                assign stat_mode_rle[gi] = 1'b0;
                assign stat_last_byte_flat[(gi*8)+:8] = lane_selected_byte;
                assign stat_live_count_flat[(gi*7)+:7] = 7'd0;
            end
        end
    endgenerate

    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            osr_enable_meta <= 1'b0;
            osr_enable_pclk <= 1'b0;
           osr_active_d <= 1'b0;
           osr_mode_pclk <= 2'd0;
           stat_pattern_pclk <= 2'd0;
           stat_pattern_index <= 8'd0;
           stat_pattern_reset_pclk <= 1'b0;
           lane_active_pclk <= 16'd0;
           pclk_count <= 8'd0;
           ch0_byte_count <= 8'd0;
           ch0_valid_toggle <= 1'b0;
        end else begin
           osr_enable_meta <= osr_enable_sys && clock_ready;
           osr_enable_pclk <= osr_enable_meta;
           osr_active_d <= osr_enable_pclk;
           stat_pattern_reset_pclk <= 1'b0;

            if (osr_start_edge) begin
                osr_mode_pclk <= osr_mode_sys;
                stat_pattern_pclk <= stat_pattern_sys;
                stat_pattern_index <= 8'd0;
                stat_pattern_reset_pclk <= 1'b1;
                lane_active_pclk <= channel_enable_sys;
                pclk_count <= 8'd0;
                ch0_byte_count <= 8'd0;
                ch0_valid_toggle <= 1'b0;
            end else if (stat_pattern_reset_pclk) begin
                stat_pattern_index <= 8'd0;
            end else if (osr_stop_edge) begin
                lane_active_pclk <= 16'd0;
            end else if (osr_active_pclk) begin
                pclk_count <= pclk_count + 8'd1;

                if (lane_valid[0]) begin
                    ch0_byte_count <= ch0_byte_count + 8'd1;
                    stat_pattern_index <= stat_pattern_index + 8'd1;
                    ch0_valid_toggle <= ~ch0_valid_toggle;
                end
            end
        end
    end

    wire [3:0]  ring_desc_rd_en;
    wire [255:0] ring_desc_data_flat;
    wire [3:0]  ring_desc_valid;
    wire [3:0]  ring_desc_empty;
    wire [3:0]  ring_desc_full;
    wire [3:0]  ring_rel_wr_en;
    wire [7:0]  ring_rel_ch_flat;
    wire [7:0]  ring_rel_slot_flat;
    wire [3:0]  ring_rel_full;
    wire [35:0] ring_raw_rd_addr_flat;
    wire [143:0] ring_raw_rd_data_flat;
    wire [63:0] ring_slot_busy_flat;
    wire [3:0]  ring_desc_overflow;
    wire [3:0]  ring_release_overflow;
    wire [3:0]  ring_slot_overrun;

    genvar rgi;
    generate
        for (rgi = 0; rgi < 4; rgi = rgi + 1) begin : g_raw_ring
            hb_stage_a_raw_ring4_pipe_20260710 #(
                .GROUP_ID(rgi)
            ) u_raw_ring (
                .pclk(capture_pclk),
                .sys_clk(sys_clk),
                .reset(sys_reset),
                .clear(osr_start_edge || frame_fifo_clear_req_sys),
                .capture_en(osr_active_pclk),
                .channel_enable(lane_active_pclk[(rgi*4)+:4]),
                .byte_valid(ring_valid[(rgi*4)+:4]),
                .byte_ch0(ring_byte_flat[((rgi*4 + 0)*8)+:8]),
                .byte_ch1(ring_byte_flat[((rgi*4 + 1)*8)+:8]),
                .byte_ch2(ring_byte_flat[((rgi*4 + 2)*8)+:8]),
                .byte_ch3(ring_byte_flat[((rgi*4 + 3)*8)+:8]),
                .desc_rd_en(ring_desc_rd_en[rgi]),
                .desc_rd_data(ring_desc_data_flat[(rgi*64)+:64]),
                .desc_rd_valid(ring_desc_valid[rgi]),
                .desc_empty(ring_desc_empty[rgi]),
                .desc_full(ring_desc_full[rgi]),
                .rel_wr_en(ring_rel_wr_en[rgi]),
                .rel_ch(ring_rel_ch_flat[(rgi*2)+:2]),
                .rel_slot(ring_rel_slot_flat[(rgi*2)+:2]),
                .rel_full(ring_rel_full[rgi]),
                .raw_rd_addr(ring_raw_rd_addr_flat[(rgi*9)+:9]),
                .raw_rd_data(ring_raw_rd_data_flat[(rgi*36)+:36]),
                .slot_busy_mask(ring_slot_busy_flat[(rgi*16)+:16]),
                .dbg_raw_wr_en(),
                .dbg_raw_wr_addr(),
                .dbg_raw_wr_data(),
                .dbg_desc_wr_en(),
                .dbg_desc_wr_data(),
                .dbg_wrq_level(),
                .dbg_desc_emit_count(),
                .desc_overflow(ring_desc_overflow[rgi]),
                .release_overflow(ring_release_overflow[rgi]),
                .slot_overrun(ring_slot_overrun[rgi])
            );
        end
    endgenerate

    wire [3:0] enc0_desc_rd_en;
    wire [3:0] enc1_desc_rd_en;
    wire [3:0] enc0_rel_wr_en;
    wire [3:0] enc1_rel_wr_en;
    wire [1:0] enc0_rel0_ch;
    wire [1:0] enc0_rel1_ch;
    wire [1:0] enc1_rel0_ch;
    wire [1:0] enc1_rel1_ch;
    wire [1:0] enc0_rel0_slot;
    wire [1:0] enc0_rel1_slot;
    wire [1:0] enc1_rel0_slot;
    wire [1:0] enc1_rel1_slot;
    wire [8:0] enc0_raw0_rd_addr;
    wire [8:0] enc0_raw1_rd_addr;
    wire [8:0] enc0_raw2_rd_addr_unused;
    wire [8:0] enc0_raw3_rd_addr_unused;
    wire [8:0] enc1_raw0_rd_addr;
    wire [8:0] enc1_raw1_rd_addr;
    wire [8:0] enc1_raw2_rd_addr_unused;
    wire [8:0] enc1_raw3_rd_addr_unused;

    assign ring_desc_rd_en = {enc1_desc_rd_en[1:0], enc0_desc_rd_en[1:0]};
    assign ring_rel_wr_en = {enc1_rel_wr_en[1:0], enc0_rel_wr_en[1:0]};
    assign ring_rel_ch_flat[1:0] = enc0_rel0_ch;
    assign ring_rel_ch_flat[3:2] = enc0_rel1_ch;
    assign ring_rel_ch_flat[5:4] = enc1_rel0_ch;
    assign ring_rel_ch_flat[7:6] = enc1_rel1_ch;
    assign ring_rel_slot_flat[1:0] = enc0_rel0_slot;
    assign ring_rel_slot_flat[3:2] = enc0_rel1_slot;
    assign ring_rel_slot_flat[5:4] = enc1_rel0_slot;
    assign ring_rel_slot_flat[7:6] = enc1_rel1_slot;
    assign ring_raw_rd_addr_flat[8:0] = enc0_raw0_rd_addr;
    assign ring_raw_rd_addr_flat[17:9] = enc0_raw1_rd_addr;
    assign ring_raw_rd_addr_flat[26:18] = enc1_raw0_rd_addr;
    assign ring_raw_rd_addr_flat[35:27] = enc1_raw1_rd_addr;

    wire        frame_fifo0_wr_en;
    wire [3:0]  frame_fifo0_wr_tag;
    wire [31:0] frame_fifo0_wr_data;
    wire        frame_fifo0_pop_valid;
    wire [3:0]  frame_fifo0_pop_tag;
    wire [31:0] frame_fifo0_pop_data;
    wire [9:0]  frame_fifo0_used_words;
    wire        frame_fifo0_empty;
    wire        frame_fifo0_full;
    wire        frame_fifo0_almost_full;
    wire [15:0] frame_fifo0_words_written;
    wire [15:0] frame_fifo0_words_popped;
    wire        frame_fifo0_write_blocked;
    wire        enc0_busy;
    wire [15:0] enc0_frames_encoded;
    wire        enc0_overflow_error;
    wire        enc0_capture_stop_req;

    wire        frame_fifo1_wr_en;
    wire [3:0]  frame_fifo1_wr_tag;
    wire [31:0] frame_fifo1_wr_data;
    wire        frame_fifo1_pop_valid;
    wire [3:0]  frame_fifo1_pop_tag;
    wire [31:0] frame_fifo1_pop_data;
    wire [9:0]  frame_fifo1_used_words;
    wire        frame_fifo1_empty;
    wire        frame_fifo1_full;
    wire        frame_fifo1_almost_full;
    wire [15:0] frame_fifo1_words_written;
    wire [15:0] frame_fifo1_words_popped;
    wire        frame_fifo1_write_blocked;
    wire        enc1_busy;
    wire [15:0] enc1_frames_encoded;
    wire        enc1_overflow_error;
    wire        enc1_capture_stop_req;

    wire        frame_fifo_pop_valid = frame_fifo_sel_sys ? frame_fifo1_pop_valid : frame_fifo0_pop_valid;
    wire [3:0]  frame_fifo_pop_tag = frame_fifo_sel_sys ? frame_fifo1_pop_tag : frame_fifo0_pop_tag;
    wire [31:0] frame_fifo_pop_data = frame_fifo_sel_sys ? frame_fifo1_pop_data : frame_fifo0_pop_data;
    wire [9:0]  frame_fifo_used_words = frame_fifo_sel_sys ? frame_fifo1_used_words : frame_fifo0_used_words;
    wire        frame_fifo_empty = frame_fifo_sel_sys ? frame_fifo1_empty : frame_fifo0_empty;
    wire        frame_fifo_full = frame_fifo_sel_sys ? frame_fifo1_full : frame_fifo0_full;
    wire        frame_fifo_almost_full = frame_fifo_sel_sys ? frame_fifo1_almost_full : frame_fifo0_almost_full;
    wire [15:0] frame_fifo_words_written = frame_fifo_sel_sys ? frame_fifo1_words_written : frame_fifo0_words_written;
    wire [15:0] frame_fifo_words_popped = frame_fifo_sel_sys ? frame_fifo1_words_popped : frame_fifo0_words_popped;
    wire        frame_fifo_write_blocked = frame_fifo0_write_blocked | frame_fifo1_write_blocked;
    wire        encoder_busy = enc0_busy | enc1_busy;
    wire [15:0] encoder_frames_encoded = frame_fifo_sel_sys ? enc1_frames_encoded : enc0_frames_encoded;
    wire        encoder_overflow_error = enc0_overflow_error | enc1_overflow_error;
    assign encoder_capture_stop_req = enc0_capture_stop_req | enc1_capture_stop_req;

    hb_replay16_frame_encoder_20260710 u_replay_encoder0 (
        .clk(sys_clk),
        .reset(sys_reset || frame_fifo_clear_req_sys),
        .enable(1'b1),
        .desc_rd_en(enc0_desc_rd_en),
        .desc0_data(ring_desc_data_flat[63:0]),
        .desc1_data(ring_desc_data_flat[127:64]),
        .desc2_data(64'd0),
        .desc3_data(64'd0),
        .desc_valid({2'b00, ring_desc_valid[1:0]}),
        .desc_empty({2'b11, ring_desc_empty[1:0]}),
        .raw0_rd_addr(enc0_raw0_rd_addr),
        .raw1_rd_addr(enc0_raw1_rd_addr),
        .raw2_rd_addr(enc0_raw2_rd_addr_unused),
        .raw3_rd_addr(enc0_raw3_rd_addr_unused),
        .raw0_rd_data(ring_raw_rd_data_flat[35:0]),
        .raw1_rd_data(ring_raw_rd_data_flat[71:36]),
        .raw2_rd_data(36'd0),
        .raw3_rd_data(36'd0),
        .rel_wr_en(enc0_rel_wr_en),
        .rel0_ch(enc0_rel0_ch),
        .rel1_ch(enc0_rel1_ch),
        .rel2_ch(),
        .rel3_ch(),
        .rel0_slot(enc0_rel0_slot),
        .rel1_slot(enc0_rel1_slot),
        .rel2_slot(),
        .rel3_slot(),
        .fifo_full(frame_fifo0_full),
        .fifo_almost_full(frame_fifo0_almost_full),
        .fifo_wr_en(frame_fifo0_wr_en),
        .fifo_wr_tag(frame_fifo0_wr_tag),
        .fifo_wr_data(frame_fifo0_wr_data),
        .busy(enc0_busy),
        .frames_encoded(enc0_frames_encoded),
        .overflow_error(enc0_overflow_error),
        .capture_stop_req(enc0_capture_stop_req)
    );

    hb_spi_frame_fifo_20260710 #(
        .ALMOST_FULL_RESERVE_WORDS(FRAME_FIFO_RESERVE_WORDS)
    ) u_frame_fifo0 (
        .clk(sys_clk),
        .reset(sys_reset || frame_fifo_clear_req_sys),
        .wr_en(frame_fifo0_wr_en),
        .wr_tag(frame_fifo0_wr_tag),
        .wr_data(frame_fifo0_wr_data),
        .pop_req(frame_fifo0_pop_req_sys),
        .pop_valid(frame_fifo0_pop_valid),
        .pop_tag(frame_fifo0_pop_tag),
        .pop_data(frame_fifo0_pop_data),
        .used_words(frame_fifo0_used_words),
        .empty(frame_fifo0_empty),
        .full(frame_fifo0_full),
        .almost_full(frame_fifo0_almost_full),
        .words_written(frame_fifo0_words_written),
        .words_popped(frame_fifo0_words_popped),
        .write_blocked(frame_fifo0_write_blocked)
    );

    hb_replay16_frame_encoder_20260710 u_replay_encoder1 (
        .clk(sys_clk),
        .reset(sys_reset || frame_fifo_clear_req_sys),
        .enable(1'b1),
        .desc_rd_en(enc1_desc_rd_en),
        .desc0_data(ring_desc_data_flat[191:128]),
        .desc1_data(ring_desc_data_flat[255:192]),
        .desc2_data(64'd0),
        .desc3_data(64'd0),
        .desc_valid({2'b00, ring_desc_valid[3:2]}),
        .desc_empty({2'b11, ring_desc_empty[3:2]}),
        .raw0_rd_addr(enc1_raw0_rd_addr),
        .raw1_rd_addr(enc1_raw1_rd_addr),
        .raw2_rd_addr(enc1_raw2_rd_addr_unused),
        .raw3_rd_addr(enc1_raw3_rd_addr_unused),
        .raw0_rd_data(ring_raw_rd_data_flat[107:72]),
        .raw1_rd_data(ring_raw_rd_data_flat[143:108]),
        .raw2_rd_data(36'd0),
        .raw3_rd_data(36'd0),
        .rel_wr_en(enc1_rel_wr_en),
        .rel0_ch(enc1_rel0_ch),
        .rel1_ch(enc1_rel1_ch),
        .rel2_ch(),
        .rel3_ch(),
        .rel0_slot(enc1_rel0_slot),
        .rel1_slot(enc1_rel1_slot),
        .rel2_slot(),
        .rel3_slot(),
        .fifo_full(frame_fifo1_full),
        .fifo_almost_full(frame_fifo1_almost_full),
        .fifo_wr_en(frame_fifo1_wr_en),
        .fifo_wr_tag(frame_fifo1_wr_tag),
        .fifo_wr_data(frame_fifo1_wr_data),
        .busy(enc1_busy),
        .frames_encoded(enc1_frames_encoded),
        .overflow_error(enc1_overflow_error),
        .capture_stop_req(enc1_capture_stop_req)
    );

    hb_spi_frame_fifo_20260710 #(
        .ALMOST_FULL_RESERVE_WORDS(FRAME_FIFO_RESERVE_WORDS)
    ) u_frame_fifo1 (
        .clk(sys_clk),
        .reset(sys_reset || frame_fifo_clear_req_sys),
        .wr_en(frame_fifo1_wr_en),
        .wr_tag(frame_fifo1_wr_tag),
        .wr_data(frame_fifo1_wr_data),
        .pop_req(frame_fifo1_pop_req_sys),
        .pop_valid(frame_fifo1_pop_valid),
        .pop_tag(frame_fifo1_pop_tag),
        .pop_data(frame_fifo1_pop_data),
        .used_words(frame_fifo1_used_words),
        .empty(frame_fifo1_empty),
        .full(frame_fifo1_full),
        .almost_full(frame_fifo1_almost_full),
        .words_written(frame_fifo1_words_written),
        .words_popped(frame_fifo1_words_popped),
        .write_blocked(frame_fifo1_write_blocked)
    );

    wire [3:0] stat_rd_ch = bus_addr[6:3];
    wire [2:0] stat_rd_field = bus_addr[2:0];
    wire [7:0] stat_rd_seq =
        stat_block_seq_flat[(stat_rd_ch * 8) +: 8];
    wire [7:0] stat_rd_run =
        stat_run_count_flat[(stat_rd_ch * 8) +: 8];
    wire [7:0] stat_rd_rle_payload_low =
        stat_rle_payload_low_flat[(stat_rd_ch * 8) +: 8];
    wire       stat_rd_rle_payload_high =
        stat_rle_payload_high[stat_rd_ch];
    wire [7:0] stat_rd_selected_payload_low =
        stat_selected_payload_low_flat[(stat_rd_ch * 8) +: 8];
    wire       stat_rd_selected_payload_high =
        stat_selected_payload_high[stat_rd_ch];
    wire       stat_rd_mode_rle =
        stat_mode_rle[stat_rd_ch];
    wire       stat_rd_block_valid =
        stat_block_valid[stat_rd_ch];
    wire [7:0] stat_rd_last_byte =
        stat_last_byte_flat[(stat_rd_ch * 8) +: 8];
    wire [6:0] stat_rd_live_count =
        stat_live_count_flat[(stat_rd_ch * 7) +: 7];

    always @* begin
        if (bus_addr[7]) begin
            case (stat_rd_field)
                3'd0: bus_rdata = stat_rd_seq;
                3'd1: bus_rdata = stat_rd_run;
                3'd2: bus_rdata = stat_rd_rle_payload_low;
                3'd3: bus_rdata = {7'd0, stat_rd_rle_payload_high};
                3'd4: bus_rdata = stat_rd_selected_payload_low;
                3'd5: bus_rdata = {5'd0, stat_rd_mode_rle, stat_rd_selected_payload_high, stat_rd_block_valid};
                3'd6: bus_rdata = stat_rd_last_byte;
                default: bus_rdata = {1'b0, stat_rd_live_count};
            endcase
        end else begin
        case (bus_addr)
            8'h00: bus_rdata = 8'ha9;
            8'h01: bus_rdata = FW_VERSION;
            8'h02: bus_rdata = scratch;
            8'h03: bus_rdata = write_count;
            8'h04: bus_rdata = read_count;
            8'h05: bus_rdata = last_addr;
            8'h06: bus_rdata = last_wdata;
            8'h08: bus_rdata = {7'd0, irq};
            8'h20: bus_rdata = {7'd0, clk_enable};
            8'h21: bus_rdata = {4'd0, pll_reset, lock_stable, pll_lock, clk_enable};
            8'h22: bus_rdata = config_tag;
            8'h23: bus_rdata = 8'hd4;
            8'h24: bus_rdata = target_rate_hz_shadow[7:0];
            8'h25: bus_rdata = target_rate_hz_shadow[15:8];
            8'h26: bus_rdata = target_rate_hz_shadow[23:16];
            8'h27: bus_rdata = target_rate_hz_shadow[31:24];
            8'h28: bus_rdata = ides_fclk_hz_shadow[7:0];
            8'h29: bus_rdata = ides_fclk_hz_shadow[15:8];
            8'h2a: bus_rdata = ides_fclk_hz_shadow[23:16];
            8'h2b: bus_rdata = ides_fclk_hz_shadow[31:24];
            8'h2c: bus_rdata = pclk_hz_shadow[7:0];
            8'h2d: bus_rdata = pclk_hz_shadow[15:8];
            8'h2e: bus_rdata = pclk_hz_shadow[23:16];
            8'h2f: bus_rdata = pclk_hz_shadow[31:24];
            8'h30: bus_rdata = {2'd0, pll_idsel};
            8'h31: bus_rdata = {2'd0, pll_fbdsel};
            8'h32: bus_rdata = CLKOUTD_SDIV_U8;
            8'h33: bus_rdata = {2'd0, pll_odsel};
            8'h34: bus_rdata = 8'd0;
            8'h35: bus_rdata = lock_stable_count[7:0];
            8'h36: bus_rdata = lock_stable_count[15:8];
            8'h37: bus_rdata = {7'd0, lock_stable_count[16]};
            8'h38: bus_rdata = pll_clkout_hz_shadow[7:0];
            8'h39: bus_rdata = pll_clkout_hz_shadow[15:8];
            8'h3a: bus_rdata = pll_clkout_hz_shadow[23:16];
            8'h3b: bus_rdata = pll_clkout_hz_shadow[31:24];
            8'h3c: bus_rdata = 8'h16;
            8'h40: bus_rdata = {5'd0, osr_mode_sys, osr_enable_sys};
            8'h41: bus_rdata = channel_enable_sys[7:0];
            8'h42: bus_rdata = channel_enable_sys[15:8];
            8'h44: bus_rdata = {3'd0, osr_mode_pclk, osr_active_pclk, clock_ready, |osr_status1};
            8'h45: bus_rdata = osr_status1;
            8'h46: bus_rdata = {6'd0, stat_pattern_sys};
            8'h50: bus_rdata = pclk_count[7:0];
            8'h51: bus_rdata = 8'd0;
            8'h52: bus_rdata = 8'd0;
            8'h53: bus_rdata = 8'd0;
            8'h54: bus_rdata = ch0_byte_count[7:0];
            8'h55: bus_rdata = 8'd0;
            8'h56: bus_rdata = 8'd0;
            8'h57: bus_rdata = 8'd0;
            8'h58: bus_rdata = total_byte_count_shadow[7:0];
            8'h59: bus_rdata = total_byte_count_shadow[15:8];
            8'h5a: bus_rdata = total_byte_count_shadow[23:16];
            8'h5b: bus_rdata = total_byte_count_shadow[31:24];
            8'h60: bus_rdata = {frame_fifo_pop_valid, frame_fifo_almost_full,
                                 frame_fifo_full, frame_fifo_empty,
                                 encoder_busy, encoder_overflow_error,
                                 |ring_slot_overrun, |ring_desc_overflow};
            8'h61: bus_rdata = frame_fifo_used_words[7:0];
            8'h62: bus_rdata = {6'd0, frame_fifo_used_words[9:8]};
            8'h63: bus_rdata = {3'd0, frame_fifo_pop_valid, frame_fifo_pop_tag};
            8'h64: bus_rdata = frame_fifo_pop_data[7:0];
            8'h65: bus_rdata = frame_fifo_pop_data[15:8];
            8'h66: bus_rdata = frame_fifo_pop_data[23:16];
            8'h67: bus_rdata = frame_fifo_pop_data[31:24];
            8'h68: bus_rdata = frame_fifo_words_written[7:0];
            8'h69: bus_rdata = frame_fifo_words_written[15:8];
            8'h6a: bus_rdata = frame_fifo_words_popped[7:0];
            8'h6b: bus_rdata = frame_fifo_words_popped[15:8];
            8'h6c: bus_rdata = encoder_frames_encoded[7:0];
            8'h6d: bus_rdata = encoder_frames_encoded[15:8];
            8'h6e: bus_rdata = {frame_fifo_sel_sys, encoder_capture_stop_req,
                                 frame_fifo_write_blocked,
                                 frame_fifo1_almost_full, frame_fifo0_almost_full,
                                 |ring_release_overflow,
                                 frame_fifo1_empty, frame_fifo0_empty};
            8'h6f: bus_rdata = {ring_desc_full, ring_desc_empty};
            8'h70: bus_rdata = stat_last_byte_flat[7:0];
            8'h71: bus_rdata = stat_last_byte_flat[15:8];
            8'h72: bus_rdata = stat_last_byte_flat[23:16];
            8'h73: bus_rdata = stat_last_byte_flat[31:24];
            8'h74: bus_rdata = stat_last_byte_flat[39:32];
            8'h75: bus_rdata = stat_last_byte_flat[47:40];
            8'h76: bus_rdata = stat_last_byte_flat[55:48];
            8'h77: bus_rdata = stat_last_byte_flat[63:56];
            8'h78: bus_rdata = stat_last_byte_flat[71:64];
            8'h79: bus_rdata = stat_last_byte_flat[79:72];
            8'h7a: bus_rdata = stat_last_byte_flat[87:80];
            8'h7b: bus_rdata = stat_last_byte_flat[95:88];
            8'h7c: bus_rdata = stat_last_byte_flat[103:96];
            8'h7d: bus_rdata = stat_last_byte_flat[111:104];
            8'h7e: bus_rdata = stat_last_byte_flat[119:112];
            8'h7f: bus_rdata = stat_last_byte_flat[127:120];
            default: bus_rdata = 8'd0;
        endcase
        end
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = ch0_valid_toggle;
    assign dbg_pin25 = osr_active_pclk;
    assign dbg_pin26 = osr_mode_pclk[1];
   assign dbg_pin27 = stat_last_byte_flat[0];
   assign dbg_pin28 = stat_last_byte_flat[16];
    assign dbg_pin29 = |osr_status1;
    assign dbg_pin30 = clock_ready;
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = pll_lock;
    assign dbg_pin44 = lock_stable;
    assign dbg_pin45 = pll_reset ^ ch0_byte_count[4];
endmodule

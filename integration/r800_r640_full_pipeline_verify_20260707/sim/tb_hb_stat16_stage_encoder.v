`timescale 1ns/1ps

module tb_hb_stat16_stage_encoder;
    localparam integer STAGE_PAGES = 4;
    localparam integer RAW_WORDS_PER_CH = 32;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg start = 1'b0;
    reg block_rle = 1'b0;
    reg [127:0] stat_rle_values =
        128'hf1_e2_d3_c4_b5_a6_97_88_79_6a_5b_4c_3d_2e_1f_00;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    reg [31:0] src_rd_data;
    reg src_rd_en_d;
    reg [3:0] src_rd_ch_d;
    reg [5:0] src_rd_word_idx_d;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire stage_drain_valid;
    wire [1:0] stage_drain_page;
    wire [8:0] stage_drain_index;
    wire [3:0] stage_drain_tag;
    wire [31:0] stage_drain_data;
    wire [15:0] stage_frames_drained;
    wire [31:0] stage_words_drained;

    wire busy;
    wire done;
    wire overflow;
    wire [15:0] channels_encoded;
    wire [15:0] frames_committed;
    wire [31:0] raw_words_read;
    wire [31:0] encoded_words;
    wire [31:0] physical_writes;
    wire [31:0] page_wait_cycles;
    wire [1:0] current_page;

    integer header_count;
    integer ch_count;
    integer raw_count;
    integer rle_count;
    integer bad_tag_count;
    integer bad_raw_data_count;
    integer expected_raw_ch;
    integer expected_rle_ch;
    integer timeout;
    integer i;

    always #4 clk = ~clk;

    hb_stat16_stage_encoder #(
        .STAGE_PAGES(STAGE_PAGES),
        .RAW_WORDS_PER_CH(RAW_WORDS_PER_CH)
    ) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .block_rle(block_rle),
        .block_slot(2'd1),
        .stat_rle_values(stat_rle_values),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data),
        .stage_page_busy(stage_page_busy),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .busy(busy),
        .done(done),
        .overflow(overflow),
        .channels_encoded(channels_encoded),
        .frames_committed(frames_committed),
        .raw_words_read(raw_words_read),
        .encoded_words(encoded_words),
        .physical_writes(physical_writes),
        .page_wait_cycles(page_wait_cycles),
        .current_page(current_page)
    );

    hb_mix32_stage_sdpb_pages #(
        .STAGE_PAGES(STAGE_PAGES)
    ) stage (
        .clk(clk),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .drain_valid(stage_drain_valid),
        .drain_page(stage_drain_page),
        .drain_index(stage_drain_index),
        .drain_tag(stage_drain_tag),
        .drain_data(stage_drain_data),
        .frames_drained(stage_frames_drained),
        .words_drained(stage_words_drained)
    );

    function [31:0] source_pattern;
        input [3:0] ch;
        input [5:0] idx;
        reg [31:0] x;
        begin
            x = {ch, idx, ch ^ idx[3:0], idx, 12'hc3a};
            source_pattern = x ^ {x[7:0], x[31:8]} ^ 32'h9e37_79b9;
        end
    endfunction

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            src_rd_data <= 32'd0;
            src_rd_en_d <= 1'b0;
            src_rd_ch_d <= 4'd0;
            src_rd_word_idx_d <= 6'd0;
        end else begin
            if (src_rd_en_d) begin
                src_rd_data <= source_pattern(src_rd_ch_d, src_rd_word_idx_d);
            end
            src_rd_en_d <= src_rd_en;
            src_rd_ch_d <= src_rd_ch;
            src_rd_word_idx_d <= src_rd_word_idx;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            header_count <= 0;
            ch_count <= 0;
            raw_count <= 0;
            rle_count <= 0;
            bad_tag_count <= 0;
            bad_raw_data_count <= 0;
        end else if (stage_drain_valid) begin
            case (stage_drain_tag)
                4'hf: header_count <= header_count + 1;
                4'h3: ch_count <= ch_count + 1;
                4'h1: begin
                    if (stage_drain_data !==
                        source_pattern(raw_count / RAW_WORDS_PER_CH,
                                       raw_count % RAW_WORDS_PER_CH)) begin
                        bad_raw_data_count <= bad_raw_data_count + 1;
                    end
                    raw_count <= raw_count + 1;
                end
                4'h2: rle_count <= rle_count + 1;
                default: bad_tag_count <= bad_tag_count + 1;
            endcase
        end
    end

    task run_case;
        input [255:0] name;
        input mode_rle;
        begin
            block_rle = mode_rle;
            reset = 1'b1;
            start = 1'b0;
            repeat (6) @(posedge clk);
            reset = 1'b0;
            repeat (2) @(posedge clk);
            @(negedge clk);
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            expected_rle_ch = mode_rle ? 16 : 0;
            expected_raw_ch = mode_rle ? 0 : 16;

            timeout = 0;
            while (((!done) || (stage_frames_drained != frames_committed)) &&
                   (timeout < 4000)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            repeat (4) @(posedge clk);

            if (timeout >= 4000) begin
                $display("FAIL %0s timeout done=%0d overflow=%0d frames=%0d drained=%0d busy=%b page_busy=%b state=%0d ch=%0d",
                         name, done, overflow, frames_committed,
                         stage_frames_drained, busy, stage_page_busy,
                         dut.state, dut.ch_idx);
                $finish(1);
            end

            if (overflow) begin
                $display("FAIL %0s overflow frames=%0d page_wait=%0d page_busy=%b",
                         name, frames_committed, page_wait_cycles, stage_page_busy);
                $finish(1);
            end

            if (channels_encoded != 16) begin
                $display("FAIL %0s channels=%0d", name, channels_encoded);
                $finish(1);
            end

            if (raw_words_read != (expected_raw_ch * RAW_WORDS_PER_CH)) begin
                $display("FAIL %0s raw_words=%0d expected=%0d",
                         name, raw_words_read,
                         expected_raw_ch * RAW_WORDS_PER_CH);
                $finish(1);
            end

            if (ch_count != 0 ||
                raw_count != (expected_raw_ch * RAW_WORDS_PER_CH) ||
                rle_count != expected_rle_ch ||
                header_count != (frames_committed * 4) ||
                bad_tag_count != 0 ||
                bad_raw_data_count != 0) begin
                $display("FAIL %0s tag counts hdr=%0d/%0d ch=%0d raw=%0d/%0d rle=%0d/%0d bad=%0d bad_raw=%0d frames=%0d",
                         name, header_count, frames_committed * 4,
                         ch_count, raw_count, expected_raw_ch * RAW_WORDS_PER_CH,
                         rle_count, expected_rle_ch, bad_tag_count,
                         bad_raw_data_count,
                         frames_committed);
                $finish(1);
            end

            if (encoded_words != (raw_count + rle_count)) begin
                $display("FAIL %0s encoded_words=%0d expected=%0d",
                         name, encoded_words, raw_count + rle_count);
                $finish(1);
            end

            $display("PASS %0s block_rle=%0d frames=%0d raw=%0d rle=%0d drained=%0d writes=%0d wait=%0d",
                     name, mode_rle, frames_committed, raw_count, rle_count,
                     stage_words_drained, physical_writes, page_wait_cycles);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("hb_ip/reports/sim/tb_hb_stat16_stage_encoder.vcd");
        $dumpvars(0, tb_hb_stat16_stage_encoder);
`endif

        run_case("block_rle", 1'b1);
        run_case("block_raw", 1'b0);

        $display("PASS tb_hb_stat16_stage_encoder");
        $finish(0);
    end
endmodule

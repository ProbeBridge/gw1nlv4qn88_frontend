`timescale 1ns/1ps

module tb_hb_stat8_mask_stage_encoder;
    localparam [7:0] MASK = 8'b1010_0101;
    localparam [63:0] VALUES = 64'hf7_e6_d5_c4_b3_a2_91_80;
    localparam [3:0] TAG_RAW = 4'h1;
    localparam [3:0] TAG_RLE = 4'h2;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg start = 1'b0;
    reg [31:0] src_rd_data = 32'd0;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire busy;
    wire done;
    wire [1:0] current_page;
    wire [8:0] payload_words;

    reg [31:0] src_d0;
    reg [3:0] captured_tag [0:255];
    reg [31:0] captured_data [0:255];
    reg [1:0] captured_page [0:255];
    reg [8:0] captured_index [0:255];
    reg [8:0] captured_commit_words [0:7];
    integer write_count;
    integer commit_count;
    integer exp_idx;
    integer ch;
    integer word_idx;

    always #5 clk = ~clk;

    hb_stat8_mask_stage_encoder #(
        .STAGE_PAGES(4),
        .RAW_WORDS_PER_CH(32),
        .SRC_READ_DELAY(3)
    ) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .block_slot(2'd0),
        .rle_mask(MASK),
        .rle_values(VALUES),
        .src_rd_en(src_rd_en),
        .src_rd_ch(src_rd_ch),
        .src_rd_slot(src_rd_slot),
        .src_rd_word_idx(src_rd_word_idx),
        .src_rd_data(src_rd_data),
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
        .current_page(current_page),
        .payload_words(payload_words)
    );

    function [31:0] raw_pattern;
        input [2:0] channel;
        input [5:0] index;
        begin
            raw_pattern = {8'hc0, channel, index, 15'h1234};
        end
    endfunction

    function [7:0] value_at;
        input integer channel;
        begin
            case (channel)
                0: value_at = VALUES[7:0];
                1: value_at = VALUES[15:8];
                2: value_at = VALUES[23:16];
                3: value_at = VALUES[31:24];
                4: value_at = VALUES[39:32];
                5: value_at = VALUES[47:40];
                6: value_at = VALUES[55:48];
                default: value_at = VALUES[63:56];
            endcase
        end
    endfunction

    function [31:0] rle_token;
        input integer channel;
        begin
            rle_token = {value_at(channel), 16'd128, 1'b0, channel[2:0], 4'h0};
        end
    endfunction

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $finish;
        end
    endtask

    always @(posedge clk) begin
        if (reset) begin
            src_d0 <= 32'd0;
            src_rd_data <= 32'd0;
            write_count <= 0;
            commit_count <= 0;
        end else begin
            if (src_rd_en) begin
                src_d0 <= raw_pattern(src_rd_ch[2:0], src_rd_word_idx);
            end
            src_rd_data <= src_d0;

            if (stage_wr_en) begin
                captured_tag[write_count] <= stage_wr_tag;
                captured_data[write_count] <= stage_wr_data;
                captured_page[write_count] <= stage_wr_page;
                captured_index[write_count] <= stage_wr_index;
                write_count <= write_count + 1;
            end

            if (stage_commit_en) begin
                captured_commit_words[commit_count] <= stage_commit_words;
                commit_count <= commit_count + 1;
            end
        end
    end

    initial begin
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait (done);
        repeat (4) @(posedge clk);

        if (write_count != 132) begin
            fail("unexpected write_count");
        end
        if (payload_words != 9'd132) begin
            fail("unexpected payload_words");
        end
        if (commit_count != 2) begin
            fail("unexpected commit_count");
        end
        if (captured_commit_words[0] != 9'd128) begin
            fail("unexpected first commit size");
        end
        if (captured_commit_words[1] != 9'd4) begin
            fail("unexpected final commit size");
        end

        exp_idx = 0;
        for (ch = 0; ch < 8; ch = ch + 1) begin
            if (MASK[ch]) begin
                if (captured_tag[exp_idx] != TAG_RLE) begin
                    fail("unexpected RLE tag");
                end
                if (captured_data[exp_idx] != rle_token(ch)) begin
                    fail("unexpected RLE token");
                end
                exp_idx = exp_idx + 1;
            end else begin
                for (word_idx = 0; word_idx < 32; word_idx = word_idx + 1) begin
                    if (captured_tag[exp_idx] != TAG_RAW) begin
                        fail("unexpected RAW tag");
                    end
                    if (captured_data[exp_idx] != raw_pattern(ch[2:0], word_idx[5:0])) begin
                        $display("RAW mismatch exp_idx=%0d ch=%0d word=%0d got=%08x exp=%08x",
                                 exp_idx, ch, word_idx,
                                 captured_data[exp_idx],
                                 raw_pattern(ch[2:0], word_idx[5:0]));
                        fail("unexpected RAW data");
                    end
                    exp_idx = exp_idx + 1;
                end
            end
        end

        if ((captured_page[127] != 2'd0) || (captured_index[127] != 9'd127)) begin
            fail("unexpected first page boundary");
        end
        if ((captured_page[128] != 2'd1) || (captured_index[128] != 9'd0)) begin
            fail("unexpected second page start");
        end

        $display("PASS tb_hb_stat8_mask_stage_encoder writes=%0d commits=%0d payload=%0d",
                 write_count, commit_count, payload_words);
        $finish;
    end

    initial begin
        repeat (2000) @(posedge clk);
        fail("timeout");
    end
endmodule

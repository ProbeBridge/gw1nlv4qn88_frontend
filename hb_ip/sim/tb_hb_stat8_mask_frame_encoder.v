`timescale 1ns/1ps

module tb_hb_stat8_mask_frame_encoder;
    localparam [7:0] MASK = 8'b1010_0101;
    localparam [63:0] VALUES = 64'hf7_e6_d5_c4_b3_a2_91_80;
    localparam [3:0] TAG_HEADER = 4'hf;
    localparam [3:0] TAG_RAW = 4'h1;
    localparam [3:0] TAG_RLE = 4'h2;
    localparam [3:0] TAG_ERROR = 4'he;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg start = 1'b0;
    reg [31:0] src_rd_data = 32'd0;
    reg fifo_almost_full = 1'b0;
    reg fifo_empty = 1'b1;

    wire src_rd_en;
    wire [3:0] src_rd_ch;
    wire [1:0] src_rd_slot;
    wire [5:0] src_rd_word_idx;
    wire fifo_wr_en;
    wire [3:0] fifo_wr_tag;
    wire [31:0] fifo_wr_data;
    wire frame_commit_en;
    wire [8:0] frame_commit_words;
    wire capture_stop_req;
    wire overflow_error;
    wire error_frame_sent;
    wire busy;
    wire done;
    wire [8:0] payload_words;
    wire [8:0] frame_words;

    reg [31:0] src_d0;
    reg [3:0] captured_tag [0:255];
    reg [31:0] captured_data [0:255];
    reg [8:0] captured_commit_words [0:7];
    integer write_count;
    integer commit_count;
    integer src_count;
    integer exp_idx;
    integer ch;
    integer word_idx;

    always #5 clk = ~clk;

    hb_stat8_mask_frame_encoder #(
        .RAW_WORDS_PER_CH(32),
        .CHANNEL_BASE(0),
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
        .fifo_almost_full(fifo_almost_full),
        .fifo_empty(fifo_empty),
        .fifo_wr_en(fifo_wr_en),
        .fifo_wr_tag(fifo_wr_tag),
        .fifo_wr_data(fifo_wr_data),
        .frame_commit_en(frame_commit_en),
        .frame_commit_words(frame_commit_words),
        .capture_stop_req(capture_stop_req),
        .overflow_error(overflow_error),
        .error_frame_sent(error_frame_sent),
        .busy(busy),
        .done(done),
        .payload_words(payload_words),
        .frame_words(frame_words)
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

    function [31:0] header_word;
        input [2:0] channel;
        input [2:0] frame_type;
        input [8:0] words;
        input mode_rle;
        begin
            header_word = {8'hf8, 1'b0, channel, frame_type, words,
                           7'd0, mode_rle};
        end
    endfunction

    function [31:0] error_word;
        input [8:0] needed;
        input [8:0] space;
        begin
            error_word = {8'hee, 4'd0, 2'd0, needed, space};
        end
    endfunction

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $finish;
        end
    endtask

    task clear_counts;
        begin
            write_count = 0;
            commit_count = 0;
            src_count = 0;
        end
    endtask

    task pulse_reset;
        begin
            reset = 1'b1;
            start = 1'b0;
            fifo_almost_full = 1'b0;
            fifo_empty = 1'b1;
            repeat (5) @(posedge clk);
            clear_counts();
            reset = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    always @(posedge clk) begin
        if (reset) begin
            src_d0 <= 32'd0;
            src_rd_data <= 32'd0;
        end else begin
            if (src_rd_en) begin
                src_d0 <= raw_pattern(src_rd_ch[2:0], src_rd_word_idx);
                src_count <= src_count + 1;
            end
            src_rd_data <= src_d0;

            if (fifo_wr_en) begin
                captured_tag[write_count] <= fifo_wr_tag;
                captured_data[write_count] <= fifo_wr_data;
                write_count <= write_count + 1;
            end

            if (frame_commit_en) begin
                captured_commit_words[commit_count] <= frame_commit_words;
                commit_count <= commit_count + 1;
            end
        end
    end

    initial begin
        pulse_reset();
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait (done);
        repeat (4) @(posedge clk);

        if (write_count != 140) begin
            fail("unexpected normal write_count");
        end
        if (payload_words != 9'd132) begin
            fail("unexpected normal payload_words");
        end
        if (frame_words != 9'd140) begin
            fail("unexpected normal frame_words");
        end
        if (commit_count != 8) begin
            fail("unexpected normal commit_count");
        end

        exp_idx = 0;
        for (ch = 0; ch < 8; ch = ch + 1) begin
            if (MASK[ch]) begin
                if (captured_commit_words[ch] != 9'd2) begin
                    fail("unexpected normal RLE commit size");
                end
                if ((captured_tag[exp_idx] != TAG_HEADER) ||
                    (captured_data[exp_idx] != header_word(ch[2:0], 3'd0, 9'd1, 1'b1))) begin
                    fail("unexpected normal RLE header");
                end
                exp_idx = exp_idx + 1;
                if (captured_tag[exp_idx] != TAG_RLE) begin
                    fail("unexpected normal RLE tag");
                end
                if (captured_data[exp_idx] != rle_token(ch)) begin
                    fail("unexpected normal RLE token");
                end
                exp_idx = exp_idx + 1;
            end else begin
                if (captured_commit_words[ch] != 9'd33) begin
                    fail("unexpected normal RAW commit size");
                end
                if ((captured_tag[exp_idx] != TAG_HEADER) ||
                    (captured_data[exp_idx] != header_word(ch[2:0], 3'd0, 9'd32, 1'b0))) begin
                    fail("unexpected normal RAW header");
                end
                exp_idx = exp_idx + 1;
                for (word_idx = 0; word_idx < 32; word_idx = word_idx + 1) begin
                    if (captured_tag[exp_idx] != TAG_RAW) begin
                        fail("unexpected normal RAW tag");
                    end
                    if (captured_data[exp_idx] != raw_pattern(ch[2:0], word_idx[5:0])) begin
                        fail("unexpected normal RAW data");
                    end
                    exp_idx = exp_idx + 1;
                end
            end
        end

        pulse_reset();
        fifo_almost_full = 1'b1;
        fifo_empty = 1'b0;
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        repeat (8) @(posedge clk);
        if (!capture_stop_req || !overflow_error) begin
            fail("overflow did not request capture stop");
        end
        if (write_count != 0) begin
            fail("overflow wrote before drain");
        end
        if (src_count != 0) begin
            fail("overflow read raw data");
        end

        fifo_almost_full = 1'b0;
        fifo_empty = 1'b1;
        wait (done);
        repeat (4) @(posedge clk);

        if (!error_frame_sent) begin
            fail("error frame not sent");
        end
        if (write_count != 2) begin
            fail("unexpected error write_count");
        end
        if (commit_count != 1) begin
            fail("unexpected error commit_count");
        end
        if (captured_commit_words[0] != 9'd2) begin
            fail("unexpected error commit size");
        end
        if ((captured_tag[0] != TAG_HEADER) ||
            (captured_data[0] != header_word(3'd0, 3'd7, 9'd1, 1'b0))) begin
            fail("unexpected error header");
        end
        if ((captured_tag[1] != TAG_ERROR) ||
            (captured_data[1] != error_word(9'd2, 9'b000000001))) begin
            fail("unexpected error payload");
        end

        $display("PASS tb_hb_stat8_mask_frame_encoder normal_writes=140 error_writes=2");
        $finish;
    end

    initial begin
        repeat (3000) @(posedge clk);
        fail("timeout");
    end
endmodule

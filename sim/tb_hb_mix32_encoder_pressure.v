`timescale 1ns/1ps

module tb_hb_mix32_encoder_pressure;
`ifndef STAGE_PAGES
    localparam integer STAGE_PAGES = 4;
`else
    localparam integer STAGE_PAGES = `STAGE_PAGES;
`endif
    localparam integer FRAME_INPUT_WORDS = (STAGE_PAGES == 2) ? 192 : 96;
    localparam integer TOTAL_WORDS = 512;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg in_valid = 1'b0;
    reg [31:0] in_data = 32'd0;
    reg [3:0] in_ch = 4'd0;
    reg in_last = 1'b0;

    wire in_ready;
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
    wire done;
    wire overflow;
    wire [31:0] input_words;
    wire [31:0] payload_words;
    wire [31:0] stage_words;
    wire [15:0] frames_committed;
    wire [2:0] max_queue_level;
    wire [1:0] current_page;

    integer cycle_count;
    integer stall_count;
    integer i;
    integer timeout;

    hb_mix32_encoder_core #(
        .STAGE_PAGES(STAGE_PAGES),
        .FRAME_INPUT_WORDS(FRAME_INPUT_WORDS)
    ) dut (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_ch(in_ch),
        .in_last(in_last),
        .stage_page_busy(stage_page_busy),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .done(done),
        .overflow(overflow),
        .input_words(input_words),
        .payload_words(payload_words),
        .stage_words(stage_words),
        .frames_committed(frames_committed),
        .max_queue_level(max_queue_level),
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

    always #4 clk = ~clk;

    always @(posedge clk) begin
        if (reset) begin
            cycle_count <= 0;
        end else begin
            cycle_count <= cycle_count + 1;
        end
    end

    function [31:0] make_word;
        input integer pattern;
        input integer idx;
        begin
            case (pattern)
                0: make_word = 32'h0102_0304 ^ (idx * 32'h0011_0101);
                1: make_word = 32'h0000_0000;
                2: make_word = idx[0] ? 32'hffff_ffff : 32'h0000_0000;
                3: begin
                    if (idx[2:0] == 3'd7) begin
                        make_word = 32'h1020_3040 ^ (idx * 32'h0001_0101);
                    end else begin
                        make_word = 32'h5555_5555;
                    end
                end
                default: make_word = idx[0] ? 32'haaaa_aaaa : 32'h5555_5555;
            endcase
        end
    endfunction

    function [3:0] make_ch;
        input integer pattern;
        input integer idx;
        begin
            if (pattern == 4) begin
                make_ch = idx[3:0];
            end else begin
                make_ch = 4'd0;
            end
        end
    endfunction

    task reset_dut;
        begin
            in_valid = 1'b0;
            in_data = 32'd0;
            in_ch = 4'd0;
            in_last = 1'b0;
            reset = 1'b1;
            repeat (6) @(posedge clk);
            reset = 1'b0;
            repeat (2) @(posedge clk);
            stall_count = 0;
        end
    endtask

    task send_word;
        input [31:0] data;
        input [3:0] ch;
        input last;
        begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data = data;
            in_ch = ch;
            in_last = last;
            while (!in_ready) begin
                @(negedge clk);
                stall_count = stall_count + 1;
            end
            @(negedge clk);
            in_valid = 1'b0;
            in_last = 1'b0;
        end
    endtask

    task run_case;
        input [255:0] name;
        input integer pattern;
        begin
            reset_dut();
            for (i = 0; i < TOTAL_WORDS; i = i + 1) begin
                send_word(make_word(pattern, i), make_ch(pattern, i), i == (TOTAL_WORDS - 1));
            end

            timeout = 0;
            while ((!done || (stage_frames_drained != frames_committed)) && (timeout < 3000)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (timeout >= 3000) begin
                $display("FAIL %0s timeout done=%0d overflow=%0d frames=%0d drained=%0d input=%0d",
                    name, done, overflow, frames_committed, stage_frames_drained, input_words);
                $finish(1);
            end
            if (overflow) begin
                $display("FAIL %0s overflow input=%0d payload=%0d stage=%0d frames=%0d drained=%0d maxq=%0d",
                    name, input_words, payload_words, stage_words, frames_committed,
                    stage_frames_drained, max_queue_level);
                $finish(1);
            end
            if (input_words != TOTAL_WORDS) begin
                $display("FAIL %0s input_words=%0d expected=%0d", name, input_words, TOTAL_WORDS);
                $finish(1);
            end

            $display("PASS %0s pages=%0d input=%0d payload=%0d stage=%0d frames=%0d drained=%0d maxq=%0d stalls=%0d cycles=%0d",
                name, STAGE_PAGES, input_words, payload_words, stage_words,
                frames_committed, stage_frames_drained, max_queue_level,
                stall_count, cycle_count);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/hb_mix32_encoder_pressure/tb_hb_mix32_encoder_pressure.vcd");
        $dumpvars(0, tb_hb_mix32_encoder_pressure);
`endif
        reset_dut();
        run_case("raw_random", 0);
        run_case("const_zero", 1);
        run_case("word_runs", 2);
        run_case("mixed_run_raw", 3);
        run_case("channel_interleave", 4);
        $display("PASS tb_hb_mix32_encoder_pressure");
        $finish(0);
    end
endmodule

`timescale 1ns/1ps

module tb_la_tile_hybrid_encoder16;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg enable = 1'b0;
    reg fixed2_mode = 1'b0;
    reg [127:0] channel_major = 128'd0;
    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire capture_active;
    wire encoder_busy;
    wire [15:0] tile_seq;
    wire [9:0] out_fifo_level;

    reg [15:0] words [0:4095];
    integer word_count = 0;
    integer i;
    integer ch;
    integer saw_edge_ch4;
    integer saw_raw_group0;
    integer saw_fixed_header;
    integer saw_fixed_payload;

    la_tile_hybrid_encoder16 dut (
        .clk(clk),
        .reset(reset),
        .enable(enable),
        .fixed2_mode(fixed2_mode),
        .fixed_ch0(4'd0),
        .fixed_ch1(4'd1),
        .fixed_mask(16'h0003),
        .channel_major(channel_major),
        .out_ready(1'b1),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy),
        .tile_seq(tile_seq),
        .out_fifo_level(out_fifo_level)
    );

    always #4 clk = ~clk;

    always @(posedge clk) begin
        if (out_valid) begin
            words[word_count] <= out_data;
            word_count <= word_count + 1;
        end
    end

    task clear_words;
        begin
            word_count = 0;
            for (i = 0; i < 4096; i = i + 1) begin
                words[i] = 16'd0;
            end
        end
    endtask

    task apply_reset;
        begin
            enable = 1'b0;
            channel_major = 128'd0;
            reset = 1'b1;
            repeat (5) @(posedge clk);
            reset = 1'b0;
            repeat (3) @(posedge clk);
        end
    endtask

    task set_hybrid_frame;
        input integer frame_idx;
        begin
            channel_major = 128'd0;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                channel_major[ch * 8 +: 8] = 8'h00;
            end

            channel_major[0 * 8 +: 8] = 8'haa;
            if (frame_idx >= 10) begin
                channel_major[4 * 8 +: 8] = 8'hff;
            end
        end
    endtask

    task set_fixed_frame;
        input integer frame_idx;
        begin
            channel_major = 128'd0;
            channel_major[0 * 8 +: 8] = frame_idx[7:0];
            channel_major[1 * 8 +: 8] = frame_idx[7:0] ^ 8'h80;
        end
    endtask

    task wait_idle;
        integer guard;
        begin
            guard = 0;
            while ((encoder_busy || out_valid || (out_fifo_level != 10'd0)) && guard < 4000) begin
                @(posedge clk);
                guard = guard + 1;
            end
            if (guard >= 4000) begin
                $display("FAIL wait_idle timeout state=%0d fifo=%0d overflow=%0d words=%0d", dut.pkt_state, out_fifo_level, overflow, word_count);
                $finish(1);
            end
        end
    endtask

    task run_hybrid_tile;
        begin
            fixed2_mode = 1'b0;
            clear_words();
            apply_reset();

            enable = 1'b1;
            @(negedge clk);
            for (i = 0; i < 32; i = i + 1) begin
                set_hybrid_frame(i);
                @(posedge clk);
                @(negedge clk);
            end
            enable = 1'b0;
            channel_major = 128'd0;
            wait_idle();

            if (overflow) begin
                $display("FAIL hybrid overflow");
                $finish(1);
            end
            if (word_count < 80) begin
                $display("FAIL hybrid too few words count=%0d desc_valid=%b pkt_state=%0d cap_frame=%0d tile_seq=%0d fifo=%0d overflow=%0d",
                    word_count, dut.desc_valid, dut.pkt_state, dut.cap_frame, tile_seq, out_fifo_level, overflow);
                $finish(1);
            end
            if (words[0] != 16'h7a10 || words[1] != 16'h0000 || words[2] != 16'h2010 || words[3] != 16'hfff0) begin
                $display("FAIL hybrid header words0..3=%h %h %h %h count=%0d",
                    words[0], words[1], words[2], words[3], word_count);
                $finish(1);
            end

            saw_edge_ch4 = 0;
            saw_raw_group0 = 0;
            for (i = 0; i < word_count; i = i + 1) begin
                if (words[i] == 16'h4450) begin
                    saw_edge_ch4 = 1;
                end
                if (words[i] == 16'h00aa) begin
                    saw_raw_group0 = 1;
                end
            end
            if (!saw_edge_ch4 || !saw_raw_group0) begin
                $display("FAIL hybrid missing edge/raw edge=%0d raw=%0d count=%0d", saw_edge_ch4, saw_raw_group0, word_count);
                $finish(1);
            end
            $display("PASS hybrid_tile words=%0d edge_ch4=%0d raw_group0=%0d", word_count, saw_edge_ch4, saw_raw_group0);
        end
    endtask

    task run_fixed2;
        begin
            fixed2_mode = 1'b1;
            clear_words();
            apply_reset();

            enable = 1'b1;
            @(negedge clk);
            for (i = 0; i < 40; i = i + 1) begin
                set_fixed_frame(i);
                @(posedge clk);
                @(negedge clk);
            end
            enable = 1'b0;
            repeat (4) @(posedge clk);
            wait_idle();

            saw_fixed_header = (words[0] == 16'hf0b2) &&
                               (words[1] == 16'hf101) &&
                               (words[2] == 16'h0003) &&
                               (words[3] == 16'd32);
            saw_fixed_payload = 0;
            for (i = 4; i < word_count; i = i + 1) begin
                if (words[i][15] == 1'b1) begin
                    saw_fixed_payload = 1;
                end
            end
            if (!saw_fixed_header || !saw_fixed_payload || (words[word_count - 1] != 16'hf0e0)) begin
                $display("FAIL fixed2 header=%0d payload=%0d last=%h count=%0d",
                    saw_fixed_header, saw_fixed_payload, words[word_count - 1], word_count);
                $finish(1);
            end
            $display("PASS fixed2 words=%0d", word_count);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/tile_hybrid_encoder16/tb_la_tile_hybrid_encoder16.vcd");
        $dumpvars(0, tb_la_tile_hybrid_encoder16);
`endif
        run_hybrid_tile();
        run_fixed2();
        $display("PASS tb_la_tile_hybrid_encoder16");
        $finish;
    end
endmodule

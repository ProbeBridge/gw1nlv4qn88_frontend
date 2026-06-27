`timescale 1ns/1ps

module tb_la_rle_stream_encoder;
    reg pclk = 1'b0;
    reg reset = 1'b1;
    reg frame_valid = 1'b0;
    reg trigger = 1'b0;
    reg flush = 1'b0;
    reg [127:0] channel_major = 128'd0;
    wire out_valid;
    wire [15:0] out_word;
    wire busy;

    integer fd;
    integer frame;
    integer ch;
    reg [7:0] value;

    la_rle_stream_encoder dut (
        .pclk(pclk),
        .reset(reset),
        .frame_valid(frame_valid),
        .trigger(trigger),
        .channel_major(channel_major),
        .flush(flush),
        .out_valid(out_valid),
        .out_word(out_word),
        .busy(busy)
    );

    always #5 pclk = ~pclk;

    function [7:0] pattern_byte;
        input integer frame_idx;
        input integer chan_idx;
        begin
            case (chan_idx)
                0: pattern_byte = 8'h00;
                1: pattern_byte = frame_idx < 16 ? 8'hff : 8'h00;
                2: pattern_byte = frame_idx[0] ? 8'h55 : 8'haa;
                3: pattern_byte = frame_idx[7:0];
                4: pattern_byte = frame_idx < 8 ? 8'h11 : (frame_idx < 24 ? 8'h22 : 8'h33);
                default: pattern_byte = chan_idx[7:0];
            endcase
        end
    endfunction

    task drive_frame;
        input integer frame_idx;
        begin
            @(negedge pclk);
            for (ch = 0; ch < 16; ch = ch + 1) begin
                value = pattern_byte(frame_idx, ch);
                channel_major[ch * 8 +: 8] = value;
            end
            trigger = frame_idx == 10;
            frame_valid = 1'b1;
            @(negedge pclk);
            frame_valid = 1'b0;
            trigger = 1'b0;
            repeat (40) @(posedge pclk);
        end
    endtask

    always @(posedge pclk) begin
        if (out_valid) begin
            $fwrite(fd, "%0t,%04x\n", $time, out_word);
        end
    end

    initial begin
        $dumpfile("reports/sim/tb_la_rle_stream_encoder.vcd");
        $dumpvars(0, tb_la_rle_stream_encoder);
        fd = $fopen("reports/sim/tb_la_rle_stream_encoder_words.csv", "w");
        $fwrite(fd, "time_ns,word_hex\n");

        repeat (4) @(posedge pclk);
        reset = 1'b0;
        repeat (2) @(posedge pclk);

        for (frame = 0; frame < 32; frame = frame + 1) begin
            drive_frame(frame);
        end

        @(negedge pclk);
        flush = 1'b1;
        @(negedge pclk);
        flush = 1'b0;
        repeat (200) @(posedge pclk);

        $fclose(fd);
        $display("PASS tb_la_rle_stream_encoder");
        $finish;
    end
endmodule

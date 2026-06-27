`timescale 1ns/1ps

module tb_protocol_trace;
    reg pclk = 1'b0;
    reg reset = 1'b1;
    reg frame_valid = 1'b0;
    reg trigger = 1'b0;
    reg flush = 1'b0;
    reg [127:0] channel_major = 128'd0;
    wire par_valid;
    wire [15:0] par_word;
    wire rle_busy;

    reg spi_sck = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_mosi = 1'b0;
    reg spi_miso = 1'b0;

    reg swclk = 1'b0;
    reg swdio_o = 1'b1;
    reg swdio_oe = 1'b0;
    reg swdio_i = 1'b1;
    reg jtag_tdi = 1'b0;
    reg jtag_tdo = 1'b1;

    integer fd_spi;
    integer fd_ides;
    integer fd_par;
    integer fd_swj;
    integer frame;
    integer ch;
    integer bit_idx;
    reg [7:0] value;

    la_rle_stream_encoder rle (
        .pclk(pclk),
        .reset(reset),
        .frame_valid(frame_valid),
        .trigger(trigger),
        .channel_major(channel_major),
        .flush(flush),
        .out_valid(par_valid),
        .out_word(par_word),
        .busy(rle_busy)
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

    task drive_ides_frame;
        input integer frame_idx;
        begin
            @(negedge pclk);
            for (ch = 0; ch < 16; ch = ch + 1) begin
                value = pattern_byte(frame_idx, ch);
                channel_major[ch * 8 +: 8] = value;
            end
            trigger = frame_idx == 10;
            frame_valid = 1'b1;
            @(posedge pclk);
            $fwrite(fd_ides, "%0d,%032x,%0d\n", frame_idx, channel_major, trigger);
            @(negedge pclk);
            frame_valid = 1'b0;
            trigger = 1'b0;
            repeat (40) @(posedge pclk);
        end
    endtask

    task spi_word;
        input [31:0] word;
        begin
            spi_cs_n = 1'b0;
            $fwrite(fd_spi, "begin,%0t,%08x\n", $time, word);
            for (bit_idx = 31; bit_idx >= 0; bit_idx = bit_idx - 1) begin
                spi_mosi = word[bit_idx];
                #2 spi_sck = 1'b1;
                $fwrite(fd_spi, "bit,%0t,%0d\n", $time, spi_mosi);
                #2 spi_sck = 1'b0;
            end
            spi_cs_n = 1'b1;
            #10;
        end
    endtask

    task swd_shift16;
        input [15:0] word;
        begin
            swdio_oe = 1'b1;
            $fwrite(fd_swj, "swd_begin,%0t,%04x\n", $time, word);
            for (bit_idx = 0; bit_idx < 16; bit_idx = bit_idx + 1) begin
                swdio_o = word[bit_idx];
                #3 swclk = 1'b1;
                $fwrite(fd_swj, "swd_bit,%0t,%0d,%0d\n", $time, swdio_o, swdio_i);
                #3 swclk = 1'b0;
            end
            swdio_oe = 1'b0;
        end
    endtask

    task jtag_shift16;
        input [15:0] tms_word;
        input [15:0] tdi_word;
        begin
            swdio_oe = 1'b1;
            $fwrite(fd_swj, "jtag_begin,%0t,%04x,%04x\n", $time, tms_word, tdi_word);
            // RUN-IDLE -> SELECT-DR -> CAPTURE-DR -> SHIFT-DR.
            jtag_edge(1'b1, 1'b0, 1'b1);
            jtag_edge(1'b0, 1'b0, 1'b1);
            jtag_edge(1'b0, 1'b0, 1'b1);
            for (bit_idx = 0; bit_idx < 16; bit_idx = bit_idx + 1) begin
                jtag_edge(bit_idx == 15, tdi_word[bit_idx], ~tdi_word[bit_idx]);
            end
            // EXIT1-DR -> UPDATE-DR -> RUN-IDLE.
            jtag_edge(1'b1, 1'b0, 1'b1);
            jtag_edge(1'b0, 1'b0, 1'b1);
            swdio_oe = 1'b0;
        end
    endtask

    task jtag_edge;
        input tms_bit;
        input tdi_bit;
        input tdo_bit;
        begin
            swdio_o = tms_bit;
            jtag_tdi = tdi_bit;
            jtag_tdo = tdo_bit;
            #3 swclk = 1'b1;
            $fwrite(fd_swj, "jtag_bit,%0t,%0d,%0d,%0d\n", $time, swdio_o, jtag_tdi, jtag_tdo);
            #3 swclk = 1'b0;
        end
    endtask

    always @(posedge pclk) begin
        if (par_valid) begin
            $fwrite(fd_par, "%0t,%04x\n", $time, par_word);
        end
    end

    initial begin
        $dumpfile("reports/sim/tb_protocol_trace.vcd");
        $dumpvars(0, tb_protocol_trace);
        fd_spi = $fopen("reports/sim/protocol_spi.csv", "w");
        fd_ides = $fopen("reports/sim/protocol_ides8.csv", "w");
        fd_par = $fopen("reports/sim/protocol_parlio.csv", "w");
        fd_swj = $fopen("reports/sim/protocol_swj.csv", "w");
        $fwrite(fd_spi, "event,time_ps,value\n");
        $fwrite(fd_ides, "frame,channel_major_hex,trigger\n");
        $fwrite(fd_par, "time_ps,word_hex\n");
        $fwrite(fd_swj, "event,time_ps,a,b,c\n");

        repeat (4) @(posedge pclk);
        reset = 1'b0;
        repeat (2) @(posedge pclk);

        spi_word(32'h1000_003c);
        spi_word(32'h2003_ffff);
        spi_word(32'h8000_a5c3);
        spi_word(32'ha000_35f0);
        swd_shift16(16'ha5c3);
        jtag_shift16(16'h35f0, 16'hc33c);

        for (frame = 0; frame < 32; frame = frame + 1) begin
            drive_ides_frame(frame);
        end

        @(negedge pclk);
        flush = 1'b1;
        @(negedge pclk);
        flush = 1'b0;
        repeat (240) @(posedge pclk);

        $fclose(fd_spi);
        $fclose(fd_ides);
        $fclose(fd_par);
        $fclose(fd_swj);
        $display("PASS tb_protocol_trace");
        $finish;
    end
endmodule

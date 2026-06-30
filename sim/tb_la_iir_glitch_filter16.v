`timescale 1ns/1ps

module tb_la_iir_glitch_filter16;
    reg pclk = 1'b0;
    reg reset = 1'b1;
    reg enable = 1'b0;
    reg [127:0] channel_major_in = 128'd0;
    reg [31:0] rate_sel_flat = 32'd0;
    wire [127:0] channel_major_out;

    integer fd;
    integer cycle = 0;

    la_iir_glitch_filter16 dut (
        .pclk(pclk),
        .reset(reset),
        .enable(enable),
        .channel_major_in(channel_major_in),
        .rate_sel_flat(rate_sel_flat),
        .channel_major_out(channel_major_out)
    );

    always #4 pclk = ~pclk;

    function [7:0] get_out;
        input integer ch;
        begin
            get_out = channel_major_out[ch * 8 +: 8];
        end
    endfunction

    task set_ch;
        input integer ch;
        input [7:0] value;
        begin
            channel_major_in[ch * 8 +: 8] = value;
        end
    endtask

    task set_rate;
        input integer ch;
        input [1:0] value;
        begin
            rate_sel_flat[ch * 2 +: 2] = value;
        end
    endtask

    task tick;
        input [7:0] ch0;
        input [7:0] ch1;
        input [7:0] ch2;
        input [7:0] ch3;
        begin
            set_ch(0, ch0);
            set_ch(1, ch1);
            set_ch(2, ch2);
            set_ch(3, ch3);
            @(posedge pclk);
            #1;
            $fwrite(fd, "%0d,%02x,%02x,%02x,%02x,%02x,%02x,%02x,%02x\n",
                    cycle, ch0, get_out(0), ch1, get_out(1), ch2, get_out(2), ch3, get_out(3));
            cycle = cycle + 1;
        end
    endtask

    task expect_eq;
        input integer ch;
        input [7:0] expected;
        input [255:0] label;
        begin
            if (get_out(ch) !== expected) begin
                $display("FAIL %0s ch%0d expected=%02x got=%02x cycle=%0d",
                         label, ch, expected, get_out(ch), cycle);
                $finish(1);
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/iir_glitch_filter/tb_la_iir_glitch_filter16.vcd");
        $dumpvars(0, tb_la_iir_glitch_filter16);
`endif

        fd = $fopen("reports/sim/iir_glitch_filter/iir_glitch_filter.csv", "w");
        $fwrite(fd, "cycle,ch0_in,ch0_out,ch1_in,ch1_out,ch2_in,ch2_out,ch3_in,ch3_out\n");

        set_rate(0, 2'd3); // 125 MS/s, one 8-sample IIR window per pclk.
        set_rate(1, 2'd2); // 250 MS/s, two 4-sample IIR windows per pclk.
        set_rate(2, 2'd1); // 500 MS/s, four 2-sample IIR windows per pclk.
        set_rate(3, 2'd0); // 1 GS/s raw pass-through.

        repeat (4) @(posedge pclk);
        reset = 1'b0;
        enable = 1'b1;

        tick(8'h00, 8'h00, 8'h00, 8'ha5);
        expect_eq(0, 8'h00, "init low");
        expect_eq(1, 8'h00, "init low");
        expect_eq(2, 8'h00, "init low");
        expect_eq(3, 8'ha5, "raw pass-through init");

        tick(8'h01, 8'h01, 8'h01, 8'h3c);
        expect_eq(0, 8'h00, "125m one-sample high glitch rejected");
        expect_eq(3, 8'h3c, "raw pass-through");

        tick(8'h80, 8'h08, 8'h40, 8'hc3);
        expect_eq(0, 8'h00, "125m shifted high glitch rejected");
        expect_eq(3, 8'hc3, "raw pass-through");

        tick(8'hff, 8'hff, 8'hff, 8'h5a);
        expect_eq(0, 8'h00, "125m first stable-high window below threshold");
        tick(8'hff, 8'hff, 8'hff, 8'h96);
        expect_eq(0, 8'hff, "125m stable high accepted");
        expect_eq(1, 8'hf0, "250m stable high partial threshold crossing");
        expect_eq(2, 8'hc0, "500m stable high partial threshold crossing");
        tick(8'hff, 8'hff, 8'hff, 8'h87);
        expect_eq(0, 8'hff, "125m stable high held");
        expect_eq(1, 8'hff, "250m stable high accepted");
        expect_eq(2, 8'hff, "500m stable high accepted");

        tick(8'h7f, 8'hf7, 8'hdf, 8'h69);
        expect_eq(0, 8'hff, "125m one-sample low glitch rejected");
        expect_eq(3, 8'h69, "raw pass-through");

        tick(8'h00, 8'h00, 8'h00, 8'h12);
        expect_eq(0, 8'hff, "125m first stable-low window still high");
        tick(8'h00, 8'h00, 8'h00, 8'h34);
        expect_eq(0, 8'h00, "125m stable low accepted");
        expect_eq(1, 8'h0f, "250m stable low partial threshold crossing");
        expect_eq(2, 8'h3f, "500m stable low partial threshold crossing");
        expect_eq(3, 8'h34, "raw pass-through");

        tick(8'h00, 8'h00, 8'h00, 8'h56);
        expect_eq(0, 8'h00, "125m stable low held");
        expect_eq(1, 8'h00, "250m stable low accepted");
        expect_eq(2, 8'h00, "500m stable low accepted");
        expect_eq(3, 8'h56, "raw pass-through");

        $fclose(fd);
        $display("PASS tb_la_iir_glitch_filter16 cycles=%0d", cycle);
        $finish;
    end
endmodule

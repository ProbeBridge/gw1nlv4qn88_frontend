`timescale 1ns/1ps

module tb_la_sample_to_channel_major;
    reg          pclk;
    reg          reset;
    reg  [127:0] sample_major;
    wire [127:0] channel_major;

    integer frame;
    integer ch;
    integer bit_idx;
    integer errors;
    reg [127:0] expected;

    la_sample_to_channel_major dut (
        .pclk(pclk),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    initial begin
        pclk = 1'b0;
        forever #5 pclk = ~pclk;
    end

    task build_expected;
        begin
            expected = 128'd0;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                    expected[ch * 8 + bit_idx] = sample_major[bit_idx * 16 + ch];
                end
            end
        end
    endtask

    task check_vector;
        input [127:0] vector;
        begin
            sample_major = vector;
            build_expected();
            @(posedge pclk);
            #1;
            if (channel_major !== expected) begin
                $display("FAIL sample_major=%032x expected=%032x got=%032x",
                         sample_major, expected, channel_major);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        sample_major = 128'd0;
        reset = 1'b1;
        repeat (2) @(posedge pclk);
        reset = 1'b0;

        check_vector(128'h0000_0000_0000_0000_0000_0000_0000_0000);
        check_vector(128'hffff_ffff_ffff_ffff_ffff_ffff_ffff_ffff);
        check_vector(128'h0123_4567_89ab_cdef_fedc_ba98_7654_3210);
        check_vector(128'h8040_2010_0804_0201_7f3f_1f0f_0703_0100);

        for (frame = 0; frame < 128; frame = frame + 1) begin
            check_vector({$random, $random, $random, $random});
        end

        if (errors == 0) begin
            $display("PASS la_sample_to_channel_major");
        end else begin
            $display("FAIL errors=%0d", errors);
        end
        $finish;
    end
endmodule

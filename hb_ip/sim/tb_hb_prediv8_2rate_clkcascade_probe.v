`timescale 1ns/1ps

module tb_hb_prediv8_2rate_clkcascade_probe;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b1;
    reg [15:0] la_din_p = 16'h1357;
    wire [7:0] status;

    always #10 osc_50m = ~osc_50m;

    always @(posedge osc_50m) begin
        la_din_p <= {la_din_p[14:0],
                     la_din_p[15] ^ la_din_p[12] ^
                     la_din_p[3] ^ 1'b1};
    end

    hb_prediv8_2rate_clkcascade_r800_pr_top dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .status(status)
    );

    initial begin
        repeat (30) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (5) @(posedge osc_50m);
        reset_n = 1'b1;

        repeat (32000) @(posedge osc_50m);

        if (dut.wr_blocks0 < 16'd8 || dut.wr_blocks1 < 16'd8 ||
            dut.wr_blocks2 < 16'd2 || dut.wr_blocks3 < 16'd2) begin
            $display("FAIL writer blocks fast=%0d/%0d slow=%0d/%0d releases=%0d status=%02x",
                     dut.wr_blocks0, dut.wr_blocks1,
                     dut.wr_blocks2, dut.wr_blocks3,
                     dut.release_count, status);
            $finish(1);
        end

        if (dut.release_count < 16'd16) begin
            $display("FAIL releases too low: %0d", dut.release_count);
            $finish(1);
        end

        if (status === 8'hxx) begin
            $display("FAIL status unknown");
            $finish(1);
        end

        $display("PASS tb_hb_prediv8_2rate_clkcascade_probe_r800 blocks=%0d/%0d/%0d/%0d releases=%0d status=%02x",
                 dut.wr_blocks0, dut.wr_blocks1,
                 dut.wr_blocks2, dut.wr_blocks3,
                 dut.release_count, status);
        $finish;
    end

    initial begin
        repeat (200000) @(posedge osc_50m);
        $display("FAIL timeout");
        $finish(1);
    end
endmodule

`timescale 1ns/1ps

module tb_hb_prediv8_global_profile_probe;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b1;
    reg [15:0] la_din_p = 16'h2468;
    wire [7:0] fast_status;
    wire [7:0] slow_status;

    always #10 osc_50m = ~osc_50m;

    always @(posedge osc_50m) begin
        la_din_p <= {la_din_p[14:0],
                     la_din_p[15] ^ la_din_p[11] ^
                     la_din_p[4] ^ 1'b1};
    end

    hb_prediv8_global_fast_pr_top dut_fast (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .status(fast_status)
    );

    hb_prediv8_global_slow_pr_top dut_slow (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p ^ 16'ha55a),
        .status(slow_status)
    );

    initial begin
        repeat (30) @(posedge osc_50m);
        reset_n = 1'b0;
        repeat (5) @(posedge osc_50m);
        reset_n = 1'b1;

        repeat (32000) @(posedge osc_50m);

        if (dut_fast.wr_blocks0_unused < 16'd8 ||
            dut_fast.wr_blocks1_unused < 16'd8 ||
            dut_fast.wr_blocks2_unused < 16'd8 ||
            dut_fast.wr_blocks3_unused < 16'd8 ||
            dut_fast.completed_blocks_unused < 16'd32) begin
            $display("FAIL fast blocks=%0d/%0d/%0d/%0d completed=%0d status=%02x",
                     dut_fast.wr_blocks0_unused,
                     dut_fast.wr_blocks1_unused,
                     dut_fast.wr_blocks2_unused,
                     dut_fast.wr_blocks3_unused,
                     dut_fast.completed_blocks_unused,
                     fast_status);
            $finish(1);
        end

        if (dut_slow.wr_blocks0_unused < 16'd2 ||
            dut_slow.wr_blocks1_unused < 16'd2 ||
            dut_slow.wr_blocks2_unused < 16'd2 ||
            dut_slow.wr_blocks3_unused < 16'd2 ||
            dut_slow.completed_blocks_unused < 16'd8) begin
            $display("FAIL slow blocks=%0d/%0d/%0d/%0d completed=%0d status=%02x",
                     dut_slow.wr_blocks0_unused,
                     dut_slow.wr_blocks1_unused,
                     dut_slow.wr_blocks2_unused,
                     dut_slow.wr_blocks3_unused,
                     dut_slow.completed_blocks_unused,
                     slow_status);
            $finish(1);
        end

        if ((fast_status === 8'hxx) || (slow_status === 8'hxx)) begin
            $display("FAIL status unknown fast=%02x slow=%02x",
                     fast_status, slow_status);
            $finish(1);
        end

        $display("PASS tb_hb_prediv8_global_profile_probe fast_blocks=%0d/%0d/%0d/%0d fast_done=%0d slow_blocks=%0d/%0d/%0d/%0d slow_done=%0d status=%02x/%02x",
                 dut_fast.wr_blocks0_unused,
                 dut_fast.wr_blocks1_unused,
                 dut_fast.wr_blocks2_unused,
                 dut_fast.wr_blocks3_unused,
                 dut_fast.completed_blocks_unused,
                 dut_slow.wr_blocks0_unused,
                 dut_slow.wr_blocks1_unused,
                 dut_slow.wr_blocks2_unused,
                 dut_slow.wr_blocks3_unused,
                 dut_slow.completed_blocks_unused,
                 fast_status,
                 slow_status);
        $finish;
    end

    initial begin
        repeat (200000) @(posedge osc_50m);
        $display("FAIL timeout");
        $finish(1);
    end
endmodule

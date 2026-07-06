`timescale 1ns/1ps

module tb_fpga_swd_phy_4x;
    reg pclk = 1'b0;
    reg fclk = 1'b0;
    reg reset = 1'b1;
    reg calib = 1'b0;
    reg swclk_en = 1'b1;
    reg swdio_drive = 1'b0;
    reg swdio_oe_bit = 1'b1;
    reg [1:0] sample_sel = 2'd1;
    reg swdio_in = 1'b0;

    wire swclk;
    wire swdio_out;
    wire swdio_oe;
    wire [3:0] sample_bits;
    wire sample;

    integer errors = 0;
    reg [3:0] got_swclk;
    reg [3:0] got_out;
    reg [3:0] got_oe;

    always #6.25 pclk = ~pclk;
    always #3.125 fclk = ~fclk;

    fpga_swd_phy_4x dut (
        .pclk(pclk),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .swclk_en(swclk_en),
        .swdio_drive(swdio_drive),
        .swdio_oe_bit(swdio_oe_bit),
        .sample_sel(sample_sel),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .sample_bits(sample_bits),
        .sample(sample)
    );

    task capture_cycle;
        begin
            @(negedge fclk); #0.05;
            got_swclk[0] = swclk;
            got_out[0] = swdio_out;
            got_oe[0] = swdio_oe;
            swdio_in = 1'b1;

            @(posedge fclk); #0.05;
            got_swclk[1] = swclk;
            got_out[1] = swdio_out;
            got_oe[1] = swdio_oe;
            swdio_in = 1'b0;

            @(negedge fclk); #0.05;
            got_swclk[2] = swclk;
            got_out[2] = swdio_out;
            got_oe[2] = swdio_oe;
            swdio_in = 1'b1;

            @(posedge fclk); #0.05;
            got_swclk[3] = swclk;
            got_out[3] = swdio_out;
            got_oe[3] = swdio_oe;
            swdio_in = 1'b0;
        end
    endtask

    task check_vec;
        input [1023:0] name;
        input [3:0] got;
        input [3:0] exp;
        begin
            if (got !== exp) begin
                $display("FAIL %0s got=%b exp=%b", name, got, exp);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_swd_phy_4x.vcd");
        $dumpvars(0, tb_fpga_swd_phy_4x);
`endif

        repeat (4) @(posedge fclk);
        reset = 1'b0;
        swdio_in = 1'b0;
        swclk_en = 1'b1;
        swdio_drive = 1'b0;
        swdio_oe_bit = 1'b1;
        capture_cycle();
        check_vec("swclk active", got_swclk, 4'b1100);
        check_vec("swdio drive low", got_out, 4'b0000);
        check_vec("swdio oe high", got_oe, 4'b1111);
        if (sample_bits !== 4'b1010 || sample !== 1'b1) begin
            $display("FAIL sample low-cycle bits=%b sample=%b", sample_bits, sample);
            errors = errors + 1;
        end

        swdio_drive = 1'b1;
        swdio_oe_bit = 1'b0;
        capture_cycle();
        check_vec("swdio drive high", got_out, 4'b1111);
        check_vec("swdio oe low", got_oe, 4'b0000);

        swclk_en = 1'b0;
        swdio_drive = 1'b1;
        swdio_oe_bit = 1'b1;
        capture_cycle();
        check_vec("swclk idle high", got_swclk, 4'b1111);

        if (errors == 0) begin
            $display("PASS tb_fpga_swd_phy_4x");
            $finish;
        end else begin
            $fatal(1, "FAIL tb_fpga_swd_phy_4x errors=%0d", errors);
        end
    end
endmodule

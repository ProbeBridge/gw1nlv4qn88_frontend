`timescale 1ns/1ps

module tb_lv4_rle_resource_skeleton;
    reg fclk = 1'b0;
    reg reset = 1'b0;
    reg [15:0] din = 16'd0;
    reg calib = 1'b0;

    reg spi_sck = 1'b0;
    reg spi_cs_n = 1'b1;
    reg spi_mosi = 1'b0;
    wire spi_miso;

    wire swclk;
    wire swdio_o;
    wire swdio_oe;
    reg swdio_i = 1'b1;
    wire jtag_tdi;
    reg jtag_tdo = 1'b0;

    wire pclk;
    wire [15:0] par_data;
    wire par_clk;
    wire par_valid;

    integer fd_par;
    integer fd_spi;
    integer bit_idx;
    integer frame_count;

    la_lv4_rle_resource_skeleton_top dut (
        .din(din),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .swclk(swclk),
        .swdio_o(swdio_o),
        .swdio_oe(swdio_oe),
        .swdio_i(swdio_i),
        .jtag_tdi(jtag_tdi),
        .jtag_tdo(jtag_tdo),
        .pclk(pclk),
        .par_data(par_data),
        .par_clk(par_clk),
        .par_valid(par_valid)
    );

    always #5 fclk = ~fclk;

    task spi_word;
        input [31:0] word;
        begin
            spi_cs_n = 1'b0;
            $fwrite(fd_spi, "begin,%0t,%08x\n", $time, word);
            for (bit_idx = 31; bit_idx >= 0; bit_idx = bit_idx - 1) begin
                spi_mosi = word[bit_idx];
                #12 spi_sck = 1'b1;
                $fwrite(fd_spi, "bit,%0t,%0d\n", $time, spi_mosi);
                #12 spi_sck = 1'b0;
            end
            spi_cs_n = 1'b1;
            #80;
        end
    endtask

    always @(posedge pclk) begin
        din <= din + 16'h0101;
        swdio_i <= din[0];
        jtag_tdo <= din[1];
    end

    always @(posedge pclk) begin
        if (par_valid) begin
            $fwrite(fd_par, "%0t,%04x\n", $time, par_data);
        end
    end

    initial begin
        $dumpfile("reports/sim/tb_lv4_rle_resource_skeleton.vcd");
        $dumpvars(0, tb_lv4_rle_resource_skeleton);

        fd_par = $fopen("reports/sim/lv4_skeleton_parlio.csv", "w");
        fd_spi = $fopen("reports/sim/lv4_skeleton_spi.csv", "w");
        $fwrite(fd_par, "time_ps,word_hex\n");
        $fwrite(fd_spi, "event,time_ps,value\n");

        repeat (4) @(posedge fclk);
        reset = 1'b1;
        repeat (16) @(posedge fclk);
        reset = 1'b0;
        repeat (8) @(posedge fclk);

        spi_word(32'h8000_a5c3);
        spi_word(32'h8000_35f0);

        frame_count = 0;
        while (frame_count < 4200) begin
            @(posedge pclk);
            frame_count = frame_count + 1;
        end

        $fclose(fd_par);
        $fclose(fd_spi);
        $display("PASS tb_lv4_rle_resource_skeleton");
        $finish;
    end
endmodule

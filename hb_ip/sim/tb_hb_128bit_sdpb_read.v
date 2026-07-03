`timescale 1ns/1ps

module tb_hb_128bit_sdpb_read;
`ifdef READ_MODE_PIPE
    localparam READ_MODE = 1'b1;
`else
    localparam READ_MODE = 1'b0;
`endif

    reg wr_clk = 1'b0;
    reg rd_clk = 1'b0;
    reg reset = 1'b1;

    reg wr_en = 1'b0;
    reg [8:0] wr_addr = 9'd0;
    reg [127:0] wr_data = 128'd0;

    reg rd_start = 1'b0;
    reg rd_block_id = 1'b0;

    wire rd_busy;
    wire out_valid;
    wire out_first;
    wire out_last;
    wire [6:0] out_index;
    wire [127:0] out_data;
    wire out_done;

    integer expected_block;
    integer expected_epoch;
    integer expected_index;
    integer burst_seen;
    integer burst_done_seen;

    always #4 wr_clk = ~wr_clk; // 125 MHz
    always #2 rd_clk = ~rd_clk; // 250 MHz

    hb_128bit_sdpb_read #(
        .READ_MODE(READ_MODE)
    ) dut (
        .wr_clk(wr_clk),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_clk(rd_clk),
        .reset(reset),
        .rd_start(rd_start),
        .rd_block_id(rd_block_id),
        .rd_busy(rd_busy),
        .out_valid(out_valid),
        .out_first(out_first),
        .out_last(out_last),
        .out_index(out_index),
        .out_data(out_data),
        .out_done(out_done)
    );

    function [127:0] expected_word;
        input integer block;
        input integer index;
        input integer epoch;
        reg [31:0] a;
        begin
            a = 32'h5a000000 ^ (epoch[7:0] << 20) ^ (block[0] << 16) ^ index[6:0];
            expected_word = {
                a ^ 32'h13579bdf,
                a + 32'h01020304,
                ~a,
                a ^ 32'ha5a55a5a
            };
        end
    endfunction

    task write_block;
        input integer block;
        input integer epoch;
        integer i;
        begin
            @(negedge wr_clk);
            wr_en = 1'b1;
            for (i = 0; i < 128; i = i + 1) begin
                wr_addr = {1'b0, block[0], i[6:0]};
                wr_data = expected_word(block, i, epoch);
                @(negedge wr_clk);
            end
            wr_en = 1'b0;
            wr_addr = 9'd0;
            wr_data = 128'd0;
        end
    endtask

    task read_and_check_block;
        input integer block;
        input integer epoch;
        begin
            expected_block = block;
            expected_epoch = epoch;
            expected_index = 0;
            burst_seen = 0;
            burst_done_seen = 0;

            @(negedge rd_clk);
            rd_block_id = block[0];
            rd_start = 1'b1;
            @(negedge rd_clk);
            rd_start = 1'b0;

            while (!burst_done_seen) begin
                @(posedge rd_clk);
                #1;
                if (burst_seen && !burst_done_seen && !out_valid) begin
                    $display("FAIL out_valid gap block=%0d epoch=%0d expected_index=%0d",
                        block, epoch, expected_index);
                    $finish(1);
                end
            end
        end
    endtask

    always @(posedge rd_clk) begin
        #1;
        if (!reset && out_valid) begin
            if (!burst_seen) begin
                burst_seen = 1;
                if (!out_first) begin
                    $display("FAIL missing out_first block=%0d epoch=%0d",
                        expected_block, expected_epoch);
                    $finish(1);
                end
            end else if (out_first) begin
                $display("FAIL repeated out_first block=%0d epoch=%0d index=%0d",
                    expected_block, expected_epoch, expected_index);
                $finish(1);
            end

            if (out_index !== expected_index[6:0]) begin
                $display("FAIL out_index block=%0d epoch=%0d expected=%0d got=%0d",
                    expected_block, expected_epoch, expected_index, out_index);
                $finish(1);
            end

            if (out_data !== expected_word(expected_block, expected_index, expected_epoch)) begin
                $display("FAIL out_data block=%0d epoch=%0d index=%0d expected=%032x got=%032x",
                    expected_block, expected_epoch, expected_index,
                    expected_word(expected_block, expected_index, expected_epoch), out_data);
                $finish(1);
            end

            if (out_last !== (expected_index == 127)) begin
                $display("FAIL out_last block=%0d epoch=%0d index=%0d got=%0d",
                    expected_block, expected_epoch, expected_index, out_last);
                $finish(1);
            end

            if (expected_index == 127) begin
                if (!out_done) begin
                    $display("FAIL missing out_done block=%0d epoch=%0d", expected_block, expected_epoch);
                    $finish(1);
                end
                burst_done_seen = 1;
            end else begin
                expected_index = expected_index + 1;
            end
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("hb_ip/reports/sim/tb_hb_128bit_sdpb_read.vcd");
        $dumpvars(0, tb_hb_128bit_sdpb_read);
`endif

        repeat (8) @(posedge rd_clk);
        reset = 1'b0;

        write_block(0, 0);
        write_block(1, 0);

        fork
            write_block(1, 1);
            read_and_check_block(0, 0);
        join

        fork
            write_block(0, 2);
            read_and_check_block(1, 1);
        join

        read_and_check_block(0, 2);

        $display("PASS tb_hb_128bit_sdpb_read READ_MODE=%0d", READ_MODE);
        $finish;
    end
endmodule

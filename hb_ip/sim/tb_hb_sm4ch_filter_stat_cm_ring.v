`timescale 1ns/1ps

module tb_hb_sm4ch_filter_stat_cm_ring;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg sm_valid = 1'b0;
    reg [127:0] sm_data = 128'd0;
    reg [15:0] sample_base = 16'd0;
    reg [8:0] dbg_rd_addr = 9'd0;
    reg cfg_we = 1'b0;
    reg [5:0] cfg_addr = 6'd0;
    reg [31:0] cfg_wdata = 32'd0;

    wire [31:0] cfg_rdata;
    wire [35:0] dbg_rd_data;
    wire [3:0] block_done;
    wire [7:0] block_ch0_count;
    wire [7:0] block_ch1_count;
    wire [7:0] block_ch2_count;
    wire [7:0] block_ch3_count;
    wire [15:0] fifo_overflow_count;
    wire [15:0] raw_overflow_count;
    wire [15:0] raw_word_count;
    wire [4:0] fifo_level;

    integer si;
    integer ch;
    reg [15:0] sample_word;

    always #4 clk = !clk;

    hb_sm4ch_filter_stat_cm_ring dut (
        .clk(clk),
        .reset(reset),
        .sm_valid(sm_valid),
        .sm_data(sm_data),
        .cfg_we(cfg_we),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .cfg_rdata(cfg_rdata),
        .dbg_rd_addr(dbg_rd_addr),
        .dbg_rd_data(dbg_rd_data),
        .block_done(block_done),
        .block_ch0_count(block_ch0_count),
        .block_ch1_count(block_ch1_count),
        .block_ch2_count(block_ch2_count),
        .block_ch3_count(block_ch3_count),
        .fifo_overflow_count(fifo_overflow_count),
        .raw_overflow_count(raw_overflow_count),
        .raw_word_count(raw_word_count),
        .fifo_level(fifo_level)
    );

    task cfg_write;
        input [5:0] addr;
        input [31:0] data;
        begin
            @(posedge clk);
            cfg_addr <= addr;
            cfg_wdata <= data;
            cfg_we <= 1'b1;
            @(posedge clk);
            cfg_we <= 1'b0;
            cfg_wdata <= 32'd0;
        end
    endtask

    task cfg_expect;
        input [5:0] addr;
        input [31:0] expected;
        begin
            cfg_addr <= addr;
            @(posedge clk);
            #1;
            if (cfg_rdata !== expected) begin
                $display("FAIL cfg addr=%0d got=%08x expected=%08x", addr, cfg_rdata, expected);
                $finish;
            end
        end
    endtask

    always @(posedge clk) begin
        if (reset) begin
            sample_base <= 16'd0;
            sm_data <= 128'd0;
            dbg_rd_addr <= 9'd0;
        end else begin
            for (si = 0; si < 8; si = si + 1) begin
                sample_word = sample_base + si[15:0];
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    sm_data[si * 16 + ch] <= sample_word[ch] ^ sample_word[4] ^ ch[0];
                end
            end
            sample_base <= sample_base + 16'd8;
            dbg_rd_addr <= dbg_rd_addr + 9'd1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("hb_ip/reports/sim/tb_hb_sm4ch_filter_stat_cm_ring.vcd");
        $dumpvars(0, tb_hb_sm4ch_filter_stat_cm_ring);
`endif
        repeat (8) @(posedge clk);
        reset = 1'b0;

        cfg_write(6'h00, {16'd0, 16'd1});   // ch0 = 1GS/s, raw pick
        cfg_write(6'h01, {16'd0, 16'd5});   // ch1 = 200MS/s, majority
        cfg_write(6'h02, {16'd0, 16'd10});  // ch2 = 100MS/s, majority
        cfg_write(6'h03, {16'd0, 16'd20});  // ch3 = 50MS/s, majority
        cfg_write(6'h04, {24'd0, 2'd1, 2'd1, 2'd1, 2'd0});
        cfg_write(6'h05, 32'd1);

        cfg_expect(6'h00, {16'd0, 16'd1});
        cfg_expect(6'h01, {16'd0, 16'd5});
        cfg_expect(6'h02, {16'd0, 16'd10});
        cfg_expect(6'h03, {16'd0, 16'd20});
        cfg_expect(6'h04, {24'd0, 2'd1, 2'd1, 2'd1, 2'd0});

        sm_valid = 1'b1;
        repeat (6200) @(posedge clk);
        sm_valid = 1'b0;
        repeat (32) @(posedge clk);

        if (fifo_overflow_count != 16'd0) begin
            $display("FAIL fifo overflow count=%0d", fifo_overflow_count);
            $finish;
        end
        if (raw_overflow_count != 16'd0) begin
            $display("FAIL raw overflow count=%0d", raw_overflow_count);
            $finish;
        end

        if (block_ch0_count < 8'd32) begin
            $display("FAIL ch0 blocks=%0d", block_ch0_count);
            $finish;
        end
        if (block_ch1_count < 8'd7) begin
            $display("FAIL ch1 blocks=%0d", block_ch1_count);
            $finish;
        end
        if (block_ch2_count < 8'd3) begin
            $display("FAIL ch2 blocks=%0d", block_ch2_count);
            $finish;
        end
        if (block_ch3_count < 8'd1) begin
            $display("FAIL ch3 blocks=%0d", block_ch3_count);
            $finish;
        end

        cfg_write(6'h03, 32'h000f4240);  // ch3 decim = 1,000,000 => 1kHz from 1GHz
        cfg_expect(6'h03, 32'h000f4240);
        cfg_write(6'h13, 32'h0007a120);  // optional full threshold = 500,000
        cfg_expect(6'h13, 32'h0007a120);

        $display("PASS tb_hb_sm4ch_filter_stat_cm_ring blocks=%0d/%0d/%0d/%0d raw_words=%0d fifo_level=%0d",
                 block_ch0_count, block_ch1_count, block_ch2_count, block_ch3_count,
                 raw_word_count, fifo_level);
        $finish;
    end
endmodule

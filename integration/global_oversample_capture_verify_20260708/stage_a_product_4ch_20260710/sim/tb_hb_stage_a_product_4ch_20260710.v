`timescale 1ns/1ps

module tb_hb_stage_a_product_4ch_20260710;
    reg sys_clk = 1'b0;
    reg capture_pclk = 1'b0;
    always #5 sys_clk = ~sys_clk;
    always #4 capture_pclk = ~capture_pclk;

    reg reset;
    reg reg_we;
    reg [7:0] reg_addr;
    reg [7:0] reg_wdata;
    reg [7:0] reg_raddr;
    wire [7:0] reg_rdata;

    reg ides_valid;
    reg [7:0] ides_ch0;
    reg [7:0] ides_ch1;
    reg [7:0] ides_ch2;
    reg [7:0] ides_ch3;

    reg desc_rd_en;
    wire [31:0] desc_rd_data;
    wire desc_rd_valid;
    wire desc_empty;
    wire desc_full;

    reg rel_wr_en;
    reg [1:0] rel_ch;
    reg [1:0] rel_slot;
    wire rel_full;

    reg [8:0] raw_rd_addr;
    wire [35:0] raw_rd_data;
    wire [1:0] osr_mode_active_dbg;
    wire [15:0] channel_enable_active_dbg;
    reg pll_sample_lock;
    reg capture_clock_ready;
    wire sample_pll_enable;
    wire [5:0] pll_idsel_active_dbg;
    wire [5:0] pll_fbdsel_active_dbg;
    wire [5:0] pll_odsel_active_dbg;
    wire [1:0] fclk_div_path_active_dbg;
    wire pll_reset_req_active_dbg;
    wire [7:0] status0_dbg;
    wire [7:0] status1_dbg;

    hb_stage_a_product_4ch_core_20260710 #(
        .WARMUP_CYCLES(4),
        .STOP_CYCLES(4)
    ) dut (
        .sys_clk(sys_clk),
        .capture_pclk(capture_pclk),
        .reset(reset),
        .reg_we(reg_we),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_raddr(reg_raddr),
        .reg_rdata(reg_rdata),
        .pll_sample_lock(pll_sample_lock),
        .capture_clock_ready(capture_clock_ready),
        .ides_valid(ides_valid),
        .ides_ch0(ides_ch0),
        .ides_ch1(ides_ch1),
        .ides_ch2(ides_ch2),
        .ides_ch3(ides_ch3),
        .desc_rd_en(desc_rd_en),
        .desc_rd_data(desc_rd_data),
        .desc_rd_valid(desc_rd_valid),
        .desc_empty(desc_empty),
        .desc_full(desc_full),
        .rel_wr_en(rel_wr_en),
        .rel_ch(rel_ch),
        .rel_slot(rel_slot),
        .rel_full(rel_full),
        .raw_rd_addr(raw_rd_addr),
        .raw_rd_data(raw_rd_data),
        .sample_pll_enable(sample_pll_enable),
        .osr_mode_active_dbg(osr_mode_active_dbg),
        .channel_enable_active_dbg(channel_enable_active_dbg),
        .pll_idsel_active_dbg(pll_idsel_active_dbg),
        .pll_fbdsel_active_dbg(pll_fbdsel_active_dbg),
        .pll_odsel_active_dbg(pll_odsel_active_dbg),
        .fclk_div_path_active_dbg(fclk_div_path_active_dbg),
        .pll_reset_req_active_dbg(pll_reset_req_active_dbg),
        .status0_dbg(status0_dbg),
        .status1_dbg(status1_dbg)
    );

    reg filter_clear;
    reg filter_valid;
    reg [7:0] filter_ides_byte;
    reg [1:0] filter_osr_mode;
    wire filter_byte_valid;
    wire [7:0] filter_byte_out;

    hb_oversample_filter_decim_20260708 filter_dut (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(filter_clear),
        .in_valid(filter_valid),
        .ides_byte(filter_ides_byte),
        .osr_mode(filter_osr_mode),
        .byte_valid(filter_byte_valid),
        .byte_out(filter_byte_out)
    );

    integer errors;
    integer i;
    reg [7:0] rd8;
    reg [31:0] rd32;
    reg [31:0] desc0;
    reg [31:0] desc1;
    reg [31:0] desc2;
    reg [31:0] desc3;

    localparam MODE_RAW = 1'b0;
    localparam MODE_RLE = 1'b1;

    function [8:0] raw_addr;
        input [1:0] ch;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {ch, slot, idx};
        end
    endfunction

    task fail_msg;
        input [8*160-1:0] msg;
        begin
            $display("FAIL: %0s", msg);
            errors = errors + 1;
        end
    endtask

    task check8;
        input [8*80-1:0] name;
        input [7:0] actual;
        input [7:0] expected;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s actual=0x%02x expected=0x%02x", name, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    task check32;
        input [8*80-1:0] name;
        input [31:0] actual;
        input [31:0] expected;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s actual=0x%08x expected=0x%08x", name, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    task check_bit;
        input [8*80-1:0] name;
        input actual;
        input expected;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s actual=%0d expected=%0d", name, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    task wait_sys;
        input integer cycles;
        begin
            for (i = 0; i < cycles; i = i + 1) begin
                @(posedge sys_clk);
            end
        end
    endtask

    task wait_pclk;
        input integer cycles;
        begin
            for (i = 0; i < cycles; i = i + 1) begin
                @(posedge capture_pclk);
            end
        end
    endtask

    task write_reg;
        input [7:0] addr;
        input [7:0] data;
        begin
            @(negedge sys_clk);
            reg_addr = addr;
            reg_wdata = data;
            reg_we = 1'b1;
            @(negedge sys_clk);
            reg_we = 1'b0;
            reg_addr = 8'd0;
            reg_wdata = 8'd0;
        end
    endtask

    task read_reg;
        input [7:0] addr;
        output [7:0] data;
        begin
            @(negedge sys_clk);
            reg_raddr = addr;
            @(posedge sys_clk);
            #1 data = reg_rdata;
        end
    endtask

    task wait_status_bit;
        input integer bit_idx;
        input expected;
        input [8*80-1:0] name;
        integer tries;
        reg [7:0] status0;
        reg done;
        begin
            done = 1'b0;
            for (tries = 0; tries < 200 && !done; tries = tries + 1) begin
                read_reg(8'h10, status0);
                if (status0[bit_idx] === expected) begin
                    done = 1'b1;
                end
            end
            if (!done) begin
                $display("FAIL: timeout waiting for %0s", name);
                errors = errors + 1;
            end
        end
    endtask

    task start_capture;
        input [1:0] osr_mode;
        input [15:0] ch_mask;
        begin
            write_reg(8'h11, 8'hff);
            write_reg(8'h01, ch_mask[7:0]);
            write_reg(8'h02, ch_mask[15:8]);
            write_reg(8'h03, 8'd63);
            write_reg(8'h04, 8'd56);
            write_reg(8'h05, 8'h3f);
            write_reg(8'h06, 8'd0);
            write_reg(8'h07, 8'd1);
            write_reg(8'h00, {5'd0, osr_mode, 1'b1});
            wait_status_bit(2, 1'b1, "capture active");
            wait_pclk(8);
            check8("active osr_mode", {6'd0, osr_mode_active_dbg}, {6'd0, osr_mode});
            if (channel_enable_active_dbg !== ch_mask) begin
                $display("FAIL: active channel mask actual=0x%04x expected=0x%04x",
                         channel_enable_active_dbg, ch_mask);
                errors = errors + 1;
            end
            check8("active pll idsel", {2'd0, pll_idsel_active_dbg}, 8'd63);
            check8("active pll fbdsel", {2'd0, pll_fbdsel_active_dbg}, 8'd56);
            check8("active pll odsel", {2'd0, pll_odsel_active_dbg}, 8'h3f);
            check8("active fclk path", {6'd0, fclk_div_path_active_dbg}, 8'd0);
            check_bit("active pll reset req", pll_reset_req_active_dbg, 1'b1);
        end
    endtask

    task stop_capture;
        begin
            write_reg(8'h00, 8'd0);
            wait_status_bit(0, 1'b1, "capture idle");
            wait_pclk(8);
            write_reg(8'h11, 8'hff);
        end
    endtask

    task send_sample;
        input [7:0] b0;
        input [7:0] b1;
        input [7:0] b2;
        input [7:0] b3;
        begin
            @(negedge capture_pclk);
            ides_ch0 = b0;
            ides_ch1 = b1;
            ides_ch2 = b2;
            ides_ch3 = b3;
            ides_valid = 1'b1;
            @(posedge capture_pclk);
            #1;
        end
    endtask

    task end_samples;
        begin
            @(negedge capture_pclk);
            ides_valid = 1'b0;
            ides_ch0 = 8'd0;
            ides_ch1 = 8'd0;
            ides_ch2 = 8'd0;
            ides_ch3 = 8'd0;
        end
    endtask

    task read_raw_u32;
        input [8:0] addr;
        output [31:0] data;
        begin
            @(negedge sys_clk);
            raw_rd_addr = addr;
            repeat (4) @(posedge sys_clk);
            #1 data = raw_rd_data[31:0];
        end
    endtask

    task read_desc;
        output [31:0] desc;
        integer tries;
        reg done;
        begin
            done = 1'b0;
            desc = 32'd0;
            desc_rd_en = 1'b0;
            for (tries = 0; tries < 400 && !done; tries = tries + 1) begin
                @(negedge sys_clk);
                if (!desc_empty) begin
                    desc_rd_en = 1'b1;
                    @(posedge sys_clk);
                    #1;
                    if (!desc_rd_valid) begin
                        fail_msg("descriptor FIFO did not assert rd_valid");
                    end
                    desc = desc_rd_data;
                    @(negedge sys_clk);
                    desc_rd_en = 1'b0;
                    done = 1'b1;
                end
            end
            if (!done) begin
                fail_msg("timeout waiting descriptor");
            end
        end
    endtask

    task expect_no_desc;
        input [8*80-1:0] name;
        integer tries;
        reg seen;
        begin
            seen = 1'b0;
            for (tries = 0; tries < 80; tries = tries + 1) begin
                @(posedge sys_clk);
                if (!desc_empty) begin
                    seen = 1'b1;
                end
            end
            if (seen) begin
                $display("FAIL: unexpected descriptor: %0s", name);
                errors = errors + 1;
            end
        end
    endtask

    task check_desc;
        input [8*80-1:0] name;
        input [31:0] desc;
        input [1:0] ch;
        input [1:0] slot;
        input [7:0] seq;
        input mode;
        input [7:0] run_count;
        input [7:0] first_b;
        input [7:0] last_b;
        reg [8:0] expected_payload;
        begin
            expected_payload = mode ? ({1'b0, run_count[7:1]} + {8'd0, run_count[0]}) : 9'd32;
            check8({name, " group"}, {6'd0, desc[31:30]}, 8'd0);
            check8({name, " ch"}, {6'd0, desc[29:28]}, {6'd0, ch});
            check8({name, " slot"}, {6'd0, desc[27:26]}, {6'd0, slot});
            check8({name, " seq"}, desc[25:18], seq);
            check_bit({name, " mode"}, desc[17], mode);
            check8({name, " payload_lsb"}, desc[15:8], expected_payload[7:0]);
            check_bit({name, " payload_msb"}, desc[16], expected_payload[8]);
        end
    endtask

    task release_desc;
        input [31:0] desc;
        begin
            @(negedge sys_clk);
            rel_ch = desc[29:28];
            rel_slot = desc[27:26];
            rel_wr_en = 1'b1;
            @(negedge sys_clk);
            rel_wr_en = 1'b0;
            rel_ch = 2'd0;
            rel_slot = 2'd0;
        end
    endtask

    task filter_reset_mode;
        input [1:0] mode;
        begin
            @(negedge capture_pclk);
            filter_osr_mode = mode;
            filter_valid = 1'b0;
            filter_clear = 1'b1;
            wait_pclk(2);
            @(negedge capture_pclk);
            filter_clear = 1'b0;
        end
    endtask

    task filter_send;
        input [7:0] data;
        begin
            @(negedge capture_pclk);
            filter_ides_byte = data;
            filter_valid = 1'b1;
            @(posedge capture_pclk);
            #1;
            @(negedge capture_pclk);
            filter_valid = 1'b0;
        end
    endtask

    task test_filter_unit;
        begin
            $display("TEST: oversample filter unit rules");

            filter_reset_mode(2'd1);
            filter_send(8'hb4);
            check_bit("OSR2 first half no byte", filter_byte_valid, 1'b0);
            filter_send(8'he1);
            check_bit("OSR2 byte_valid", filter_byte_valid, 1'b1);
            check8("OSR2 hold/update byte", filter_byte_out, 8'h9c);

            filter_reset_mode(2'd2);
            for (i = 0; i < 4; i = i + 1) begin
                filter_send(8'ha3);
            end
            check_bit("OSR4 tie byte_valid", filter_byte_valid, 1'b1);
            check8("OSR4 tie last-sample byte", filter_byte_out, 8'haa);

            filter_reset_mode(2'd2);
            for (i = 0; i < 4; i = i + 1) begin
                filter_send(8'h71);
            end
            check_bit("OSR4 majority byte_valid", filter_byte_valid, 1'b1);
            check8("OSR4 majority byte", filter_byte_out, 8'haa);

            filter_reset_mode(2'd3);
            filter_send(8'h1f);
            filter_send(8'h07);
            filter_send(8'h87);
            filter_send(8'h0f);
            filter_send(8'h01);
            filter_send(8'hf8);
            filter_send(8'h33);
            filter_send(8'haa);
            check_bit("OSR8 byte_valid", filter_byte_valid, 1'b1);
            check8("OSR8 majority/tie byte", filter_byte_out, 8'he1);
        end
    endtask

    task test_register_guards;
        begin
            $display("TEST: register start/guard behavior");

            write_reg(8'h11, 8'hff);
            write_reg(8'h00, 8'h01);
            read_reg(8'h11, rd8);
            if (!rd8[1]) begin
                fail_msg("invalid start without channels did not set status1[1]");
            end
            write_reg(8'h11, 8'hff);

            write_reg(8'h01, 8'h00);
            write_reg(8'h02, 8'h01);
            write_reg(8'h00, 8'h01);
            read_reg(8'h11, rd8);
            if (!rd8[1]) begin
                fail_msg("4ch probe accepted CH_EN[15:4]");
            end
            write_reg(8'h11, 8'hff);
            write_reg(8'h02, 8'h00);

            start_capture(2'd0, 16'h0001);
            write_reg(8'h01, 8'h02);
            read_reg(8'h11, rd8);
            if (!rd8[0]) begin
                fail_msg("guarded write while active did not set status1[0]");
            end
            if (channel_enable_active_dbg !== 16'h0001) begin
                fail_msg("active channel mask changed during guarded write");
            end
            stop_capture();
        end
    endtask

    task test_osr1_top;
        begin
            $display("TEST: Stage A top OSR1 bypass, 4ch raw ring and descriptors");
            start_capture(2'd0, 16'h000f);

            for (i = 0; i < 128; i = i + 1) begin
                send_sample(
                    i[7:0],
                    8'h55,
                    i[0] ? 8'haa : 8'h55,
                    8'hc0 + i[6:2]
                );
            end
            end_samples();
            wait_pclk(32);
            wait_sys(32);

            read_raw_u32(raw_addr(2'd0, 2'd0, 5'd0), rd32);
            check32("OSR1 ch0 raw word0", rd32, 32'h03020100);
            read_raw_u32(raw_addr(2'd1, 2'd0, 5'd0), rd32);
            check32("OSR1 ch1 raw word0", rd32, 32'h55555555);
            read_raw_u32(raw_addr(2'd2, 2'd0, 5'd0), rd32);
            check32("OSR1 ch2 raw word0", rd32, 32'haa55aa55);
            read_raw_u32(raw_addr(2'd3, 2'd0, 5'd0), rd32);
            check32("OSR1 ch3 raw word0", rd32, 32'hc0c0c0c0);

            read_desc(desc0);
            read_desc(desc1);
            read_desc(desc2);
            read_desc(desc3);
            check_desc("OSR1 desc0", desc0, 2'd0, 2'd0, 8'd0, MODE_RAW, 8'd128, 8'h00, 8'h7f);
            check_desc("OSR1 desc1", desc1, 2'd1, 2'd0, 8'd0, MODE_RLE, 8'd1, 8'h55, 8'h55);
            check_desc("OSR1 desc2", desc2, 2'd2, 2'd0, 8'd0, MODE_RAW, 8'd128, 8'h55, 8'haa);
            check_desc("OSR1 desc3", desc3, 2'd3, 2'd0, 8'd0, MODE_RLE, 8'd32, 8'hc0, 8'hdf);

            read_reg(8'h12, rd8);
            check8("SLOT_BUSY low before release", rd8, 8'h11);
            read_reg(8'h13, rd8);
            check8("SLOT_BUSY high before release", rd8, 8'h11);

            release_desc(desc0);
            release_desc(desc1);
            release_desc(desc2);
            release_desc(desc3);
            wait_pclk(32);
            wait_sys(32);
            read_reg(8'h12, rd8);
            check8("SLOT_BUSY low after release", rd8, 8'h00);
            read_reg(8'h13, rd8);
            check8("SLOT_BUSY high after release", rd8, 8'h00);

            stop_capture();
        end
    endtask

    task test_osr2_top;
        begin
            $display("TEST: Stage A top OSR2 one-channel path");
            start_capture(2'd1, 16'h0001);
            for (i = 0; i < 256; i = i + 1) begin
                send_sample(8'hcc, 8'h12, 8'h34, 8'h56);
            end
            end_samples();
            wait_pclk(32);
            wait_sys(32);

            read_raw_u32(raw_addr(2'd0, 2'd0, 5'd0), rd32);
            check32("OSR2 ch0 raw word0", rd32, 32'haaaaaaaa);
            read_desc(desc0);
            check_desc("OSR2 desc0", desc0, 2'd0, 2'd0, 8'd0, MODE_RLE, 8'd1, 8'haa, 8'haa);
            expect_no_desc("OSR2 disabled channels");
            release_desc(desc0);
            wait_pclk(24);
            stop_capture();
        end
    endtask

    task test_osr4_top;
        begin
            $display("TEST: Stage A top OSR4 one-channel path");
            start_capture(2'd2, 16'h0001);
            for (i = 0; i < 512; i = i + 1) begin
                send_sample(8'hf0, 8'h12, 8'h34, 8'h56);
            end
            end_samples();
            wait_pclk(32);
            wait_sys(32);

            read_raw_u32(raw_addr(2'd0, 2'd0, 5'd0), rd32);
            check32("OSR4 ch0 raw word0", rd32, 32'haaaaaaaa);
            read_desc(desc0);
            check_desc("OSR4 desc0", desc0, 2'd0, 2'd0, 8'd0, MODE_RLE, 8'd1, 8'haa, 8'haa);
            expect_no_desc("OSR4 disabled channels");
            release_desc(desc0);
            wait_pclk(24);
            stop_capture();
        end
    endtask

    task test_osr8_top;
        begin
            $display("TEST: Stage A top OSR8 one-channel path");
            start_capture(2'd3, 16'h0001);
            for (i = 0; i < 1024; i = i + 1) begin
                send_sample(i[0] ? 8'hff : 8'h00, 8'h12, 8'h34, 8'h56);
            end
            end_samples();
            wait_pclk(32);
            wait_sys(32);

            read_raw_u32(raw_addr(2'd0, 2'd0, 5'd0), rd32);
            check32("OSR8 ch0 raw word0", rd32, 32'haaaaaaaa);
            read_desc(desc0);
            check_desc("OSR8 desc0", desc0, 2'd0, 2'd0, 8'd0, MODE_RLE, 8'd1, 8'haa, 8'haa);
            expect_no_desc("OSR8 disabled channels");
            release_desc(desc0);
            wait_pclk(24);
            stop_capture();
        end
    endtask

    initial begin
        errors = 0;
        reset = 1'b1;
        pll_sample_lock = 1'b1;
        capture_clock_ready = 1'b1;
        reg_we = 1'b0;
        reg_addr = 8'd0;
        reg_wdata = 8'd0;
        reg_raddr = 8'd0;
        ides_valid = 1'b0;
        ides_ch0 = 8'd0;
        ides_ch1 = 8'd0;
        ides_ch2 = 8'd0;
        ides_ch3 = 8'd0;
        desc_rd_en = 1'b0;
        rel_wr_en = 1'b0;
        rel_ch = 2'd0;
        rel_slot = 2'd0;
        raw_rd_addr = 9'd0;
        filter_clear = 1'b1;
        filter_valid = 1'b0;
        filter_ides_byte = 8'd0;
        filter_osr_mode = 2'd0;

        wait_sys(8);
        reset = 1'b0;
        wait_sys(8);
        wait_pclk(8);

        test_filter_unit();
        test_register_guards();
        test_osr1_top();
        test_osr2_top();
        test_osr4_top();
        test_osr8_top();

        if (errors == 0) begin
            $display("PASS: Stage A product 4ch simulation");
        end else begin
            $display("FAIL: Stage A product 4ch simulation errors=%0d", errors);
        end
        $finish;
    end
endmodule

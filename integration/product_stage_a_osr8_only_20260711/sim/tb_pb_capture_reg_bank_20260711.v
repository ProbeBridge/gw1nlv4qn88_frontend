`timescale 1ns / 1ps

module tb_pb_capture_reg_bank_20260711;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg reg_wr_en = 1'b0;
    reg reg_rd_en = 1'b0;
    reg [7:0] reg_addr = 8'h00;
    reg [7:0] reg_wdata = 8'h00;
    wire [7:0] reg_rdata;
    wire capture_active;
    wire [1:0] osr_mode_shadow;
    wire [15:0] channel_enable;
    wire [7:0] pll_idsel_shadow;
    wire [7:0] pll_fbdsel_shadow;
    wire [7:0] pll_odsel_shadow;
    wire [7:0] pll_profile_tag;
    wire fclk_div_path;
    wire [15:0] stage_read_addr;
    wire pll_reconfig_req_toggle;
    wire invalid_start_cfg;
    wire [7:0] invalid_cfg;
    wire dbg_start_accepted_toggle;
    wire dbg_invalid_start_toggle;
    wire dbg_guarded_write_blocked_toggle;

    reg [7:0] rd;

    always #10 clk = ~clk;

    pb_capture_reg_bank_20260711 dut (
        .clk(clk),
        .reset(reset),
        .reg_wr_en(reg_wr_en),
        .reg_rd_en(reg_rd_en),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_rdata(reg_rdata),
        .pll_lock(1'b1),
        .pll_busy(1'b0),
        .overflow(1'b0),
        .stage_count0(16'h1234),
        .stage_last_byte0(8'hab),
        .stage_ptr0(16'h5678),
        .stage_block_count0(16'h9abc),
        .stage_status0(8'h5a),
        .stage_drop_count0(8'h06),
        .stage_overflow_count0(8'h07),
        .stage_raw_word0(32'hddccbbaa),
        .stage_desc_level0(8'h08),
        .stage_desc_overflow_count0(8'h09),
        .capture_active(capture_active),
        .osr_mode_shadow(osr_mode_shadow),
        .channel_enable(channel_enable),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_profile_tag(pll_profile_tag),
        .fclk_div_path(fclk_div_path),
        .stage_read_addr(stage_read_addr),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .invalid_start_cfg(invalid_start_cfg),
        .invalid_cfg(invalid_cfg),
        .dbg_start_accepted_toggle(dbg_start_accepted_toggle),
        .dbg_invalid_start_toggle(dbg_invalid_start_toggle),
        .dbg_guarded_write_blocked_toggle(dbg_guarded_write_blocked_toggle)
    );

    task write_reg;
        input [7:0] addr;
        input [7:0] data;
        begin
            @(posedge clk);
            reg_addr <= addr;
            reg_wdata <= data;
            reg_wr_en <= 1'b1;
            @(posedge clk);
            reg_wr_en <= 1'b0;
            reg_wdata <= 8'h00;
        end
    endtask

    task read_reg;
        input [7:0] addr;
        output [7:0] data;
        begin
            @(posedge clk);
            reg_addr <= addr;
            reg_rd_en <= 1'b1;
            #1;
            data = reg_rdata;
            @(posedge clk);
            reg_rd_en <= 1'b0;
        end
    endtask

    task expect_reg;
        input [7:0] addr;
        input [7:0] exp;
        begin
            read_reg(addr, rd);
            if (rd !== exp) begin
                $display("FAIL addr 0x%02x expected 0x%02x got 0x%02x", addr, exp, rd);
                $finish;
            end
        end
    endtask

    initial begin
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        expect_reg(8'h00, 8'ha8);
        expect_reg(8'h01, 8'h31);
        expect_reg(8'h03, 8'h01);
        expect_reg(8'h05, 8'h0f);
        expect_reg(8'h06, 8'h00);
        expect_reg(8'h24, 8'h78);
        expect_reg(8'h25, 8'h56);
        expect_reg(8'h26, 8'hbc);
        expect_reg(8'h27, 8'h9a);
        expect_reg(8'h28, 8'h5a);
        expect_reg(8'h29, 8'h06);
        expect_reg(8'h2a, 8'h07);
        expect_reg(8'h2b, 8'haa);
        expect_reg(8'h2c, 8'hbb);
        expect_reg(8'h2d, 8'hcc);
        expect_reg(8'h2e, 8'hdd);
        expect_reg(8'h2f, 8'h08);
        expect_reg(8'h30, 8'h09);

        write_reg(8'h31, 8'h5c);
        write_reg(8'h32, 8'h01);
        expect_reg(8'h31, 8'h5c);
        expect_reg(8'h32, 8'h01);
        if (stage_read_addr !== 16'h015c) begin
            $display("FAIL stage_read_addr expected 0x015c got 0x%04x", stage_read_addr);
            $finish;
        end

        write_reg(8'h02, 8'h5a);
        expect_reg(8'h02, 8'h5a);

        write_reg(8'h04, 8'h01);
        expect_reg(8'h03, 8'h03);
        expect_reg(8'h04, 8'h01);
        expect_reg(8'h20, 8'h01);

        write_reg(8'h05, 8'h00);
        expect_reg(8'h05, 8'h0f);
        expect_reg(8'h23, 8'h20);
        write_reg(8'h23, 8'h20);
        expect_reg(8'h23, 8'h00);

        write_reg(8'h04, 8'h00);
        expect_reg(8'h03, 8'h01);

        write_reg(8'h04, 8'h03);
        expect_reg(8'h03, 8'h09);
        expect_reg(8'h04, 8'h02);
        expect_reg(8'h23, 8'h02);
        write_reg(8'h23, 8'hff);
        expect_reg(8'h03, 8'h01);

        write_reg(8'h04, 8'h05);
        expect_reg(8'h03, 8'h09);
        expect_reg(8'h04, 8'h04);
        expect_reg(8'h23, 8'h02);
        write_reg(8'h23, 8'hff);

        write_reg(8'h04, 8'h07);
        expect_reg(8'h03, 8'h03);
        expect_reg(8'h04, 8'h07);
        expect_reg(8'h20, 8'h02);
        write_reg(8'h04, 8'h00);

        write_reg(8'h13, 8'h02);
        write_reg(8'h04, 8'h01);
        expect_reg(8'h03, 8'h09);
        expect_reg(8'h23, 8'h08);
        write_reg(8'h23, 8'hff);
        write_reg(8'h13, 8'h00);

        write_reg(8'h05, 8'h00);
        write_reg(8'h04, 8'h01);
        expect_reg(8'h03, 8'h09);
        expect_reg(8'h23, 8'h01);

        $display("PASS tb_pb_capture_reg_bank_20260711");
        $finish;
    end
endmodule

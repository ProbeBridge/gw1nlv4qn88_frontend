`timescale 1ns / 1ps

module tb_pb_capture_reg_bank_csi_trigger_20260720;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg reg_wr_en = 1'b0;
    reg reg_rd_en = 1'b0;
    reg [7:0] reg_addr = 8'd0;
    reg [7:0] reg_wdata = 8'd0;
    wire [7:0] reg_rdata;
    reg pll_lock = 1'b1;
    reg pll_busy = 1'b0;
    reg force_stop = 1'b0;
    reg trigger_armed = 1'b0;
    reg trigger_fired = 1'b0;
    reg trigger_complete = 1'b0;
    wire capture_active;
    wire [15:0] trigger_mask;
    wire [15:0] trigger_value;
    wire trigger_arm_req_toggle;
    wire trigger_ack_req_toggle;
    wire [15:0] channel_enable;
    reg arm_before;
    reg ack_before;

    always #8 clk = ~clk;

    pb_capture_reg_bank_csi_lean_20260719 #(
        .BUILD_ID_VALUE(8'hc4)
    ) u_regs (
        .clk(clk), .reset(reset),
        .reg_wr_en(reg_wr_en), .reg_rd_en(reg_rd_en),
        .reg_addr(reg_addr), .reg_wdata(reg_wdata),
        .reg_rdata(reg_rdata), .pll_lock(pll_lock),
        .pll_busy(pll_busy), .force_stop(force_stop),
        .trigger_armed(trigger_armed), .trigger_fired(trigger_fired),
        .trigger_complete(trigger_complete), .trigger_block_id(16'h1234),
        .trigger_sample_offset(10'h2aa), .capture_active(capture_active),
        .mode_shadow(), .channel_enable(channel_enable),
        .input_source_synthetic(),
        .pll_idsel_shadow(), .pll_fbdsel_shadow(), .pll_odsel_shadow(),
        .pll_profile_tag(), .fclk_div_path(), .trigger_enable(),
        .trigger_mode(), .trigger_mask(trigger_mask),
        .trigger_value(trigger_value), .trigger_pre_blocks(),
        .trigger_post_blocks(),
        .trigger_arm_req_toggle(trigger_arm_req_toggle),
        .trigger_ack_req_toggle(trigger_ack_req_toggle),
        .pll_reconfig_req_toggle(), .invalid_start_cfg(), .invalid_cfg()
    );

    task write_reg;
        input [7:0] addr;
        input [7:0] data;
        begin
            @(negedge clk);
            reg_addr = addr;
            reg_wdata = data;
            reg_wr_en = 1'b1;
            @(negedge clk);
            reg_wr_en = 1'b0;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        reg_addr = 8'h00;
        #1;
        if (reg_rdata != 8'hc8)
            $fatal(1, "FAIL version=%h", reg_rdata);
        reg_addr = 8'h01;
        #1;
        if (reg_rdata != 8'hc4)
            $fatal(1, "FAIL build=%h", reg_rdata);
        if (channel_enable != 16'h000f)
            $fatal(1, "FAIL reset channel mask=%h", channel_enable);
        write_reg(8'h05, 8'hff);
        if (channel_enable != 16'h000f)
            $fatal(1, "FAIL channel mask was not clamped=%h",
                   channel_enable);

        write_reg(8'h18, 8'h03);
        write_reg(8'h19, 8'h01);
        write_reg(8'h1a, 8'h00);
        write_reg(8'h1b, 8'h01);
        write_reg(8'h1c, 8'h00);
        write_reg(8'h05, 8'h01);
        if (trigger_mask != 16'h0001 || trigger_value != 16'h0001)
            $fatal(1, "FAIL trigger config mask=%h value=%h",
                   trigger_mask, trigger_value);

        arm_before = trigger_arm_req_toggle;
        write_reg(8'h22, 8'h01);
        if (trigger_arm_req_toggle != arm_before)
            $fatal(1, "FAIL ARM accepted before capture");

        write_reg(8'h04, 8'h01);
        if (!capture_active)
            $fatal(1, "FAIL capture did not start");
        write_reg(8'h22, 8'h01);
        if (trigger_arm_req_toggle == arm_before)
            $fatal(1, "FAIL ARM request did not toggle");
        write_reg(8'h19, 8'haa);
        if (trigger_mask != 16'h0001)
            $fatal(1, "FAIL pending-ARM config write was not guarded");

        trigger_armed = 1'b1;
        reg_addr = 8'h1d;
        #1;
        if (reg_rdata != 8'h01)
            $fatal(1, "FAIL armed status=%h", reg_rdata);
        write_reg(8'h19, 8'haa);
        if (trigger_mask != 16'h0001)
            $fatal(1, "FAIL armed config write was not guarded");

        trigger_armed = 1'b0;
        trigger_fired = 1'b1;
        trigger_complete = 1'b0;
        repeat (2) @(posedge clk);
        if (!capture_active)
            $fatal(1, "FAIL trigger stopped continuous capture");
        reg_addr = 8'h1d;
        #1;
        if (reg_rdata != 8'h02)
            $fatal(1, "FAIL fired status=%h", reg_rdata);

        ack_before = trigger_ack_req_toggle;
        write_reg(8'h22, 8'h02);
        if (trigger_ack_req_toggle == ack_before)
            $fatal(1, "FAIL ACK request did not toggle");

        trigger_fired = 1'b0;
        trigger_complete = 1'b0;
        write_reg(8'h19, 8'h05);
        if (trigger_mask != 16'h0005)
            $fatal(1, "FAIL post-ACK config write mask=%h", trigger_mask);
        arm_before = trigger_arm_req_toggle;
        write_reg(8'h22, 8'h01);
        if (trigger_arm_req_toggle != arm_before)
            $fatal(1, "FAIL ARM accepted disabled trigger channel");

        $display("PASS tb_pb_capture_reg_bank_csi_trigger_20260720");
        $finish;
    end
endmodule

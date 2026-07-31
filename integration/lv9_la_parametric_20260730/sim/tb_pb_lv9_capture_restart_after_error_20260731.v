`timescale 1ns / 1ps

module tb_pb_lv9_capture_restart_after_error_20260731;
    reg clk = 1'b0;
    reg reset = 1'b1;
    always #10 clk = ~clk;

    reg reg_wr_en = 1'b0;
    reg reg_rd_en = 1'b0;
    reg [7:0] reg_addr = 8'd0;
    reg [7:0] reg_wdata = 8'd0;
    wire [7:0] reg_rdata;
    wire reg_rdata_valid;
    reg [7:0] async_status = 8'd0;
    wire [7:0] sync_status;
    wire capture_active;
    wire capture_clear;
    wire [15:0] channel_enable;
    wire input_source_synthetic;
    wire [2:0] trigger_mode;
    wire [15:0] trigger_mask;
    wire [15:0] trigger_value;
    wire trigger_arm_req_toggle;
    wire trigger_ack_req_toggle;

    pb_lv9_status_level_cdc_20260731 #(
        .WIDTH(8)
    ) u_status_cdc (
        .clk(clk),
        .reset(reset),
        .async_levels(async_status),
        .sync_levels(sync_status)
    );

    wire force_stop = (|sync_status) && !capture_clear;

    pb_lv9_capture_control_8ch_20260731 #(
        .NUM_CHANNELS(8)
    ) u_control (
        .clk(clk),
        .reset(reset),
        .reg_wr_en(reg_wr_en),
        .reg_rd_en(reg_rd_en),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_rdata(reg_rdata),
        .reg_rdata_valid(reg_rdata_valid),
        .sample_pll_lock(1'b1),
        .force_stop(force_stop),
        .trigger_armed(1'b0),
        .trigger_fired(1'b0),
        .trigger_complete(1'b0),
        .trigger_block_id(16'd0),
        .fault_status(sync_status),
        .capture_active(capture_active),
        .capture_clear(capture_clear),
        .channel_enable(channel_enable),
        .input_source_synthetic(input_source_synthetic),
        .trigger_mode(trigger_mode),
        .trigger_mask(trigger_mask),
        .trigger_value(trigger_value),
        .trigger_arm_req_toggle(trigger_arm_req_toggle),
        .trigger_ack_req_toggle(trigger_ack_req_toggle)
    );

    task write_capture;
        input enable;
        begin
            @(negedge clk);
            reg_wr_en = 1'b1;
            reg_addr = 8'h04;
            reg_wdata = {7'd0, enable};
            @(negedge clk);
            reg_wr_en = 1'b0;
            reg_addr = 8'd0;
            reg_wdata = 8'd0;
        end
    endtask

    integer timeout_count;
    initial begin
        repeat (4) @(posedge clk);
        reset = 1'b0;

        timeout_count = 0;
        while (capture_clear && timeout_count < 100) begin
            @(posedge clk);
            timeout_count = timeout_count + 1;
        end
        if (capture_clear) begin
            $display("FAIL initial clear did not finish");
            $fatal(1);
        end

        write_capture(1'b1);
        if (!capture_active || !capture_clear) begin
            $display(
                "FAIL initial start active=%b clear=%b",
                capture_active, capture_clear);
            $fatal(1);
        end

        timeout_count = 0;
        while (capture_clear && timeout_count < 100) begin
            @(posedge clk);
            timeout_count = timeout_count + 1;
        end
        if (!capture_active) begin
            $display("FAIL initial capture did not remain active");
            $fatal(1);
        end

        // Create a real old-session sticky error and let it stop capture.
        @(negedge clk);
        async_status[3] = 1'b1;
        repeat (3) @(posedge clk);
        #1;
        if (capture_active || !sync_status[3]) begin
            $display(
                "FAIL error did not stop capture active=%b sync=%h",
                capture_active, sync_status);
            $fatal(1);
        end
        reg_addr = 8'h20;
        reg_rd_en = 1'b1;
        #1;
        if (!reg_rdata_valid || reg_rdata != 8'h08) begin
            $display(
                "FAIL fault register valid=%b data=%h expected=08",
                reg_rdata_valid, reg_rdata);
            $fatal(1);
        end
        reg_rd_en = 1'b0;
        reg_addr = 8'd0;

        // Drop the source, but issue exactly one start while the synchronized
        // old error is still high. The clear window must mask force_stop.
        @(negedge clk);
        async_status[3] = 1'b0;
        reg_wr_en = 1'b1;
        reg_addr = 8'h04;
        reg_wdata = 8'h01;
        @(negedge clk);
        reg_wr_en = 1'b0;
        reg_addr = 8'd0;
        reg_wdata = 8'd0;
        if (!capture_active || !capture_clear || !sync_status[3]) begin
            $display(
                "FAIL restart window active=%b clear=%b old_sync=%b",
                capture_active, capture_clear, sync_status[3]);
            $fatal(1);
        end

        timeout_count = 0;
        while (capture_clear && timeout_count < 100) begin
            @(posedge clk);
            #1;
            if (!capture_active) begin
                $display(
                    "FAIL old error cancelled start during clear cycle=%0d",
                    timeout_count);
                $fatal(1);
            end
            timeout_count = timeout_count + 1;
        end
        repeat (5) @(posedge clk);
        #1;
        if (capture_clear || !capture_active ||
            sync_status != 8'h00 || force_stop) begin
            $display(
                "FAIL restart final active=%b clear=%b sync=%h force=%b",
                capture_active, capture_clear,
                sync_status, force_stop);
            $fatal(1);
        end
        reg_addr = 8'h20;
        reg_rd_en = 1'b1;
        #1;
        if (!reg_rdata_valid || reg_rdata != 8'h00) begin
            $display(
                "FAIL cleared fault register valid=%b data=%h expected=00",
                reg_rdata_valid, reg_rdata);
            $fatal(1);
        end

        $display(
            "PASS tb_pb_lv9_capture_restart_after_error_20260731 clear_cycles=%0d",
            timeout_count);
        $finish;
    end
endmodule

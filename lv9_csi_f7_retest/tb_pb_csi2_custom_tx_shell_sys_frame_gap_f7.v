`timescale 1ns / 1ps

module tb_pb_csi2_custom_tx_shell_sys_frame_gap_f7;
    reg osc_50m = 1'b0;
    reg byteclk = 1'b0;
    reg clk_bit_raw = 1'b0;
    reg clk_bit_90_raw = 1'b0;
    reg pll_lock = 1'b1;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;

    always #10 osc_50m = ~osc_50m;
    always #4 byteclk = ~byteclk;
    always #1 clk_bit_raw = ~clk_bit_raw;
    always #1 clk_bit_90_raw = ~clk_bit_90_raw;

    pb_csi2_custom_tx_shell #(
        .BUILD_ID(8'hf7),
        .LANE_RATE_MBPS(16'd1000),
        .BYTECLK_KHZ(24'd125000),
        .BYTECLK_MHZ(8'd125),
        .LPX_CYCLES(8),
        .HS_PREP_CYCLES(8),
        .HS_ZERO_CYCLES(32),
        .CLK_PREP_CYCLES(8),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(16),
        .HS_EXIT_CYCLES(16)
    ) dut (
        .osc_50m(osc_50m),
        .clk_bit_raw(clk_bit_raw),
        .clk_bit_90_raw(clk_bit_90_raw),
        .byteclk(byteclk),
        .pll_lock(pll_lock),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(),
        .irq(),
        .csi_lp_clk_n(),
        .csi_lp_clk_p(),
        .csi_lp_d0_n(),
        .csi_lp_d0_p(),
        .csi_lp_d1_n(),
        .csi_lp_d1_p(),
        .csi_hs_clk_n(),
        .csi_hs_clk_p(),
        .csi_hs_d0_n(),
        .csi_hs_d0_p(),
        .csi_hs_d1_n(),
        .csi_hs_d1_p(),
        .dbg_pin23(),
        .dbg_pin24(),
        .dbg_pin25(),
        .dbg_pin26(),
        .dbg_pin27(),
        .dbg_pin28(),
        .dbg_pin29(),
        .dbg_pin30()
    );

    task fail;
        input [8*120-1:0] message;
        begin
            $display("FAIL: %0s at %0t", message, $time);
            $fatal(1);
        end
    endtask

    task finish_frame;
        begin
            @(negedge byteclk);
            force dut.core_busy = 1'b0;
            force dut.core_frame_done = 1'b1;
            @(posedge byteclk);
            #1;
            force dut.core_frame_done = 1'b0;
        end
    endtask

    integer i;
    reg start_toggle_before;
    reg [15:0] frame_count_before;
    initial begin
        force dut.core_busy = 1'b0;
        force dut.core_frame_done = 1'b0;
        wait (dut.sys_reset == 1'b0);
        force dut.frame_gap_reload = 16'd4;
        force dut.ctrl = 8'h01;

        repeat (200) begin
            @(posedge byteclk);
            #1;
            if (dut.core_start) begin
                force dut.core_busy = 1'b1;
                finish_frame();

                wait (dut.frame_gap_pending_sys == 1'b1);
                if (dut.frame_gap_count_sys != 16'd4) begin
                    fail("system-clock frame-gap timer did not load");
                end
                start_toggle_before = dut.start_toggle_sys;
                for (i = 0; i < 4; i = i + 1) begin
                    @(posedge osc_50m);
                    #1;
                    if (dut.start_toggle_sys != start_toggle_before) begin
                        fail("next frame was requested before the programmed gap elapsed");
                    end
                end
                @(posedge osc_50m);
                #1;
                if (dut.start_toggle_sys == start_toggle_before) begin
                    fail("next frame was not requested after the programmed gap");
                end
                wait (dut.core_start == 1'b1);

                force dut.core_busy = 1'b1;
                force dut.frame_gap_reload = 16'd0;
                repeat (2) @(posedge osc_50m);
                finish_frame();
                wait (dut.frame_gap_pending_sys == 1'b1);
                start_toggle_before = dut.start_toggle_sys;
                @(posedge osc_50m);
                #1;
                if (dut.start_toggle_sys == start_toggle_before) begin
                    fail("zero-gap frame was not requested at the first timer cycle");
                end
                wait (dut.core_start == 1'b1);

                force dut.core_busy = 1'b1;
                force dut.ctrl = 8'h03;
                repeat (2) @(posedge osc_50m);
                frame_count_before = dut.frame_count_sys;
                finish_frame();
                wait (dut.frame_count_sys != frame_count_before);
                start_toggle_before = dut.start_toggle_sys;
                repeat (32) begin
                    @(posedge osc_50m);
                    #1;
                    if (dut.start_toggle_sys != start_toggle_before) begin
                        fail("single-shot mode requested another frame");
                    end
                end

                $display("PASS: F7 external-50MHz inter-frame gap and single-shot scheduler");
                $finish;
            end
        end
        fail("initial frame did not start");
    end

    initial begin
        #200000;
        fail("system-clock frame-gap scheduler simulation timeout");
    end
endmodule

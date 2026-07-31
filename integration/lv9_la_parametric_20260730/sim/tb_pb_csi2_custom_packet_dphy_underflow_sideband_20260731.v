`timescale 1ns / 1ps

module tb_pb_csi2_custom_packet_dphy_underflow_sideband_20260731;
    reg byteclk = 1'b0;
    always #4 byteclk = ~byteclk;

    reg reset_n = 1'b0;
    reg start = 1'b0;
    reg payload_valid = 1'b1;
    reg [15:0] payload_word = 16'h1234;

    wire payload_ready;
    wire frame_done;
    wire payload_underflow;

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(8),
        .LINES_PER_FRAME(1),
        .LPX_CYCLES(2),
        .HS_PREP_CYCLES(2),
        .HS_ZERO_CYCLES(2),
        .CLK_PREP_CYCLES(2),
        .CLK_ZERO_CYCLES(2),
        .HS_TRAIL_CYCLES(2),
        .HS_EXIT_CYCLES(2)
    ) dut (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(payload_ready),
        .payload_line_start(),
        .payload_underflow(payload_underflow),
        .busy(),
        .frame_done(frame_done),
        .frame_number(),
        .line_number(),
        .state_dbg(),
        .hs_clk_en(),
        .hs_data_en(),
        .hs_clk_data(),
        .hs_data0(),
        .hs_data1(),
        .lp_clk_out(),
        .lp_data_out()
    );

    task fail;
        input [255:0] reason;
        begin
            $display("FAIL: %0s", reason);
            $fatal(1);
        end
    endtask

    task reset_and_start;
        begin
            reset_n = 1'b0;
            start = 1'b0;
            payload_valid = 1'b1;
            repeat (4) @(posedge byteclk);
            reset_n = 1'b1;
            repeat (2) @(posedge byteclk);
            @(negedge byteclk);
            start = 1'b1;
            @(negedge byteclk);
            start = 1'b0;
        end
    endtask

    always @(posedge byteclk) begin
        if (reset_n && dut.state[10] &&
            (dut.payload_more_q !== (dut.payload_index != 10'd3))) begin
            fail("payload_more_q disagrees with terminal count");
        end
        if (reset_n && payload_ready && payload_valid) begin
            payload_word <= payload_word + 16'h0101;
        end
    end

    initial begin
        reset_and_start();
        wait (dut.state[10] && dut.payload_more_q);
        @(negedge byteclk);
        payload_valid = 1'b0;
        @(negedge byteclk);
        payload_valid = 1'b1;
        wait (frame_done);
        if (!payload_underflow) begin
            fail("non-final payload starvation was not reported");
        end

        reset_and_start();
        wait (dut.state[10] && !dut.payload_more_q);
        @(negedge byteclk);
        payload_valid = 1'b0;
        @(negedge byteclk);
        payload_valid = 1'b1;
        wait (frame_done);
        if (payload_underflow) begin
            fail("unused final prefetch was reported as underflow");
        end

        $display("PASS underflow sideband matches payload terminal semantics");
        $finish;
    end

    initial begin
        #100000;
        fail("simulation timeout");
    end
endmodule

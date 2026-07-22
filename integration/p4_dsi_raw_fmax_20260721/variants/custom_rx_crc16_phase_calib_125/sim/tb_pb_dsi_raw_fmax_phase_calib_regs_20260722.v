`timescale 1ns / 1ps

module tb_pb_dsi_raw_fmax_phase_calib_regs_20260722;
    reg clk;
    reg reset;
    reg sys_wr_en;
    reg sys_rd_en;
    reg [7:0] sys_addr;
    reg [7:0] sys_wdata;
    wire [7:0] sys_rdata;
    wire [7:0] burst_data;
    wire burst_valid;
    wire arm_toggle;
    wire clear_toggle;
    wire force_toggle;
    wire release_toggle;
    wire stats_clear_toggle;
    wire snapshot_req_toggle;
    wire [15:0] expected_wc;
    wire [6:0] delay_target0;
    wire [6:0] delay_target1;
    wire [6:0] delay_target_clock;
    wire delay_apply_toggle;
    wire [1:0] phase_target;
    reg delay_supported;
    reg delay_apply_allowed;
    reg delay_busy;
    reg delay_ack_toggle;
    reg delay_reject_toggle;
    reg [6:0] delay_applied0;
    reg [6:0] delay_applied1;
    reg [6:0] delay_applied_clock;
    reg delay_reset_hold;
    reg [2:0] delay_flag;
    reg phase_write_allowed;
    reg [1:0] phase_applied;
    reg phase_ready;
    reg phase_busy;
    reg phase_calib_active;
    reg phase_aligner_hold;
    integer errors;

    pb_dsi_raw_fmax_reg_bank_20260721 dut (
        .clk(clk), .reset(reset),
        .sys_wr_en(sys_wr_en), .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr), .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .burst_start(1'b0), .burst_take(1'b0), .burst_abort(1'b0),
        .burst_length(7'd0), .burst_data(burst_data),
        .burst_valid(burst_valid),
        .arm_toggle(arm_toggle), .clear_toggle(clear_toggle),
        .force_toggle(force_toggle), .release_toggle(release_toggle),
        .stats_clear_toggle(stats_clear_toggle),
        .snapshot_req_toggle(snapshot_req_toggle),
        .expected_wc(expected_wc),
        .delay_target0(delay_target0), .delay_target1(delay_target1),
        .delay_target_clock(delay_target_clock),
        .delay_apply_toggle(delay_apply_toggle),
        .phase_target(phase_target),
        .delay_supported(delay_supported),
        .delay_apply_allowed(delay_apply_allowed),
        .delay_busy(delay_busy), .delay_ack_toggle(delay_ack_toggle),
        .delay_reject_toggle(delay_reject_toggle),
        .delay_applied0(delay_applied0), .delay_applied1(delay_applied1),
        .delay_applied_clock(delay_applied_clock),
        .delay_reset_hold(delay_reset_hold), .delay_flag(delay_flag),
        .phase_write_allowed(phase_write_allowed),
        .phase_applied(phase_applied), .phase_ready(phase_ready),
        .phase_busy(phase_busy), .phase_calib_active(phase_calib_active),
        .phase_aligner_hold(phase_aligner_hold),
        .byteclk_seen(1'b0), .byte_count(24'd0),
        .byte_rate_delta(24'd0), .hs_entry_count(16'd0),
        .sot_count(16'd0), .hs_active(1'b0), .release_hold(1'b1),
        .data_term_en(1'b0), .clk_term_en(1'b0), .ready(4'd0),
        .lp_clk(2'b11), .lp_data0(2'b11), .lp_data1(2'b11),
        .last_data0(8'd0), .last_data1(8'd0),
        .snapshot_ack_toggle(1'b0), .parser_active(1'b0),
        .error_sticky(1'b0),
        .snap_sys50_cycles(64'd0), .snap_byteclk_edges(64'd0),
        .snap_sot_count(64'd0), .snap_target_packets(64'd0),
        .snap_dsi_payload_bytes(64'd0), .snap_good_user_bytes(64'd0),
        .snap_crc16_fail(64'd0), .snap_bit_errors(64'd0),
        .snap_bits_checked(64'd0), .snap_protocol_errors(64'd0)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;

    task write8;
        input [7:0] address;
        input [7:0] data;
        begin
            @(negedge clk);
            sys_addr = address;
            sys_wdata = data;
            sys_wr_en = 1'b1;
            @(posedge clk);
            #1;
            sys_wr_en = 1'b0;
        end
    endtask

    task expect_read8;
        input [7:0] address;
        input [7:0] expected;
        begin
            sys_addr = address;
            #1;
            if (sys_rdata !== expected) begin
                $display("FAIL read 0x%02x got=0x%02x expected=0x%02x",
                         address, sys_rdata, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        reset = 1'b1;
        sys_wr_en = 1'b0;
        sys_rd_en = 1'b0;
        sys_addr = 8'd0;
        sys_wdata = 8'd0;
        delay_supported = 1'b1;
        delay_apply_allowed = 1'b1;
        delay_busy = 1'b0;
        delay_ack_toggle = 1'b0;
        delay_reject_toggle = 1'b0;
        delay_applied0 = 7'd0;
        delay_applied1 = 7'd0;
        delay_applied_clock = 7'd0;
        delay_reset_hold = 1'b1;
        delay_flag = 3'b000;
        phase_write_allowed = 1'b1;
        phase_applied = 2'd0;
        phase_ready = 1'b0;
        phase_busy = 1'b0;
        phase_calib_active = 1'b0;
        phase_aligner_hold = 1'b1;
        repeat (3) @(posedge clk);
        #1 reset = 1'b0;

        expect_read8(8'h00, 8'hd5);
        expect_read8(8'h01, 8'h28);
        expect_read8(8'h02, 8'h01);
        expect_read8(8'h3b, 8'h03);
        expect_read8(8'h40, 8'h02);
        expect_read8(8'h41, 8'h00);
        expect_read8(8'h42, 8'hc4);
        write8(8'h41, 8'hff);
        expect_read8(8'h41, 8'h03);

        phase_write_allowed = 1'b0;
        phase_applied = 2'd2;
        phase_ready = 1'b1;
        phase_aligner_hold = 1'b0;
        expect_read8(8'h42, 8'h8a);
        phase_write_allowed = 1'b1;
        phase_applied = 2'd0;
        phase_ready = 1'b0;
        phase_aligner_hold = 1'b1;
        write8(8'h38, 8'hff);
        write8(8'h39, 8'h85);
        write8(8'h3e, 8'haa);
        expect_read8(8'h38, 8'h7f);
        expect_read8(8'h39, 8'h05);
        expect_read8(8'h3e, 8'h2a);

        write8(8'h3a, 8'h01);
        if (delay_apply_toggle !== 1'b1) begin
            $display("FAIL safe apply did not toggle request");
            errors = errors + 1;
        end
        expect_read8(8'h3b, 8'h0b);

        delay_busy = 1'b1;
        delay_reset_hold = 1'b1;
        write8(8'h02, 8'h17);
        if (arm_toggle || clear_toggle || force_toggle) begin
            $display("FAIL link start controls changed while delay busy");
            errors = errors + 1;
        end
        if (!release_toggle) begin
            $display("FAIL release command was blocked while delay busy");
            errors = errors + 1;
        end
        expect_read8(8'h3b, 8'h2f);
        expect_read8(8'h40, 8'h02);

        delay_busy = 1'b0;
        delay_reset_hold = 1'b1;
        write8(8'h3a, 8'h02);
        delay_ack_toggle = 1'b1;
        delay_applied0 = 7'd127;
        delay_applied1 = 7'd5;
        delay_applied_clock = 7'd42;
        delay_flag = 3'b111;
        expect_read8(8'h3b, 8'hdb);
        expect_read8(8'h3c, 8'h7f);
        expect_read8(8'h3d, 8'h05);
        expect_read8(8'h3f, 8'h2a);
        expect_read8(8'h40, 8'h03);

        delay_reset_hold = 1'b0;
        expect_read8(8'h40, 8'h01);

        delay_apply_allowed = 1'b0;
        write8(8'h3a, 8'h01);
        if (delay_apply_toggle !== 1'b1) begin
            $display("FAIL unsafe apply changed request toggle");
            errors = errors + 1;
        end
        expect_read8(8'h3b, 8'hf9);

        write8(8'h3a, 8'h02);
        delay_reject_toggle = 1'b1;
        @(posedge clk);
        #1;
        expect_read8(8'h3b, 8'hf9);

        if (errors == 0)
            $display("PASS tb_pb_dsi_raw_fmax_phase_calib_regs_20260722");
        else
            $display("FAIL tb_pb_dsi_raw_fmax_phase_calib_regs_20260722 errors=%0d",
                     errors);
        $finish;
    end
endmodule

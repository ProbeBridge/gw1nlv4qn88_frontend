`timescale 1ns / 1ps

module pb_dsi_raw_fmax_reg_bank_20260721 (
    input  wire        clk,
    input  wire        reset,
    input  wire        sys_wr_en,
    input  wire        sys_rd_en,
    input  wire [7:0]  sys_addr,
    input  wire [7:0]  sys_wdata,
    output reg  [7:0]  sys_rdata,

    input  wire        burst_start,
    input  wire        burst_take,
    input  wire        burst_abort,
    input  wire [6:0]  burst_length,
    output wire [7:0]  burst_data,
    output wire        burst_valid,

    output reg         arm_toggle,
    output reg         clear_toggle,
    output reg         force_toggle,
    output reg         release_toggle,
    output reg         stats_clear_toggle,
    output reg         snapshot_req_toggle,
    output reg  [15:0] expected_wc,
    output reg  [6:0]  delay_target0,
    output reg  [6:0]  delay_target1,
    output reg  [6:0]  delay_target_clock,
    output reg         delay_apply_toggle,
    output reg  [1:0]  phase_target,

    input  wire        delay_supported,
    input  wire        delay_apply_allowed,
    input  wire        delay_busy,
    input  wire        delay_ack_toggle,
    input  wire        delay_reject_toggle,
    input  wire [6:0]  delay_applied0,
    input  wire [6:0]  delay_applied1,
    input  wire [6:0]  delay_applied_clock,
    input  wire        delay_reset_hold,
    input  wire [2:0]  delay_flag,
    input  wire        phase_write_allowed,
    input  wire [1:0]  phase_applied,
    input  wire        phase_ready,
    input  wire        phase_busy,
    input  wire        phase_calib_active,
    input  wire        phase_aligner_hold,

    input  wire        byteclk_seen,
    input  wire [23:0] byte_count,
    input  wire [23:0] byte_rate_delta,
    input  wire [15:0] hs_entry_count,
    input  wire [15:0] sot_count,
    input  wire        hs_active,
    input  wire        release_hold,
    input  wire        data_term_en,
    input  wire        clk_term_en,
    input  wire [3:0]  ready,
    input  wire [1:0]  lp_clk,
    input  wire [1:0]  lp_data0,
    input  wire [1:0]  lp_data1,
    input  wire [7:0]  last_data0,
    input  wire [7:0]  last_data1,

    input  wire        snapshot_ack_toggle,
    input  wire        parser_active,
    input  wire        error_sticky,
    input  wire [63:0] snap_sys50_cycles,
    input  wire [63:0] snap_byteclk_edges,
    input  wire [63:0] snap_sot_count,
    input  wire [63:0] snap_target_packets,
    input  wire [63:0] snap_dsi_payload_bytes,
    input  wire [63:0] snap_good_user_bytes,
    input  wire [63:0] snap_crc16_fail,
    input  wire [63:0] snap_bit_errors,
    input  wire [63:0] snap_bits_checked,
    input  wire [63:0] snap_protocol_errors
);
    reg [7:0] stats_selector;
    reg [63:0] selected_snapshot;
    reg delay_reject_seen;
    reg delay_rejected_sticky;

    assign burst_data = 8'd0;
    assign burst_valid = 1'b0;

    always @* begin
        case (stats_selector)
            8'd0: selected_snapshot = snap_sys50_cycles;
            8'd1: selected_snapshot = snap_byteclk_edges;
            8'd2: selected_snapshot = snap_sot_count;
            8'd3: selected_snapshot = snap_target_packets;
            8'd4: selected_snapshot = snap_dsi_payload_bytes;
            8'd5: selected_snapshot = snap_good_user_bytes;
            8'd6: selected_snapshot = snap_crc16_fail;
            8'd7: selected_snapshot = 64'd0;
            8'd8: selected_snapshot = snap_bit_errors;
            8'd9: selected_snapshot = snap_bits_checked;
            8'd10: selected_snapshot = 64'd0;
            8'd11: selected_snapshot = snap_protocol_errors;
            default: selected_snapshot = 64'd0;
        endcase
    end

    always @* begin
        case (sys_addr)
            8'h00: sys_rdata = 8'hd5;
            8'h01: sys_rdata = 8'h28;
            8'h02: sys_rdata = 8'h01;
            8'h03: sys_rdata = {
                4'd0,
                hs_active,
                (byte_rate_delta != 24'd0),
                byteclk_seen,
                1'b1
            };
            8'h04: sys_rdata = {4'd0, ready};
            8'h05: sys_rdata = {2'd0, lp_data1, lp_data0, lp_clk};
            8'h06: sys_rdata = last_data0;
            8'h07: sys_rdata = last_data1;
            8'h08: sys_rdata = byte_count[7:0];
            8'h09: sys_rdata = byte_count[15:8];
            8'h0a: sys_rdata = byte_count[23:16];
            8'h0b: sys_rdata = 8'd20;
            8'h0c: sys_rdata = byte_rate_delta[7:0];
            8'h0d: sys_rdata = byte_rate_delta[15:8];
            8'h0e: sys_rdata = byte_rate_delta[23:16];
            8'h0f: sys_rdata = 8'd0;
            8'h10: sys_rdata = hs_entry_count[7:0];
            8'h11: sys_rdata = hs_entry_count[15:8];
            8'h12: sys_rdata = sot_count[7:0];
            8'h13: sys_rdata = sot_count[15:8];
            8'h14: sys_rdata = sot_count[7:0];
            8'h15: sys_rdata = sot_count[15:8];
            8'h28: sys_rdata = {
                5'd0,
                release_hold,
                data_term_en,
                clk_term_en
            };
            8'h29: sys_rdata = 8'd0;
            8'h2a: sys_rdata = {
                5'd0,
                error_sticky,
                parser_active,
                snapshot_ack_toggle
            };
            8'h2b: sys_rdata = 8'd0;
            8'h2c: sys_rdata = {2'd0, 6'h0e};
            8'h2d: sys_rdata = expected_wc[7:0];
            8'h2e: sys_rdata = expected_wc[15:8];
            8'h2f: sys_rdata = stats_selector;
            8'h30: sys_rdata = selected_snapshot[7:0];
            8'h31: sys_rdata = selected_snapshot[15:8];
            8'h32: sys_rdata = selected_snapshot[23:16];
            8'h33: sys_rdata = selected_snapshot[31:24];
            8'h34: sys_rdata = selected_snapshot[39:32];
            8'h35: sys_rdata = selected_snapshot[47:40];
            8'h36: sys_rdata = selected_snapshot[55:48];
            8'h37: sys_rdata = selected_snapshot[63:56];
            8'h38: sys_rdata = {1'b0, delay_target0};
            8'h39: sys_rdata = {1'b0, delay_target1};
            8'h3a: sys_rdata = 8'd0;
            8'h3b: sys_rdata = {
                delay_flag[1],
                delay_flag[0],
                delay_rejected_sticky,
                delay_ack_toggle,
                delay_apply_toggle,
                delay_busy,
                delay_apply_allowed,
                delay_supported
            };
            8'h3c: sys_rdata = {1'b0, delay_applied0};
            8'h3d: sys_rdata = {1'b0, delay_applied1};
            8'h3e: sys_rdata = {1'b0, delay_target_clock};
            8'h3f: sys_rdata = {1'b0, delay_applied_clock};
            8'h40: sys_rdata = {
                6'd0, delay_reset_hold, delay_flag[2]
            };
            8'h41: sys_rdata = {6'd0, phase_target};
            8'h42: sys_rdata = {
                1'b1,
                phase_aligner_hold,
                phase_calib_active,
                phase_busy,
                phase_ready,
                phase_write_allowed,
                phase_applied
            };
            default: sys_rdata = 8'd0;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            arm_toggle <= 1'b0;
            clear_toggle <= 1'b0;
            force_toggle <= 1'b0;
            release_toggle <= 1'b0;
            stats_clear_toggle <= 1'b0;
            snapshot_req_toggle <= 1'b0;
            expected_wc <= 16'd2048;
            stats_selector <= 8'd0;
            delay_target0 <= 7'd0;
            delay_target1 <= 7'd0;
            delay_target_clock <= 7'd0;
            delay_apply_toggle <= 1'b0;
            phase_target <= 2'd0;
            delay_reject_seen <= 1'b0;
            delay_rejected_sticky <= 1'b0;
        end else begin
            delay_reject_seen <= delay_reject_toggle;
            if (delay_reject_toggle != delay_reject_seen) begin
                delay_rejected_sticky <= 1'b1;
            end

            if (sys_wr_en) begin
                case (sys_addr)
                    8'h02: begin
                        if (sys_wdata[0]) begin
                            if (!delay_supported || !delay_busy)
                                arm_toggle <= ~arm_toggle;
                            else
                                delay_rejected_sticky <= 1'b1;
                        end
                        if (sys_wdata[1]) begin
                            if (!delay_supported || !delay_busy)
                                clear_toggle <= ~clear_toggle;
                            else
                                delay_rejected_sticky <= 1'b1;
                        end
                        if (sys_wdata[2]) begin
                            if (!delay_supported || !delay_busy)
                                force_toggle <= ~force_toggle;
                            else
                                delay_rejected_sticky <= 1'b1;
                        end
                        if (sys_wdata[4]) release_toggle <= ~release_toggle;
                    end
                    8'h29: begin
                        if (sys_wdata[0])
                            stats_clear_toggle <= ~stats_clear_toggle;
                        if (sys_wdata[1])
                            snapshot_req_toggle <= ~snapshot_req_toggle;
                    end
                    8'h2d: expected_wc[7:0] <= sys_wdata;
                    8'h2e: expected_wc[15:8] <= sys_wdata;
                    8'h2f: stats_selector <= sys_wdata;
                    8'h38: delay_target0 <= sys_wdata[6:0];
                    8'h39: delay_target1 <= sys_wdata[6:0];
                    8'h3e: delay_target_clock <= sys_wdata[6:0];
                    8'h41: begin
                        if (phase_write_allowed && !phase_busy)
                            phase_target <= sys_wdata[1:0];
                        else
                            delay_rejected_sticky <= 1'b1;
                    end
                    8'h3a: begin
                        if (sys_wdata[1]) delay_rejected_sticky <= 1'b0;
                        if (sys_wdata[0]) begin
                            if (delay_supported && delay_apply_allowed &&
                                !delay_busy)
                                delay_apply_toggle <= ~delay_apply_toggle;
                            else
                                delay_rejected_sticky <= 1'b1;
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

    wire unused_bus = sys_rd_en ^ burst_start ^ burst_take ^ burst_abort ^
                      burst_length[0];
endmodule

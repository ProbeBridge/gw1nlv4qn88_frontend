`timescale 1ns / 1ps

module pb_dsi_rx_reg_bank_20260721 (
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
    output reg  [7:0]  burst_data,
    output wire        burst_valid,

    output reg         arm_toggle,
    output reg         clear_toggle,
    output reg         force_toggle,
    output reg         release_toggle,

    input  wire        byteclk_seen,
    input  wire [23:0] byte_count,
    input  wire [23:0] byte_rate_delta,
    input  wire [15:0] hs_entry_count,
    input  wire [15:0] b8_lane0_count,
    input  wire [15:0] b8_lane1_count,
    input  wire [9:0]  capture_count,
    input  wire        hs_active,
    input  wire        capture_active,
    input  wire        capture_done,
    input  wire        release_hold,
    input  wire        data_term_en,
    input  wire        clk_term_en,
    input  wire [3:0]  ready,
    input  wire [1:0]  lp_clk,
    input  wire [1:0]  lp_data0,
    input  wire [1:0]  lp_data1,
    input  wire [7:0]  last_data0,
    input  wire [7:0]  last_data1,
    input  wire [31:0] snapshot_hash,
    input  wire [31:0] snapshot_last_word,

    output reg  [8:0]  trace_rd_addr,
    input  wire [31:0] trace_rd_data
);
    reg       burst_active;
    reg [1:0] burst_byte_index;
    reg [1:0] burst_prime_count;
    reg [6:0] burst_bytes_taken;

    wire trace_read_safe = capture_done && !capture_active;
    assign burst_valid = burst_active &&
                         (burst_prime_count == 2'd3) &&
                         trace_read_safe;

    always @* begin
        case (burst_byte_index)
            2'd0: burst_data = trace_rd_data[7:0];
            2'd1: burst_data = trace_rd_data[15:8];
            2'd2: burst_data = trace_rd_data[23:16];
            default: burst_data = trace_rd_data[31:24];
        endcase
    end

    always @* begin
        case (sys_addr)
            8'h00: sys_rdata = 8'hd5;
            8'h01: sys_rdata = 8'h22;
            8'h02: sys_rdata = 8'h00;
            8'h03: sys_rdata = {
                trace_read_safe,
                |ready,
                capture_done,
                capture_active,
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
            8'h12: sys_rdata = b8_lane0_count[7:0];
            8'h13: sys_rdata = b8_lane0_count[15:8];
            8'h14: sys_rdata = b8_lane1_count[7:0];
            8'h15: sys_rdata = b8_lane1_count[15:8];
            8'h16: sys_rdata = capture_count[7:0];
            8'h17: sys_rdata = {6'd0, capture_count[9:8]};
            8'h18: sys_rdata = snapshot_hash[7:0];
            8'h19: sys_rdata = snapshot_hash[15:8];
            8'h1a: sys_rdata = snapshot_hash[23:16];
            8'h1b: sys_rdata = snapshot_hash[31:24];
            8'h1c: sys_rdata = snapshot_last_word[7:0];
            8'h1d: sys_rdata = snapshot_last_word[15:8];
            8'h1e: sys_rdata = snapshot_last_word[23:16];
            8'h1f: sys_rdata = snapshot_last_word[31:24];
            8'h20: sys_rdata = trace_rd_addr[7:0];
            8'h21: sys_rdata = {7'd0, trace_rd_addr[8]};
            8'h22: sys_rdata = 8'h01;
            8'h23: sys_rdata = {
                2'd0,
                trace_read_safe,
                burst_valid,
                burst_active,
                1'b0,
                burst_byte_index
            };
            8'h24: sys_rdata = trace_rd_data[7:0];
            8'h25: sys_rdata = trace_rd_data[15:8];
            8'h26: sys_rdata = trace_rd_data[23:16];
            8'h27: sys_rdata = trace_rd_data[31:24];
            8'h28: sys_rdata = {
                5'd0,
                release_hold,
                data_term_en,
                clk_term_en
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
            trace_rd_addr <= 9'd0;
            burst_active <= 1'b0;
            burst_byte_index <= 2'd0;
            burst_prime_count <= 2'd0;
            burst_bytes_taken <= 7'd0;
        end else begin
            if (sys_wr_en) begin
                case (sys_addr)
                    8'h02: begin
                        if (sys_wdata[0]) begin
                            arm_toggle <= ~arm_toggle;
                        end
                        if (sys_wdata[1]) begin
                            clear_toggle <= ~clear_toggle;
                        end
                        if (sys_wdata[2]) begin
                            force_toggle <= ~force_toggle;
                        end
                        if (sys_wdata[3]) begin
                            trace_rd_addr <= 9'd0;
                        end
                        if (sys_wdata[4]) begin
                            release_toggle <= ~release_toggle;
                        end
                    end
                    8'h20: trace_rd_addr[7:0] <= sys_wdata;
                    8'h21: trace_rd_addr[8] <= sys_wdata[0];
                    default: begin
                    end
                endcase
            end

            // Reading the most significant byte advances the manual word
            // window after the bridge has already sampled the old word.
            if (sys_rd_en && (sys_addr == 8'h27)) begin
                trace_rd_addr <= trace_rd_addr + 9'd1;
            end

            if (burst_abort) begin
                burst_active <= 1'b0;
                burst_byte_index <= 2'd0;
                burst_prime_count <= 2'd0;
                burst_bytes_taken <= 7'd0;
            end else if (burst_start) begin
                burst_active <= 1'b1;
                burst_byte_index <= 2'd0;
                burst_prime_count <= 2'd0;
                burst_bytes_taken <= 7'd0;
            end else if (burst_active) begin
                if (burst_prime_count != 2'd3) begin
                    burst_prime_count <= burst_prime_count + 2'd1;
                end

                if (burst_take) begin
                    burst_bytes_taken <= burst_bytes_taken + 7'd1;
                    if (burst_byte_index == 2'd3) begin
                        burst_byte_index <= 2'd0;
                        trace_rd_addr <= trace_rd_addr + 9'd1;
                    end else begin
                        burst_byte_index <= burst_byte_index + 2'd1;
                    end

                    if ((burst_length != 7'd0) &&
                        ((burst_bytes_taken + 7'd1) >= burst_length)) begin
                        burst_active <= 1'b0;
                    end
                end
            end
        end
    end
endmodule

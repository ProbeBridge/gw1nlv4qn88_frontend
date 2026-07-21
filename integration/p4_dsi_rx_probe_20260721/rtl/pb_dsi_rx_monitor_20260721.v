`timescale 1ns / 1ps

module pb_dsi_rx_monitor_20260721 (
    input  wire        byte_clk,
    input  wire        reset_n,
    input  wire        data_hs_en,
    input  wire [7:0]  data0,
    input  wire [7:0]  data1,
    input  wire [1:0]  lp_clk,
    input  wire [1:0]  lp_data0,
    input  wire [1:0]  lp_data1,
    input  wire [3:0]  ready,
    input  wire        arm_toggle_async,
    input  wire        clear_toggle_async,
    input  wire        force_toggle_async,

    output wire        trace_wr_en,
    output wire [8:0]  trace_wr_addr,
    output wire [31:0] trace_wr_data,
    output reg         capture_active,
    output reg         capture_done,
    output wire [9:0]  capture_count_gray,
    output wire [23:0] byte_count_gray,
    output wire [15:0] b8_lane0_count_gray,
    output wire [15:0] b8_lane1_count_gray,
    output reg  [7:0]  last_data0,
    output reg  [7:0]  last_data1,
    output reg  [1:0]  last_lp_clk,
    output reg  [1:0]  last_lp_data0,
    output reg  [1:0]  last_lp_data1,
    output reg  [3:0]  last_ready,
    output reg         snapshot_toggle,
    output reg  [31:0] snapshot_hash,
    output reg  [31:0] snapshot_last_word
);
    reg [23:0] byte_count;
    reg [15:0] b8_lane0_count;
    reg [15:0] b8_lane1_count;
    reg [9:0]  capture_count;
    reg [31:0] capture_hash;
    reg [8:0]  capture_addr;
    reg        capture_armed;
    reg        data_hs_en_d;

    (* syn_keep = "true" *) reg arm_toggle_meta;
    (* syn_keep = "true" *) reg arm_toggle_sync;
    (* syn_keep = "true" *) reg clear_toggle_meta;
    (* syn_keep = "true" *) reg clear_toggle_sync;
    (* syn_keep = "true" *) reg force_toggle_meta;
    (* syn_keep = "true" *) reg force_toggle_sync;
    reg arm_toggle_seen;
    reg clear_toggle_seen;
    reg force_toggle_seen;

    wire arm_event = arm_toggle_sync ^ arm_toggle_seen;
    wire clear_event = clear_toggle_sync ^ clear_toggle_seen;
    wire force_event = force_toggle_sync ^ force_toggle_seen;
    wire hs_start = data_hs_en && !data_hs_en_d;

    wire [31:0] current_trace_word = {
        capture_addr[3:0],
        data_hs_en,
        data_hs_en,
        ready,
        lp_clk,
        lp_data1,
        lp_data0,
        data1,
        data0
    };

    function [31:0] hash_next;
        input [31:0] state;
        input [31:0] word_value;
        begin
            hash_next = {state[26:0], state[31:27]} ^
                        word_value ^ 32'h9e3779b9;
        end
    endfunction

    assign byte_count_gray = (byte_count >> 1) ^ byte_count;
    assign b8_lane0_count_gray =
        (b8_lane0_count >> 1) ^ b8_lane0_count;
    assign b8_lane1_count_gray =
        (b8_lane1_count >> 1) ^ b8_lane1_count;
    assign capture_count_gray = (capture_count >> 1) ^ capture_count;
    assign trace_wr_en = capture_active;
    assign trace_wr_addr = capture_addr;
    assign trace_wr_data = current_trace_word;

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            arm_toggle_meta <= 1'b0;
            arm_toggle_sync <= 1'b0;
            clear_toggle_meta <= 1'b0;
            clear_toggle_sync <= 1'b0;
            force_toggle_meta <= 1'b0;
            force_toggle_sync <= 1'b0;
        end else begin
            arm_toggle_meta <= arm_toggle_async;
            arm_toggle_sync <= arm_toggle_meta;
            clear_toggle_meta <= clear_toggle_async;
            clear_toggle_sync <= clear_toggle_meta;
            force_toggle_meta <= force_toggle_async;
            force_toggle_sync <= force_toggle_meta;
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            byte_count <= 24'd0;
            b8_lane0_count <= 16'd0;
            b8_lane1_count <= 16'd0;
            last_data0 <= 8'd0;
            last_data1 <= 8'd0;
            last_lp_clk <= 2'b11;
            last_lp_data0 <= 2'b11;
            last_lp_data1 <= 2'b11;
            last_ready <= 4'd0;
        end else begin
            byte_count <= byte_count + 24'd1;
            last_data0 <= data0;
            last_data1 <= data1;
            last_lp_clk <= lp_clk;
            last_lp_data0 <= lp_data0;
            last_lp_data1 <= lp_data1;
            last_ready <= ready;

            if (clear_event) begin
                b8_lane0_count <= 16'd0;
                b8_lane1_count <= 16'd0;
            end else if (data_hs_en) begin
                if (data0 == 8'hb8) begin
                    b8_lane0_count <= b8_lane0_count + 16'd1;
                end
                if (data1 == 8'hb8) begin
                    b8_lane1_count <= b8_lane1_count + 16'd1;
                end
            end
        end
    end

    always @(posedge byte_clk or negedge reset_n) begin
        if (!reset_n) begin
            arm_toggle_seen <= 1'b0;
            clear_toggle_seen <= 1'b0;
            force_toggle_seen <= 1'b0;
            capture_addr <= 9'd0;
            capture_active <= 1'b0;
            capture_done <= 1'b0;
            capture_count <= 10'd0;
            capture_hash <= 32'h6d5a56e9;
            capture_armed <= 1'b1;
            data_hs_en_d <= 1'b0;
            snapshot_toggle <= 1'b0;
            snapshot_hash <= 32'd0;
            snapshot_last_word <= 32'd0;
        end else begin
            arm_toggle_seen <= arm_toggle_sync;
            clear_toggle_seen <= clear_toggle_sync;
            force_toggle_seen <= force_toggle_sync;
            data_hs_en_d <= data_hs_en;

            if (clear_event) begin
                capture_addr <= 9'd0;
                capture_active <= 1'b0;
                capture_done <= 1'b0;
                capture_count <= 10'd0;
                capture_hash <= 32'h6d5a56e9;
                capture_armed <= 1'b1;
            end else if (force_event) begin
                capture_addr <= 9'd0;
                capture_active <= 1'b1;
                capture_done <= 1'b0;
                capture_count <= 10'd0;
                capture_hash <= 32'h6d5a56e9;
                capture_armed <= 1'b0;
            end else if (arm_event) begin
                capture_addr <= 9'd0;
                capture_active <= 1'b0;
                capture_done <= 1'b0;
                capture_count <= 10'd0;
                capture_hash <= 32'h6d5a56e9;
                capture_armed <= 1'b1;
            end else if (!capture_active && capture_armed && hs_start) begin
                capture_addr <= 9'd0;
                capture_active <= 1'b1;
                capture_done <= 1'b0;
                capture_count <= 10'd0;
                capture_hash <= 32'h6d5a56e9;
                capture_armed <= 1'b0;
            end else if (capture_active) begin
                capture_hash <= hash_next(capture_hash,
                                          current_trace_word);

                if (capture_addr == 9'd511) begin
                    capture_active <= 1'b0;
                    capture_done <= 1'b1;
                    capture_count <= 10'd512;
                    snapshot_hash <= hash_next(capture_hash,
                                               current_trace_word);
                    snapshot_last_word <= current_trace_word;
                    snapshot_toggle <= ~snapshot_toggle;
                end else begin
                    capture_addr <= capture_addr + 9'd1;
                    capture_count <= capture_count + 10'd1;
                end
            end
        end
    end
endmodule

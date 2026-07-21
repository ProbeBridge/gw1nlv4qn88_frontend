`timescale 1ns / 1ps

module pb_p4_dsi_rx_probe_lq144_top_20260721 (
    input  wire osc_50m,

    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    input  wire dsi_hs_clk_n,
    input  wire dsi_hs_clk_p,
    input  wire dsi_hs_d0_n,
    input  wire dsi_hs_d0_p,
    input  wire dsi_hs_d1_n,
    input  wire dsi_hs_d1_p,
    inout  wire dsi_lp_clk_n,
    inout  wire dsi_lp_clk_p,
    inout  wire dsi_lp_d0_n,
    inout  wire dsi_lp_d0_p,
    inout  wire dsi_lp_d1_n,
    inout  wire dsi_lp_d1_p
);
    reg [7:0] por_shift = 8'hff;
    always @(posedge osc_50m) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = por_shift[7];
    wire dphy_reset_n = !sys_reset;

    wire [7:0] rx_data0;
    wire [7:0] rx_data1;
    wire [1:0] rx_lp_clk;
    wire [1:0] rx_lp_data0;
    wire [1:0] rx_lp_data1;
    wire [3:0] rx_ready;
    wire dsi_byte_clk;
    wire clk_hs_en;
    wire clk_term_en;
    wire data_hs_en;
    wire data_term_en;

    wire arm_toggle;
    wire clear_toggle;
    wire force_toggle;
    wire release_toggle;
    reg arm_toggle_seen;
    reg clear_toggle_seen;
    reg force_toggle_seen;
    reg release_toggle_seen;
    wire arm_pulse = arm_toggle ^ arm_toggle_seen;
    wire clear_pulse = clear_toggle ^ clear_toggle_seen;
    wire force_pulse = force_toggle ^ force_toggle_seen;
    wire release_pulse = release_toggle ^ release_toggle_seen;

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            arm_toggle_seen <= 1'b0;
            clear_toggle_seen <= 1'b0;
            force_toggle_seen <= 1'b0;
            release_toggle_seen <= 1'b0;
        end else begin
            arm_toggle_seen <= arm_toggle;
            clear_toggle_seen <= clear_toggle;
            force_toggle_seen <= force_toggle;
            release_toggle_seen <= release_toggle;
        end
    end

    wire [1:0] lp_clk_sample;
    wire [1:0] lp_data0_sample;
    wire [15:0] hs_entry_count;
    wire release_hold;
    pb_dsi_rx_lp_hs_ctrl_20260721 u_lp_hs_ctrl (
        .sys_clk(osc_50m),
        .sys_reset(sys_reset),
        .lp_clk_async(rx_lp_clk),
        .lp_data0_async(rx_lp_data0),
        .arm_pulse(arm_pulse),
        .clear_pulse(clear_pulse),
        .force_pulse(force_pulse),
        .release_pulse(release_pulse),
        .clk_hs_en(clk_hs_en),
        .clk_term_en(clk_term_en),
        .data_hs_en(data_hs_en),
        .data_term_en(data_term_en),
        .release_hold(release_hold),
        .lp_clk_sample(lp_clk_sample),
        .lp_data0_sample(lp_data0_sample),
        .hs_entry_count(hs_entry_count)
    );

    MIPI_RX_Advance_TLVDS_2Lane_Top u_mipi_rx (
        .reset_n(dphy_reset_n),
        .HS_CLK_P(dsi_hs_clk_p),
        .HS_CLK_N(dsi_hs_clk_n),
        .clk_byte_out(dsi_byte_clk),
        .HS_DATA1_P(dsi_hs_d1_p),
        .HS_DATA1_N(dsi_hs_d1_n),
        .data_out1(rx_data1),
        .HS_DATA0_P(dsi_hs_d0_p),
        .HS_DATA0_N(dsi_hs_d0_n),
        .data_out0(rx_data0),
        .LP_CLK({dsi_lp_clk_p, dsi_lp_clk_n}),
        .lp_clk_out(rx_lp_clk),
        .lp_clk_in(2'b00),
        .lp_clk_dir(1'b0),
        .LP_DATA1({dsi_lp_d1_p, dsi_lp_d1_n}),
        .lp_data1_out(rx_lp_data1),
        .lp_data1_in(2'b00),
        .lp_data1_dir(1'b0),
        .LP_DATA0({dsi_lp_d0_p, dsi_lp_d0_n}),
        .lp_data0_out(rx_lp_data0),
        .lp_data0_in(2'b00),
        .lp_data0_dir(1'b0),
        .clk_hs_en(clk_hs_en),
        .data_hs_en(data_hs_en),
        .clk_term_en(clk_term_en),
        .data_term_en(data_term_en),
        .ready(rx_ready)
    );

    wire trace_wr_en;
    wire [8:0] trace_wr_addr;
    wire [31:0] trace_wr_data;
    wire capture_active_byte;
    wire capture_done_byte;
    wire [9:0] capture_count_gray_byte;
    wire [23:0] byte_count_gray_byte;
    wire [15:0] b8_lane0_gray_byte;
    wire [15:0] b8_lane1_gray_byte;
    wire [7:0] last_data0_byte;
    wire [7:0] last_data1_byte;
    wire [1:0] last_lp_clk_byte;
    wire [1:0] last_lp_data0_byte;
    wire [1:0] last_lp_data1_byte;
    wire [3:0] last_ready_byte;
    wire snapshot_toggle_byte;
    wire [31:0] snapshot_hash_byte;
    wire [31:0] snapshot_last_word_byte;

    pb_dsi_rx_monitor_20260721 u_monitor (
        .byte_clk(dsi_byte_clk),
        .reset_n(dphy_reset_n),
        .data_hs_en(data_hs_en),
        .data0(rx_data0),
        .data1(rx_data1),
        .lp_clk(rx_lp_clk),
        .lp_data0(rx_lp_data0),
        .lp_data1(rx_lp_data1),
        .ready(rx_ready),
        .arm_toggle_async(arm_toggle),
        .clear_toggle_async(clear_toggle),
        .force_toggle_async(force_toggle),
        .trace_wr_en(trace_wr_en),
        .trace_wr_addr(trace_wr_addr),
        .trace_wr_data(trace_wr_data),
        .capture_active(capture_active_byte),
        .capture_done(capture_done_byte),
        .capture_count_gray(capture_count_gray_byte),
        .byte_count_gray(byte_count_gray_byte),
        .b8_lane0_count_gray(b8_lane0_gray_byte),
        .b8_lane1_count_gray(b8_lane1_gray_byte),
        .last_data0(last_data0_byte),
        .last_data1(last_data1_byte),
        .last_lp_clk(last_lp_clk_byte),
        .last_lp_data0(last_lp_data0_byte),
        .last_lp_data1(last_lp_data1_byte),
        .last_ready(last_ready_byte),
        .snapshot_toggle(snapshot_toggle_byte),
        .snapshot_hash(snapshot_hash_byte),
        .snapshot_last_word(snapshot_last_word_byte)
    );

    wire [8:0] trace_rd_addr;
    wire [31:0] trace_rd_data;
    pb_dsi_rx_trace_ram_20260721 u_trace_ram (
        .wr_clk(dsi_byte_clk),
        .rd_clk(osc_50m),
        .reset(sys_reset),
        .wr_en(trace_wr_en),
        .wr_addr(trace_wr_addr),
        .wr_data(trace_wr_data),
        .rd_addr(trace_rd_addr),
        .rd_data(trace_rd_data)
    );

    function [23:0] gray24_to_bin;
        input [23:0] gray;
        integer i;
        begin
            gray24_to_bin[23] = gray[23];
            for (i = 22; i >= 0; i = i - 1) begin
                gray24_to_bin[i] = gray24_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    function [15:0] gray16_to_bin;
        input [15:0] gray;
        integer i;
        begin
            gray16_to_bin[15] = gray[15];
            for (i = 14; i >= 0; i = i - 1) begin
                gray16_to_bin[i] = gray16_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    function [9:0] gray10_to_bin;
        input [9:0] gray;
        integer i;
        begin
            gray10_to_bin[9] = gray[9];
            for (i = 8; i >= 0; i = i - 1) begin
                gray10_to_bin[i] = gray10_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    (* syn_keep = "true" *) reg [23:0] byte_gray_meta;
    (* syn_keep = "true" *) reg [23:0] byte_gray_sync;
    (* syn_keep = "true" *) reg [15:0] b8_lane0_gray_meta;
    (* syn_keep = "true" *) reg [15:0] b8_lane0_gray_sync;
    (* syn_keep = "true" *) reg [15:0] b8_lane1_gray_meta;
    (* syn_keep = "true" *) reg [15:0] b8_lane1_gray_sync;
    (* syn_keep = "true" *) reg [9:0] capture_gray_meta;
    (* syn_keep = "true" *) reg [9:0] capture_gray_sync;
    reg capture_active_meta;
    reg capture_active_sync;
    reg capture_done_meta;
    reg capture_done_sync;
    reg [3:0] ready_meta;
    reg [3:0] ready_sync;
    reg [7:0] last_data0_meta;
    reg [7:0] last_data0_sync;
    reg [7:0] last_data1_meta;
    reg [7:0] last_data1_sync;
    reg [1:0] lp_clk_meta;
    reg [1:0] lp_clk_sync;
    reg [1:0] lp_data1_meta;
    reg [1:0] lp_data1_sync;

    reg snapshot_toggle_meta;
    reg snapshot_toggle_sync;
    reg snapshot_toggle_seen;
    reg [31:0] snapshot_hash_sys;
    reg [31:0] snapshot_last_word_sys;

    wire [23:0] byte_count_sys = gray24_to_bin(byte_gray_sync);
    wire [15:0] b8_lane0_count_sys = gray16_to_bin(b8_lane0_gray_sync);
    wire [15:0] b8_lane1_count_sys = gray16_to_bin(b8_lane1_gray_sync);
    wire [9:0] capture_count_sys = gray10_to_bin(capture_gray_sync);

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            byte_gray_meta <= 24'd0;
            byte_gray_sync <= 24'd0;
            b8_lane0_gray_meta <= 16'd0;
            b8_lane0_gray_sync <= 16'd0;
            b8_lane1_gray_meta <= 16'd0;
            b8_lane1_gray_sync <= 16'd0;
            capture_gray_meta <= 10'd0;
            capture_gray_sync <= 10'd0;
            capture_active_meta <= 1'b0;
            capture_active_sync <= 1'b0;
            capture_done_meta <= 1'b0;
            capture_done_sync <= 1'b0;
            ready_meta <= 4'd0;
            ready_sync <= 4'd0;
            last_data0_meta <= 8'd0;
            last_data0_sync <= 8'd0;
            last_data1_meta <= 8'd0;
            last_data1_sync <= 8'd0;
            lp_clk_meta <= 2'b11;
            lp_clk_sync <= 2'b11;
            lp_data1_meta <= 2'b11;
            lp_data1_sync <= 2'b11;
            snapshot_toggle_meta <= 1'b0;
            snapshot_toggle_sync <= 1'b0;
            snapshot_toggle_seen <= 1'b0;
            snapshot_hash_sys <= 32'd0;
            snapshot_last_word_sys <= 32'd0;
        end else begin
            byte_gray_meta <= byte_count_gray_byte;
            byte_gray_sync <= byte_gray_meta;
            b8_lane0_gray_meta <= b8_lane0_gray_byte;
            b8_lane0_gray_sync <= b8_lane0_gray_meta;
            b8_lane1_gray_meta <= b8_lane1_gray_byte;
            b8_lane1_gray_sync <= b8_lane1_gray_meta;
            capture_gray_meta <= capture_count_gray_byte;
            capture_gray_sync <= capture_gray_meta;
            capture_active_meta <= capture_active_byte;
            capture_active_sync <= capture_active_meta;
            capture_done_meta <= capture_done_byte;
            capture_done_sync <= capture_done_meta;
            ready_meta <= last_ready_byte;
            ready_sync <= ready_meta;
            last_data0_meta <= last_data0_byte;
            last_data0_sync <= last_data0_meta;
            last_data1_meta <= last_data1_byte;
            last_data1_sync <= last_data1_meta;
            lp_clk_meta <= last_lp_clk_byte;
            lp_clk_sync <= lp_clk_meta;
            lp_data1_meta <= last_lp_data1_byte;
            lp_data1_sync <= lp_data1_meta;

            snapshot_toggle_meta <= snapshot_toggle_byte;
            snapshot_toggle_sync <= snapshot_toggle_meta;
            snapshot_toggle_seen <= snapshot_toggle_sync;
            if (snapshot_toggle_sync != snapshot_toggle_seen) begin
                snapshot_hash_sys <= snapshot_hash_byte;
                snapshot_last_word_sys <= snapshot_last_word_byte;
            end
        end
    end

    reg [19:0] rate_window_count;
    reg [23:0] rate_window_start;
    reg [23:0] byte_rate_delta;
    reg [23:0] byte_seen_sample;
    reg byteclk_seen;

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            rate_window_count <= 20'd0;
            rate_window_start <= 24'd0;
            byte_rate_delta <= 24'd0;
            byte_seen_sample <= 24'd0;
            byteclk_seen <= 1'b0;
        end else if (clear_pulse) begin
            rate_window_count <= 20'd0;
            rate_window_start <= byte_count_sys;
            byte_rate_delta <= 24'd0;
            byte_seen_sample <= byte_count_sys;
            byteclk_seen <= 1'b0;
        end else begin
            rate_window_count <= rate_window_count + 20'd1;
            if (byte_count_sys != byte_seen_sample) begin
                byte_seen_sample <= byte_count_sys;
                byteclk_seen <= 1'b1;
            end
            if (&rate_window_count) begin
                byte_rate_delta <= byte_count_sys - rate_window_start;
                rate_window_start <= byte_count_sys;
            end
        end
    end

    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    wire [7:0] sys_rdata;
    wire burst_start;
    wire burst_take;
    wire burst_abort;
    wire [6:0] burst_length;
    wire [7:0] burst_data;
    wire burst_valid;
    wire spi_miso_dbg;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;

    pb_spi_reg_bridge_20260711 u_spi_bridge (
        .sys_clk(osc_50m),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .sys_burst_start(burst_start),
        .sys_burst_take(burst_take),
        .sys_burst_abort(burst_abort),
        .sys_burst_length(burst_length),
        .sys_burst_data(burst_data),
        .sys_burst_valid(burst_valid),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    pb_dsi_rx_reg_bank_20260721 u_reg_bank (
        .clk(osc_50m),
        .reset(sys_reset),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .burst_start(burst_start),
        .burst_take(burst_take),
        .burst_abort(burst_abort),
        .burst_length(burst_length),
        .burst_data(burst_data),
        .burst_valid(burst_valid),
        .arm_toggle(arm_toggle),
        .clear_toggle(clear_toggle),
        .force_toggle(force_toggle),
        .release_toggle(release_toggle),
        .byteclk_seen(byteclk_seen),
        .byte_count(byte_count_sys),
        .byte_rate_delta(byte_rate_delta),
        .hs_entry_count(hs_entry_count),
        .b8_lane0_count(b8_lane0_count_sys),
        .b8_lane1_count(b8_lane1_count_sys),
        .capture_count(capture_count_sys),
        .hs_active(data_hs_en),
        .capture_active(capture_active_sync),
        .capture_done(capture_done_sync),
        .release_hold(release_hold),
        .data_term_en(data_term_en),
        .clk_term_en(clk_term_en),
        .ready(ready_sync),
        .lp_clk(lp_clk_sample),
        .lp_data0(lp_data0_sample),
        .lp_data1(lp_data1_sync),
        .last_data0(last_data0_sync),
        .last_data1(last_data1_sync),
        .snapshot_hash(snapshot_hash_sys),
        .snapshot_last_word(snapshot_last_word_sys),
        .trace_rd_addr(trace_rd_addr),
        .trace_rd_data(trace_rd_data)
    );

    wire unused_debug = spi_miso_dbg ^ dbg_spi_req_toggle ^
                        dbg_sys_wr_toggle ^ dbg_sys_rd_toggle ^
                        last_lp_data0_byte[0];
endmodule

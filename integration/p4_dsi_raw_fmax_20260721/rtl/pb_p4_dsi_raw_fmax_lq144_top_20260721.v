`timescale 1ns / 1ps

`ifndef PB_DSI_CLOCK_DLY
`define PB_DSI_CLOCK_DLY 0
`endif

module pb_p4_dsi_raw_fmax_lq144_top_20260721 (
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
    // The only fabric reference clock is the external board oscillator.
    reg [7:0] por_shift = 8'hff;
    always @(posedge osc_50m) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = por_shift[7];
    wire dphy_reset_n = !sys_reset;

`ifdef PB_DSI_RX_1TO16
    wire [15:0] rx_data0;
    wire [15:0] rx_data1;
`else
    wire [7:0] rx_data0;
    wire [7:0] rx_data1;
`endif
    wire [1:0] rx_lp_clk;
    wire [1:0] rx_lp_data0;
    wire [1:0] rx_lp_data1;
    wire [3:0] rx_ready;
    wire dsi_byte_clk;
    wire clk_hs_en;
    wire clk_term_en;
    wire data_hs_en;
    wire data_term_en;
    wire mipi_clk_term_en;
    wire mipi_data_term_en;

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

`ifdef PB_DSI_EXTERNAL_TERM
    // MIPI_IBUF HSREN controls the on-chip 100-ohm differential resistor.
    // Leave it off when the board already provides external 100-ohm
    // termination; keep the logical LP/HS controller state unchanged for the
    // validated d5/25 safety/status ABI.
    assign mipi_clk_term_en = 1'b0;
    assign mipi_data_term_en = 1'b0;
`else
    assign mipi_clk_term_en = clk_term_en;
    assign mipi_data_term_en = data_term_en;
`endif

    wire [6:0] delay_target0;
    wire [6:0] delay_target1;
    wire delay_apply_toggle;
    wire delay_supported;
    wire delay_apply_allowed;
    wire delay_busy;
    wire delay_ack_toggle;
    wire delay_reject_toggle;
    wire [6:0] delay_applied0;
    wire [6:0] delay_applied1;
`ifdef PB_DSI_PHASE_CALIB
    wire [1:0] phase_target;
    wire [1:0] phase_applied;
    wire phase_ready;
    wire phase_busy;
    wire phase_calib_active;
    wire phase_aligner_hold;
`endif
`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
    wire [6:0] delay_target_clock;
    wire [6:0] delay_applied_clock;
    wire [2:0] delay_sdtap;
    wire [2:0] delay_setn;
    wire [2:0] delay_value;
    wire [2:0] delay_flag;
`ifdef PB_DSI_PHASE_CALIB
    wire rx_reset_n = dphy_reset_n && !delay_busy && !release_hold;
`elsif PB_DSI_SESSION_RESET
    wire rx_reset_n = dphy_reset_n && !delay_busy && !release_hold;
`else
    wire rx_reset_n = dphy_reset_n && !delay_busy;
`endif
`else
    wire [1:0] delay_sdtap;
    wire [1:0] delay_setn;
    wire [1:0] delay_value;
    wire [1:0] delay_flag;
`endif

`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
    assign delay_supported = 1'b1;
    assign delay_apply_allowed = release_hold && !data_hs_en &&
                                 !data_term_en && !clk_term_en;

    pb_iodelay_dynamic_ctrl_3ch_20260722 u_delay_ctrl (
        .clk(osc_50m),
        .reset(sys_reset),
        .apply_allowed(delay_apply_allowed),
        .request_toggle(delay_apply_toggle),
        .target0(delay_target0),
        .target1(delay_target1),
        .target_clock(delay_target_clock),
        .busy(delay_busy),
        .ack_toggle(delay_ack_toggle),
        .reject_toggle(delay_reject_toggle),
        .applied0(delay_applied0),
        .applied1(delay_applied1),
        .applied_clock(delay_applied_clock),
        .sdtap(delay_sdtap),
        .setn(delay_setn),
        .value(delay_value)
    );
`elsif PB_DSI_DYNAMIC_DELAY
    assign delay_supported = 1'b1;
    assign delay_apply_allowed = release_hold && !data_hs_en &&
                                 !data_term_en && !clk_term_en;

    pb_iodelay_dynamic_ctrl_2lane_20260721 u_delay_ctrl (
        .clk(osc_50m),
        .reset(sys_reset),
        .apply_allowed(delay_apply_allowed),
        .request_toggle(delay_apply_toggle),
        .target0(delay_target0),
        .target1(delay_target1),
        .busy(delay_busy),
        .ack_toggle(delay_ack_toggle),
        .reject_toggle(delay_reject_toggle),
        .applied0(delay_applied0),
        .applied1(delay_applied1),
        .sdtap(delay_sdtap),
        .setn(delay_setn),
        .value(delay_value)
    );
`else
    assign delay_supported = 1'b0;
    assign delay_apply_allowed = 1'b0;
    assign delay_busy = 1'b0;
    assign delay_ack_toggle = 1'b0;
    assign delay_reject_toggle = 1'b0;
    assign delay_applied0 = 7'd0;
    assign delay_applied1 = 7'd0;
    assign delay_sdtap = 2'b00;
    assign delay_setn = 2'b00;
    assign delay_value = 2'b00;
    assign delay_flag = 2'b00;
`endif

`ifdef PB_DSI_RX_1TO16
    MIPI_RX_Advance_TLVDS_2Lane_1to16_Top u_mipi_rx (
`elsif PB_DSI_DYNAMIC_CLOCK_DELAY
`ifdef PB_DSI_PHASE_CALIB
    pb_mipi_rx_tlvds_2lane_phase_calib_20260722 #(
        .DATA0_DLY(`PB_DSI_DATA0_DLY),
        .DATA1_DLY(`PB_DSI_DATA1_DLY)
    ) u_mipi_rx (
`elsif PB_DSI_SESSION_RESET
    pb_mipi_rx_tlvds_2lane_session_reset_20260722 #(
        .DATA0_DLY(`PB_DSI_DATA0_DLY),
        .DATA1_DLY(`PB_DSI_DATA1_DLY)
    ) u_mipi_rx (
`else
    pb_mipi_rx_tlvds_2lane_clock_dynamic_20260722 #(
        .DATA0_DLY(`PB_DSI_DATA0_DLY),
        .DATA1_DLY(`PB_DSI_DATA1_DLY)
    ) u_mipi_rx (
`endif
`elsif PB_DSI_CUSTOM_RX
    pb_mipi_rx_tlvds_2lane_min_20260721 #(
        .DATA0_DLY(`PB_DSI_DATA0_DLY),
        .CLOCK_DLY(`PB_DSI_CLOCK_DLY),
`ifdef PB_DSI_DYNAMIC_DELAY
        .DATA1_DLY(`PB_DSI_DATA1_DLY),
        .DYNAMIC_DELAY(1)
`else
        .DATA1_DLY(`PB_DSI_DATA1_DLY)
`endif
    ) u_mipi_rx (
`else
    MIPI_RX_Advance_TLVDS_2Lane_Top u_mipi_rx (
`endif
`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
        .delay_sdtap(delay_sdtap),
        .delay_setn(delay_setn),
        .delay_value(delay_value),
        .delay_flag(delay_flag),
`ifdef PB_DSI_PHASE_CALIB
        .calib_clk(osc_50m),
        .phase_target(phase_target),
        .phase_applied(phase_applied),
        .phase_ready(phase_ready),
        .phase_busy(phase_busy),
        .phase_calib_active(phase_calib_active),
        .phase_aligner_hold(phase_aligner_hold),
`endif
`elsif PB_DSI_DYNAMIC_DELAY
        .delay_sdtap(delay_sdtap),
        .delay_setn(delay_setn),
        .delay_value(delay_value),
        .delay_flag(delay_flag),
`endif
`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
        .reset_n(rx_reset_n),
`else
        .reset_n(dphy_reset_n),
`endif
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
        .clk_term_en(mipi_clk_term_en),
        .data_term_en(mipi_data_term_en),
        .ready(rx_ready)
    );

    wire stats_clear_toggle;
    wire snapshot_req_toggle;
    wire [15:0] expected_wc;
    wire parser_active_byte;
    wire error_sticky_byte;
    wire [23:0] byte_count_gray_byte;
    wire [15:0] sot_count_gray_byte;
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
    wire [15:0] b8_lane0_count_gray_byte;
    wire [15:0] b8_lane1_count_gray_byte;
`endif
    wire snapshot_ack_byte;
    wire [63:0] snap_byteclk_edges_byte;
    wire [63:0] snap_sot_count_byte;
    wire [63:0] snap_target_packets_byte;
    wire [63:0] snap_dsi_payload_bytes_byte;
    wire [63:0] snap_good_user_bytes_byte;
    wire [63:0] snap_crc16_fail_byte;
    wire [63:0] snap_bit_errors_byte;
    wire [63:0] snap_bits_checked_byte;
    wire [63:0] snap_protocol_errors_byte;

`ifdef PB_DSI_RX_1TO16
    pb_dsi_raw_fmax_checker_1to16_20260730 u_checker (
`else
    pb_dsi_raw_fmax_checker_20260721 u_checker (
`endif
        .byte_clk(dsi_byte_clk),
        .reset_n(dphy_reset_n),
        .data0(rx_data0),
        .data1(rx_data1),
        .expected_wc_async(expected_wc),
        .link_clear_toggle_async(clear_toggle),
        .stats_clear_toggle_async(stats_clear_toggle),
        .snapshot_req_toggle_async(snapshot_req_toggle),
        .parser_active(parser_active_byte),
        .error_sticky(error_sticky_byte),
        .byte_count_gray(byte_count_gray_byte),
        .sot_count_gray(sot_count_gray_byte),
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
        .b8_lane0_count_gray(b8_lane0_count_gray_byte),
        .b8_lane1_count_gray(b8_lane1_count_gray_byte),
`endif
        .snapshot_ack_toggle(snapshot_ack_byte),
        .snap_byteclk_edges(snap_byteclk_edges_byte),
        .snap_sot_count(snap_sot_count_byte),
        .snap_target_packets(snap_target_packets_byte),
        .snap_dsi_payload_bytes(snap_dsi_payload_bytes_byte),
        .snap_good_user_bytes(snap_good_user_bytes_byte),
        .snap_crc16_fail(snap_crc16_fail_byte),
        .snap_bit_errors(snap_bit_errors_byte),
        .snap_bits_checked(snap_bits_checked_byte),
        .snap_protocol_errors(snap_protocol_errors_byte)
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

    (* syn_keep = "true" *) reg [23:0] byte_gray_meta;
    (* syn_keep = "true" *) reg [23:0] byte_gray_sync;
    (* syn_keep = "true" *) reg [15:0] sot_gray_meta;
    (* syn_keep = "true" *) reg [15:0] sot_gray_sync;
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
    (* syn_keep = "true" *) reg [15:0] b8_lane0_gray_meta;
    (* syn_keep = "true" *) reg [15:0] b8_lane0_gray_sync;
    (* syn_keep = "true" *) reg [15:0] b8_lane1_gray_meta;
    (* syn_keep = "true" *) reg [15:0] b8_lane1_gray_sync;
`endif
    reg [7:0] last_data0_meta;
    reg [7:0] last_data0_sync;
    reg [7:0] last_data1_meta;
    reg [7:0] last_data1_sync;
    reg [1:0] lp_data1_meta;
    reg [1:0] lp_data1_sync;
    reg parser_active_meta;
    reg parser_active_sync;
    reg error_sticky_meta;
    reg error_sticky_sync;
    (* syn_keep = "true" *) reg snapshot_ack_meta;
    (* syn_keep = "true" *) reg snapshot_ack_sync;
    reg snapshot_ack_seen;

    wire [23:0] byte_count_sys = gray24_to_bin(byte_gray_sync);
    wire [15:0] sot_count_sys = gray16_to_bin(sot_gray_sync);
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
    wire [15:0] b8_lane0_count_sys =
        gray16_to_bin(b8_lane0_gray_sync);
    wire [15:0] b8_lane1_count_sys =
        gray16_to_bin(b8_lane1_gray_sync);
`endif

    reg [63:0] sys50_cycles_live;
    reg [63:0] pending_sys50_cycles;
    reg [63:0] snap_sys50_cycles;
    reg [63:0] snap_byteclk_edges_sys;
    reg [63:0] snap_sot_count_sys;
    reg [63:0] snap_target_packets_sys;
    reg [63:0] snap_dsi_payload_bytes_sys;
    reg [63:0] snap_good_user_bytes_sys;
    reg [63:0] snap_crc16_fail_sys;
    reg [63:0] snap_bit_errors_sys;
    reg [63:0] snap_bits_checked_sys;
    reg [63:0] snap_protocol_errors_sys;
    reg stats_clear_seen_sys;
    reg snapshot_req_seen_sys;
    wire stats_clear_pulse_sys =
        stats_clear_toggle ^ stats_clear_seen_sys;
    wire snapshot_req_pulse_sys =
        snapshot_req_toggle ^ snapshot_req_seen_sys;

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            byte_gray_meta <= 24'd0;
            byte_gray_sync <= 24'd0;
            sot_gray_meta <= 16'd0;
            sot_gray_sync <= 16'd0;
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
            b8_lane0_gray_meta <= 16'd0;
            b8_lane0_gray_sync <= 16'd0;
            b8_lane1_gray_meta <= 16'd0;
            b8_lane1_gray_sync <= 16'd0;
`endif
            last_data0_meta <= 8'd0;
            last_data0_sync <= 8'd0;
            last_data1_meta <= 8'd0;
            last_data1_sync <= 8'd0;
            lp_data1_meta <= 2'b11;
            lp_data1_sync <= 2'b11;
            parser_active_meta <= 1'b0;
            parser_active_sync <= 1'b0;
            error_sticky_meta <= 1'b0;
            error_sticky_sync <= 1'b0;
            snapshot_ack_meta <= 1'b0;
            snapshot_ack_sync <= 1'b0;
            snapshot_ack_seen <= 1'b0;
            stats_clear_seen_sys <= 1'b0;
            snapshot_req_seen_sys <= 1'b0;
            sys50_cycles_live <= 64'd0;
            pending_sys50_cycles <= 64'd0;
            snap_sys50_cycles <= 64'd0;
            snap_byteclk_edges_sys <= 64'd0;
            snap_sot_count_sys <= 64'd0;
            snap_target_packets_sys <= 64'd0;
            snap_dsi_payload_bytes_sys <= 64'd0;
            snap_good_user_bytes_sys <= 64'd0;
            snap_crc16_fail_sys <= 64'd0;
            snap_bit_errors_sys <= 64'd0;
            snap_bits_checked_sys <= 64'd0;
            snap_protocol_errors_sys <= 64'd0;
        end else begin
            byte_gray_meta <= byte_count_gray_byte;
            byte_gray_sync <= byte_gray_meta;
            sot_gray_meta <= sot_count_gray_byte;
            sot_gray_sync <= sot_gray_meta;
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
            b8_lane0_gray_meta <= b8_lane0_count_gray_byte;
            b8_lane0_gray_sync <= b8_lane0_gray_meta;
            b8_lane1_gray_meta <= b8_lane1_count_gray_byte;
            b8_lane1_gray_sync <= b8_lane1_gray_meta;
`endif
            last_data0_meta <= rx_data0[7:0];
            last_data0_sync <= last_data0_meta;
            last_data1_meta <= rx_data1[7:0];
            last_data1_sync <= last_data1_meta;
            lp_data1_meta <= rx_lp_data1;
            lp_data1_sync <= lp_data1_meta;
            parser_active_meta <= parser_active_byte;
            parser_active_sync <= parser_active_meta;
            error_sticky_meta <= error_sticky_byte;
            error_sticky_sync <= error_sticky_meta;
            snapshot_ack_meta <= snapshot_ack_byte;
            snapshot_ack_sync <= snapshot_ack_meta;
            snapshot_ack_seen <= snapshot_ack_sync;
            stats_clear_seen_sys <= stats_clear_toggle;
            snapshot_req_seen_sys <= snapshot_req_toggle;

            if (stats_clear_pulse_sys) begin
                sys50_cycles_live <= 64'd0;
            end else begin
                sys50_cycles_live <= sys50_cycles_live + 64'd1;
            end
            if (snapshot_req_pulse_sys) begin
                if (stats_clear_pulse_sys) begin
                    pending_sys50_cycles <= 64'd0;
                end else begin
                    pending_sys50_cycles <= sys50_cycles_live;
                end
            end
            if (snapshot_ack_sync != snapshot_ack_seen) begin
                snap_sys50_cycles <= pending_sys50_cycles;
                snap_byteclk_edges_sys <= snap_byteclk_edges_byte;
                snap_sot_count_sys <= snap_sot_count_byte;
                snap_target_packets_sys <= snap_target_packets_byte;
                snap_dsi_payload_bytes_sys <= snap_dsi_payload_bytes_byte;
                snap_good_user_bytes_sys <= snap_good_user_bytes_byte;
                snap_crc16_fail_sys <= snap_crc16_fail_byte;
                snap_bit_errors_sys <= snap_bit_errors_byte;
                snap_bits_checked_sys <= snap_bits_checked_byte;
                snap_protocol_errors_sys <= snap_protocol_errors_byte;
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
    wire [7:0] reg_bank_rdata;
`ifdef PB_DSI_LANE_B8_DIAGNOSTICS
    assign sys_rdata =
        (sys_addr == 8'h12) ? b8_lane0_count_sys[7:0] :
        (sys_addr == 8'h13) ? b8_lane0_count_sys[15:8] :
        (sys_addr == 8'h14) ? b8_lane1_count_sys[7:0] :
        (sys_addr == 8'h15) ? b8_lane1_count_sys[15:8] :
        reg_bank_rdata;
`else
    assign sys_rdata = reg_bank_rdata;
`endif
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

    pb_dsi_raw_fmax_reg_bank_20260721 u_reg_bank (
        .clk(osc_50m),
        .reset(sys_reset),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(reg_bank_rdata),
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
        .stats_clear_toggle(stats_clear_toggle),
        .snapshot_req_toggle(snapshot_req_toggle),
        .expected_wc(expected_wc),
        .delay_target0(delay_target0),
        .delay_target1(delay_target1),
`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
        .delay_target_clock(delay_target_clock),
`endif
        .delay_apply_toggle(delay_apply_toggle),
`ifdef PB_DSI_PHASE_CALIB
        .phase_target(phase_target),
`endif
        .delay_supported(delay_supported),
        .delay_apply_allowed(delay_apply_allowed),
        .delay_busy(delay_busy),
        .delay_ack_toggle(delay_ack_toggle),
        .delay_reject_toggle(delay_reject_toggle),
        .delay_applied0(delay_applied0),
        .delay_applied1(delay_applied1),
`ifdef PB_DSI_DYNAMIC_CLOCK_DELAY
        .delay_applied_clock(delay_applied_clock),
`ifdef PB_DSI_PHASE_CALIB
        .delay_reset_hold(!rx_reset_n),
`elsif PB_DSI_SESSION_RESET
        .delay_reset_hold(!rx_reset_n),
`else
        .delay_reset_hold(delay_busy),
`endif
`endif
        .delay_flag(delay_flag),
`ifdef PB_DSI_PHASE_CALIB
        .phase_write_allowed(delay_apply_allowed),
        .phase_applied(phase_applied),
        .phase_ready(phase_ready),
        .phase_busy(phase_busy),
        .phase_calib_active(phase_calib_active),
        .phase_aligner_hold(phase_aligner_hold),
`endif
        .byteclk_seen(byteclk_seen),
        .byte_count(byte_count_sys),
        .byte_rate_delta(byte_rate_delta),
        .hs_entry_count(hs_entry_count),
        .sot_count(sot_count_sys),
        .hs_active(data_hs_en),
        .release_hold(release_hold),
        .data_term_en(data_term_en),
        .clk_term_en(clk_term_en),
        .ready(rx_ready),
        .lp_clk(lp_clk_sample),
        .lp_data0(lp_data0_sample),
        .lp_data1(lp_data1_sync),
        .last_data0(last_data0_sync),
        .last_data1(last_data1_sync),
        .snapshot_ack_toggle(snapshot_ack_sync),
        .parser_active(parser_active_sync),
        .error_sticky(error_sticky_sync),
        .snap_sys50_cycles(snap_sys50_cycles),
        .snap_byteclk_edges(snap_byteclk_edges_sys),
        .snap_sot_count(snap_sot_count_sys),
        .snap_target_packets(snap_target_packets_sys),
        .snap_dsi_payload_bytes(snap_dsi_payload_bytes_sys),
        .snap_good_user_bytes(snap_good_user_bytes_sys),
        .snap_crc16_fail(snap_crc16_fail_sys),
        .snap_bit_errors(snap_bit_errors_sys),
        .snap_bits_checked(snap_bits_checked_sys),
        .snap_protocol_errors(snap_protocol_errors_sys)
    );

    wire unused_debug = spi_miso_dbg ^ dbg_spi_req_toggle ^
                        dbg_sys_wr_toggle ^ dbg_sys_rd_toggle;
endmodule

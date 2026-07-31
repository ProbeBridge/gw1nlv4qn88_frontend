`timescale 1ns / 1ps

module pb_csi2_custom_tx_shell #(
    parameter [7:0]  BUILD_ID = 8'hf1,
    parameter [15:0] LANE_RATE_MBPS = 16'd500,
    parameter [23:0] BYTECLK_KHZ = 24'd62500,
    parameter [7:0]  BYTECLK_MHZ = 8'd62,
    parameter integer LPX_CYCLES = 5,
    parameter integer HS_PREP_CYCLES = 5,
    parameter integer HS_ZERO_CYCLES = 20,
    parameter integer CLK_PREP_CYCLES = 5,
    parameter integer CLK_ZERO_CYCLES = 15,
    parameter integer HS_TRAIL_CYCLES = 10,
    parameter integer HS_EXIT_CYCLES = 10,
    parameter integer ENABLE_LINK_TELEMETRY = 1,
    parameter [15:0] PAYLOAD_BYTES = 16'd1920,
    parameter [9:0] LINES_PER_FRAME = 10'd546,
    parameter integer EXTERNAL_STREAM_MODE = 0
) (
    input  wire osc_50m,
    input  wire clk_bit_raw,
    input  wire clk_bit_90_raw,
    input  wire byteclk,
    input  wire pll_lock,

    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    input  wire        ext_core_start,
    input  wire [15:0] ext_payload_word,
    input  wire        ext_payload_valid,
    output wire        ext_payload_ready,
    output wire        ext_payload_line_start,
    output wire        ext_frame_done,
    output wire        ext_core_busy,
    output wire        ext_stream_reset_n,
    output wire        ext_payload_underflow,

    output wire        ext_reg_wr_en,
    output wire        ext_reg_rd_en,
    output wire [7:0]  ext_reg_addr,
    output wire [7:0]  ext_reg_wdata,
    input  wire [7:0]  ext_reg_rdata,
    input  wire        ext_reg_rdata_valid,
    input  wire        ext_irq,
    input  wire        ext_tx_enable,

    inout  wire csi_lp_clk_n,
    inout  wire csi_lp_clk_p,
    inout  wire csi_lp_d0_n,
    inout  wire csi_lp_d0_p,
    inout  wire csi_lp_d1_n,
    inout  wire csi_lp_d1_p,
    output wire csi_hs_clk_n,
    output wire csi_hs_clk_p,
    output wire csi_hs_d0_n,
    output wire csi_hs_d0_p,
    output wire csi_hs_d1_n,
    output wire csi_hs_d1_p,

    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30
);
    localparam [7:0] VERSION = 8'hc7;
    // Frame-gap values are external 50 MHz clock ticks (20 ns each).
    localparam [15:0] DEFAULT_FRAME_GAP = 16'd25000;
    // F4c keeps the maximum-bandwidth profile: packet gap is fixed at zero.
    localparam [7:0] DEFAULT_PACKET_GAP = 8'd0;
    localparam [15:0] INITIAL_START_TICKS = 16'd32;

    reg [7:0] reset_shift = 8'hff;
    wire sys_reset = reset_shift[7];
    always @(posedge osc_50m) begin
        reset_shift <= {reset_shift[6:0], 1'b0};
    end

    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    wire [7:0] sys_rdata;
    reg [7:0] internal_sys_rdata;
    wire spi_miso_dbg;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;
    wire spi_irq_toggle;

    assign ext_reg_wr_en = sys_wr_en;
    assign ext_reg_rd_en = sys_rd_en;
    assign ext_reg_addr = sys_addr;
    assign ext_reg_wdata = sys_wdata;
    assign sys_rdata =
        (EXTERNAL_STREAM_MODE != 0 && ext_reg_rdata_valid) ?
        ext_reg_rdata : internal_sys_rdata;
    assign irq = (EXTERNAL_STREAM_MODE != 0) ?
                 ext_irq : spi_irq_toggle;

    pb_spi_reg_bridge_20260711 u_spi (
        .sys_clk(osc_50m),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(spi_irq_toggle),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    reg [7:0] scratch;
    reg [7:0] ctrl;
    reg [15:0] frame_gap_reload;
    reg telemetry_clear_toggle_sys;
    reg start_toggle_sys;
    reg [15:0] frame_gap_count_sys;
    reg frame_gap_pending_sys;
    reg tx_enable_sys_q;

    wire byte_reset_async_n = pll_lock && !sys_reset;
    reg [3:0] byte_reset_sync;
    always @(posedge byteclk or negedge byte_reset_async_n) begin
        if (!byte_reset_async_n) begin
            byte_reset_sync <= 4'b0000;
        end else begin
            byte_reset_sync <= {byte_reset_sync[2:0], 1'b1};
        end
    end
    wire byte_reset_n = byte_reset_sync[3];

    reg [7:0] ctrl_meta;
    reg [7:0] ctrl_byte;
    reg ext_tx_enable_meta;
    reg ext_tx_enable_byte;
    always @(posedge byteclk or negedge byte_reset_n) begin
        if (!byte_reset_n) begin
            ctrl_meta <= 8'd0;
            ctrl_byte <= 8'd0;
            ext_tx_enable_meta <= 1'b0;
            ext_tx_enable_byte <= 1'b0;
        end else begin
            ctrl_meta <= ctrl;
            ctrl_byte <= ctrl_meta;
            ext_tx_enable_meta <= ext_tx_enable;
            ext_tx_enable_byte <= ext_tx_enable_meta;
        end
    end

    reg phy_reset_n;
    reg phy_clock_run;
    reg phy_clocks_ready;
    reg [2:0] phy_start_count;
    always @(posedge byteclk or negedge byte_reset_async_n) begin
        if (!byte_reset_async_n) begin
            phy_reset_n <= 1'b0;
            phy_clock_run <= 1'b0;
            phy_clocks_ready <= 1'b0;
            phy_start_count <= 3'd0;
        end else if (!byte_reset_n) begin
            phy_reset_n <= 1'b0;
            phy_clock_run <= 1'b0;
            phy_clocks_ready <= 1'b0;
            phy_start_count <= 3'd0;
        end else if (!phy_reset_n) begin
            phy_reset_n <= 1'b1;
            phy_start_count <= 3'd0;
        end else if (!phy_clock_run) begin
            if (phy_start_count == 3'd3) begin
                phy_clock_run <= 1'b1;
                phy_start_count <= 3'd0;
            end else begin
                phy_start_count <= phy_start_count + 3'd1;
            end
        end else if (!phy_clocks_ready) begin
            if (phy_start_count == 3'd3) begin
                phy_clocks_ready <= 1'b1;
            end else begin
                phy_start_count <= phy_start_count + 3'd1;
            end
        end
    end

    wire clk_bit;
    wire clk_bit_90;
`ifdef SIM
    assign clk_bit = phy_clock_run ? clk_bit_raw : 1'b0;
    assign clk_bit_90 = phy_clock_run ? clk_bit_90_raw : 1'b0;
`else
    wire [3:0] phy_clock_dcs_sel = phy_clock_run ? 4'b0001 : 4'b0100;
    wire phy_clock_gnd = 1'b0;
    DCS u_data_clk_dcs (
        .CLKOUT(clk_bit),
        .CLK0(clk_bit_raw),
        .CLK1(phy_clock_gnd),
        .CLK2(phy_clock_gnd),
        .CLK3(phy_clock_gnd),
        .CLKSEL(phy_clock_dcs_sel),
        .SELFORCE(phy_clock_gnd)
    );
    defparam u_data_clk_dcs.DCS_MODE = "FALLING";
    DCS u_clock_clk_dcs (
        .CLKOUT(clk_bit_90),
        .CLK0(clk_bit_90_raw),
        .CLK1(phy_clock_gnd),
        .CLK2(phy_clock_gnd),
        .CLK3(phy_clock_gnd),
        .CLKSEL(phy_clock_dcs_sel),
        .SELFORCE(phy_clock_gnd)
    );
    defparam u_clock_clk_dcs.DCS_MODE = "FALLING";
`endif

    wire tx_enable = (EXTERNAL_STREAM_MODE != 0) ?
                     ext_tx_enable_byte : ctrl_byte[0];
    wire tx_active = tx_enable && phy_clocks_ready;
    wire core_reset_n = byte_reset_n && tx_active;

    reg scheduled_core_start;
    reg start_toggle_sync0;
    reg start_toggle_sync1;
    reg start_toggle_sync2;
    reg frame_done_toggle;
    wire core_busy;
    wire core_frame_done;
    wire [15:0] core_frame_number;
    wire [9:0] core_line_number;
    wire [4:0] core_state;
    wire payload_ready;
    wire payload_line_start;
    wire payload_underflow;
    reg [7:0] payload_byte;
    wire [15:0] pattern_payload_word =
        {payload_byte + 8'd1, payload_byte};
    wire core_start = (EXTERNAL_STREAM_MODE != 0) ?
                      ext_core_start : scheduled_core_start;
    wire [15:0] payload_word = (EXTERNAL_STREAM_MODE != 0) ?
                               ext_payload_word :
                               pattern_payload_word;
    wire payload_valid = (EXTERNAL_STREAM_MODE != 0) ?
                         ext_payload_valid : 1'b1;

    assign ext_payload_ready = payload_ready;
    assign ext_payload_line_start = payload_line_start;
    assign ext_frame_done = core_frame_done;
    assign ext_core_busy = core_busy;
    assign ext_stream_reset_n = core_reset_n;
    assign ext_payload_underflow = payload_underflow;

    always @(posedge byteclk or negedge byte_reset_n) begin
        if (!byte_reset_n) begin
            scheduled_core_start <= 1'b0;
            start_toggle_sync0 <= 1'b0;
            start_toggle_sync1 <= 1'b0;
            start_toggle_sync2 <= 1'b0;
            frame_done_toggle <= 1'b0;
        end else begin
            start_toggle_sync0 <= start_toggle_sys;
            start_toggle_sync1 <= start_toggle_sync0;
            start_toggle_sync2 <= start_toggle_sync1;
            scheduled_core_start <= tx_active &&
                                    (start_toggle_sync1 ^
                                     start_toggle_sync2);
            if (core_frame_done) begin
                frame_done_toggle <= ~frame_done_toggle;
            end
        end
    end

    always @(posedge byteclk or negedge core_reset_n) begin
        if (!core_reset_n) begin
            payload_byte <= 8'd0;
        end else if (payload_line_start) begin
            payload_byte <= 8'd0;
        end else if (payload_ready) begin
            payload_byte <= payload_byte + 8'd2;
        end
    end

    wire core_hs_clk_en;
    wire core_hs_data_en;
    wire [7:0] core_hs_clk_data;
    wire [7:0] core_hs_data0;
    wire [7:0] core_hs_data1;
    wire [1:0] core_lp_clk_out;
    wire [1:0] core_lp_data_out;

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(PAYLOAD_BYTES),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(LPX_CYCLES),
        .HS_PREP_CYCLES(HS_PREP_CYCLES),
        .HS_ZERO_CYCLES(HS_ZERO_CYCLES),
        .CLK_PREP_CYCLES(CLK_PREP_CYCLES),
        .CLK_ZERO_CYCLES(CLK_ZERO_CYCLES),
        .HS_TRAIL_CYCLES(HS_TRAIL_CYCLES),
        .HS_EXIT_CYCLES(HS_EXIT_CYCLES)
    ) u_custom_csi2 (
        .byteclk(byteclk),
        .reset_n(core_reset_n),
        .start(core_start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(payload_ready),
        .payload_line_start(payload_line_start),
        .payload_underflow(payload_underflow),
        .busy(core_busy),
        .frame_done(core_frame_done),
        .frame_number(core_frame_number),
        .line_number(core_line_number),
        .state_dbg(core_state),
        .hs_clk_en(core_hs_clk_en),
        .hs_data_en(core_hs_data_en),
        .hs_clk_data(core_hs_clk_data),
        .hs_data0(core_hs_data0),
        .hs_data1(core_hs_data1),
        .lp_clk_out(core_lp_clk_out),
        .lp_data_out(core_lp_data_out)
    );

    reg [7:0] emit_data0;
    reg [7:0] emit_data1;
    reg [7:0] emit_clk_data;
    reg emit_hs_clk_en;
    reg emit_hs_data_en;
    reg [1:0] emit_lp_clk_out;
    reg [1:0] emit_lp_data_out;
    reg emit_bit_reverse;
    reg emit_data_invert;
    reg emit_clk_invert;

    always @(posedge byteclk or negedge core_reset_n) begin
        if (!core_reset_n) begin
            emit_data0 <= 8'h00;
            emit_data1 <= 8'h00;
            emit_clk_data <= 8'haa;
            emit_hs_clk_en <= 1'b0;
            emit_hs_data_en <= 1'b0;
            emit_lp_clk_out <= 2'b11;
            emit_lp_data_out <= 2'b11;
            emit_bit_reverse <= 1'b0;
            emit_data_invert <= 1'b0;
            emit_clk_invert <= 1'b0;
        end else begin
            emit_data0 <= core_hs_data0;
            emit_data1 <= core_hs_data1;
            emit_clk_data <= core_hs_clk_data;
            emit_hs_clk_en <= core_hs_clk_en;
            emit_hs_data_en <= core_hs_data_en;
            emit_lp_clk_out <= core_lp_clk_out;
            emit_lp_data_out <= core_lp_data_out;
            emit_bit_reverse <= ctrl_byte[5];
            emit_data_invert <= ctrl_byte[3];
            emit_clk_invert <= ctrl_byte[4];
        end
    end

    wire [7:0] data0_reversed = {emit_data0[0], emit_data0[1],
                                  emit_data0[2], emit_data0[3],
                                  emit_data0[4], emit_data0[5],
                                  emit_data0[6], emit_data0[7]};
    wire [7:0] data1_reversed = {emit_data1[0], emit_data1[1],
                                  emit_data1[2], emit_data1[3],
                                  emit_data1[4], emit_data1[5],
                                  emit_data1[6], emit_data1[7]};
    wire [7:0] phy_data0_preinvert = emit_bit_reverse ? data0_reversed :
                                                               emit_data0;
    wire [7:0] phy_data1_preinvert = emit_bit_reverse ? data1_reversed :
                                                               emit_data1;
    wire [7:0] phy_data0_next = emit_data_invert ? ~phy_data0_preinvert :
                                                    phy_data0_preinvert;
    wire [7:0] phy_data1_next = emit_data_invert ? ~phy_data1_preinvert :
                                                    phy_data1_preinvert;
    // Match the board-proven clock-pair polarity by default. ctrl[4] toggles
    // back to the packetizer convention for diagnostics.
    wire [7:0] phy_clk_data_next = emit_clk_invert ? emit_clk_data :
                                                         ~emit_clk_data;
    reg [7:0] phy_data0;
    reg [7:0] phy_data1;
    reg [7:0] phy_clk_data;
    reg phy_hs_clk_en;
    reg phy_hs_data_en;
    reg [1:0] phy_lp_clk_out;
    reg [1:0] phy_lp_data_out;

    // The second bundle stage performs optional transforms and isolates them
    // from both the packet decode and the fixed OSER8 input placement.
    always @(posedge byteclk or negedge core_reset_n) begin
        if (!core_reset_n) begin
            phy_data0 <= 8'h00;
            phy_data1 <= 8'h00;
            phy_clk_data <= 8'haa;
            phy_hs_clk_en <= 1'b0;
            phy_hs_data_en <= 1'b0;
            phy_lp_clk_out <= 2'b11;
            phy_lp_data_out <= 2'b11;
        end else begin
            phy_data0 <= phy_data0_next;
            phy_data1 <= phy_data1_next;
            phy_clk_data <= phy_clk_data_next;
            phy_hs_clk_en <= tx_active && emit_hs_clk_en;
            phy_hs_data_en <= tx_active && emit_hs_data_en;
            phy_lp_clk_out <= tx_active ? emit_lp_clk_out : 2'b11;
            phy_lp_data_out <= tx_active ? emit_lp_data_out : 2'b11;
        end
    end
    wire [1:0] lp_clk_in;
    wire [1:0] lp_data0_in;
    wire [1:0] lp_data1_in;
    wire hs_ready;

    MIPI_TX_Advance_TLVDS_Top u_mipi_tx (
        .reset_n(phy_reset_n),
        .HS_CLK_P(csi_hs_clk_p),
        .HS_CLK_N(csi_hs_clk_n),
        .clk_data(phy_clk_data),
        .clk_bit(clk_bit),
        .clk_bit_90(clk_bit_90),
        .sclk(byteclk),
        .clk_lock(pll_lock),
        .hs_ready(hs_ready),
        .HS_DATA1_P(csi_hs_d1_p),
        .HS_DATA1_N(csi_hs_d1_n),
        .data_in1(phy_data1),
        .HS_DATA0_P(csi_hs_d0_p),
        .HS_DATA0_N(csi_hs_d0_n),
        .data_in0(phy_data0),
        .LP_CLK({csi_lp_clk_p, csi_lp_clk_n}),
        .lp_clk_out(phy_lp_clk_out),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(1'b1),
        .LP_DATA1({csi_lp_d1_p, csi_lp_d1_n}),
        .lp_data1_out(phy_lp_data_out),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(1'b1),
        .LP_DATA0({csi_lp_d0_p, csi_lp_d0_n}),
        .lp_data0_out(phy_lp_data_out),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(1'b1),
        .hs_clk_en(phy_hs_clk_en),
        .hs_data_en(phy_hs_data_en)
    );

    wire [15:0] hs_burst_count;
    wire [15:0] hs_active_cycles;
    wire [15:0] hs_sot_b8_count;
    wire telemetry_clear_ack_byte;

    generate
        if (ENABLE_LINK_TELEMETRY != 0) begin : gen_link_telemetry
            reg prev_hs_data_en;
            reg sot_seen_in_burst;
            reg [7:0] hs_burst_count_lo, hs_burst_count_hi;
            reg [7:0] hs_active_cycles_lo, hs_active_cycles_hi;
            reg [7:0] hs_sot_b8_count_lo, hs_sot_b8_count_hi;
            reg hs_burst_carry, hs_active_carry, hs_sot_carry;
            reg telemetry_clear_meta;
            reg telemetry_clear_sync;
            reg telemetry_clear_seen;
            reg telemetry_clear_ack_byte_q;
            reg telemetry_clear_do;

            wire hs_burst_event =
                phy_hs_data_en && !prev_hs_data_en;
            wire hs_sot_event =
                phy_hs_data_en && !sot_seen_in_burst &&
                phy_data0 == 8'hb8 && phy_data1 == 8'hb8;
            wire telemetry_clear_pulse =
                telemetry_clear_sync != telemetry_clear_seen;

            assign hs_burst_count = {
                hs_burst_count_hi, hs_burst_count_lo
            };
            assign hs_active_cycles = {
                hs_active_cycles_hi, hs_active_cycles_lo
            };
            assign hs_sot_b8_count = {
                hs_sot_b8_count_hi, hs_sot_b8_count_lo
            };
            assign telemetry_clear_ack_byte =
                telemetry_clear_ack_byte_q;

            always @(posedge byteclk or negedge byte_reset_n) begin
                if (!byte_reset_n) begin
                    telemetry_clear_meta <= 1'b0;
                    telemetry_clear_sync <= 1'b0;
                    telemetry_clear_seen <= 1'b0;
                    telemetry_clear_ack_byte_q <= 1'b0;
                    telemetry_clear_do <= 1'b0;
                end else begin
                    telemetry_clear_meta <= telemetry_clear_toggle_sys;
                    telemetry_clear_sync <= telemetry_clear_meta;
                    telemetry_clear_do <= telemetry_clear_pulse;
                    if (telemetry_clear_pulse) begin
                        telemetry_clear_seen <= telemetry_clear_sync;
                        telemetry_clear_ack_byte_q <=
                            telemetry_clear_sync;
                    end
                end
            end

            always @(posedge byteclk or negedge byte_reset_n) begin
                if (!byte_reset_n || telemetry_clear_do) begin
                    prev_hs_data_en <= 1'b0;
                    sot_seen_in_burst <= 1'b0;
                    hs_burst_count_lo <= 8'd0;
                    hs_burst_count_hi <= 8'd0;
                    hs_active_cycles_lo <= 8'd0;
                    hs_active_cycles_hi <= 8'd0;
                    hs_sot_b8_count_lo <= 8'd0;
                    hs_sot_b8_count_hi <= 8'd0;
                    hs_burst_carry <= 1'b0;
                    hs_active_carry <= 1'b0;
                    hs_sot_carry <= 1'b0;
                end else begin
                    prev_hs_data_en <= phy_hs_data_en;
                    if (!phy_hs_data_en)
                        sot_seen_in_burst <= 1'b0;
                    hs_burst_carry <= hs_burst_event &&
                                      hs_burst_count_lo == 8'hff;
                    hs_active_carry <= phy_hs_data_en &&
                                       hs_active_cycles_lo == 8'hff;
                    hs_sot_carry <= hs_sot_event &&
                                    hs_sot_b8_count_lo == 8'hff;

                    if (hs_burst_event)
                        hs_burst_count_lo <= hs_burst_count_lo + 8'd1;
                    if (phy_hs_data_en)
                        hs_active_cycles_lo <=
                            hs_active_cycles_lo + 8'd1;
                    if (hs_sot_event) begin
                        sot_seen_in_burst <= 1'b1;
                        hs_sot_b8_count_lo <=
                            hs_sot_b8_count_lo + 8'd1;
                    end
                    if (hs_burst_carry)
                        hs_burst_count_hi <= hs_burst_count_hi + 8'd1;
                    if (hs_active_carry)
                        hs_active_cycles_hi <=
                            hs_active_cycles_hi + 8'd1;
                    if (hs_sot_carry)
                        hs_sot_b8_count_hi <=
                            hs_sot_b8_count_hi + 8'd1;
                end
            end
        end else begin : gen_no_link_telemetry
            assign hs_burst_count = 16'd0;
            assign hs_active_cycles = 16'd0;
            assign hs_sot_b8_count = 16'd0;
            assign telemetry_clear_ack_byte = 1'b0;
        end
    endgenerate

    reg [15:0] frame_count_sys;
    reg frame_toggle_sync0, frame_toggle_sync1, frame_toggle_sync2;
    reg pll_sync0, pll_sync1, ready_sync0, ready_sync1;
    reg busy_sync0, busy_sync1, hsclk_sync0, hsclk_sync1;
    reg hsdata_sync0, hsdata_sync1;
    reg [4:0] state_sync0, state_sync1;
    wire [15:0] bursts_sync1;
    wire [15:0] active_sync1;
    wire [15:0] sot_sync1;
    wire telemetry_ack_sync1;
    wire telemetry_clear_busy_sys =
        (ENABLE_LINK_TELEMETRY != 0) &&
        (telemetry_clear_toggle_sys != telemetry_ack_sync1);

    generate
        if (ENABLE_LINK_TELEMETRY != 0) begin : gen_telemetry_sys_sync
            reg [15:0] bursts_sync0_q, bursts_sync1_q;
            reg [15:0] active_sync0_q, active_sync1_q;
            reg [15:0] sot_sync0_q, sot_sync1_q;
            reg telemetry_ack_sync0_q, telemetry_ack_sync1_q;

            assign bursts_sync1 = bursts_sync1_q;
            assign active_sync1 = active_sync1_q;
            assign sot_sync1 = sot_sync1_q;
            assign telemetry_ack_sync1 = telemetry_ack_sync1_q;

            always @(posedge osc_50m or posedge sys_reset) begin
                if (sys_reset) begin
                    bursts_sync0_q <= 16'd0;
                    bursts_sync1_q <= 16'd0;
                    active_sync0_q <= 16'd0;
                    active_sync1_q <= 16'd0;
                    sot_sync0_q <= 16'd0;
                    sot_sync1_q <= 16'd0;
                    telemetry_ack_sync0_q <= 1'b0;
                    telemetry_ack_sync1_q <= 1'b0;
                end else begin
                    bursts_sync0_q <= hs_burst_count;
                    bursts_sync1_q <= bursts_sync0_q;
                    active_sync0_q <= hs_active_cycles;
                    active_sync1_q <= active_sync0_q;
                    sot_sync0_q <= hs_sot_b8_count;
                    sot_sync1_q <= sot_sync0_q;
                    telemetry_ack_sync0_q <= telemetry_clear_ack_byte;
                    telemetry_ack_sync1_q <= telemetry_ack_sync0_q;
                end
            end
        end else begin : gen_no_telemetry_sys_sync
            assign bursts_sync1 = 16'd0;
            assign active_sync1 = 16'd0;
            assign sot_sync1 = 16'd0;
            assign telemetry_ack_sync1 = 1'b0;
        end
    endgenerate

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            scratch <= 8'd0;
            ctrl <= 8'd0;
            frame_gap_reload <= DEFAULT_FRAME_GAP;
            telemetry_clear_toggle_sys <= 1'b0;
            start_toggle_sys <= 1'b0;
            frame_gap_count_sys <= 16'd0;
            frame_gap_pending_sys <= 1'b0;
            tx_enable_sys_q <= 1'b0;
            frame_count_sys <= 16'd0;
            frame_toggle_sync0 <= 1'b0;
            frame_toggle_sync1 <= 1'b0;
            frame_toggle_sync2 <= 1'b0;
            pll_sync0 <= 1'b0;
            pll_sync1 <= 1'b0;
            ready_sync0 <= 1'b0;
            ready_sync1 <= 1'b0;
            busy_sync0 <= 1'b0;
            busy_sync1 <= 1'b0;
            hsclk_sync0 <= 1'b0;
            hsclk_sync1 <= 1'b0;
            hsdata_sync0 <= 1'b0;
            hsdata_sync1 <= 1'b0;
            state_sync0 <= 5'd0;
            state_sync1 <= 5'd0;
        end else begin
            tx_enable_sys_q <= ctrl[0];
            frame_toggle_sync0 <= frame_done_toggle;
            frame_toggle_sync1 <= frame_toggle_sync0;
            frame_toggle_sync2 <= frame_toggle_sync1;
            if (frame_toggle_sync1 ^ frame_toggle_sync2) begin
                frame_count_sys <= frame_count_sys + 16'd1;
            end

            if (!ctrl[0]) begin
                frame_gap_count_sys <= 16'd0;
                frame_gap_pending_sys <= 1'b0;
            end else if (!tx_enable_sys_q) begin
                frame_gap_count_sys <= INITIAL_START_TICKS;
                frame_gap_pending_sys <= 1'b1;
            end else if (frame_toggle_sync1 ^ frame_toggle_sync2) begin
                if (ctrl[1]) begin
                    frame_gap_count_sys <= 16'd0;
                    frame_gap_pending_sys <= 1'b0;
                end else begin
                    frame_gap_count_sys <= frame_gap_reload;
                    frame_gap_pending_sys <= 1'b1;
                end
            end else if (frame_gap_pending_sys) begin
                if (frame_gap_count_sys == 16'd0) begin
                    start_toggle_sys <= ~start_toggle_sys;
                    frame_gap_pending_sys <= 1'b0;
                end else begin
                    frame_gap_count_sys <= frame_gap_count_sys - 16'd1;
                end
            end
            pll_sync0 <= pll_lock;
            pll_sync1 <= pll_sync0;
            ready_sync0 <= hs_ready;
            ready_sync1 <= ready_sync0;
            busy_sync0 <= core_busy;
            busy_sync1 <= busy_sync0;
            hsclk_sync0 <= phy_hs_clk_en;
            hsclk_sync1 <= hsclk_sync0;
            hsdata_sync0 <= phy_hs_data_en;
            hsdata_sync1 <= hsdata_sync0;
            state_sync0 <= core_state;
            state_sync1 <= state_sync0;
            if (sys_wr_en) begin
                case (sys_addr)
                    8'h02: scratch <= sys_wdata;
                    8'h10: ctrl <= sys_wdata;
                    8'h13: frame_gap_reload[7:0] <= sys_wdata;
                    8'h24: frame_gap_reload[15:8] <= sys_wdata;
                    8'h19: begin
                        if ((ENABLE_LINK_TELEMETRY != 0) &&
                            sys_wdata[0] && !telemetry_clear_busy_sys) begin
                            telemetry_clear_toggle_sys <=
                                ~telemetry_clear_toggle_sys;
                        end
                    end
                    default: begin end
                endcase
            end
        end
    end

    always @* begin
        case (sys_addr)
            8'h00: internal_sys_rdata = VERSION;
            8'h01: internal_sys_rdata = BUILD_ID;
            8'h02: internal_sys_rdata = scratch;
            8'h03: internal_sys_rdata =
                {pll_sync1, ready_sync1, busy_sync1,
                 hsclk_sync1, hsdata_sync1,
                 frame_toggle_sync1, ctrl[1:0]};
            8'h04: internal_sys_rdata = {3'd0, state_sync1};
            8'h05: internal_sys_rdata = frame_count_sys[7:0];
            8'h06: internal_sys_rdata = frame_count_sys[15:8];
            8'h10: internal_sys_rdata = ctrl;
            8'h11: internal_sys_rdata = PAYLOAD_BYTES[7:0];
            8'h12: internal_sys_rdata = BYTECLK_MHZ;
            8'h13: internal_sys_rdata = frame_gap_reload[7:0];
            8'h14: internal_sys_rdata = 8'd2;
            8'h15: internal_sys_rdata = LANE_RATE_MBPS[7:0];
            8'h16: internal_sys_rdata = 8'h2a;
            8'h17: internal_sys_rdata = BUILD_ID;
            8'h18: internal_sys_rdata = DEFAULT_PACKET_GAP;
            8'h19: internal_sys_rdata =
                (ENABLE_LINK_TELEMETRY != 0) ?
                {6'd0, telemetry_clear_busy_sys,
                 telemetry_clear_toggle_sys} : 8'd0;
            8'h1a: internal_sys_rdata = bursts_sync1[7:0];
            8'h1b: internal_sys_rdata = bursts_sync1[15:8];
            8'h1c: internal_sys_rdata = active_sync1[7:0];
            8'h1d: internal_sys_rdata = active_sync1[15:8];
            8'h1e: internal_sys_rdata = sot_sync1[7:0];
            8'h1f: internal_sys_rdata = sot_sync1[15:8];
            8'h20: internal_sys_rdata = LANE_RATE_MBPS[7:0];
            8'h21: internal_sys_rdata = LANE_RATE_MBPS[15:8];
            8'h22: internal_sys_rdata = BYTECLK_KHZ[7:0];
            8'h23: internal_sys_rdata = BYTECLK_KHZ[15:8];
            8'h24: internal_sys_rdata = frame_gap_reload[15:8];
            8'h25: internal_sys_rdata = PAYLOAD_BYTES[15:8];
            8'h26: internal_sys_rdata = LINES_PER_FRAME[7:0];
            8'h27: internal_sys_rdata =
                {6'd0, LINES_PER_FRAME[9:8]};
            8'h28: internal_sys_rdata = DEFAULT_PACKET_GAP;
            8'h29: internal_sys_rdata = BYTECLK_KHZ[23:16];
            8'h2a: internal_sys_rdata =
                {7'd0, payload_underflow};
            8'h2b: internal_sys_rdata = 8'd50;
            8'h2c: internal_sys_rdata =
                {7'd0, frame_gap_pending_sys};
            8'h30: internal_sys_rdata = 8'h40;
            8'h31: internal_sys_rdata = LANE_RATE_MBPS[7:0];
            default: internal_sys_rdata = 8'he6;
        endcase
    end

    assign dbg_pin23 = byteclk;
    assign dbg_pin24 = pll_lock;
    assign dbg_pin25 = core_busy;
    assign dbg_pin26 = phy_hs_clk_en;
    assign dbg_pin27 = phy_hs_data_en;
    assign dbg_pin28 = core_state[0];
    assign dbg_pin29 = core_state[1];
    assign dbg_pin30 = frame_done_toggle ^ dbg_spi_req_toggle ^
                       dbg_sys_wr_toggle ^ dbg_sys_rd_toggle ^ spi_miso_dbg;
endmodule

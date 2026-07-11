`timescale 1ns / 1ps

module pb_stage_a_lane4_lq144_top_20260711 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire osc_50m,

    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30
);
    localparam [1:0] OSR1_BYPASS = 2'd0;
    localparam [1:0] OSR8_FILTER = 2'd3;

    reg [7:0] reset_shift = 8'hff;

    wire sys_reset = reset_shift[7];
    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    wire [7:0] sys_rdata;
    wire spi_miso_dbg;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;

    wire capture_active;
    wire [1:0] osr_mode_shadow;
    wire [15:0] channel_enable;
    wire [7:0] pll_idsel_shadow;
    wire [7:0] pll_fbdsel_shadow;
    wire [7:0] pll_odsel_shadow;
    wire [7:0] pll_profile_tag;
    wire fclk_div_path;
    wire [15:0] stage_read_addr;
    wire pll_reconfig_req_toggle;
    wire invalid_start_cfg;
    wire [7:0] invalid_cfg;
    wire dbg_start_accepted_toggle;
    wire dbg_invalid_start_toggle;
    wire dbg_guarded_write_blocked_toggle;

    wire sample_fclk;
    wire sample_pclk;
    wire pll_raw_lock;
    wire pll_reset;
    wire pll_busy;
    wire pll_ready;
    wire [16:0] lock_stable_count;

    reg [7:0] pattern_counter;
    reg capture_active_p_meta;
    reg capture_active_p_sync;
    reg pll_ready_p_meta;
    reg pll_ready_p_sync;
    reg [1:0] osr_mode_p_meta;
    reg [1:0] osr_mode_p_sync;
    reg [3:0] channel_enable_p_meta;
    reg [3:0] channel_enable_p_sync;
    wire lane_enable_p = capture_active_p_sync && pll_ready_p_sync;
    wire lane_reset_p = !lane_enable_p;
    wire [7:0] sample_ch0 =
        (osr_mode_p_sync == OSR1_BYPASS) ? pattern_counter :
        (pattern_counter[0] ? 8'hff : 8'h00);
    wire [7:0] sample_ch1 =
        (osr_mode_p_sync == OSR1_BYPASS) ? (pattern_counter + 8'h11) :
        8'hf0;
    wire [7:0] sample_ch2 =
        (osr_mode_p_sync == OSR1_BYPASS) ? (pattern_counter + 8'h22) :
        8'h1f;
    wire [7:0] sample_ch3 =
        (osr_mode_p_sync == OSR1_BYPASS) ? (pattern_counter + 8'h33) :
        8'h07;

    wire [3:0] lane_byte_valid;
    wire [7:0] lane_byte_ch0;
    wire [7:0] lane_byte_ch1;
    wire [7:0] lane_byte_ch2;
    wire [7:0] lane_byte_ch3;
    wire [15:0] lane_valid_count0;
    wire [7:0] lane_last_byte0;
    wire lane_valid_toggle0;
    wire lane_mode_active;

    reg capture_active_d;
    reg lane_valid_meta;
    reg lane_valid_sync;
    reg lane_valid_last;
    reg [7:0] lane_last_meta;
    reg [7:0] lane_last_sync;
    reg [15:0] sys_stage_count0;
    reg [7:0] sys_stage_last_byte0;

    always @(posedge osc_50m) begin
        reset_shift <= {reset_shift[6:0], 1'b0};
    end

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
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    pb_capture_reg_bank_20260711 #(
        .VERSION_VALUE(8'ha8),
        .BUILD_ID_VALUE(8'h33),
        .PLL_SDIV_VALUE(8'd4),
        .PLL_IDSEL_RESET(8'h3b),
        .PLL_FBDSEL_RESET(8'h3e),
        .PLL_ODSEL_RESET(8'h30),
        .PLL_PROFILE_RESET(8'h11),
        .USE_STAGE_STATUS(1)
    ) u_reg_bank (
        .clk(osc_50m),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_rd_en(sys_rd_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(sys_rdata),
        .pll_lock(pll_ready),
        .pll_busy(pll_busy),
        .overflow(1'b0),
        .stage_count0(sys_stage_count0),
        .stage_last_byte0(sys_stage_last_byte0),
        .stage_ptr0(16'h0000),
        .stage_block_count0(16'h0000),
        .stage_status0(8'h00),
        .stage_drop_count0(8'h00),
        .stage_overflow_count0(8'h00),
        .stage_raw_word0(32'h00000000),
        .stage_desc_level0(8'h00),
        .stage_desc_overflow_count0(8'h00),
        .capture_active(capture_active),
        .osr_mode_shadow(osr_mode_shadow),
        .channel_enable(channel_enable),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_profile_tag(pll_profile_tag),
        .fclk_div_path(fclk_div_path),
        .stage_read_addr(stage_read_addr),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .invalid_start_cfg(invalid_start_cfg),
        .invalid_cfg(invalid_cfg),
        .dbg_start_accepted_toggle(dbg_start_accepted_toggle),
        .dbg_invalid_start_toggle(dbg_invalid_start_toggle),
        .dbg_guarded_write_blocked_toggle(dbg_guarded_write_blocked_toggle)
    );

    pb_sample_clock_ctrl_20260711 #(
        .RESET_HOLD_CYCLES(RESET_HOLD_CYCLES),
        .LOCK_STABLE_CYCLES(LOCK_STABLE_CYCLES)
    ) u_sample_clock (
        .sys_clk(osc_50m),
        .sys_reset(sys_reset),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .pll_raw_lock(pll_raw_lock),
        .pll_reset(pll_reset),
        .pll_busy(pll_busy),
        .pll_ready(pll_ready),
        .lock_stable_count(lock_stable_count)
    );

    always @(posedge sample_pclk) begin
        capture_active_p_meta <= capture_active;
        capture_active_p_sync <= capture_active_p_meta;
        pll_ready_p_meta <= pll_ready;
        pll_ready_p_sync <= pll_ready_p_meta;
        osr_mode_p_meta <= osr_mode_shadow;
        osr_mode_p_sync <= osr_mode_p_meta;
        channel_enable_p_meta <= channel_enable[3:0];
        channel_enable_p_sync <= channel_enable_p_meta;

        if (lane_reset_p) begin
            pattern_counter <= 8'h00;
        end else begin
            pattern_counter <= pattern_counter + 8'd1;
        end
    end

    pb_osr8_lane4_20260711 u_lane4 (
        .clk(sample_pclk),
        .reset(lane_reset_p),
        .enable(lane_enable_p),
        .osr_mode(osr_mode_p_sync),
        .channel_enable(channel_enable_p_sync),
        .sample_valid(pll_ready_p_sync),
        .sample_ch0(sample_ch0),
        .sample_ch1(sample_ch1),
        .sample_ch2(sample_ch2),
        .sample_ch3(sample_ch3),
        .byte_valid(lane_byte_valid),
        .byte_ch0(lane_byte_ch0),
        .byte_ch1(lane_byte_ch1),
        .byte_ch2(lane_byte_ch2),
        .byte_ch3(lane_byte_ch3),
        .valid_count0(lane_valid_count0),
        .last_byte0(lane_last_byte0),
        .valid_toggle0(lane_valid_toggle0),
        .mode_active(lane_mode_active)
    );

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            capture_active_d <= 1'b0;
            lane_valid_meta <= 1'b0;
            lane_valid_sync <= 1'b0;
            lane_valid_last <= 1'b0;
            lane_last_meta <= 8'h00;
            lane_last_sync <= 8'h00;
            sys_stage_count0 <= 16'h0000;
            sys_stage_last_byte0 <= 8'h00;
        end else begin
            capture_active_d <= capture_active;
            lane_valid_meta <= lane_valid_toggle0;
            lane_valid_sync <= lane_valid_meta;
            lane_last_meta <= lane_last_byte0;
            lane_last_sync <= lane_last_meta;

            if (!capture_active_d && capture_active) begin
                sys_stage_count0 <= 16'h0000;
                sys_stage_last_byte0 <= 8'h00;
                lane_valid_last <= lane_valid_sync;
            end else if (capture_active && (lane_valid_sync != lane_valid_last)) begin
                lane_valid_last <= lane_valid_sync;
                sys_stage_count0 <= sys_stage_count0 + 16'd1;
                sys_stage_last_byte0 <= lane_last_sync;
            end else if (!capture_active) begin
                lane_valid_last <= lane_valid_sync;
            end
        end
    end

    assign dbg_pin23 = pll_ready ? sample_pclk : 1'b0;
    assign dbg_pin24 = lane_valid_toggle0;
    assign dbg_pin25 = lane_byte_valid[0];
    assign dbg_pin26 = capture_active_p_sync;
    assign dbg_pin27 = lane_mode_active;
    assign dbg_pin28 = sys_stage_last_byte0[0];
    assign dbg_pin29 = sys_stage_last_byte0[1];
    assign dbg_pin30 = sys_stage_last_byte0[2];

    wire unused_spi_miso_dbg = spi_miso_dbg;
    wire unused_dbg_spi_req_toggle = dbg_spi_req_toggle;
    wire unused_dbg_sys_wr_toggle = dbg_sys_wr_toggle;
    wire unused_dbg_sys_rd_toggle = dbg_sys_rd_toggle;
    wire unused_fclk_div_path = fclk_div_path;
    wire unused_invalid_start_cfg = invalid_start_cfg;
    wire [7:0] unused_invalid_cfg = invalid_cfg;
    wire unused_dbg_start_accepted_toggle = dbg_start_accepted_toggle;
    wire unused_dbg_invalid_start_toggle = dbg_invalid_start_toggle;
    wire unused_dbg_guarded_write_blocked_toggle = dbg_guarded_write_blocked_toggle;
    wire [7:0] unused_pll_profile_tag = pll_profile_tag;
    wire unused_pll_raw_lock = pll_raw_lock;
    wire unused_pll_reset = pll_reset;
    wire [16:0] unused_lock_stable_count = lock_stable_count;
    wire unused_sample_fclk = sample_fclk;
    wire [7:0] unused_lane_byte_ch1 = lane_byte_ch1;
    wire [7:0] unused_lane_byte_ch2 = lane_byte_ch2;
    wire [7:0] unused_lane_byte_ch3 = lane_byte_ch3;
    wire [15:0] unused_lane_valid_count0 = lane_valid_count0;
    wire [7:3] unused_stage_last_bits = sys_stage_last_byte0[7:3];
    wire [15:4] unused_channel_enable = channel_enable[15:4];
    wire unused_osr8_filter_const = (osr_mode_p_sync == OSR8_FILTER);
endmodule

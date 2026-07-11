`timescale 1ns / 1ps

module pb_stage_a_pll_sdiv4_lq144_top_20260711 #(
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
        .BUILD_ID_VALUE(8'h32),
        .PLL_SDIV_VALUE(8'd4)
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
        .stage_count0(16'h0000),
        .stage_last_byte0(8'h00),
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

    assign dbg_pin23 = pll_ready ? sample_pclk : 1'b0;
    assign dbg_pin24 = pll_ready ? sample_fclk : 1'b0;
    assign dbg_pin25 = pll_raw_lock;
    assign dbg_pin26 = pll_ready;
    assign dbg_pin27 = pll_reset || pll_busy;
    assign dbg_pin28 = pll_profile_tag[0];
    assign dbg_pin29 = pll_profile_tag[1];
    assign dbg_pin30 = pll_profile_tag[2];

    wire unused_spi_miso_dbg = spi_miso_dbg;
    wire unused_dbg_spi_req_toggle = dbg_spi_req_toggle;
    wire unused_dbg_sys_wr_toggle = dbg_sys_wr_toggle;
    wire unused_dbg_sys_rd_toggle = dbg_sys_rd_toggle;
    wire unused_capture_active = capture_active;
    wire [1:0] unused_osr_mode_shadow = osr_mode_shadow;
    wire [15:0] unused_channel_enable = channel_enable;
    wire unused_fclk_div_path = fclk_div_path;
    wire unused_invalid_start_cfg = invalid_start_cfg;
    wire [7:0] unused_invalid_cfg = invalid_cfg;
    wire unused_dbg_start_accepted_toggle = dbg_start_accepted_toggle;
    wire unused_dbg_invalid_start_toggle = dbg_invalid_start_toggle;
    wire unused_dbg_guarded_write_blocked_toggle = dbg_guarded_write_blocked_toggle;
    wire [16:0] unused_lock_stable_count = lock_stable_count;
endmodule

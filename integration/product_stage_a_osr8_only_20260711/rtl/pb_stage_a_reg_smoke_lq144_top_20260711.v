`timescale 1ns / 1ps

module pb_stage_a_reg_smoke_lq144_top_20260711 (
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
    reg [15:0] dbg_clk_div = 16'h0000;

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

    always @(posedge osc_50m) begin
        reset_shift <= {reset_shift[6:0], 1'b0};
        dbg_clk_div <= dbg_clk_div + 16'd1;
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

    pb_capture_reg_bank_20260711 u_reg_bank (
        .clk(osc_50m),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_rd_en(sys_rd_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(sys_rdata),
        .pll_lock(1'b1),
        .pll_busy(1'b0),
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

    assign dbg_pin23 = dbg_clk_div[8];
    assign dbg_pin24 = capture_active;
    assign dbg_pin25 = dbg_start_accepted_toggle;
    assign dbg_pin26 = invalid_start_cfg;
    assign dbg_pin27 = dbg_spi_req_toggle;
    assign dbg_pin28 = dbg_sys_wr_toggle;
    assign dbg_pin29 = dbg_sys_rd_toggle;
    assign dbg_pin30 = dbg_guarded_write_blocked_toggle;

    wire unused_spi_miso_dbg = spi_miso_dbg;
    wire [1:0] unused_osr_mode_shadow = osr_mode_shadow;
    wire [15:0] unused_channel_enable = channel_enable;
    wire [7:0] unused_pll_idsel_shadow = pll_idsel_shadow;
    wire [7:0] unused_pll_fbdsel_shadow = pll_fbdsel_shadow;
    wire [7:0] unused_pll_odsel_shadow = pll_odsel_shadow;
    wire [7:0] unused_pll_profile_tag = pll_profile_tag;
    wire unused_fclk_div_path = fclk_div_path;
    wire unused_pll_reconfig_req_toggle = pll_reconfig_req_toggle;
    wire [7:0] unused_invalid_cfg = invalid_cfg;
endmodule

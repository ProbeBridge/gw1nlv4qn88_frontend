`timescale 1ns / 1ps

module pb_stage_a_16ch_capture_top_20260711 #(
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
    wire [1:0] group_select;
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

    reg capture_active_p_meta;
    reg capture_active_p_sync;
    reg capture_active_p_d;
    reg pll_ready_p_meta;
    reg pll_ready_p_sync;
    reg [1:0] osr_mode_p_meta;
    reg [1:0] osr_mode_p_sync;
    reg [15:0] channel_enable_p_meta;
    reg [15:0] channel_enable_p_sync;
    reg [1:0] group_select_p_meta;
    reg [1:0] group_select_p_sync;

    wire group_enable_p = capture_active_p_sync && pll_ready_p_sync;
    wire group_clear_p = group_enable_p && !capture_active_p_d && capture_active_p_sync;
    wire group_reset_p = !pll_ready_p_sync;

    wire g0_lane_toggle;
    wire g1_lane_toggle;
    wire g2_lane_toggle;
    wire g3_lane_toggle;
    wire g0_write_pulse;
    wire g1_write_pulse;
    wire g2_write_pulse;
    wire g3_write_pulse;
    wire g0_write_toggle;
    wire g1_write_toggle;
    wire g2_write_toggle;
    wire g3_write_toggle;
    wire g0_commit_pulse;
    wire g1_commit_pulse;
    wire g2_commit_pulse;
    wire g3_commit_pulse;
    wire g0_commit_toggle;
    wire g1_commit_toggle;
    wire g2_commit_toggle;
    wire g3_commit_toggle;
    wire [15:0] g0_write_count;
    wire [15:0] g1_write_count;
    wire [15:0] g2_write_count;
    wire [15:0] g3_write_count;
    wire [15:0] g0_write_ptr;
    wire [15:0] g1_write_ptr;
    wire [15:0] g2_write_ptr;
    wire [15:0] g3_write_ptr;
    wire [15:0] g0_block_count;
    wire [15:0] g1_block_count;
    wire [15:0] g2_block_count;
    wire [15:0] g3_block_count;
    wire [7:0] g0_overflow_count;
    wire [7:0] g1_overflow_count;
    wire [7:0] g2_overflow_count;
    wire [7:0] g3_overflow_count;
    wire [7:0] g0_drop_count;
    wire [7:0] g1_drop_count;
    wire [7:0] g2_drop_count;
    wire [7:0] g3_drop_count;
    wire [7:0] g0_status;
    wire [7:0] g1_status;
    wire [7:0] g2_status;
    wire [7:0] g3_status;
    wire [31:0] g0_last_word;
    wire [31:0] g1_last_word;
    wire [31:0] g2_last_word;
    wire [31:0] g3_last_word;
    wire [31:0] g0_debug_word;
    wire [31:0] g1_debug_word;
    wire [31:0] g2_debug_word;
    wire [31:0] g3_debug_word;
    wire [7:0] g0_desc_level;
    wire [7:0] g1_desc_level;
    wire [7:0] g2_desc_level;
    wire [7:0] g3_desc_level;
    wire [7:0] g0_desc_ovf;
    wire [7:0] g1_desc_ovf;
    wire [7:0] g2_desc_ovf;
    wire [7:0] g3_desc_ovf;

    wire [63:0] group_count_p = {g3_write_count, g2_write_count, g1_write_count, g0_write_count};
    wire [63:0] group_ptr_p = {g3_write_ptr, g2_write_ptr, g1_write_ptr, g0_write_ptr};
    wire [63:0] group_block_count_p = {g3_block_count, g2_block_count, g1_block_count, g0_block_count};
    wire [31:0] group_status_p = {g3_status, g2_status, g1_status, g0_status};
    wire [31:0] group_drop_count_p = {g3_drop_count, g2_drop_count, g1_drop_count, g0_drop_count};
    wire [31:0] group_overflow_count_p = {g3_overflow_count, g2_overflow_count, g1_overflow_count, g0_overflow_count};
    wire [127:0] group_last_word_p = {g3_last_word, g2_last_word, g1_last_word, g0_last_word};
    wire [127:0] group_raw_word_p = {g3_debug_word, g2_debug_word, g1_debug_word, g0_debug_word};
    wire [31:0] group_desc_level_p = {g3_desc_level, g2_desc_level, g1_desc_level, g0_desc_level};
    wire [31:0] group_desc_ovf_p = {g3_desc_ovf, g2_desc_ovf, g1_desc_ovf, g0_desc_ovf};

    reg [63:0] sys_group_count_meta;
    reg [63:0] sys_group_count;
    reg [63:0] sys_group_ptr_meta;
    reg [63:0] sys_group_ptr;
    reg [63:0] sys_group_block_count_meta;
    reg [63:0] sys_group_block_count;
    reg [31:0] sys_group_status_meta;
    reg [31:0] sys_group_status;
    reg [31:0] sys_group_drop_count_meta;
    reg [31:0] sys_group_drop_count;
    reg [31:0] sys_group_overflow_count_meta;
    reg [31:0] sys_group_overflow_count;
    reg [127:0] sys_group_last_word_meta;
    reg [127:0] sys_group_last_word;
    reg [127:0] sys_group_raw_word_meta;
    reg [127:0] sys_group_raw_word;
    reg [31:0] sys_group_desc_level_meta;
    reg [31:0] sys_group_desc_level;
    reg [31:0] sys_group_desc_ovf_meta;
    reg [31:0] sys_group_desc_ovf;

    wire all_group_overflow =
        sys_group_status[2] | sys_group_status[10] |
        sys_group_status[18] | sys_group_status[26];

    wire selected_lane_toggle =
        (group_select_p_sync == 2'd0) ? g0_lane_toggle :
        (group_select_p_sync == 2'd1) ? g1_lane_toggle :
        (group_select_p_sync == 2'd2) ? g2_lane_toggle :
                                        g3_lane_toggle;
    wire selected_write_toggle =
        (group_select_p_sync == 2'd0) ? g0_write_toggle :
        (group_select_p_sync == 2'd1) ? g1_write_toggle :
        (group_select_p_sync == 2'd2) ? g2_write_toggle :
                                        g3_write_toggle;
    wire selected_commit_toggle =
        (group_select_p_sync == 2'd0) ? g0_commit_toggle :
        (group_select_p_sync == 2'd1) ? g1_commit_toggle :
        (group_select_p_sync == 2'd2) ? g2_commit_toggle :
                                        g3_commit_toggle;
    wire any_drop_seen = g0_status[3] | g1_status[3] | g2_status[3] | g3_status[3];
    wire any_overflow_seen = g0_status[2] | g1_status[2] | g2_status[2] | g3_status[2];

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

    pb_capture_reg_bank_16ch_20260711 #(
        .VERSION_VALUE(8'ha8),
        .BUILD_ID_VALUE(8'h36),
        .PLL_SDIV_VALUE(8'd4),
        .PLL_IDSEL_RESET(8'h3b),
        .PLL_FBDSEL_RESET(8'h3e),
        .PLL_ODSEL_RESET(8'h30),
        .PLL_PROFILE_RESET(8'h11)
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
        .all_group_overflow(all_group_overflow),
        .force_stop(1'b0),
        .group_count(sys_group_count),
        .group_ptr(sys_group_ptr),
        .group_block_count(sys_group_block_count),
        .group_status(sys_group_status),
        .group_drop_count(sys_group_drop_count),
        .group_overflow_count(sys_group_overflow_count),
        .group_last_word(sys_group_last_word),
        .group_raw_word(sys_group_raw_word),
        .group_desc_level(sys_group_desc_level),
        .group_desc_overflow_count(sys_group_desc_ovf),
        .capture_active(capture_active),
        .osr_mode_shadow(osr_mode_shadow),
        .channel_enable(channel_enable),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_profile_tag(pll_profile_tag),
        .fclk_div_path(fclk_div_path),
        .stage_read_addr(stage_read_addr),
        .group_select(group_select),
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
        capture_active_p_d <= capture_active_p_sync;
        pll_ready_p_meta <= pll_ready;
        pll_ready_p_sync <= pll_ready_p_meta;
        osr_mode_p_meta <= osr_mode_shadow;
        osr_mode_p_sync <= osr_mode_p_meta;
        channel_enable_p_meta <= channel_enable;
        channel_enable_p_sync <= channel_enable_p_meta;
        group_select_p_meta <= group_select;
        group_select_p_sync <= group_select_p_meta;
    end

    pb_stage_a_4ch_group_20260711 #(
        .PATTERN_SEED(8'h00)
    ) u_group0 (
        .clk(sample_pclk),
        .reset(group_reset_p),
        .clear(group_clear_p),
        .enable(group_enable_p),
        .osr_mode(osr_mode_p_sync),
        .channel_enable(channel_enable_p_sync[3:0]),
        .debug_read_addr(stage_read_addr),
        .lane_valid_toggle0(g0_lane_toggle),
        .ring_write_pulse(g0_write_pulse),
        .ring_write_toggle(g0_write_toggle),
        .ring_block_commit_pulse(g0_commit_pulse),
        .ring_block_commit_toggle(g0_commit_toggle),
        .ring_write_count(g0_write_count),
        .ring_write_ptr(g0_write_ptr),
        .ring_block_count(g0_block_count),
        .ring_overflow_count(g0_overflow_count),
        .ring_drop_count(g0_drop_count),
        .ring_status(g0_status),
        .ring_last_word(g0_last_word),
        .ring_debug_read_word(g0_debug_word),
        .ring_desc_level(g0_desc_level),
        .ring_desc_overflow_count(g0_desc_ovf)
    );

    pb_stage_a_4ch_group_20260711 #(
        .PATTERN_SEED(8'h40)
    ) u_group1 (
        .clk(sample_pclk),
        .reset(group_reset_p),
        .clear(group_clear_p),
        .enable(group_enable_p),
        .osr_mode(osr_mode_p_sync),
        .channel_enable(channel_enable_p_sync[7:4]),
        .debug_read_addr(stage_read_addr),
        .lane_valid_toggle0(g1_lane_toggle),
        .ring_write_pulse(g1_write_pulse),
        .ring_write_toggle(g1_write_toggle),
        .ring_block_commit_pulse(g1_commit_pulse),
        .ring_block_commit_toggle(g1_commit_toggle),
        .ring_write_count(g1_write_count),
        .ring_write_ptr(g1_write_ptr),
        .ring_block_count(g1_block_count),
        .ring_overflow_count(g1_overflow_count),
        .ring_drop_count(g1_drop_count),
        .ring_status(g1_status),
        .ring_last_word(g1_last_word),
        .ring_debug_read_word(g1_debug_word),
        .ring_desc_level(g1_desc_level),
        .ring_desc_overflow_count(g1_desc_ovf)
    );

    pb_stage_a_4ch_group_20260711 #(
        .PATTERN_SEED(8'h80)
    ) u_group2 (
        .clk(sample_pclk),
        .reset(group_reset_p),
        .clear(group_clear_p),
        .enable(group_enable_p),
        .osr_mode(osr_mode_p_sync),
        .channel_enable(channel_enable_p_sync[11:8]),
        .debug_read_addr(stage_read_addr),
        .lane_valid_toggle0(g2_lane_toggle),
        .ring_write_pulse(g2_write_pulse),
        .ring_write_toggle(g2_write_toggle),
        .ring_block_commit_pulse(g2_commit_pulse),
        .ring_block_commit_toggle(g2_commit_toggle),
        .ring_write_count(g2_write_count),
        .ring_write_ptr(g2_write_ptr),
        .ring_block_count(g2_block_count),
        .ring_overflow_count(g2_overflow_count),
        .ring_drop_count(g2_drop_count),
        .ring_status(g2_status),
        .ring_last_word(g2_last_word),
        .ring_debug_read_word(g2_debug_word),
        .ring_desc_level(g2_desc_level),
        .ring_desc_overflow_count(g2_desc_ovf)
    );

    pb_stage_a_4ch_group_20260711 #(
        .PATTERN_SEED(8'hc0)
    ) u_group3 (
        .clk(sample_pclk),
        .reset(group_reset_p),
        .clear(group_clear_p),
        .enable(group_enable_p),
        .osr_mode(osr_mode_p_sync),
        .channel_enable(channel_enable_p_sync[15:12]),
        .debug_read_addr(stage_read_addr),
        .lane_valid_toggle0(g3_lane_toggle),
        .ring_write_pulse(g3_write_pulse),
        .ring_write_toggle(g3_write_toggle),
        .ring_block_commit_pulse(g3_commit_pulse),
        .ring_block_commit_toggle(g3_commit_toggle),
        .ring_write_count(g3_write_count),
        .ring_write_ptr(g3_write_ptr),
        .ring_block_count(g3_block_count),
        .ring_overflow_count(g3_overflow_count),
        .ring_drop_count(g3_drop_count),
        .ring_status(g3_status),
        .ring_last_word(g3_last_word),
        .ring_debug_read_word(g3_debug_word),
        .ring_desc_level(g3_desc_level),
        .ring_desc_overflow_count(g3_desc_ovf)
    );

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            sys_group_count_meta <= 64'h0000000000000000;
            sys_group_count <= 64'h0000000000000000;
            sys_group_ptr_meta <= 64'h0000000000000000;
            sys_group_ptr <= 64'h0000000000000000;
            sys_group_block_count_meta <= 64'h0000000000000000;
            sys_group_block_count <= 64'h0000000000000000;
            sys_group_status_meta <= 32'h00000000;
            sys_group_status <= 32'h00000000;
            sys_group_drop_count_meta <= 32'h00000000;
            sys_group_drop_count <= 32'h00000000;
            sys_group_overflow_count_meta <= 32'h00000000;
            sys_group_overflow_count <= 32'h00000000;
            sys_group_last_word_meta <= 128'h00000000000000000000000000000000;
            sys_group_last_word <= 128'h00000000000000000000000000000000;
            sys_group_raw_word_meta <= 128'h00000000000000000000000000000000;
            sys_group_raw_word <= 128'h00000000000000000000000000000000;
            sys_group_desc_level_meta <= 32'h00000000;
            sys_group_desc_level <= 32'h00000000;
            sys_group_desc_ovf_meta <= 32'h00000000;
            sys_group_desc_ovf <= 32'h00000000;
        end else begin
            sys_group_count_meta <= group_count_p;
            sys_group_count <= sys_group_count_meta;
            sys_group_ptr_meta <= group_ptr_p;
            sys_group_ptr <= sys_group_ptr_meta;
            sys_group_block_count_meta <= group_block_count_p;
            sys_group_block_count <= sys_group_block_count_meta;
            sys_group_status_meta <= group_status_p;
            sys_group_status <= sys_group_status_meta;
            sys_group_drop_count_meta <= group_drop_count_p;
            sys_group_drop_count <= sys_group_drop_count_meta;
            sys_group_overflow_count_meta <= group_overflow_count_p;
            sys_group_overflow_count <= sys_group_overflow_count_meta;
            sys_group_last_word_meta <= group_last_word_p;
            sys_group_last_word <= sys_group_last_word_meta;
            sys_group_raw_word_meta <= group_raw_word_p;
            sys_group_raw_word <= sys_group_raw_word_meta;
            sys_group_desc_level_meta <= group_desc_level_p;
            sys_group_desc_level <= sys_group_desc_level_meta;
            sys_group_desc_ovf_meta <= group_desc_ovf_p;
            sys_group_desc_ovf <= sys_group_desc_ovf_meta;
        end
    end

    assign dbg_pin23 = pll_ready ? sample_fclk : 1'b0;
    assign dbg_pin24 = pll_ready ? sample_pclk : 1'b0;
    assign dbg_pin25 = selected_lane_toggle;
    assign dbg_pin26 = selected_write_toggle;
    assign dbg_pin27 = selected_commit_toggle;
    assign dbg_pin28 = capture_active_p_sync;
    assign dbg_pin29 = any_overflow_seen;
    assign dbg_pin30 = any_drop_seen;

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
    wire unused_write_pulse = g0_write_pulse | g1_write_pulse | g2_write_pulse | g3_write_pulse;
    wire unused_commit_pulse = g0_commit_pulse | g1_commit_pulse | g2_commit_pulse | g3_commit_pulse;
endmodule

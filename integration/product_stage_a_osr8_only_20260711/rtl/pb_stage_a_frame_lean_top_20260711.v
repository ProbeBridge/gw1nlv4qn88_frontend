`timescale 1ns / 1ps

module pb_stage_a_frame_lean_top_20260711 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000,
    parameter integer FAST_RESET_HOLD_CYCLES = 1024,
    parameter integer FAST_LOCK_STABLE_CYCLES = 100000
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
    wire [7:0] base_sys_rdata;
    wire [7:0] frame_sys_rdata;
    wire frame_reg_sel;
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

    wire fast_clk;
    wire fast_raw_lock;
    wire fast_reset_pll;
    wire fast_ready_sys;
    wire [16:0] fast_lock_stable_count;
    reg fast_ready_f_meta;
    reg fast_ready_f_sync;
    wire fast_domain_reset = sys_reset || !fast_ready_f_sync;

    wire frame_pop_req;
    wire frame_clear_req;
    wire frame_clear_sys;
    reg sys_capture_active_d;
    reg frame_clear_sys_toggle;
    reg frame_clear_f_toggle_meta;
    reg frame_clear_f_toggle_sync;
    reg frame_clear_f_toggle_seen;
    wire frame_clear_fast = frame_clear_f_toggle_sync ^ frame_clear_f_toggle_seen;

    wire enc_frame_fifo_write;
    wire [31:0] enc_frame_fifo_wdata;
    wire enc_desc_pop_pulse;
    wire enc_desc_pop_toggle;
    wire enc_frame_write_pulse;
    wire enc_frame_write_toggle;
    wire enc_release_pulse;
    wire enc_release_toggle;
    wire [15:0] enc_frame_word_count;
    wire [15:0] enc_frame_release_count;
    wire [15:0] enc_desc_pop_count;
    reg [15:0] sys_frame_word_count_meta;
    reg [15:0] sys_frame_word_count;
    reg [15:0] sys_frame_release_count_meta;
    reg [15:0] sys_frame_release_count;
    reg [15:0] sys_desc_pop_count_meta;
    reg [15:0] sys_desc_pop_count;

    wire frame_fifo_full_fast;
    reg frame_fifo_full_fast_q;
    wire frame_fifo_overflow_fast;
    reg sys_frame_fifo_full_fast_meta;
    reg sys_frame_fifo_full_fast_sync;
    reg sys_frame_fifo_overflow_fast_meta;
    reg sys_frame_fifo_overflow_fast_sync;
    wire frame_read_valid;
    wire [31:0] frame_read_word;
    wire frame_fifo_empty;
    wire frame_fifo_full_sys;
    wire [11:0] frame_fifo_level;
    wire frame_fifo_overflow_seen;
    wire frame_fifo_underflow_seen;
    wire frame_fifo_full_any_sys = frame_fifo_full_sys || sys_frame_fifo_full_fast_sync;
    wire frame_fifo_overflow_any_seen = frame_fifo_overflow_seen || sys_frame_fifo_overflow_fast_sync;
    wire frame_stop_req = frame_fifo_full_any_sys || frame_fifo_overflow_any_seen;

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

    reg capture_active_f_meta;
    reg capture_active_f_sync;
    reg [1:0] osr_mode_f_meta;
    reg [1:0] osr_mode_f_sync;
    reg [15:0] channel_enable_f_meta;
    reg [15:0] channel_enable_f_sync;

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

    wire [63:0] group_block_count_p = {g3_block_count, g2_block_count, g1_block_count, g0_block_count};
    wire [31:0] group_status_p = {g3_status, g2_status, g1_status, g0_status};
    wire [127:0] group_last_word_p = {g3_last_word, g2_last_word, g1_last_word, g0_last_word};

    reg [63:0] fast_group_block_count_meta;
    reg [63:0] fast_group_block_count;
    reg [127:0] fast_group_last_word_meta;
    reg [127:0] fast_group_last_word;
    reg [3:0] fast_group_commit_meta;
    reg [3:0] fast_group_commit_sync;
    reg [63:0] sys_group_block_count_meta;
    reg [63:0] sys_group_block_count;
    reg [31:0] sys_group_status_meta;
    reg [31:0] sys_group_status;
    reg [31:0] sys_selected_raw_word_meta;
    reg [31:0] sys_selected_raw_word;

    wire [31:0] selected_raw_word_p =
        (group_select_p_sync == 2'd0) ? g0_debug_word :
        (group_select_p_sync == 2'd1) ? g1_debug_word :
        (group_select_p_sync == 2'd2) ? g2_debug_word :
                                        g3_debug_word;

    wire raw_group_overflow =
        sys_group_status[2] | sys_group_status[10] |
        sys_group_status[18] | sys_group_status[26];
    wire all_group_overflow = frame_stop_req;

    always @(posedge osc_50m) begin
        reset_shift <= {reset_shift[6:0], 1'b0};
    end

    assign frame_reg_sel = (sys_addr >= 8'h34) && (sys_addr <= 8'h3f);
    assign sys_rdata = frame_reg_sel ? frame_sys_rdata : base_sys_rdata;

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
        .BUILD_ID_VALUE(8'h3a),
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
        .reg_rdata(base_sys_rdata),
        .pll_lock(pll_ready && fast_ready_sys),
        .pll_busy(pll_busy || !fast_ready_sys),
        .all_group_overflow(all_group_overflow),
        .force_stop(frame_stop_req),
        .group_count(64'h0000000000000000),
        .group_ptr(64'h0000000000000000),
        .group_block_count(sys_group_block_count),
        .group_status(sys_group_status),
        .group_drop_count(32'h00000000),
        .group_overflow_count(32'h00000000),
        .group_last_word(128'h00000000000000000000000000000000),
        .group_raw_word({4{sys_selected_raw_word}}),
        .group_desc_level(32'h00000000),
        .group_desc_overflow_count(32'h00000000),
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

    pb_fast_clock_80_20260711 #(
        .RESET_HOLD_CYCLES(FAST_RESET_HOLD_CYCLES),
        .LOCK_STABLE_CYCLES(FAST_LOCK_STABLE_CYCLES)
    ) u_fast_clock (
        .sys_clk(osc_50m),
        .sys_reset(sys_reset),
        .fast_clk(fast_clk),
        .fast_raw_lock(fast_raw_lock),
        .fast_reset(fast_reset_pll),
        .fast_ready(fast_ready_sys),
        .lock_stable_count(fast_lock_stable_count)
    );

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            sys_capture_active_d <= 1'b0;
            frame_clear_sys_toggle <= 1'b0;
        end else begin
            sys_capture_active_d <= capture_active;
            if (frame_clear_sys) begin
                frame_clear_sys_toggle <= ~frame_clear_sys_toggle;
            end
        end
    end

    assign frame_clear_sys = frame_clear_req || (capture_active && !sys_capture_active_d);

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            fast_ready_f_meta <= 1'b0;
            fast_ready_f_sync <= 1'b0;
            frame_clear_f_toggle_meta <= 1'b0;
            frame_clear_f_toggle_sync <= 1'b0;
            frame_clear_f_toggle_seen <= 1'b0;
            capture_active_f_meta <= 1'b0;
            capture_active_f_sync <= 1'b0;
            osr_mode_f_meta <= 2'd0;
            osr_mode_f_sync <= 2'd0;
            channel_enable_f_meta <= 16'h0000;
            channel_enable_f_sync <= 16'h0000;
            fast_group_block_count_meta <= 64'h0000000000000000;
            fast_group_block_count <= 64'h0000000000000000;
            fast_group_last_word_meta <= 128'h00000000000000000000000000000000;
            fast_group_last_word <= 128'h00000000000000000000000000000000;
            fast_group_commit_meta <= 4'h0;
            fast_group_commit_sync <= 4'h0;
        end else begin
            fast_ready_f_meta <= fast_ready_sys;
            fast_ready_f_sync <= fast_ready_f_meta;
            frame_clear_f_toggle_meta <= frame_clear_sys_toggle;
            frame_clear_f_toggle_sync <= frame_clear_f_toggle_meta;
            if (frame_clear_fast) begin
                frame_clear_f_toggle_seen <= frame_clear_f_toggle_sync;
            end
            capture_active_f_meta <= capture_active;
            capture_active_f_sync <= capture_active_f_meta;
            osr_mode_f_meta <= osr_mode_shadow;
            osr_mode_f_sync <= osr_mode_f_meta;
            channel_enable_f_meta <= channel_enable;
            channel_enable_f_sync <= channel_enable_f_meta;
            fast_group_block_count_meta <= group_block_count_p;
            fast_group_block_count <= fast_group_block_count_meta;
            fast_group_last_word_meta <= group_last_word_p;
            fast_group_last_word <= fast_group_last_word_meta;
            fast_group_commit_meta <= {g3_commit_toggle, g2_commit_toggle, g1_commit_toggle, g0_commit_toggle};
            fast_group_commit_sync <= fast_group_commit_meta;
        end
    end

    pb_replay_encoder_pipe_20260711 u_replay_encoder (
        .clk(fast_clk),
        .reset(fast_domain_reset),
        .clear(frame_clear_fast),
        .capture_active(capture_active_f_sync),
        .osr_mode(osr_mode_f_sync),
        .channel_enable(channel_enable_f_sync),
        .group_block_count(fast_group_block_count),
        .group_last_word(fast_group_last_word),
        .group_commit_toggle(fast_group_commit_sync),
        .frame_fifo_full(frame_fifo_full_fast_q),
        .frame_fifo_write(enc_frame_fifo_write),
        .frame_fifo_wdata(enc_frame_fifo_wdata),
        .desc_pop_pulse(enc_desc_pop_pulse),
        .desc_pop_toggle(enc_desc_pop_toggle),
        .frame_write_pulse(enc_frame_write_pulse),
        .frame_write_toggle(enc_frame_write_toggle),
        .release_pulse(enc_release_pulse),
        .release_toggle(enc_release_toggle),
        .frame_word_count(enc_frame_word_count),
        .frame_release_count(enc_frame_release_count),
        .desc_pop_count(enc_desc_pop_count)
    );

    pb_frame_async_fifo_20260711 #(
        .DEPTH_LOG2(9)
    ) u_frame_fifo (
        .wr_clk(fast_clk),
        .rd_clk(osc_50m),
        .reset(sys_reset),
        .wr_clear(frame_clear_fast),
        .rd_clear(frame_clear_sys),
        .write_en(enc_frame_fifo_write),
        .write_data(enc_frame_fifo_wdata),
        .wr_full(frame_fifo_full_fast),
        .wr_overflow_seen(frame_fifo_overflow_fast),
        .read_en(frame_pop_req),
        .read_data(frame_read_word),
        .read_valid(frame_read_valid),
        .rd_empty(frame_fifo_empty),
        .rd_full(frame_fifo_full_sys),
        .rd_level(frame_fifo_level),
        .rd_overflow_seen(frame_fifo_overflow_seen),
        .rd_underflow_seen(frame_fifo_underflow_seen)
    );

    pb_frame_reg_overlay_20260711 u_frame_regs (
        .clk(osc_50m),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(frame_sys_rdata),
        .frame_pop_req(frame_pop_req),
        .frame_clear_req(frame_clear_req),
        .fifo_empty(frame_fifo_empty),
        .fifo_full(frame_fifo_full_any_sys),
        .fifo_level(frame_fifo_level),
        .fifo_overflow_seen(frame_fifo_overflow_any_seen),
        .fifo_underflow_seen(frame_fifo_underflow_seen),
        .frame_read_word(frame_read_word),
        .frame_read_valid(frame_read_valid),
        .frame_word_count(sys_frame_word_count),
        .frame_release_count(sys_frame_release_count),
        .frame_write_seen(sys_frame_word_count != 16'h0000),
        .frame_release_seen(sys_frame_release_count != 16'h0000),
        .desc_pop_seen(sys_desc_pop_count != 16'h0000)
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
            sys_group_block_count_meta <= 64'h0000000000000000;
            sys_group_block_count <= 64'h0000000000000000;
            sys_group_status_meta <= 32'h00000000;
            sys_group_status <= 32'h00000000;
            sys_selected_raw_word_meta <= 32'h00000000;
            sys_selected_raw_word <= 32'h00000000;
            sys_frame_word_count_meta <= 16'h0000;
            sys_frame_word_count <= 16'h0000;
            sys_frame_release_count_meta <= 16'h0000;
            sys_frame_release_count <= 16'h0000;
            sys_desc_pop_count_meta <= 16'h0000;
            sys_desc_pop_count <= 16'h0000;
            sys_frame_fifo_full_fast_meta <= 1'b0;
            sys_frame_fifo_full_fast_sync <= 1'b0;
            sys_frame_fifo_overflow_fast_meta <= 1'b0;
            sys_frame_fifo_overflow_fast_sync <= 1'b0;
        end else if (frame_clear_sys) begin
            sys_frame_fifo_full_fast_meta <= 1'b0;
            sys_frame_fifo_full_fast_sync <= 1'b0;
            sys_frame_fifo_overflow_fast_meta <= 1'b0;
            sys_frame_fifo_overflow_fast_sync <= 1'b0;
        end else begin
            sys_group_block_count_meta <= group_block_count_p;
            sys_group_block_count <= sys_group_block_count_meta;
            sys_group_status_meta <= group_status_p;
            sys_group_status <= sys_group_status_meta;
            sys_selected_raw_word_meta <= selected_raw_word_p;
            sys_selected_raw_word <= sys_selected_raw_word_meta;
            sys_frame_word_count_meta <= enc_frame_word_count;
            sys_frame_word_count <= sys_frame_word_count_meta;
            sys_frame_release_count_meta <= enc_frame_release_count;
            sys_frame_release_count <= sys_frame_release_count_meta;
            sys_desc_pop_count_meta <= enc_desc_pop_count;
            sys_desc_pop_count <= sys_desc_pop_count_meta;
            sys_frame_fifo_full_fast_meta <= frame_fifo_full_fast_q;
            sys_frame_fifo_full_fast_sync <= sys_frame_fifo_full_fast_meta;
            sys_frame_fifo_overflow_fast_meta <= frame_fifo_overflow_fast;
            sys_frame_fifo_overflow_fast_sync <= sys_frame_fifo_overflow_fast_meta;
        end
    end

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            frame_fifo_full_fast_q <= 1'b1;
        end else if (fast_domain_reset || frame_clear_fast) begin
            frame_fifo_full_fast_q <= 1'b0;
        end else begin
            frame_fifo_full_fast_q <= frame_fifo_full_fast;
        end
    end

    assign dbg_pin23 = pll_ready ? sample_fclk : 1'b0;
    assign dbg_pin24 = pll_ready ? sample_pclk : 1'b0;
    assign dbg_pin25 = fast_ready_f_sync ? fast_clk : 1'b0;
    assign dbg_pin26 = enc_frame_write_toggle;
    assign dbg_pin27 = enc_release_toggle;
    assign dbg_pin28 = capture_active_p_sync;
    assign dbg_pin29 = frame_fifo_overflow_seen || frame_fifo_full_sys;
    assign dbg_pin30 = frame_fifo_underflow_seen;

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
    wire unused_fast_raw_lock = fast_raw_lock;
    wire unused_fast_reset_pll = fast_reset_pll;
    wire [16:0] unused_fast_lock_stable_count = fast_lock_stable_count;
    wire unused_desc_pop_pulse = enc_desc_pop_pulse;
    wire unused_frame_write_pulse = enc_frame_write_pulse;
    wire unused_release_pulse = enc_release_pulse;
    wire unused_frame_fifo_overflow_fast = frame_fifo_overflow_fast;
    wire unused_raw_group_overflow = raw_group_overflow;
    wire unused_lane_toggles = g0_lane_toggle | g1_lane_toggle | g2_lane_toggle | g3_lane_toggle;
    wire unused_write_pulse = g0_write_pulse | g1_write_pulse | g2_write_pulse | g3_write_pulse;
    wire unused_write_toggle = g0_write_toggle | g1_write_toggle | g2_write_toggle | g3_write_toggle;
    wire unused_commit_pulse = g0_commit_pulse | g1_commit_pulse | g2_commit_pulse | g3_commit_pulse;
    wire unused_commit_toggle = g0_commit_toggle | g1_commit_toggle | g2_commit_toggle | g3_commit_toggle;
    wire [63:0] unused_group_write_count = {g3_write_count, g2_write_count, g1_write_count, g0_write_count};
    wire [63:0] unused_group_write_ptr = {g3_write_ptr, g2_write_ptr, g1_write_ptr, g0_write_ptr};
    wire [31:0] unused_group_overflow_count = {g3_overflow_count, g2_overflow_count, g1_overflow_count, g0_overflow_count};
    wire [31:0] unused_group_drop_count = {g3_drop_count, g2_drop_count, g1_drop_count, g0_drop_count};
    wire [31:0] unused_group_desc_level = {g3_desc_level, g2_desc_level, g1_desc_level, g0_desc_level};
    wire [31:0] unused_group_desc_ovf = {g3_desc_ovf, g2_desc_ovf, g1_desc_ovf, g0_desc_ovf};
endmodule

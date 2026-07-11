`timescale 1ns / 1ps

module pb_stage_a_raw_ring_lq144_top_20260711 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000,
    parameter [7:0] BUILD_ID_VALUE = 8'h34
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
    reg capture_active_p_d;
    reg pll_ready_p_meta;
    reg pll_ready_p_sync;
    reg [1:0] osr_mode_p_meta;
    reg [1:0] osr_mode_p_sync;
    reg [3:0] channel_enable_p_meta;
    reg [3:0] channel_enable_p_sync;
    wire lane_enable_p = capture_active_p_sync && pll_ready_p_sync;
    wire lane_reset_p = !lane_enable_p;
    wire ring_clear_p = lane_enable_p && !capture_active_p_d && capture_active_p_sync;
    wire ring_reset_p = !pll_ready_p_sync;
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

    wire ring_write_pulse;
    wire ring_write_toggle;
    wire ring_block_commit_pulse;
    wire ring_block_commit_toggle;
    wire [15:0] ring_write_count;
    wire [15:0] ring_write_ptr;
    wire [15:0] ring_block_count;
    wire [7:0] ring_overflow_count;
    wire [7:0] ring_drop_count;
    wire [7:0] ring_status;
    wire [31:0] ring_last_word;
    wire [31:0] ring_debug_read_word;
    wire [7:0] ring_desc_level;
    wire [7:0] ring_desc_overflow_count;

    reg [15:0] sys_ring_write_count_meta;
    reg [15:0] sys_ring_write_count;
    reg [15:0] sys_ring_write_ptr_meta;
    reg [15:0] sys_ring_write_ptr;
    reg [15:0] sys_ring_block_count_meta;
    reg [15:0] sys_ring_block_count;
    reg [7:0] sys_ring_overflow_count_meta;
    reg [7:0] sys_ring_overflow_count;
    reg [7:0] sys_ring_drop_count_meta;
    reg [7:0] sys_ring_drop_count;
    reg [7:0] sys_ring_status_meta;
    reg [7:0] sys_ring_status;
    reg [31:0] sys_ring_last_word_meta;
    reg [31:0] sys_ring_last_word;
    reg [31:0] sys_ring_debug_word_meta;
    reg [31:0] sys_ring_debug_word;
    reg [7:0] sys_ring_desc_level_meta;
    reg [7:0] sys_ring_desc_level;
    reg [7:0] sys_ring_desc_ovf_meta;
    reg [7:0] sys_ring_desc_ovf;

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
        .BUILD_ID_VALUE(BUILD_ID_VALUE),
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
        .overflow(sys_ring_status[2]),
        .stage_count0(sys_ring_write_count),
        .stage_last_byte0(sys_ring_last_word[7:0]),
        .stage_ptr0(sys_ring_write_ptr),
        .stage_block_count0(sys_ring_block_count),
        .stage_status0(sys_ring_status),
        .stage_drop_count0(sys_ring_drop_count),
        .stage_overflow_count0(sys_ring_overflow_count),
        .stage_raw_word0(sys_ring_debug_word),
        .stage_desc_level0(sys_ring_desc_level),
        .stage_desc_overflow_count0(sys_ring_desc_ovf),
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
        capture_active_p_d <= capture_active_p_sync;
        pll_ready_p_meta <= pll_ready;
        pll_ready_p_sync <= pll_ready_p_meta;
        osr_mode_p_meta <= osr_mode_shadow;
        osr_mode_p_sync <= osr_mode_p_meta;
        channel_enable_p_meta <= channel_enable[3:0];
        channel_enable_p_sync <= channel_enable_p_meta;

        if (lane_reset_p || ring_clear_p) begin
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

    pb_raw_ring_4ch_20260711 #(
        .ADDR_WIDTH(8),
        .BLOCK_WORDS(64),
        .DESC_DEPTH_LOG2(4)
    ) u_raw_ring (
        .clk(sample_pclk),
        .reset(ring_reset_p),
        .clear(ring_clear_p),
        .enable(lane_enable_p),
        .byte_valid(lane_byte_valid),
        .byte_ch0(lane_byte_ch0),
        .byte_ch1(lane_byte_ch1),
        .byte_ch2(lane_byte_ch2),
        .byte_ch3(lane_byte_ch3),
        .debug_read_addr(stage_read_addr),
        .write_pulse(ring_write_pulse),
        .write_toggle(ring_write_toggle),
        .block_commit_pulse(ring_block_commit_pulse),
        .block_commit_toggle(ring_block_commit_toggle),
        .write_count(ring_write_count),
        .write_ptr(ring_write_ptr),
        .block_count(ring_block_count),
        .overflow_count(ring_overflow_count),
        .drop_count(ring_drop_count),
        .status(ring_status),
        .last_word(ring_last_word),
        .debug_read_word(ring_debug_read_word),
        .desc_level(ring_desc_level),
        .desc_overflow_count(ring_desc_overflow_count)
    );

    always @(posedge osc_50m or posedge sys_reset) begin
        if (sys_reset) begin
            sys_ring_write_count_meta <= 16'h0000;
            sys_ring_write_count <= 16'h0000;
            sys_ring_write_ptr_meta <= 16'h0000;
            sys_ring_write_ptr <= 16'h0000;
            sys_ring_block_count_meta <= 16'h0000;
            sys_ring_block_count <= 16'h0000;
            sys_ring_overflow_count_meta <= 8'h00;
            sys_ring_overflow_count <= 8'h00;
            sys_ring_drop_count_meta <= 8'h00;
            sys_ring_drop_count <= 8'h00;
            sys_ring_status_meta <= 8'h00;
            sys_ring_status <= 8'h00;
            sys_ring_last_word_meta <= 32'h00000000;
            sys_ring_last_word <= 32'h00000000;
            sys_ring_debug_word_meta <= 32'h00000000;
            sys_ring_debug_word <= 32'h00000000;
            sys_ring_desc_level_meta <= 8'h00;
            sys_ring_desc_level <= 8'h00;
            sys_ring_desc_ovf_meta <= 8'h00;
            sys_ring_desc_ovf <= 8'h00;
        end else begin
            sys_ring_write_count_meta <= ring_write_count;
            sys_ring_write_count <= sys_ring_write_count_meta;
            sys_ring_write_ptr_meta <= ring_write_ptr;
            sys_ring_write_ptr <= sys_ring_write_ptr_meta;
            sys_ring_block_count_meta <= ring_block_count;
            sys_ring_block_count <= sys_ring_block_count_meta;
            sys_ring_overflow_count_meta <= ring_overflow_count;
            sys_ring_overflow_count <= sys_ring_overflow_count_meta;
            sys_ring_drop_count_meta <= ring_drop_count;
            sys_ring_drop_count <= sys_ring_drop_count_meta;
            sys_ring_status_meta <= ring_status;
            sys_ring_status <= sys_ring_status_meta;
            sys_ring_last_word_meta <= ring_last_word;
            sys_ring_last_word <= sys_ring_last_word_meta;
            sys_ring_debug_word_meta <= ring_debug_read_word;
            sys_ring_debug_word <= sys_ring_debug_word_meta;
            sys_ring_desc_level_meta <= ring_desc_level;
            sys_ring_desc_level <= sys_ring_desc_level_meta;
            sys_ring_desc_ovf_meta <= ring_desc_overflow_count;
            sys_ring_desc_ovf <= sys_ring_desc_ovf_meta;
        end
    end

    assign dbg_pin23 = pll_ready ? sample_fclk : 1'b0;
    assign dbg_pin24 = pll_ready ? sample_pclk : 1'b0;
    assign dbg_pin25 = lane_valid_toggle0;
    assign dbg_pin26 = ring_write_toggle;
    assign dbg_pin27 = ring_block_commit_toggle;
    assign dbg_pin28 = capture_active_p_sync;
    assign dbg_pin29 = ring_status[2];
    assign dbg_pin30 = ring_status[3];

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
    wire [15:0] unused_lane_valid_count0 = lane_valid_count0;
    wire [7:0] unused_lane_last_byte0 = lane_last_byte0;
    wire unused_lane_mode_active = lane_mode_active;
    wire unused_ring_block_commit_pulse = ring_block_commit_pulse;
    wire [15:4] unused_channel_enable = channel_enable[15:4];
    wire unused_osr8_filter_const = (osr_mode_p_sync == OSR8_FILTER);
endmodule

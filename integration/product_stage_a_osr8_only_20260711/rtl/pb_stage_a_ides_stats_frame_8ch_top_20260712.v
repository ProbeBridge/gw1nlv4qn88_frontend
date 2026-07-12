`timescale 1ns / 1ps

module pb_stage_a_ides_stats_frame_8ch_top_20260712 #(
    parameter integer FAST_RESET_HOLD_CYCLES = 1024,
    parameter integer FAST_LOCK_STABLE_CYCLES = 100000,
    parameter integer SAMPLE_RESET_HOLD_CYCLES = 1024,
    parameter integer SAMPLE_LOCK_STABLE_CYCLES = 100000
) (
    input  wire        osc_50m,

    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output wire        spi_miso,
    output wire        irq,

    input  wire [7:0]  la_din_p,
    input  wire [7:0]  la_ref_n,

    output wire        dbg_pin23,
    output wire        dbg_pin24,
    output wire        dbg_pin29,
    output wire        dbg_pin30,
    output wire        bank2_vccio33_anchor
);
    reg [7:0] por_shift = 8'hff;
    always @(posedge osc_50m) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire por_reset = por_shift[7];

    wire fast_clk;
    wire fast_raw_lock;
    wire fast_reset_pll;
    wire fast_ready_ref;
    wire [16:0] fast_lock_stable_count;

    pb_fast_clock_75_20260712 #(
        .RESET_HOLD_CYCLES(FAST_RESET_HOLD_CYCLES),
        .LOCK_STABLE_CYCLES(FAST_LOCK_STABLE_CYCLES)
    ) u_fast_clock (
        .sys_clk(osc_50m),
        .sys_reset(por_reset),
        .fast_clk(fast_clk),
        .fast_raw_lock(fast_raw_lock),
        .fast_reset(fast_reset_pll),
        .fast_ready(fast_ready_ref),
        .lock_stable_count(fast_lock_stable_count)
    );

    reg [2:0] fast_reset_pipe = 3'b111;
    wire fast_reset_request = por_reset || !fast_ready_ref;
    always @(posedge fast_clk or posedge fast_reset_request) begin
        if (fast_reset_request) begin
            fast_reset_pipe <= 3'b111;
        end else begin
            fast_reset_pipe <= {fast_reset_pipe[1:0], 1'b0};
        end
    end
    wire sys_reset = fast_reset_pipe[2];

    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    wire [7:0] sys_rdata;
    wire [7:0] base_sys_rdata;
    wire [7:0] frame_sys_rdata;
    wire frame_reg_sel = (sys_addr[7:4] == 4'h3) &&
                         (sys_addr[3:2] != 2'b00);
    assign sys_rdata = frame_reg_sel ? frame_sys_rdata : base_sys_rdata;

    wire spi_miso_dbg;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;
    wire frame_burst_start;
    wire frame_burst_take;
    wire frame_burst_abort;
    wire [6:0] frame_burst_length;
    wire [7:0] frame_burst_data;
    wire frame_burst_valid;

    pb_spi_reg_bridge_20260711 u_spi_bridge (
        .sys_clk(fast_clk),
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
        .sys_burst_start(frame_burst_start),
        .sys_burst_take(frame_burst_take),
        .sys_burst_abort(frame_burst_abort),
        .sys_burst_length(frame_burst_length),
        .sys_burst_data(frame_burst_data),
        .sys_burst_valid(frame_burst_valid),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    wire capture_active;
    wire [1:0] mode_shadow;
    wire [15:0] channel_enable_raw;
    wire [15:0] channel_enable = {8'h00, channel_enable_raw[7:0]};
    wire input_source_synthetic;
    wire trigger_enable_cfg;
    wire [1:0] trigger_mode_cfg;
    wire [15:0] trigger_mask_cfg;
    wire [15:0] trigger_value_cfg;
    wire [1:0] trigger_pre_blocks_cfg;
    wire [1:0] trigger_post_blocks_cfg;
    wire [38:0] trigger_config_bus = {
        trigger_enable_cfg, trigger_mode_cfg, trigger_mask_cfg,
        trigger_value_cfg, trigger_pre_blocks_cfg, trigger_post_blocks_cfg
    };
    wire [7:0] pll_idsel_shadow;
    wire [7:0] pll_fbdsel_shadow;
    wire [7:0] pll_odsel_shadow;
    wire [7:0] pll_profile_tag;
    wire fclk_div_path;
    wire pll_reconfig_req_toggle;
    wire invalid_start_cfg;
    wire [7:0] invalid_cfg;

    wire sample_fclk;
    wire sample_pclk;
    wire sample_pll_clkout;
    wire sample_pll_clkoutd;
    wire sample_io_reset;
    wire sample_pll_raw_lock;
    wire sample_pll_reset;
    wire sample_pll_busy;
    wire sample_pll_ready;
    wire [16:0] sample_lock_stable_count;
    wire sample_path_reset_active;
    reg sample_pll_ready_fast_meta;
    reg sample_pll_ready_fast_sync;
    reg sample_pll_busy_fast_meta;
    reg sample_pll_busy_fast_sync;

    pb_sample_clock_ctrl_80_20260712 #(
        .RESET_HOLD_CYCLES(SAMPLE_RESET_HOLD_CYCLES),
        .LOCK_STABLE_CYCLES(SAMPLE_LOCK_STABLE_CYCLES)
    ) u_sample_clock (
        .ref_clk_50m(osc_50m),
        .ctrl_clk(fast_clk),
        .ctrl_reset(sys_reset),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .fclk_div_path(fclk_div_path),
        .pll_clkout(sample_pll_clkout),
        .pll_clkoutd(sample_pll_clkoutd),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_io_reset(sample_io_reset),
        .pll_raw_lock(sample_pll_raw_lock),
        .pll_reset(sample_pll_reset),
        .pll_busy(sample_pll_busy),
        .pll_ready(sample_pll_ready),
        .lock_stable_count(sample_lock_stable_count),
        .path_reset_active(sample_path_reset_active)
    );

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            sample_pll_ready_fast_meta <= 1'b0;
            sample_pll_ready_fast_sync <= 1'b0;
            sample_pll_busy_fast_meta <= 1'b1;
            sample_pll_busy_fast_sync <= 1'b1;
        end else begin
            sample_pll_ready_fast_meta <= sample_pll_ready;
            sample_pll_ready_fast_sync <= sample_pll_ready_fast_meta;
            sample_pll_busy_fast_meta <= sample_pll_busy;
            sample_pll_busy_fast_sync <= sample_pll_busy_fast_meta;
        end
    end

    wire frame_pop_req;
    wire frame_clear_req;
    reg capture_active_d;
    wire capture_start_sys = capture_active && !capture_active_d;
    wire clear_event_fast = frame_clear_req || capture_start_sys;

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            capture_active_d <= 1'b0;
        end else begin
            capture_active_d <= capture_active;
        end
    end

    reg clear_req_toggle_fast;
    reg clear_busy_fast;
    reg clear_ack_fast_meta;
    reg clear_ack_fast_sync;
    reg clear_ack_toggle_cap;
    wire frame_clear_fast = clear_event_fast || clear_busy_fast;
    reg frame_clear_datapath_q;

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            clear_req_toggle_fast <= 1'b0;
            clear_busy_fast <= 1'b0;
            clear_ack_fast_meta <= 1'b0;
            clear_ack_fast_sync <= 1'b0;
            frame_clear_datapath_q <= 1'b1;
        end else begin
            frame_clear_datapath_q <= frame_clear_fast;
            clear_ack_fast_meta <= clear_ack_toggle_cap;
            clear_ack_fast_sync <= clear_ack_fast_meta;

            if (clear_event_fast && !clear_busy_fast) begin
                clear_req_toggle_fast <= ~clear_req_toggle_fast;
                clear_busy_fast <= 1'b1;
            end else if (clear_busy_fast &&
                         (clear_ack_fast_sync == clear_req_toggle_fast)) begin
                clear_busy_fast <= 1'b0;
            end
        end
    end

    reg capture_active_cap_meta;
    reg capture_active_cap_sync;
    reg capture_active_cap_d;
    reg sample_ready_cap_meta;
    reg sample_ready_cap_sync;
    reg [15:0] channel_enable_cap_meta;
    reg [15:0] channel_enable_cap_sync;
    reg source_synthetic_cap_meta;
    reg source_synthetic_cap_sync;
    reg [15:0] session_channel_enable_cap;
    reg session_source_synthetic_cap;
    reg [38:0] trigger_config_cap_meta;
    reg [38:0] trigger_config_cap_sync;
    reg [38:0] session_trigger_config_cap;
    reg clear_req_cap_meta;
    reg clear_req_cap_sync;
    reg clear_req_cap_seen;
    reg cap_clear;
    reg capture_enable_cap;
    reg capture_session_cleared_cap;

    wire capture_start_cap = capture_active_cap_sync && !capture_active_cap_d;
    wire clear_request_cap = clear_req_cap_sync ^ clear_req_cap_seen;
    // Capture start already creates a fast-domain clear request. Use only the
    // acknowledged toggle here so one start cannot create two independently
    // phased sample-domain clear pulses.
    wire cap_clear_event = clear_request_cap;
    wire [3:0] active_group_mask_cap = {
        |session_channel_enable_cap[15:12],
        |session_channel_enable_cap[11:8],
        |session_channel_enable_cap[7:4],
        |session_channel_enable_cap[3:0]
    };
    wire session_trigger_enable_cap = session_trigger_config_cap[38];
    wire [1:0] session_trigger_mode_cap = session_trigger_config_cap[37:36];
    wire [15:0] session_trigger_mask_cap = session_trigger_config_cap[35:20];
    wire [15:0] session_trigger_value_cap = session_trigger_config_cap[19:4];
    wire [1:0] session_trigger_pre_cap = session_trigger_config_cap[3:2];
    wire [1:0] session_trigger_post_cap = session_trigger_config_cap[1:0];

    always @(posedge sample_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            capture_active_cap_meta <= 1'b0;
            capture_active_cap_sync <= 1'b0;
            capture_active_cap_d <= 1'b0;
            sample_ready_cap_meta <= 1'b0;
            sample_ready_cap_sync <= 1'b0;
            channel_enable_cap_meta <= 16'h0000;
            channel_enable_cap_sync <= 16'h0000;
            source_synthetic_cap_meta <= 1'b1;
            source_synthetic_cap_sync <= 1'b1;
            session_channel_enable_cap <= 16'hffff;
            session_source_synthetic_cap <= 1'b1;
            trigger_config_cap_meta <= {1'b0, 2'b00, 16'h0001,
                                        16'h0000, 2'd0, 2'd0};
            trigger_config_cap_sync <= {1'b0, 2'b00, 16'h0001,
                                        16'h0000, 2'd0, 2'd0};
            session_trigger_config_cap <= {1'b0, 2'b00, 16'h0001,
                                           16'h0000, 2'd0, 2'd0};
            clear_req_cap_meta <= 1'b0;
            clear_req_cap_sync <= 1'b0;
            clear_req_cap_seen <= 1'b0;
            clear_ack_toggle_cap <= 1'b0;
            cap_clear <= 1'b1;
            capture_enable_cap <= 1'b0;
            capture_session_cleared_cap <= 1'b0;
        end else begin
            capture_active_cap_meta <= capture_active;
            capture_active_cap_sync <= capture_active_cap_meta;
            capture_active_cap_d <= capture_active_cap_sync;
            sample_ready_cap_meta <= sample_pll_ready;
            sample_ready_cap_sync <= sample_ready_cap_meta;
            channel_enable_cap_meta <= channel_enable;
            channel_enable_cap_sync <= channel_enable_cap_meta;
            source_synthetic_cap_meta <= input_source_synthetic;
            source_synthetic_cap_sync <= source_synthetic_cap_meta;
            trigger_config_cap_meta <= trigger_config_bus;
            trigger_config_cap_sync <= trigger_config_cap_meta;
            if (capture_start_cap) begin
                session_channel_enable_cap <= channel_enable_cap_sync;
                session_source_synthetic_cap <= source_synthetic_cap_sync;
                session_trigger_config_cap <= trigger_config_cap_sync;
            end
            clear_req_cap_meta <= clear_req_toggle_fast;
            clear_req_cap_sync <= clear_req_cap_meta;
            cap_clear <= cap_clear_event;
            // A capture-start request is generated after capture_active rises,
            // so the meta stage also covers the rare phase where the request
            // reaches this domain one edge before capture_active_cap_sync.
            if (!capture_active_cap_sync && !capture_active_cap_meta)
                capture_session_cleared_cap <= 1'b0;
            if (clear_request_cap &&
                (capture_active_cap_sync || capture_active_cap_meta))
                capture_session_cleared_cap <= 1'b1;

            if (cap_clear_event || cap_clear ||
                !capture_session_cleared_cap)
                capture_enable_cap <= 1'b0;
            else
                capture_enable_cap <= capture_active_cap_sync &&
                                      sample_ready_cap_sync;
            if (clear_request_cap) begin
                clear_req_cap_seen <= clear_req_cap_sync;
                clear_ack_toggle_cap <= clear_req_cap_sync;
            end
        end
    end

    wire [63:0] ides_channel_major_8ch;
    wire [127:0] ides_channel_major = {64'd0, ides_channel_major_8ch};
    wire [127:0] synthetic_channel_major;
    wire synthetic_valid;
    wire [15:0] synthetic_sample_base;

    pb_tlvds_ides8_8ch_20260712 u_ides (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(sample_io_reset),
        .calib(1'b0),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(ides_channel_major_8ch)
    );

    pb_synthetic_counter16_cm_20260712 u_synthetic (
        .clk(sample_pclk),
        .reset(sys_reset),
        .clear(cap_clear),
        .enable(capture_enable_cap),
        .valid(synthetic_valid),
        .sample_base(synthetic_sample_base),
        .channel_major(synthetic_channel_major)
    );

    wire [127:0] source_channel_major_full = session_source_synthetic_cap ?
        synthetic_channel_major : ides_channel_major;
    wire [127:0] source_channel_major = {64'd0,
                                         source_channel_major_full[63:0]};
    wire source_valid = session_source_synthetic_cap ? synthetic_valid :
        capture_enable_cap;
    reg [127:0] source_input_q;
    reg source_input_valid_q;
    reg source_input_capture_enable_q;
    reg [127:0] source_channel_major_q;
    reg [15:0] source_byte_changed_q;
    reg source_valid_q;
    reg source_capture_enable_q;
    wire [15:0] source_byte_changed_next;
    genvar source_ch;
    generate
        for (source_ch = 0; source_ch < 16;
             source_ch = source_ch + 1) begin : gen_source_changed
            assign source_byte_changed_next[source_ch] =
                source_input_q[source_ch * 8 +: 8] !=
                source_channel_major_q[source_ch * 8 +: 8];
        end
    endgenerate

    // Isolate the IDES/synthetic source from the byte comparators. The second
    // stage compares this registered beat with the previous accepted beat.
    always @(posedge sample_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            source_input_q <= 128'd0;
            source_input_valid_q <= 1'b0;
            source_input_capture_enable_q <= 1'b0;
            source_channel_major_q <= 128'd0;
            source_byte_changed_q <= 16'd0;
            source_valid_q <= 1'b0;
            source_capture_enable_q <= 1'b0;
        end else if (cap_clear) begin
            source_input_valid_q <= 1'b0;
            source_input_capture_enable_q <= 1'b0;
            source_byte_changed_q <= 16'd0;
            source_valid_q <= 1'b0;
            source_capture_enable_q <= 1'b0;
        end else begin
            if (source_valid) begin
                source_input_q <= source_channel_major;
            end
            source_input_valid_q <= source_valid;
            source_input_capture_enable_q <= capture_enable_cap &&
                                             (|active_group_mask_cap);

            if (source_input_valid_q) begin
                source_channel_major_q <= source_input_q;
                source_byte_changed_q <= source_byte_changed_next;
            end else begin
                source_byte_changed_q <= 16'd0;
            end
            source_valid_q <= source_input_valid_q;
            source_capture_enable_q <= source_input_capture_enable_q;
        end
    end

    wire slot_available_cap;
    wire next_block_permit_cap;
    wire producer_capacity_stop;
    wire [2:0] producer_gray_cap;
    wire [2:0] producer_level_cap;
    reg ring_slot_available_cap_q;
    reg ring_next_block_permit_cap_q;

    // Ownership changes at block granularity. Register its two decisions so
    // Gray decoding and level arithmetic cannot enter the per-beat BSRAM
    // write enable/data cone.
    always @(posedge sample_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            ring_slot_available_cap_q <= 1'b1;
            ring_next_block_permit_cap_q <= 1'b1;
        end else if (cap_clear) begin
            ring_slot_available_cap_q <= 1'b1;
            ring_next_block_permit_cap_q <= 1'b1;
        end else begin
            ring_slot_available_cap_q <= slot_available_cap;
            ring_next_block_permit_cap_q <= next_block_permit_cap;
        end
    end

    wire shared_input_block_done;
    wire shared_block_commit;
    wire shared_capacity_stop_cap;
    wire shared_error_cap;
    wire [3:0] group_input_block_done = {4{shared_input_block_done}};
    wire [3:0] group_block_commit = {4{shared_block_commit}};
    wire [3:0] enc_ring_rd_en;
    wire [3:0] ring_rd_en = {2'b00, enc_ring_rd_en[1:0]};
    wire [8:0] ring_rd_addr;
    wire [143:0] ring_rd_data;
    wire [3:0] ring_rd_valid;
    wire [143:0] enc_ring_rd_data = {72'd0, ring_rd_data[71:0]};
    wire [3:0] enc_ring_rd_valid = {2'b00, ring_rd_valid[1:0]};
    wire trigger_armed_cap;
    wire trigger_fired_cap;
    wire trigger_complete_cap;
    wire [15:0] trigger_block_id_cap;
    wire [9:0] trigger_sample_offset_cap;

    pb_cm_ring_stats_16ch_shared_20260712 u_ring (
        .cap_clk(sample_pclk),
        .fast_clk(fast_clk),
        .reset(sys_reset),
        .cap_clear(cap_clear),
        .fast_clear(frame_clear_datapath_q),
        .capture_enable(source_capture_enable_q && !trigger_complete_cap),
        .slot_available(ring_slot_available_cap_q),
        .next_block_permit(ring_next_block_permit_cap_q),
        .channel_enable(session_channel_enable_cap),
        .channel_any_enabled(source_capture_enable_q && !trigger_complete_cap),
        .source_valid(source_valid_q),
        .channel_major(source_channel_major_q),
        .byte_changed(source_byte_changed_q),
        .input_block_done(shared_input_block_done),
        .block_commit(shared_block_commit),
        .capture_slot(),
        .capacity_stop(shared_capacity_stop_cap),
        .error(shared_error_cap),
        .fast_rd_en(ring_rd_en),
        .fast_rd_addr(ring_rd_addr),
        .fast_rd_data(ring_rd_data),
        .fast_rd_valid(ring_rd_valid)
    );

    pb_sample_trigger_8ch_20260712 u_trigger (
        .clk(sample_pclk),
        .reset(sys_reset),
        .clear(cap_clear),
        .capture_enable(source_capture_enable_q && !trigger_complete_cap),
        .source_valid(source_valid_q),
        .channel_major(source_channel_major_q[63:0]),
        .input_block_done(shared_input_block_done),
        .trigger_enable(session_trigger_enable_cap),
        .trigger_mode(session_trigger_mode_cap),
        .trigger_mask(session_trigger_mask_cap),
        .trigger_value(session_trigger_value_cap),
        .pre_blocks(session_trigger_pre_cap),
        .post_blocks(session_trigger_post_cap),
        .armed(trigger_armed_cap),
        .fired(trigger_fired_cap),
        .complete(trigger_complete_cap),
        .trigger_block_id(trigger_block_id_cap),
        .trigger_sample_offset(trigger_sample_offset_cap)
    );

    wire enc_frame_valid;
    wire [31:0] enc_frame_data;
    wire enc_capacity_stop;
    wire enc_error;
    wire [15:0] enc_release_count;

    wire frame_fifo_full;
    wire frame_fifo_overflow;
    wire [11:0] frame_fifo_wr_level;
    wire [11:0] frame_fifo_free_words;
    reg [15:0] session_channel_enable_fast;
    reg session_source_synthetic_fast;
    reg [38:0] session_trigger_config_fast;
    wire [28:0] trigger_status_cap_bus = {
        trigger_armed_cap, trigger_fired_cap, trigger_complete_cap,
        trigger_block_id_cap, trigger_sample_offset_cap
    };
    reg [28:0] trigger_status_fast_meta;
    reg [28:0] trigger_status_fast_sync;
    wire session_trigger_enable_fast = session_trigger_config_fast[38];
    wire [1:0] session_trigger_pre_fast = session_trigger_config_fast[3:2];

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            session_channel_enable_fast <= 16'hffff;
            session_source_synthetic_fast <= 1'b1;
            session_trigger_config_fast <= {1'b0, 2'b00, 16'h0001,
                                            16'h0000, 2'd0, 2'd0};
            trigger_status_fast_meta <= 29'd0;
            trigger_status_fast_sync <= 29'd0;
        end else begin
            trigger_status_fast_meta <= trigger_status_cap_bus;
            trigger_status_fast_sync <= trigger_status_fast_meta;
            if (capture_start_sys) begin
                session_channel_enable_fast <= channel_enable;
                session_source_synthetic_fast <= input_source_synthetic;
                session_trigger_config_fast <= trigger_config_bus;
            end
        end
    end

    pb_stats_replay_encoder_word_pipeline_20260712 u_encoder (
        .cap_clk(sample_pclk),
        .fast_clk(fast_clk),
        .reset(sys_reset),
        .cap_clear(cap_clear),
        .fast_clear(frame_clear_datapath_q),
        .capture_enable_cap(capture_enable_cap && !trigger_complete_cap),
        .trigger_enable_fast(session_trigger_enable_fast),
        .trigger_fired_fast(trigger_status_fast_sync[27]),
        .pretrigger_keep_fast(session_trigger_pre_fast),
        .active_group_mask_cap(active_group_mask_cap),
        .group_input_block_done(group_input_block_done),
        .group_block_commit(group_block_commit),
        .slot_available_cap(slot_available_cap),
        .next_block_permit_cap(next_block_permit_cap),
        .producer_capacity_stop(producer_capacity_stop),
        .producer_gray_cap(producer_gray_cap),
        .producer_level_cap(producer_level_cap),
        .channel_enable_fast(session_channel_enable_fast),
        .source_synthetic_fast(session_source_synthetic_fast),
        .ring_rd_data(enc_ring_rd_data),
        .ring_rd_valid(enc_ring_rd_valid),
        .ring_rd_en(enc_ring_rd_en),
        .ring_rd_addr(ring_rd_addr),
        .frame_free_words(frame_fifo_free_words),
        // This is the FIFO's only writer. Whole-frame admission reserves the
        // exact word count before HDR0, so the accepted frame cannot back up.
        .frame_ready(1'b1),
        .frame_valid(enc_frame_valid),
        .frame_data(enc_frame_data),
        .capacity_stop(enc_capacity_stop),
        .error(enc_error),
        .consumer_gray_fast(),
        .consumer_level_fast(),
        .frame_word_count(),
        .frame_count(),
        .release_count(enc_release_count),
        .raw_channel_count(),
        .rle_channel_count()
    );

    wire frame_fifo_write_accept;
    wire [31:0] frame_read_word;
    wire frame_read_valid;
    wire frame_fifo_empty;
    wire frame_fifo_rd_full;
    wire [11:0] frame_fifo_level;
    wire frame_fifo_rd_overflow;
    wire frame_fifo_underflow;
    wire frame_burst_underflow;
    wire frame_burst_fifo_read_req;
    reg [15:0] frame_accepted_word_count;

    pb_frame_sync_fifo_20260712 #(
        .DEPTH_LOG2(11)
    ) u_frame_fifo (
        .clk(fast_clk),
        .reset(sys_reset),
        .clear(frame_clear_datapath_q),
        .write_en(enc_frame_valid),
        .write_data(enc_frame_data),
        .full(frame_fifo_full),
        .overflow_seen(frame_fifo_overflow),
        .level(frame_fifo_wr_level),
        .free_words(frame_fifo_free_words),
        .write_accept(frame_fifo_write_accept),
        .read_en(frame_pop_req || frame_burst_fifo_read_req),
        .read_data(frame_read_word),
        .read_valid(frame_read_valid),
        .empty(frame_fifo_empty),
        .underflow_seen(frame_fifo_underflow)
    );

    assign frame_fifo_rd_full = frame_fifo_full;
    assign frame_fifo_level = frame_fifo_wr_level;
    assign frame_fifo_rd_overflow = frame_fifo_overflow;

    pb_frame_burst_reader_20260712 u_frame_burst_reader (
        .clk(fast_clk),
        .reset(sys_reset),
        .clear(frame_clear_datapath_q),
        .burst_start(frame_burst_start),
        .burst_take(frame_burst_take),
        .burst_abort(frame_burst_abort),
        .burst_length(frame_burst_length),
        .burst_data(frame_burst_data),
        .burst_valid(frame_burst_valid),
        .underflow_seen(frame_burst_underflow),
        .fifo_empty(frame_fifo_empty),
        .fifo_read_req(frame_burst_fifo_read_req),
        .fifo_read_word(frame_read_word),
        .fifo_read_valid(frame_read_valid)
    );

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            frame_accepted_word_count <= 16'd0;
        end else if (frame_clear_datapath_q) begin
            frame_accepted_word_count <= 16'd0;
        end else if (frame_fifo_write_accept) begin
            frame_accepted_word_count <= frame_accepted_word_count + 16'd1;
        end
    end

    reg producer_stop_meta;
    reg producer_stop_sync;
    reg ring_stop_meta;
    reg ring_stop_sync;
    reg ring_error_meta;
    reg ring_error_sync;
    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            producer_stop_meta <= 1'b0;
            producer_stop_sync <= 1'b0;
            ring_stop_meta <= 1'b0;
            ring_stop_sync <= 1'b0;
            ring_error_meta <= 1'b0;
            ring_error_sync <= 1'b0;
        end else begin
            producer_stop_meta <= producer_capacity_stop;
            producer_stop_sync <= producer_stop_meta;
            ring_stop_meta <= shared_capacity_stop_cap;
            ring_stop_sync <= ring_stop_meta;
            ring_error_meta <= shared_error_cap;
            ring_error_sync <= ring_error_meta;
        end
    end

    wire frame_capacity_stop = enc_capacity_stop || producer_stop_sync ||
                               ring_stop_sync;
    wire frame_encoder_error = enc_error || ring_error_sync;
    wire force_stop = frame_capacity_stop || frame_encoder_error ||
                      frame_fifo_full || frame_fifo_overflow;
    wire capture_stop = force_stop || trigger_status_fast_sync[26];

    wire [31:0] last_pop_word;
    wire last_pop_valid;
    pb_frame_reg_overlay_product_20260712 u_frame_regs (
        .clk(fast_clk),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(frame_sys_rdata),
        .frame_pop_req(frame_pop_req),
        .frame_clear_req(frame_clear_req),
        .fifo_empty(frame_fifo_empty),
        .fifo_full(frame_fifo_full || frame_fifo_rd_full),
        .fifo_level(frame_fifo_level),
        .fifo_overflow_seen(frame_fifo_overflow || frame_fifo_rd_overflow),
        .fifo_underflow_seen(frame_fifo_underflow || frame_burst_underflow),
        .capacity_stop(frame_capacity_stop),
        .encoder_error(frame_encoder_error),
        .frame_read_word(frame_read_word),
        .frame_read_valid(frame_read_valid),
        .accepted_word_count(frame_accepted_word_count),
        .frame_release_count(enc_release_count),
        .last_pop_word(last_pop_word),
        .last_pop_valid(last_pop_valid)
    );

    pb_capture_reg_bank_product_20260712 #(
        .VERSION_VALUE(8'ha8),
        .BUILD_ID_VALUE(8'h40),
        .PLL_SDIV_VALUE(8'd20),
        .PLL_IDSEL_RESET(8'h3b),
        .PLL_FBDSEL_RESET(8'h3e),
        .PLL_ODSEL_RESET(8'h30),
        .PLL_PROFILE_RESET(8'h11),
        .VALID_TRIGGER_MASK(16'h00ff)
    ) u_reg_bank (
        .clk(fast_clk),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_rd_en(sys_rd_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(base_sys_rdata),
        .pll_lock(sample_pll_ready_fast_sync),
        .pll_busy(sample_pll_busy_fast_sync),
        .force_stop(force_stop),
        .trigger_armed(trigger_status_fast_sync[28]),
        .trigger_fired(trigger_status_fast_sync[27]),
        .trigger_complete(trigger_status_fast_sync[26]),
        .trigger_block_id(trigger_status_fast_sync[25:10]),
        .trigger_sample_offset(trigger_status_fast_sync[9:0]),
        .capture_active(capture_active),
        .mode_shadow(mode_shadow),
        .channel_enable(channel_enable_raw),
        .pll_idsel_shadow(pll_idsel_shadow),
        .pll_fbdsel_shadow(pll_fbdsel_shadow),
        .pll_odsel_shadow(pll_odsel_shadow),
        .pll_profile_tag(pll_profile_tag),
        .fclk_div_path(fclk_div_path),
        .trigger_enable(trigger_enable_cfg),
        .trigger_mode(trigger_mode_cfg),
        .trigger_mask(trigger_mask_cfg),
        .trigger_value(trigger_value_cfg),
        .trigger_pre_blocks(trigger_pre_blocks_cfg),
        .trigger_post_blocks(trigger_post_blocks_cfg),
        .input_source_synthetic(input_source_synthetic),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .invalid_start_cfg(invalid_start_cfg),
        .invalid_cfg(invalid_cfg)
    );

    assign dbg_pin23 = sample_pclk;
    assign dbg_pin24 = capture_enable_cap;
    assign dbg_pin29 = enc_frame_valid && !frame_fifo_full;
    assign dbg_pin30 = capture_stop;
    assign bank2_vccio33_anchor = 1'b0;

    wire unused_fast_status = fast_raw_lock | fast_reset_pll |
                              fast_lock_stable_count[0];
    wire unused_sample_status = sample_pll_clkout | sample_pll_clkoutd |
        sample_pll_raw_lock | sample_pll_reset | sample_path_reset_active |
        sample_lock_stable_count[0];
    wire unused_control = mode_shadow[0] | pll_profile_tag[0] |
        invalid_start_cfg | invalid_cfg[0];
    wire unused_spi_debug = spi_miso_dbg | dbg_spi_req_toggle |
                            dbg_sys_wr_toggle | dbg_sys_rd_toggle;
    wire unused_frame_debug = frame_fifo_write_accept |
        frame_fifo_wr_level[0] | last_pop_word[0] | last_pop_valid |
        producer_gray_cap[0] | synthetic_sample_base[0];
endmodule

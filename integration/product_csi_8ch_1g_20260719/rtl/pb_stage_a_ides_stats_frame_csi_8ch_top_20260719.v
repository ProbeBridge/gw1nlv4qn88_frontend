`timescale 1ns / 1ps

module pb_stage_a_ides_stats_frame_csi_8ch_top_20260719 #(
    parameter integer FAST_RESET_HOLD_CYCLES = 1024,
    parameter integer FAST_LOCK_STABLE_CYCLES = 100000,
    parameter integer SAMPLE_RESET_HOLD_CYCLES = 1024,
    parameter integer SAMPLE_LOCK_STABLE_CYCLES = 100000,
    parameter integer CSI_LINES_PER_FRAME = 8
) (
    input  wire        osc_50m,

    input  wire        spi_cs_n,
    input  wire        spi_sck,
    input  wire        spi_mosi,
    output wire        spi_miso,
    output wire        irq,

    input  wire [3:0]  la_din_p,
    input  wire [3:0]  la_ref_n,

    inout  wire        csi_lp_clk_n,
    inout  wire        csi_lp_clk_p,
    inout  wire        csi_lp_d0_n,
    inout  wire        csi_lp_d0_p,
    inout  wire        csi_lp_d1_n,
    inout  wire        csi_lp_d1_p,
    output wire        csi_hs_clk_n,
    output wire        csi_hs_clk_p,
    output wire        csi_hs_d0_n,
    output wire        csi_hs_d0_p,
    output wire        csi_hs_d1_n,
    output wire        csi_hs_d1_p,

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

    localparam [16:0] FAST_LOCK_STABLE_CYCLES_U17 =
        FAST_LOCK_STABLE_CYCLES;
    wire fast_clk = osc_50m;
    wire csi_byteclk;
    wire csi_clk_bit_raw;
    wire csi_clk_bit_90_raw;
    wire fast_raw_lock;
    reg [16:0] fast_lock_stable_count;
    wire fast_lock_stable =
        fast_lock_stable_count == FAST_LOCK_STABLE_CYCLES_U17;
    wire fast_ready_ref = !por_reset && fast_raw_lock && fast_lock_stable;

    pb_csi_encoder_clock_1000m_4ch_20260720 u_csi_encoder_clock (
        .clkin_50m(osc_50m),
        .clk_bit_500m(csi_clk_bit_raw),
        .clk_bit_90_500m(csi_clk_bit_90_raw),
        .byteclk_125m(csi_byteclk),
        .lock(fast_raw_lock)
    );

    always @(posedge osc_50m or posedge por_reset) begin
        if (por_reset || !fast_raw_lock) begin
            fast_lock_stable_count <= 17'd0;
        end else if (!fast_lock_stable) begin
            fast_lock_stable_count <= fast_lock_stable_count + 17'd1;
        end
    end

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
    wire [7:0] frame_overlay_rdata;
    reg  [7:0] csi_status_rdata;
    wire csi_status_reg_sel = (sys_addr >= 8'h38) &&
                              (sys_addr <= 8'h3b);
    wire frame_reg_sel = (sys_addr[7:4] == 4'h3) &&
                         (sys_addr[3:2] != 2'b00);
    assign sys_rdata = frame_reg_sel ? frame_sys_rdata : base_sys_rdata;
    assign frame_sys_rdata = csi_status_reg_sel ? csi_status_rdata :
                                                      frame_overlay_rdata;

    wire spi_miso_dbg;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;
    wire spi_irq_legacy;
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
        .irq(spi_irq_legacy),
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
    wire [15:0] channel_enable = {12'h000, channel_enable_raw[3:0]};
    wire input_source_synthetic;
    wire trigger_enable_cfg;
    wire [1:0] trigger_mode_cfg;
    wire [15:0] trigger_mask_cfg;
    wire [15:0] trigger_value_cfg;
    wire [1:0] trigger_pre_blocks_cfg;
    wire [1:0] trigger_post_blocks_cfg;
    wire trigger_arm_req_toggle;
    wire trigger_ack_req_toggle;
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
    wire sample_io_reset;
    wire sample_pll_raw_lock;
    wire sample_pll_ready;
    reg sample_pll_ready_fast_meta;
    reg sample_pll_ready_fast_sync;

    pb_sample_clock_fixed_80_ext_qualified_20260720 #(
        .LOCK_STABLE_CYCLES(SAMPLE_LOCK_STABLE_CYCLES)
    ) u_sample_clock (
        .ref_clk_50m(osc_50m),
        .reset(por_reset),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_io_reset(sample_io_reset),
        .pll_lock(sample_pll_raw_lock),
        .ready(sample_pll_ready)
    );

    wire cap_reset_request = sys_reset;
    (* syn_preserve = 1 *) reg [2:0] cap_reset_pipe = 3'b111;
    always @(posedge sample_pclk or posedge cap_reset_request) begin
        if (cap_reset_request)
            cap_reset_pipe <= 3'b111;
        else
            cap_reset_pipe <= {cap_reset_pipe[1:0], 1'b0};
    end
    wire cap_reset = cap_reset_pipe[2];

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            sample_pll_ready_fast_meta <= 1'b0;
            sample_pll_ready_fast_sync <= 1'b0;
        end else begin
            sample_pll_ready_fast_meta <= sample_pll_ready;
            sample_pll_ready_fast_sync <= sample_pll_ready_fast_meta;
        end
    end

    wire frame_pop_req;
    wire frame_clear_req;
    reg capture_active_d;
    wire capture_start_sys = capture_active && !capture_active_d;
    wire sample_clock_fault_fast =
        capture_active && !sample_pll_ready_fast_sync;
    wire clear_event_fast = frame_clear_req || capture_start_sys ||
                            sample_clock_fault_fast;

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

    always @(posedge sample_pclk or posedge cap_reset) begin
        if (cap_reset) begin
            capture_active_cap_meta <= 1'b0;
            capture_active_cap_sync <= 1'b0;
            capture_active_cap_d <= 1'b0;
            sample_ready_cap_meta <= 1'b0;
            sample_ready_cap_sync <= 1'b0;
            channel_enable_cap_meta <= 16'h0000;
            channel_enable_cap_sync <= 16'h0000;
            source_synthetic_cap_meta <= 1'b1;
            source_synthetic_cap_sync <= 1'b1;
            session_channel_enable_cap <= 16'h000f;
            session_source_synthetic_cap <= 1'b1;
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
            if (capture_start_cap) begin
                session_channel_enable_cap <= channel_enable_cap_sync;
                session_source_synthetic_cap <= source_synthetic_cap_sync;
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

    // The SPI configuration is bundled data: it is written before ARM and is
    // guarded against changes while armed/fired. The synchronized ARM toggle
    // arrives several capture clocks after that stable bus; only the command
    // toggles therefore require individual synchronizers.
    reg trigger_arm_cap_meta;
    reg trigger_arm_cap_sync;
    reg trigger_arm_cap_seen;
    reg trigger_ack_cap_meta;
    reg trigger_ack_cap_sync;
    reg trigger_ack_cap_seen;
    wire trigger_arm_event_cap =
        trigger_arm_cap_sync ^ trigger_arm_cap_seen;
    wire trigger_ack_event_cap =
        trigger_ack_cap_sync ^ trigger_ack_cap_seen;

    always @(posedge sample_pclk or posedge cap_reset) begin
        if (cap_reset) begin
            trigger_arm_cap_meta <= 1'b0;
            trigger_arm_cap_sync <= 1'b0;
            trigger_arm_cap_seen <= 1'b0;
            trigger_ack_cap_meta <= 1'b0;
            trigger_ack_cap_sync <= 1'b0;
            trigger_ack_cap_seen <= 1'b0;
        end else begin
            trigger_arm_cap_meta <= trigger_arm_req_toggle;
            trigger_arm_cap_sync <= trigger_arm_cap_meta;
            trigger_arm_cap_seen <= trigger_arm_cap_sync;
            trigger_ack_cap_meta <= trigger_ack_req_toggle;
            trigger_ack_cap_sync <= trigger_ack_cap_meta;
            trigger_ack_cap_seen <= trigger_ack_cap_sync;
        end
    end

    wire [31:0] ides_channel_major_4ch;
    wire [127:0] synthetic_channel_major;
    wire synthetic_valid;
    wire [15:0] synthetic_sample_base;

    pb_tlvds_ides8_4ch_dcs_reset_candidate_20260720 u_ides (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(sample_io_reset),
        .calib(1'b0),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(ides_channel_major_4ch)
    );

    pb_synthetic_counter16_cm_20260712 u_synthetic (
        .clk(sample_pclk),
        .reset(cap_reset),
        .clear(cap_clear),
        .enable(capture_enable_cap),
        .valid(synthetic_valid),
        .sample_base(synthetic_sample_base),
        .channel_major(synthetic_channel_major)
    );

    wire [31:0] source_channel_major = session_source_synthetic_cap ?
        synthetic_channel_major[31:0] : ides_channel_major_4ch;
    wire source_valid = session_source_synthetic_cap ? synthetic_valid :
        capture_enable_cap;
    reg [31:0] source_input_q;
    reg source_input_valid_q;
    reg source_input_capture_enable_q;
    reg [31:0] source_channel_major_q;
    reg [3:0] source_byte_changed_q;
    reg source_valid_q;
    reg source_capture_enable_q;
    wire [3:0] source_byte_changed_next;
    genvar source_ch;
    generate
        for (source_ch = 0; source_ch < 4;
             source_ch = source_ch + 1) begin : gen_source_changed
            assign source_byte_changed_next[source_ch] =
                source_input_q[source_ch * 8 +: 8] !=
                source_channel_major_q[source_ch * 8 +: 8];
        end
    endgenerate

    // Isolate the IDES/synthetic source from the byte comparators. The second
    // stage compares this registered beat with the previous accepted beat.
    always @(posedge sample_pclk or posedge cap_reset) begin
        if (cap_reset) begin
            source_input_q <= 32'd0;
            source_input_valid_q <= 1'b0;
            source_input_capture_enable_q <= 1'b0;
            source_channel_major_q <= 32'd0;
            source_byte_changed_q <= 4'd0;
            source_valid_q <= 1'b0;
            source_capture_enable_q <= 1'b0;
        end else if (cap_clear) begin
            source_input_valid_q <= 1'b0;
            source_input_capture_enable_q <= 1'b0;
            source_byte_changed_q <= 4'd0;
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
                source_byte_changed_q <= 4'd0;
            end
            source_valid_q <= source_input_valid_q;
            source_capture_enable_q <= source_input_capture_enable_q;
        end
    end

    wire slot_available_cap;
    wire next_block_permit_cap;
    wire producer_capacity_stop;
    wire [3:0] producer_gray_cap;
    wire [3:0] producer_level_cap;
    reg ring_slot_available_cap_q;
    reg ring_next_block_permit_cap_q;

    // Ownership changes at block granularity. Register its two decisions so
    // Gray decoding and level arithmetic cannot enter the per-beat BSRAM
    // write enable/data cone.
    always @(posedge sample_pclk or posedge cap_reset) begin
        if (cap_reset) begin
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
    wire [2:0] ring_capture_slot;
    wire ring_sample_accept;
    wire ring_rd_en;
    wire [9:0] ring_rd_addr;
    wire [35:0] ring_rd_data;
    wire ring_rd_valid;
    pb_cm_ring_stats_4ch_8slot_20260720 u_ring (
        .cap_clk(sample_pclk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(sys_reset),
        .cap_clear(cap_clear),
        .fast_clear(frame_clear_datapath_q),
        .capture_enable(source_capture_enable_q),
        .slot_available(ring_slot_available_cap_q),
        .next_block_permit(ring_next_block_permit_cap_q),
        .channel_enable(session_channel_enable_cap[3:0]),
        .channel_any_enabled(source_capture_enable_q),
        .source_valid(source_valid_q),
        .channel_major(source_channel_major_q),
        .byte_changed(source_byte_changed_q),
        .input_block_done(shared_input_block_done),
        .block_commit(shared_block_commit),
        .capture_slot(ring_capture_slot),
        .sample_accept(ring_sample_accept),
        .capacity_stop(shared_capacity_stop_cap),
        .error(shared_error_cap),
        .fast_rd_en(ring_rd_en),
        .fast_rd_addr(ring_rd_addr),
        .fast_rd_data(ring_rd_data),
        .fast_rd_valid(ring_rd_valid)
    );

    wire trigger_armed_cap;
    wire trigger_fired_cap;
    wire trigger_blocked_cap;
    pb_stream_trigger_8ch_20260720 u_stream_trigger (
        .clk(sample_pclk),
        .reset(cap_reset),
        .clear(cap_clear),
        .sample_accept(ring_sample_accept),
        .channel_major(source_channel_major_q),
        .input_block_done(shared_input_block_done),
        .trigger_enable(trigger_enable_cfg),
        .trigger_mode(trigger_mode_cfg),
        .trigger_mask(trigger_mask_cfg[3:0]),
        .trigger_value(trigger_value_cfg[3:0]),
        .arm_event(trigger_arm_event_cap),
        .ack_event(trigger_ack_event_cap),
        .armed(trigger_armed_cap),
        .fired(trigger_fired_cap),
        .block_triggered(trigger_blocked_cap)
    );

    wire [7:0] slot_trigger_fast;
    pb_trigger_slot_tags_8_20260720 u_trigger_tags (
        .cap_clk(sample_pclk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(sys_reset),
        .cap_clear(cap_clear),
        .input_block_done(shared_input_block_done),
        .next_capture_slot(ring_capture_slot),
        .block_triggered(trigger_blocked_cap),
        .slot_trigger_fast(slot_trigger_fast)
    );

    wire enc_frame_valid;
    wire [31:0] enc_frame_data;
    wire enc_capacity_stop;
    wire enc_error;
    wire [15:0] enc_release_count;

    wire frame_fifo_full;
    wire frame_fifo_overflow;
    wire [12:0] frame_fifo_wr_level;
    wire [12:0] frame_fifo_free_words_u13;
    // FIFO free-space status is registered without the current write in its
    // combinational cone. Reserve three words for the registering edge, the
    // encoder's observation cycle, and a possible admission-edge write.
    wire [12:0] frame_fifo_free_words_safe_u13 =
        (frame_fifo_free_words_u13 > 13'd3) ?
            (frame_fifo_free_words_u13 - 13'd3) : 13'd0;
    wire [11:0] frame_fifo_free_words =
        frame_fifo_free_words_safe_u13[12] ? 12'hfff :
                                             frame_fifo_free_words_safe_u13[11:0];
    reg [15:0] session_channel_enable_fast;
    reg session_source_synthetic_fast;
    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            session_channel_enable_fast <= 16'h000f;
            session_source_synthetic_fast <= 1'b1;
        end else begin
            if (capture_start_sys) begin
                session_channel_enable_fast <= channel_enable;
                session_source_synthetic_fast <= input_source_synthetic;
            end
        end
    end

    pb_stats_replay_encoder_c4_20260720 #(
        .TRIGGER_TAG_ENABLE(1)
    ) u_encoder (
        .cap_clk(sample_pclk),
        .fast_clk(fast_clk),
        .cap_reset(cap_reset),
        .fast_reset(sys_reset),
        .cap_clear(cap_clear),
        .fast_clear(frame_clear_datapath_q),
        .capture_enable_cap(capture_enable_cap),
        .trigger_enable_fast(1'b0),
        .trigger_fired_fast(
            slot_trigger_fast[enc_release_count[2:0]]),
        .pretrigger_keep_fast(2'd0),
        .input_block_done(shared_input_block_done),
        .block_commit(shared_block_commit),
        .slot_available_cap(slot_available_cap),
        .next_block_permit_cap(next_block_permit_cap),
        .producer_capacity_stop(producer_capacity_stop),
        .producer_gray_cap(producer_gray_cap),
        .producer_level_cap(producer_level_cap),
        .channel_enable_fast(session_channel_enable_fast[3:0]),
        .source_synthetic_fast(session_source_synthetic_fast),
        .ring_rd_data(ring_rd_data),
        .ring_rd_valid(ring_rd_valid),
        .ring_rd_en(ring_rd_en),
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
    wire [31:0] frame_fifo_read_word;
    wire frame_fifo_read_valid;
    wire [31:0] frame_read_word = 32'd0;
    wire frame_read_valid = 1'b0;
    wire frame_fifo_empty;
    wire frame_fifo_rd_full;
    wire [11:0] frame_fifo_level;
    wire frame_fifo_rd_overflow;
    wire frame_fifo_underflow;
    wire frame_fifo_empty_fast = frame_fifo_wr_level == 13'd0;
    reg frame_fifo_underflow_fast_meta;
    reg frame_fifo_underflow_fast_sync;
    wire [12:0] frame_fifo_rd_level;
    wire csi_fifo_read_req;

    pb_frame_async_fifo_4096x32_20260719 u_frame_fifo (
        .wr_clk(fast_clk),
        .rd_clk(csi_byteclk),
        .reset(sys_reset),
        .wr_clear(frame_clear_datapath_q),
        .rd_clear(frame_clear_datapath_q),
        .write_en(enc_frame_valid),
        .write_data(enc_frame_data),
        .wr_full(frame_fifo_full),
        .wr_overflow_seen(frame_fifo_overflow),
        .wr_level(frame_fifo_wr_level),
        .wr_free_words(frame_fifo_free_words_u13),
        .write_accept(frame_fifo_write_accept),
        .read_en(csi_fifo_read_req),
        .read_data(frame_fifo_read_word),
        .read_valid(frame_fifo_read_valid),
        .rd_empty(frame_fifo_empty),
        .rd_full(frame_fifo_rd_full),
        .rd_level(frame_fifo_rd_level),
        .rd_overflow_seen(frame_fifo_rd_overflow),
        .rd_underflow_seen(frame_fifo_underflow)
    );

    assign frame_fifo_level = frame_fifo_wr_level[12] ? 12'hfff :
                                                       frame_fifo_wr_level[11:0];
    assign frame_burst_data = 8'd0;
    assign frame_burst_valid = 1'b0;

    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset || frame_clear_datapath_q) begin
            frame_fifo_underflow_fast_meta <= 1'b0;
            frame_fifo_underflow_fast_sync <= 1'b0;
        end else begin
            frame_fifo_underflow_fast_meta <= frame_fifo_underflow;
            frame_fifo_underflow_fast_sync <=
                frame_fifo_underflow_fast_meta;
        end
    end

    reg producer_stop_meta;
    reg producer_stop_sync;
    reg ring_stop_meta;
    reg ring_stop_sync;
    reg ring_error_meta;
    reg ring_error_sync;
    reg trigger_armed_fast_meta;
    reg trigger_armed_fast_sync;
    reg trigger_fired_fast_meta;
    reg trigger_fired_fast_sync;
    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            producer_stop_meta <= 1'b0;
            producer_stop_sync <= 1'b0;
            ring_stop_meta <= 1'b0;
            ring_stop_sync <= 1'b0;
            ring_error_meta <= 1'b0;
            ring_error_sync <= 1'b0;
            trigger_armed_fast_meta <= 1'b0;
            trigger_armed_fast_sync <= 1'b0;
            trigger_fired_fast_meta <= 1'b0;
            trigger_fired_fast_sync <= 1'b0;
        end else begin
            producer_stop_meta <= producer_capacity_stop;
            producer_stop_sync <= producer_stop_meta;
            ring_stop_meta <= shared_capacity_stop_cap;
            ring_stop_sync <= ring_stop_meta;
            ring_error_meta <= shared_error_cap;
            ring_error_sync <= ring_error_meta;
            trigger_armed_fast_meta <= trigger_armed_cap;
            trigger_armed_fast_sync <= trigger_armed_fast_meta;
            trigger_fired_fast_meta <= trigger_fired_cap;
            trigger_fired_fast_sync <= trigger_fired_fast_meta;
        end
    end

    // The physical IRQ is a sticky trigger level. The SPI bridge's historical
    // per-request toggle remains internal for diagnostics only.
    assign irq = trigger_fired_fast_sync;

    wire frame_capacity_stop = enc_capacity_stop || producer_stop_sync ||
                               ring_stop_sync;
    wire frame_encoder_error = enc_error || ring_error_sync;
    wire force_stop = frame_capacity_stop || frame_encoder_error ||
                      frame_fifo_full || frame_fifo_overflow ||
                      sample_clock_fault_fast;
    wire capture_stop = force_stop;

    wire [31:0] last_pop_word;
    wire last_pop_valid;
    pb_frame_reg_overlay_product_20260712 u_frame_regs (
        .clk(fast_clk),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(frame_overlay_rdata),
        .frame_pop_req(frame_pop_req),
        .frame_clear_req(frame_clear_req),
        .fifo_empty(frame_fifo_empty_fast),
        .fifo_full(frame_fifo_full),
        .fifo_level(frame_fifo_level),
        .fifo_overflow_seen(frame_fifo_overflow),
        .fifo_underflow_seen(frame_fifo_underflow_fast_sync),
        .capacity_stop(frame_capacity_stop),
        .encoder_error(frame_encoder_error),
        .frame_read_word(frame_read_word),
        .frame_read_valid(frame_read_valid),
        .accepted_word_count(16'd0),
        .frame_release_count(enc_release_count),
        .last_pop_word(last_pop_word),
        .last_pop_valid(last_pop_valid)
    );

    pb_capture_reg_bank_csi_lean_20260719 #(
        .VERSION_VALUE(8'hc8),
        .BUILD_ID_VALUE(8'hc4)
    ) u_reg_bank (
        .clk(fast_clk),
        .reset(sys_reset),
        .reg_wr_en(sys_wr_en),
        .reg_rd_en(sys_rd_en),
        .reg_addr(sys_addr),
        .reg_wdata(sys_wdata),
        .reg_rdata(base_sys_rdata),
        .pll_lock(sample_pll_ready_fast_sync),
        .pll_busy(!sample_pll_ready_fast_sync),
        .force_stop(force_stop),
        .trigger_armed(trigger_armed_fast_sync),
        .trigger_fired(trigger_fired_fast_sync),
        .trigger_complete(1'b0),
        .trigger_block_id(16'd0),
        .trigger_sample_offset(10'd0),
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
        .trigger_arm_req_toggle(trigger_arm_req_toggle),
        .trigger_ack_req_toggle(trigger_ack_req_toggle),
        .input_source_synthetic(input_source_synthetic),
        .pll_reconfig_req_toggle(pll_reconfig_req_toggle),
        .invalid_start_cfg(invalid_start_cfg),
        .invalid_cfg(invalid_cfg)
    );

    // CSI byte-domain reset and a synchronized copy of the frame flush.
    wire byte_reset_async_n = fast_raw_lock && !por_reset;
    reg [3:0] byte_reset_sync;
    reg frame_clear_byte_meta;
    reg frame_clear_byte_sync;
    always @(posedge csi_byteclk or negedge byte_reset_async_n) begin
        if (!byte_reset_async_n) begin
            byte_reset_sync <= 4'b0000;
            frame_clear_byte_meta <= 1'b1;
            frame_clear_byte_sync <= 1'b1;
        end else begin
            byte_reset_sync <= {byte_reset_sync[2:0], 1'b1};
            frame_clear_byte_meta <= frame_clear_datapath_q;
            frame_clear_byte_sync <= frame_clear_byte_meta;
        end
    end
    wire byte_reset_n = byte_reset_sync[3];

    // Start the serializer clocks in the same sequence as the board-proven
    // F5B build: release PHY reset, enable both 500 MHz DCS paths, then allow
    // packet traffic after four byte-clock cycles.
    reg phy_reset_n;
    reg phy_clock_run;
    reg phy_clocks_ready;
    reg [2:0] phy_start_count;
    always @(posedge csi_byteclk or negedge byte_reset_async_n) begin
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

    wire csi_clk_bit;
    wire csi_clk_bit_90;
`ifdef SIM
    assign csi_clk_bit = phy_clock_run ? csi_clk_bit_raw : 1'b0;
    assign csi_clk_bit_90 = phy_clock_run ? csi_clk_bit_90_raw : 1'b0;
`else
    wire [3:0] phy_clock_dcs_sel = phy_clock_run ? 4'b0001 : 4'b0100;
    wire phy_clock_gnd = 1'b0;
    DCS u_csi_data_clk_dcs (
        .CLKOUT(csi_clk_bit),
        .CLK0(csi_clk_bit_raw),
        .CLK1(phy_clock_gnd),
        .CLK2(phy_clock_gnd),
        .CLK3(phy_clock_gnd),
        .CLKSEL(phy_clock_dcs_sel),
        .SELFORCE(phy_clock_gnd)
    );
    defparam u_csi_data_clk_dcs.DCS_MODE = "FALLING";
    DCS u_csi_clock_clk_dcs (
        .CLKOUT(csi_clk_bit_90),
        .CLK0(csi_clk_bit_90_raw),
        .CLK1(phy_clock_gnd),
        .CLK2(phy_clock_gnd),
        .CLK3(phy_clock_gnd),
        .CLKSEL(phy_clock_dcs_sel),
        .SELFORCE(phy_clock_gnd)
    );
    defparam u_csi_clock_clk_dcs.DCS_MODE = "FALLING";
`endif

    wire csi_core_busy;
    wire csi_core_frame_done;
    wire [15:0] csi_core_frame_number;
    wire [9:0] csi_core_line_number;
    wire [4:0] csi_core_state;
    wire csi_payload_ready;
    wire csi_payload_line_start;
    wire csi_payload_underflow;
    wire [15:0] csi_payload_word;
    wire csi_payload_valid;
    wire csi_line_waiting;
    wire csi_line_active;
    wire csi_line_done;
    wire csi_adapter_underflow;
    wire csi_adapter_protocol_error;
    wire [9:0] csi_payload_beats_sent;
    wire [8:0] csi_fifo_words_requested;
    wire csi_datapath_clear = frame_clear_byte_sync || !phy_clocks_ready;
    wire csi_tx_active = phy_clocks_ready;
    wire csi_core_reset_n = byte_reset_n && csi_tx_active &&
                            !frame_clear_byte_sync;
    wire csi_core_start;

    pb_csi_stream_start_ctrl_20260719 u_csi_start_ctrl (
        .byteclk(csi_byteclk),
        .reset_n(csi_core_reset_n),
        .core_busy(csi_core_busy),
        .core_frame_done(csi_core_frame_done),
        .fifo_rd_level(frame_fifo_rd_level),
        .core_start(csi_core_start)
    );

    pb_frame_fifo_to_csi16_20260719 #(
        .LINE_BYTES(1920)
    ) u_frame_to_csi (
        .byteclk(csi_byteclk),
        .reset(!byte_reset_n),
        .clear(csi_datapath_clear),
        .payload_line_start(csi_payload_line_start),
        .payload_ready(csi_payload_ready),
        .payload_word(csi_payload_word),
        .payload_valid(csi_payload_valid),
        .fifo_rd_level(frame_fifo_rd_level),
        .fifo_rd_empty(frame_fifo_empty),
        .fifo_rd_en(csi_fifo_read_req),
        .fifo_rd_data(frame_fifo_read_word),
        .fifo_rd_valid(frame_fifo_read_valid),
        .line_waiting(csi_line_waiting),
        .line_active(csi_line_active),
        .line_done(csi_line_done),
        .underflow_seen(csi_adapter_underflow),
        .protocol_error_seen(csi_adapter_protocol_error),
        .payload_beats_sent(csi_payload_beats_sent),
        .fifo_words_requested(csi_fifo_words_requested)
    );

    wire csi_core_hs_clk_en;
    wire csi_core_hs_data_en;
    wire [7:0] csi_core_hs_clk_data;
    wire [7:0] csi_core_hs_data0;
    wire [7:0] csi_core_hs_data1;
    wire [1:0] csi_core_lp_clk_out;
    wire [1:0] csi_core_lp_data_out;

    pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
        .PAYLOAD_BYTES(1920),
        .LINES_PER_FRAME(CSI_LINES_PER_FRAME),
        .LPX_CYCLES(7),
        .HS_PREP_CYCLES(6),
        .HS_ZERO_CYCLES(14),
        .CLK_PREP_CYCLES(8),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(8),
        .HS_EXIT_CYCLES(13)
    ) u_custom_csi2 (
        .byteclk(csi_byteclk),
        .reset_n(csi_core_reset_n),
        .start(csi_core_start),
        .packet_gap_cycles(8'd0),
        .payload_word(csi_payload_word),
        .payload_valid(csi_payload_valid),
        .payload_ready(csi_payload_ready),
        .payload_line_start(csi_payload_line_start),
        .payload_underflow(csi_payload_underflow),
        .busy(csi_core_busy),
        .frame_done(csi_core_frame_done),
        .frame_number(csi_core_frame_number),
        .line_number(csi_core_line_number),
        .state_dbg(csi_core_state),
        .hs_clk_en(csi_core_hs_clk_en),
        .hs_data_en(csi_core_hs_data_en),
        .hs_clk_data(csi_core_hs_clk_data),
        .hs_data0(csi_core_hs_data0),
        .hs_data1(csi_core_hs_data1),
        .lp_clk_out(csi_core_lp_clk_out),
        .lp_data_out(csi_core_lp_data_out)
    );

    reg [7:0] csi_emit_data0;
    reg [7:0] csi_emit_data1;
    reg [7:0] csi_emit_clk_data;
    reg csi_emit_hs_clk_en;
    reg csi_emit_hs_data_en;
    reg [1:0] csi_emit_lp_clk_out;
    reg [1:0] csi_emit_lp_data_out;
    always @(posedge csi_byteclk or negedge csi_core_reset_n) begin
        if (!csi_core_reset_n) begin
            csi_emit_data0 <= 8'h00;
            csi_emit_data1 <= 8'h00;
            csi_emit_clk_data <= 8'haa;
            csi_emit_hs_clk_en <= 1'b0;
            csi_emit_hs_data_en <= 1'b0;
            csi_emit_lp_clk_out <= 2'b11;
            csi_emit_lp_data_out <= 2'b11;
        end else begin
            csi_emit_data0 <= csi_core_hs_data0;
            csi_emit_data1 <= csi_core_hs_data1;
            csi_emit_clk_data <= csi_core_hs_clk_data;
            csi_emit_hs_clk_en <= csi_core_hs_clk_en;
            csi_emit_hs_data_en <= csi_core_hs_data_en;
            csi_emit_lp_clk_out <= csi_core_lp_clk_out;
            csi_emit_lp_data_out <= csi_core_lp_data_out;
        end
    end

    reg [7:0] csi_phy_data0;
    reg [7:0] csi_phy_data1;
    reg [7:0] csi_phy_clk_data;
    reg csi_phy_hs_clk_en;
    reg csi_phy_hs_data_en;
    reg [1:0] csi_phy_lp_clk_out;
    reg [1:0] csi_phy_lp_data_out;
    always @(posedge csi_byteclk or negedge csi_core_reset_n) begin
        if (!csi_core_reset_n) begin
            csi_phy_data0 <= 8'h00;
            csi_phy_data1 <= 8'h00;
            csi_phy_clk_data <= 8'haa;
            csi_phy_hs_clk_en <= 1'b0;
            csi_phy_hs_data_en <= 1'b0;
            csi_phy_lp_clk_out <= 2'b11;
            csi_phy_lp_data_out <= 2'b11;
        end else begin
            csi_phy_data0 <= csi_emit_data0;
            csi_phy_data1 <= csi_emit_data1;
            // F5B board validation uses the inverted packetizer clock pair.
            csi_phy_clk_data <= ~csi_emit_clk_data;
            csi_phy_hs_clk_en <= csi_tx_active && csi_emit_hs_clk_en;
            csi_phy_hs_data_en <= csi_tx_active && csi_emit_hs_data_en;
            csi_phy_lp_clk_out <= csi_tx_active ?
                csi_emit_lp_clk_out : 2'b11;
            csi_phy_lp_data_out <= csi_tx_active ?
                csi_emit_lp_data_out : 2'b11;
        end
    end

    wire [1:0] csi_lp_clk_in;
    wire [1:0] csi_lp_data0_in;
    wire [1:0] csi_lp_data1_in;
    wire csi_hs_ready;
    MIPI_TX_Advance_TLVDS_Top u_mipi_tx (
        .reset_n(phy_reset_n),
        .HS_CLK_P(csi_hs_clk_p),
        .HS_CLK_N(csi_hs_clk_n),
        .clk_data(csi_phy_clk_data),
        .clk_bit(csi_clk_bit),
        .clk_bit_90(csi_clk_bit_90),
        .sclk(csi_byteclk),
        .clk_lock(fast_raw_lock),
        .hs_ready(csi_hs_ready),
        .HS_DATA1_P(csi_hs_d1_p),
        .HS_DATA1_N(csi_hs_d1_n),
        .data_in1(csi_phy_data1),
        .HS_DATA0_P(csi_hs_d0_p),
        .HS_DATA0_N(csi_hs_d0_n),
        .data_in0(csi_phy_data0),
        .LP_CLK({csi_lp_clk_p, csi_lp_clk_n}),
        .lp_clk_out(csi_phy_lp_clk_out),
        .lp_clk_in(csi_lp_clk_in),
        .lp_clk_dir(1'b1),
        .LP_DATA1({csi_lp_d1_p, csi_lp_d1_n}),
        .lp_data1_out(csi_phy_lp_data_out),
        .lp_data1_in(csi_lp_data1_in),
        .lp_data1_dir(1'b1),
        .LP_DATA0({csi_lp_d0_p, csi_lp_d0_n}),
        .lp_data0_out(csi_phy_lp_data_out),
        .lp_data0_in(csi_lp_data0_in),
        .lp_data0_dir(1'b1),
        .hs_clk_en(csi_phy_hs_clk_en),
        .hs_data_en(csi_phy_hs_data_en)
    );

    wire [7:0] csi_flags_byte = {
        fast_raw_lock, csi_hs_ready, csi_core_busy,
        csi_phy_hs_clk_en, csi_phy_hs_data_en,
        csi_payload_underflow, csi_adapter_underflow,
        csi_adapter_protocol_error
    };
    reg [7:0] csi_flags_fast_meta;
    reg [7:0] csi_flags_fast_sync;
    always @(posedge fast_clk or posedge sys_reset) begin
        if (sys_reset) begin
            csi_flags_fast_meta <= 8'd0;
            csi_flags_fast_sync <= 8'd0;
        end else begin
            csi_flags_fast_meta <= csi_flags_byte;
            csi_flags_fast_sync <= csi_flags_fast_meta;
        end
    end

    always @* begin
        case (sys_addr)
            8'h38: csi_status_rdata = csi_flags_fast_sync;
            8'h39: csi_status_rdata = 8'h08;
            8'h3a: csi_status_rdata = 8'h80;
            8'h3b: csi_status_rdata = 8'h07;
            default: csi_status_rdata = 8'he5;
        endcase
    end

    assign dbg_pin23 = sample_pclk;
    assign dbg_pin24 = capture_enable_cap;
    assign dbg_pin29 = csi_phy_hs_data_en;
    assign dbg_pin30 = capture_stop || csi_payload_underflow ||
                       csi_adapter_underflow ||
                       csi_adapter_protocol_error;
    assign bank2_vccio33_anchor = 1'b0;

    wire unused_fast_status = fast_raw_lock | fast_lock_stable_count[0] |
                              FAST_RESET_HOLD_CYCLES[0];
    wire unused_sample_status = sample_pll_raw_lock |
        SAMPLE_RESET_HOLD_CYCLES[0] | SAMPLE_LOCK_STABLE_CYCLES[0];
    wire unused_control = mode_shadow[0] | pll_profile_tag[0] |
        invalid_start_cfg | invalid_cfg[0] | trigger_pre_blocks_cfg[0] |
        trigger_post_blocks_cfg[0];
    wire unused_spi_debug = spi_miso_dbg | dbg_spi_req_toggle |
                            dbg_sys_wr_toggle | dbg_sys_rd_toggle |
                            spi_irq_legacy;
    wire unused_frame_debug = frame_fifo_write_accept |
        frame_fifo_wr_level[0] | last_pop_word[0] | last_pop_valid |
        producer_gray_cap[0] | synthetic_sample_base[0];
    wire unused_csi_debug = csi_line_waiting | csi_line_active |
        csi_line_done | csi_payload_beats_sent[0] |
        csi_fifo_words_requested[0] | csi_core_frame_number[0] |
        csi_lp_clk_in[0] | csi_lp_data0_in[0] | csi_lp_data1_in[0] |
        frame_pop_req | frame_burst_start | frame_burst_take |
        frame_burst_abort | frame_burst_length[0];
endmodule

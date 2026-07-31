`timescale 1ns / 1ps

// Parameterized LA input bank plus the validated two-lane CSI transmitter.
// The product build connects the complete IDES/raw-ring/encoder/FIFO stream;
// the smaller feasibility variants retain the shell's local link pattern.
module pb_lv9_la_io_param_top_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter [7:0] BUILD_ID = 8'he8,
    parameter integer ENABLE_CAPTURE_RING_PROBE = 0,
    parameter integer ENABLE_CAPTURE_ENCODER_FIFO = 0,
    parameter integer ENABLE_CSI_TELEMETRY =
        (ENABLE_CAPTURE_RING_PROBE == 0 &&
         ENABLE_CAPTURE_ENCODER_FIFO == 0)
) (
    input  wire                    osc_50m,
    input  wire                    spi_cs_n,
    input  wire                    spi_sck,
    input  wire                    spi_mosi,
    output wire                    spi_miso,
    output wire                    irq,
    input  wire [NUM_CHANNELS-1:0] la_din_p,
    input  wire [NUM_CHANNELS-1:0] la_ref_n,
    output wire                    la_activity,
    inout  wire                    csi_lp_clk_n,
    inout  wire                    csi_lp_clk_p,
    inout  wire                    csi_lp_d0_n,
    inout  wire                    csi_lp_d0_p,
    inout  wire                    csi_lp_d1_n,
    inout  wire                    csi_lp_d1_p,
    output wire                    csi_hs_clk_n,
    output wire                    csi_hs_clk_p,
    output wire                    csi_hs_d0_n,
    output wire                    csi_hs_d0_p,
    output wire                    csi_hs_d1_n,
    output wire                    csi_hs_d1_p
);
    reg [7:0] por_shift = 8'hff;
    always @(posedge osc_50m)
        por_shift <= {por_shift[6:0], 1'b0};
    wire por_reset = por_shift[7];

    wire sample_fclk;
    wire sample_pclk;
    wire sample_reset;
    wire sample_clock_ready;
    wire sample_capture_ready;
    wire sample_pll_lock;
    wire sample_pll_reset;
    wire sample_clock_busy;
    wire sample_cfg_accepted;
    wire sample_cfg_rejected;
    wire [5:0] sample_active_idsel;
    wire [5:0] sample_active_fbdsel;
    wire [5:0] sample_active_odsel;

    // Product default: 80 MHz FCLK and 20 MHz PCLK, hence 160 MS/s through
    // DDR IDES8. The dynamic rPLL remains present for future faster profiles.
    pb_lv9_sample_clock_dyn_sdiv4_20260730 #(
        .DEFAULT_IDSEL(6'd59),
        .DEFAULT_FBDSEL(6'd56),
        .DEFAULT_ODSEL(6'd60),
        .SIM_FCLK_HALF_NS(6.25),
        .SIM_PCLK_HALF_NS(25.00)
    ) u_sample_clock (
        .ref_clk_50m(osc_50m),
        .reset(por_reset),
        .capture_run(1'b1),
        .cfg_apply(1'b0),
        .cfg_idsel(6'd59),
        .cfg_fbdsel(6'd56),
        .cfg_odsel(6'd60),
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .sample_reset(sample_reset),
        .clock_ready(sample_clock_ready),
        .capture_ready(sample_capture_ready),
        .pll_raw_lock(sample_pll_lock),
        .pll_reset(sample_pll_reset),
        .busy(sample_clock_busy),
        .cfg_accepted(sample_cfg_accepted),
        .cfg_rejected(sample_cfg_rejected),
        .active_idsel(sample_active_idsel),
        .active_fbdsel(sample_active_fbdsel),
        .active_odsel(sample_active_odsel)
    );

    (* syn_keep = "true" *)
    wire [(NUM_CHANNELS * 8)-1:0] channel_major;
    (* syn_keep = "true" *) wire [15:0] sample_checksum;
    (* syn_keep = "true" *) wire [15:0] sample_activity_count;

    pb_lv9_la_io_core_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .ENABLE_DIAGNOSTICS((ENABLE_CAPTURE_RING_PROBE == 0) &&
                            (ENABLE_CAPTURE_ENCODER_FIFO == 0))
    ) u_la_core (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(sample_reset),
        .calib(1'b0),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(channel_major),
        .sample_checksum(sample_checksum),
        .sample_activity(sample_activity_count)
    );

    wire csi_clk_bit_raw;
    wire csi_clk_bit_90_raw;
    wire csi_byteclk;
    wire csi_pll_lock;

    gowin_rpll_50m_to_1000m_90_20260719 u_tx_pll (
        .clkin(osc_50m),
        .clk_bit(csi_clk_bit_raw),
        .clk_bit_90(csi_clk_bit_90_raw),
        .byteclk(csi_byteclk),
        .lock(csi_pll_lock)
    );

    wire csi_stream_start;
    wire [15:0] csi_stream_payload_word;
    wire csi_stream_payload_valid;
    wire csi_stream_payload_ready;
    wire csi_stream_payload_line_start;
    wire csi_stream_frame_done;
    wire csi_stream_core_busy;
    wire csi_stream_reset_n;
    wire csi_stream_payload_underflow;
    wire csi_reg_wr_en;
    wire csi_reg_rd_en;
    wire [7:0] csi_reg_addr;
    wire [7:0] csi_reg_wdata;
    wire [7:0] csi_reg_rdata;
    wire csi_reg_rdata_valid;
    wire csi_external_irq;
    wire csi_external_tx_enable;

    generate
        if (ENABLE_CAPTURE_ENCODER_FIFO != 0) begin : gen_capture_pipeline
            wire session_reset_async =
                por_reset || sample_reset || !csi_pll_lock;
            wire encoder_clk;
            pb_lv9_encoder_clock_62m5_20260731 u_encoder_clock (
                .clk_125m(csi_byteclk),
                .reset_async(por_reset || !csi_pll_lock),
                .clk_62m5(encoder_clk)
            );
            reg [2:0] cap_session_reset_pipe;
            reg [2:0] enc_session_reset_pipe;
            reg [2:0] frame_session_reset_pipe;
            always @(posedge sample_pclk or posedge session_reset_async) begin
                if (session_reset_async)
                    cap_session_reset_pipe <= 3'b111;
                else
                    cap_session_reset_pipe <=
                        {cap_session_reset_pipe[1:0], 1'b0};
            end
            always @(posedge encoder_clk or posedge session_reset_async) begin
                if (session_reset_async)
                    enc_session_reset_pipe <= 3'b111;
                else
                    enc_session_reset_pipe <=
                        {enc_session_reset_pipe[1:0], 1'b0};
            end
            always @(posedge csi_byteclk or posedge session_reset_async) begin
                if (session_reset_async)
                    frame_session_reset_pipe <= 3'b111;
                else
                    frame_session_reset_pipe <=
                        {frame_session_reset_pipe[1:0], 1'b0};
            end
            wire cap_session_reset = cap_session_reset_pipe[2];
            wire enc_session_reset = enc_session_reset_pipe[2];
            wire frame_session_reset = frame_session_reset_pipe[2];

            wire capture_active_sys;
            wire capture_clear_sys;
            wire [15:0] channel_enable_sys;
            wire source_synthetic_sys;
            wire [2:0] trigger_mode_sys;
            wire [15:0] trigger_mask_sys;
            wire [15:0] trigger_value_sys;
            wire trigger_arm_req_toggle;
            wire trigger_ack_req_toggle;
            wire [7:0] capture_reg_rdata;
            wire capture_reg_rdata_valid;
            reg [1:0] cap_clear_sync_q;
            reg [1:0] enc_clear_sync_q;
            reg [1:0] frame_clear_sync_q;
            always @(posedge sample_pclk or posedge cap_session_reset) begin
                if (cap_session_reset)
                    cap_clear_sync_q <= 2'b11;
                else
                    cap_clear_sync_q <=
                        {cap_clear_sync_q[0], capture_clear_sys};
            end
            always @(posedge encoder_clk or posedge enc_session_reset) begin
                if (enc_session_reset)
                    enc_clear_sync_q <= 2'b11;
                else
                    enc_clear_sync_q <=
                        {enc_clear_sync_q[0], capture_clear_sys};
            end
            always @(posedge csi_byteclk or
                     posedge frame_session_reset) begin
                if (frame_session_reset)
                    frame_clear_sync_q <= 2'b11;
                else
                    frame_clear_sync_q <=
                        {frame_clear_sync_q[0], capture_clear_sys};
            end
            wire cap_clear_local = cap_clear_sync_q[1];
            wire enc_clear_local = enc_clear_sync_q[1];
            wire frame_clear_local = frame_clear_sync_q[1];

            reg capture_active_cap_meta;
            reg capture_active_cap;
            reg [15:0] channel_enable_cap_meta;
            reg [15:0] channel_enable_cap;
            reg source_synthetic_cap_meta;
            reg source_synthetic_cap;
            reg [2:0] trigger_mode_cap_meta;
            reg [2:0] trigger_mode_cap;
            reg [15:0] trigger_mask_cap_meta;
            reg [15:0] trigger_mask_cap;
            reg [15:0] trigger_value_cap_meta;
            reg [15:0] trigger_value_cap;
            reg trigger_arm_cap_meta;
            reg trigger_arm_cap_sync;
            reg trigger_arm_cap_seen;
            reg trigger_ack_cap_meta;
            reg trigger_ack_cap_sync;
            reg trigger_ack_cap_seen;
            reg [NUM_CHANNELS-1:0] channel_enable_ingress_cap;
            reg channel_any_ingress_cap;
            reg trigger_mask_any_cap;
            reg trigger_mode_enabled_cap;
            reg trigger_arm_eligible_cap;
            wire trigger_arm_event_cap =
                trigger_arm_cap_sync ^ trigger_arm_cap_seen;
            wire trigger_ack_event_cap =
                trigger_ack_cap_sync ^ trigger_ack_cap_seen;
            wire capture_enable_cap =
                capture_active_cap && sample_capture_ready &&
                !cap_clear_local;

            always @(posedge sample_pclk or posedge cap_session_reset) begin
                if (cap_session_reset) begin
                    capture_active_cap_meta <= 1'b0;
                    capture_active_cap <= 1'b0;
                    channel_enable_cap_meta <= 16'd0;
                    channel_enable_cap <= 16'd0;
                    source_synthetic_cap_meta <= 1'b1;
                    source_synthetic_cap <= 1'b1;
                    trigger_mode_cap_meta <= 3'd0;
                    trigger_mode_cap <= 3'd0;
                    trigger_mask_cap_meta <= 16'd0;
                    trigger_mask_cap <= 16'd0;
                    trigger_value_cap_meta <= 16'd0;
                    trigger_value_cap <= 16'd0;
                    trigger_arm_cap_meta <= 1'b0;
                    trigger_arm_cap_sync <= 1'b0;
                    trigger_arm_cap_seen <= 1'b0;
                    trigger_ack_cap_meta <= 1'b0;
                    trigger_ack_cap_sync <= 1'b0;
                    trigger_ack_cap_seen <= 1'b0;
                    channel_enable_ingress_cap <=
                        {NUM_CHANNELS{1'b0}};
                    channel_any_ingress_cap <= 1'b0;
                    trigger_mask_any_cap <= 1'b0;
                    trigger_mode_enabled_cap <= 1'b0;
                    trigger_arm_eligible_cap <= 1'b0;
                end else begin
                    capture_active_cap_meta <= capture_active_sys;
                    capture_active_cap <= capture_active_cap_meta;
                    channel_enable_cap_meta <= channel_enable_sys;
                    channel_enable_cap <= channel_enable_cap_meta;
                    source_synthetic_cap_meta <= source_synthetic_sys;
                    source_synthetic_cap <= source_synthetic_cap_meta;
                    trigger_mode_cap_meta <= trigger_mode_sys;
                    trigger_mode_cap <= trigger_mode_cap_meta;
                    trigger_mask_cap_meta <= trigger_mask_sys;
                    trigger_mask_cap <= trigger_mask_cap_meta;
                    trigger_value_cap_meta <= trigger_value_sys;
                    trigger_value_cap <= trigger_value_cap_meta;
                    trigger_arm_cap_meta <= trigger_arm_req_toggle;
                    trigger_arm_cap_sync <= trigger_arm_cap_meta;
                    trigger_arm_cap_seen <= trigger_arm_cap_sync;
                    trigger_ack_cap_meta <= trigger_ack_req_toggle;
                    trigger_ack_cap_sync <= trigger_ack_cap_meta;
                    trigger_ack_cap_seen <= trigger_ack_cap_sync;
                    channel_enable_ingress_cap <=
                        channel_enable_cap[NUM_CHANNELS-1:0];
                    channel_any_ingress_cap <=
                        |channel_enable_cap[NUM_CHANNELS-1:0];
                    trigger_mask_any_cap <= trigger_mask_cap != 16'd0;
                    trigger_mode_enabled_cap <=
                        trigger_mode_cap != 3'd0;
                    trigger_arm_eligible_cap <=
                        capture_enable_cap &&
                        trigger_mode_enabled_cap &&
                        trigger_mask_any_cap;
                end
            end

            wire [NUM_CHANNELS*8-1:0] synthetic_channel_major;
            wire synthetic_valid;
            wire [15:0] unused_synthetic_sample_base;
            pb_lv9_synthetic_counter16_cm_20260731 #(
                .NUM_CHANNELS(NUM_CHANNELS)
            ) u_synthetic_counter (
                .clk(sample_pclk),
                .reset(cap_session_reset),
                .clear(cap_clear_local),
                .enable(capture_enable_cap),
                .valid(synthetic_valid),
                .sample_base(unused_synthetic_sample_base),
                .channel_major(synthetic_channel_major)
            );
            wire [NUM_CHANNELS*8-1:0] capture_channel_major;
            wire capture_source_valid;
            wire capture_source_select;
            pb_lv9_capture_source_stage_param_20260731 #(
                .NUM_CHANNELS(NUM_CHANNELS)
            ) u_capture_source_stage (
                .clk(sample_pclk),
                .reset(cap_session_reset),
                .clear(cap_clear_local),
                .source_select(source_synthetic_cap),
                .synthetic_valid(
                    synthetic_valid && channel_any_ingress_cap),
                .synthetic_channel_major(synthetic_channel_major),
                .external_valid(
                    capture_enable_cap && channel_any_ingress_cap),
                .external_channel_major(channel_major),
                .output_valid(capture_source_valid),
                .output_source(capture_source_select),
                .output_channel_major(capture_channel_major)
            );

            wire cap_sample_accept;
            wire cap_block_start_pulse;
            wire [2:0] cap_started_slot;
            wire cap_block_commit_pulse;
            wire [15:0] cap_committed_block_id;
            wire [2:0] cap_committed_slot;
            wire cap_committed_trigger;
            wire cap_slot_release_pulse;
            wire [2:0] cap_released_slot;
            wire [7:0] cap_slot_busy;
            wire cap_capacity_stop;
            wire cap_error;
            wire frame_read_valid;
            wire [31:0] frame_read_data;
            wire frame_fifo_full;
            wire frame_fifo_empty;
            wire [12:0] frame_fifo_level;
            wire [12:0] frame_fifo_free_words;
            wire [12:0] frame_fifo_read_level;
            wire frame_fifo_overflow;
            wire frame_fifo_underflow;
            wire backend_busy;
            wire backend_capacity_stop;
            wire backend_error;
            wire integration_error;
            wire [15:0] integration_error_count;
            wire csi_fifo_read_req;
            wire csi_adapter_line_waiting;
            wire csi_adapter_line_active;
            wire csi_adapter_line_done;
            wire csi_adapter_underflow;
            wire csi_adapter_protocol_error;
            wire [9:0] csi_payload_beats_sent;
            wire [8:0] csi_fifo_words_requested;
            wire csi_core_start_auto;

            reg trigger_arm_pending_cap;
            reg trigger_armed_cap;
            reg trigger_fired_cap;
            reg [15:0] trigger_block_id_cap;
            wire trigger_boundary_arm =
                trigger_arm_pending_cap && cap_block_start_pulse;
            wire [2:0] capture_trigger_mode =
                (trigger_armed_cap || trigger_boundary_arm) ?
                trigger_mode_cap : 3'd0;

            always @(posedge sample_pclk or posedge cap_session_reset) begin
                if (cap_session_reset) begin
                    trigger_arm_pending_cap <= 1'b0;
                    trigger_armed_cap <= 1'b0;
                    trigger_fired_cap <= 1'b0;
                    trigger_block_id_cap <= 16'd0;
                end else if (cap_clear_local) begin
                    trigger_arm_pending_cap <= 1'b0;
                    trigger_armed_cap <= 1'b0;
                    trigger_fired_cap <= 1'b0;
                    trigger_block_id_cap <= 16'd0;
                end else if (cap_committed_trigger &&
                             trigger_armed_cap) begin
                    trigger_arm_pending_cap <= 1'b0;
                    trigger_armed_cap <= 1'b0;
                    trigger_fired_cap <= 1'b1;
                    trigger_block_id_cap <= cap_committed_block_id;
                end else if (trigger_ack_event_cap) begin
                    trigger_arm_pending_cap <= 1'b0;
                    trigger_armed_cap <= 1'b0;
                    trigger_fired_cap <= 1'b0;
                end else begin
                    if (trigger_arm_event_cap) begin
                        trigger_arm_pending_cap <=
                            trigger_arm_eligible_cap;
                        trigger_armed_cap <= 1'b0;
                        trigger_fired_cap <= 1'b0;
                    end
                    if (trigger_boundary_arm) begin
                        trigger_arm_pending_cap <= 1'b0;
                        trigger_armed_cap <= 1'b1;
                    end
                end
            end

            pb_lv9_capture_encoder_fifo_param_20260731 #(
                .NUM_CHANNELS(NUM_CHANNELS),
                .KEEP_RUNTIME_CHECKS(1),
                .PREQUALIFIED_INGRESS(1),
                .STATIC_TRIGGER_CONFIG(1)
            ) u_capture_pipeline (
                .cap_clk(sample_pclk),
                .enc_clk(encoder_clk),
                .frame_clk(csi_byteclk),
                .cap_reset(cap_session_reset),
                .enc_reset(enc_session_reset),
                .frame_reset(frame_session_reset),
                .cap_clear(cap_clear_local),
                .enc_clear(enc_clear_local),
                .frame_clear(frame_clear_local),
                // The registered source stage has already qualified valid
                // with capture_active/clear. Keeping this constant removes
                // the session-clear net from the wide ingress register CE.
                .capture_enable(1'b1),
                .source_valid(capture_source_valid),
                .source_select(capture_source_select),
                .channel_enable(channel_enable_ingress_cap),
                .channel_major(capture_channel_major),
                .trigger_mode(capture_trigger_mode),
                .trigger_mask(trigger_mask_cap),
                .trigger_value(trigger_value_cap),
                .cap_sample_accept(cap_sample_accept),
                .cap_block_start_pulse(cap_block_start_pulse),
                .cap_started_slot(cap_started_slot),
                .cap_block_commit_pulse(cap_block_commit_pulse),
                .cap_committed_block_id(cap_committed_block_id),
                .cap_committed_slot(cap_committed_slot),
                .cap_committed_trigger(cap_committed_trigger),
                .cap_slot_release_pulse(cap_slot_release_pulse),
                .cap_released_slot(cap_released_slot),
                .cap_slot_busy(cap_slot_busy),
                .cap_capacity_stop(cap_capacity_stop),
                .cap_error(cap_error),
                .frame_read_ready(csi_fifo_read_req),
                .frame_read_valid(frame_read_valid),
                .frame_read_data(frame_read_data),
                .frame_fifo_full(frame_fifo_full),
                .frame_fifo_empty(frame_fifo_empty),
                .frame_fifo_level(frame_fifo_level),
                .frame_fifo_free_words(frame_fifo_free_words),
                .frame_fifo_read_level(frame_fifo_read_level),
                .frame_fifo_overflow(frame_fifo_overflow),
                .frame_fifo_underflow(frame_fifo_underflow),
                .backend_busy(backend_busy),
                .backend_capacity_stop(backend_capacity_stop),
                .backend_error(backend_error),
                .integration_error(integration_error),
                .integration_error_count(integration_error_count)
            );

            pb_lv9_csi_stream_start_ctrl_20260731 u_start_ctrl (
                .byteclk(csi_byteclk),
                .reset_n(csi_stream_reset_n &&
                         !frame_clear_local),
                .core_busy(csi_stream_core_busy),
                .core_frame_done(csi_stream_frame_done),
                .fifo_rd_level(frame_fifo_read_level),
                .core_start(csi_core_start_auto)
            );

            pb_lv9_frame_fifo_to_csi16_20260731 #(
                .LINE_BYTES(1920)
            ) u_frame_to_csi (
                .byteclk(csi_byteclk),
                .reset(frame_session_reset),
                .clear(frame_clear_local ||
                       !csi_stream_reset_n),
                .payload_line_start(csi_stream_payload_line_start),
                .payload_ready(csi_stream_payload_ready),
                .payload_word(csi_stream_payload_word),
                .payload_valid(csi_stream_payload_valid),
                .fifo_rd_level(frame_fifo_read_level),
                .fifo_rd_empty(frame_fifo_empty),
                .fifo_rd_en(csi_fifo_read_req),
                .fifo_rd_data(frame_read_data),
                .fifo_rd_valid(frame_read_valid),
                .line_waiting(csi_adapter_line_waiting),
                .line_active(csi_adapter_line_active),
                .line_done(csi_adapter_line_done),
                .underflow_seen(csi_adapter_underflow),
                .protocol_error_seen(csi_adapter_protocol_error),
                .payload_beats_sent(csi_payload_beats_sent),
                .fifo_words_requested(csi_fifo_words_requested)
            );

            wire [7:0] pipeline_status_async = {
                csi_adapter_underflow |
                    csi_adapter_protocol_error |
                    csi_stream_payload_underflow,
                frame_fifo_underflow,
                frame_fifo_overflow,
                integration_error,
                backend_error,
                backend_capacity_stop,
                cap_error,
                cap_capacity_stop
            };
            wire [7:0] pipeline_status_sys;
            pb_lv9_status_level_cdc_20260731 #(
                .WIDTH(8)
            ) u_pipeline_status_cdc (
                .clk(osc_50m),
                .reset(por_reset),
                .async_levels(pipeline_status_async),
                .sync_levels(pipeline_status_sys)
            );

            reg trigger_armed_sys_meta;
            reg trigger_armed_sys;
            reg trigger_fired_sys_meta;
            reg trigger_fired_sys;
            reg [15:0] trigger_block_id_sys_meta;
            reg [15:0] trigger_block_id_sys;
            always @(posedge osc_50m or posedge por_reset) begin
                if (por_reset) begin
                    trigger_armed_sys_meta <= 1'b0;
                    trigger_armed_sys <= 1'b0;
                    trigger_fired_sys_meta <= 1'b0;
                    trigger_fired_sys <= 1'b0;
                    trigger_block_id_sys_meta <= 16'd0;
                    trigger_block_id_sys <= 16'd0;
                end else begin
                    trigger_armed_sys_meta <= trigger_armed_cap;
                    trigger_armed_sys <= trigger_armed_sys_meta;
                    trigger_fired_sys_meta <= trigger_fired_cap;
                    trigger_fired_sys <= trigger_fired_sys_meta;
                    trigger_block_id_sys_meta <= trigger_block_id_cap;
                    trigger_block_id_sys <= trigger_block_id_sys_meta;
                end
            end

            // A new capture holds clear long enough for every sticky source
            // and its two-stage synchronizer to return low. Do not let the
            // previous session's synchronized error cancel that one start.
            wire pipeline_force_stop =
                (|pipeline_status_sys) && !capture_clear_sys;

            pb_lv9_capture_control_8ch_20260731 #(
                .NUM_CHANNELS(NUM_CHANNELS)
            ) u_capture_control (
                .clk(osc_50m),
                .reset(por_reset),
                .reg_wr_en(csi_reg_wr_en),
                .reg_rd_en(csi_reg_rd_en),
                .reg_addr(csi_reg_addr),
                .reg_wdata(csi_reg_wdata),
                .reg_rdata(capture_reg_rdata),
                .reg_rdata_valid(capture_reg_rdata_valid),
                .sample_pll_lock(sample_clock_ready),
                .force_stop(pipeline_force_stop),
                .trigger_armed(trigger_armed_sys),
                .trigger_fired(trigger_fired_sys),
                .trigger_complete(trigger_fired_sys),
                .trigger_block_id(trigger_block_id_sys),
                .fault_status(pipeline_status_sys),
                .capture_active(capture_active_sys),
                .capture_clear(capture_clear_sys),
                .channel_enable(channel_enable_sys),
                .input_source_synthetic(source_synthetic_sys),
                .trigger_mode(trigger_mode_sys),
                .trigger_mask(trigger_mask_sys),
                .trigger_value(trigger_value_sys),
                .trigger_arm_req_toggle(trigger_arm_req_toggle),
                .trigger_ack_req_toggle(trigger_ack_req_toggle)
            );

            assign csi_stream_start = csi_core_start_auto;
            assign csi_reg_rdata = capture_reg_rdata;
            assign csi_reg_rdata_valid = capture_reg_rdata_valid;
            assign csi_external_irq = trigger_fired_sys;
            // Stop/clear must reset the CSI packetizer as well as the FIFO
            // adapter. Otherwise a packetizer paused between lines can keep
            // waiting for an old-session line_start after the FIFO is flushed.
            // The CSI shell synchronizes this level into byteclk before it
            // drives core_reset_n.
            assign csi_external_tx_enable =
                capture_active_sys && !capture_clear_sys;

            assign la_activity =
                capture_active_sys ^ cap_sample_accept ^
                cap_block_commit_pulse ^ backend_busy ^
                csi_stream_core_busy ^ csi_adapter_line_active ^
                integration_error_count[0] ^ frame_fifo_level[0] ^
                frame_fifo_free_words[0] ^
                csi_payload_beats_sent[0] ^
                csi_fifo_words_requested[0] ^
                cap_started_slot[0] ^ cap_committed_slot[0] ^
                cap_slot_release_pulse ^ cap_released_slot[0] ^
                cap_slot_busy[0] ^ frame_fifo_full;
        end else if (ENABLE_CAPTURE_RING_PROBE == 0) begin : gen_io_activity
            // Keep every sampled lane observable in the IO-only build.
            assign la_activity = (^sample_checksum) ^
                                 (^sample_activity_count) ^
                                 sample_capture_ready;
        end else begin : gen_capture_ring_probe
            wire session_reset_async =
                por_reset || sample_reset || !csi_pll_lock;
            reg [2:0] cap_session_reset_pipe;
            reg [2:0] enc_session_reset_pipe;
            always @(posedge sample_pclk or posedge session_reset_async) begin
                if (session_reset_async)
                    cap_session_reset_pipe <= 3'b111;
                else
                    cap_session_reset_pipe <=
                        {cap_session_reset_pipe[1:0], 1'b0};
            end
            always @(posedge csi_byteclk or posedge session_reset_async) begin
                if (session_reset_async)
                    enc_session_reset_pipe <= 3'b111;
                else
                    enc_session_reset_pipe <=
                        {enc_session_reset_pipe[1:0], 1'b0};
            end
            wire cap_session_reset = cap_session_reset_pipe[2];
            wire enc_session_reset = enc_session_reset_pipe[2];

            wire cap_sample_accept;
            wire cap_block_start_pulse;
            wire [2:0] cap_started_slot;
            wire cap_block_commit_pulse;
            wire [15:0] cap_committed_block_id;
            wire [2:0] cap_committed_slot;
            wire cap_committed_trigger;
            wire cap_slot_release_pulse;
            wire [2:0] cap_released_slot;
            wire [7:0] cap_slot_busy;
            wire cap_capacity_stop;
            wire cap_error;
            wire enc_block_claim_pulse;
            wire enc_scan_done_pulse;
            wire enc_block_release_pulse;
            wire [15:0] enc_active_block_id;
            wire [15:0] enc_active_channel_mask;
            wire enc_active_trigger;
            wire enc_active_source;
            wire [2:0] enc_active_slot;
            wire [(NUM_CHANNELS/4)*36-1:0] enc_group_checksums;
            wire [35:0] enc_scan_checksum;
            wire enc_busy;
            wire enc_empty;
            wire enc_error;

            pb_lv9_capture_ring_probe_param_20260730 #(
                .NUM_CHANNELS(NUM_CHANNELS),
                .KEEP_GROUP_CHECKSUMS(0),
                .KEEP_INTEGRITY_CHECKS(0)
            ) u_capture_ring_probe (
                .cap_clk(sample_pclk),
                .enc_clk(csi_byteclk),
                .cap_reset(cap_session_reset),
                .enc_reset(enc_session_reset),
                .cap_clear(1'b0),
                .enc_clear(1'b0),
                .capture_enable(sample_capture_ready),
                .source_valid(sample_capture_ready),
                .source_select(1'b0),
                .channel_enable({NUM_CHANNELS{1'b1}}),
                .channel_major(channel_major),
                .trigger_mode(3'd2),
                .trigger_mask(16'hffff),
                .trigger_value(16'd0),
                .cap_sample_accept(cap_sample_accept),
                .cap_block_start_pulse(cap_block_start_pulse),
                .cap_started_slot(cap_started_slot),
                .cap_block_commit_pulse(cap_block_commit_pulse),
                .cap_committed_block_id(cap_committed_block_id),
                .cap_committed_slot(cap_committed_slot),
                .cap_committed_trigger(cap_committed_trigger),
                .cap_slot_release_pulse(cap_slot_release_pulse),
                .cap_released_slot(cap_released_slot),
                .cap_slot_busy(cap_slot_busy),
                .cap_capacity_stop(cap_capacity_stop),
                .cap_error(cap_error),
                .enc_block_claim_pulse(enc_block_claim_pulse),
                .enc_scan_done_pulse(enc_scan_done_pulse),
                .enc_block_release_pulse(enc_block_release_pulse),
                .enc_active_block_id(enc_active_block_id),
                .enc_active_channel_mask(enc_active_channel_mask),
                .enc_active_trigger(enc_active_trigger),
                .enc_active_source(enc_active_source),
                .enc_active_slot(enc_active_slot),
                .enc_group_checksums(enc_group_checksums),
                .enc_scan_checksum(enc_scan_checksum),
                .enc_busy(enc_busy),
                .enc_empty(enc_empty),
                .enc_error(enc_error),
                .backend_desc_valid(),
                .backend_desc_ready(1'b0),
                .backend_block_id(),
                .backend_channel_mask(),
                .backend_trigger(),
                .backend_source(),
                .backend_group_mask(),
                .backend_slot(),
                .backend_owner_active(),
                .backend_group_pending_mask(),
                .backend_group_done_valid(1'b0),
                .backend_group_done_mask(4'd0),
                .backend_ring_rd_en({(NUM_CHANNELS/4){1'b0}}),
                .backend_ring_rd_addr({
                    (NUM_CHANNELS/4)*10{1'b0}
                }),
                .backend_ring_rd_data(),
                .backend_ring_rd_valid(),
                .backend_ring_rd_ready(),
                .backend_ring_stat_rd_en({
                    (NUM_CHANNELS/4){1'b0}
                }),
                .backend_ring_stat_rd_slot({
                    (NUM_CHANNELS/4)*3{1'b0}
                }),
                .backend_ring_stat_rd_data(),
                .backend_ring_stat_rd_valid(),
                .backend_ring_stat_rd_ready()
            );

            assign la_activity =
                (^enc_scan_checksum) ^
                cap_sample_accept ^ cap_block_start_pulse ^
                (^cap_started_slot) ^ cap_block_commit_pulse ^
                (^cap_committed_block_id) ^ (^cap_committed_slot) ^
                cap_committed_trigger ^ cap_slot_release_pulse ^
                (^cap_released_slot) ^ (^cap_slot_busy) ^
                cap_capacity_stop ^ cap_error ^
                enc_block_claim_pulse ^ enc_scan_done_pulse ^
                enc_block_release_pulse ^ (^enc_active_block_id) ^
                (^enc_active_channel_mask) ^ enc_active_trigger ^
                enc_active_source ^ (^enc_active_slot) ^
                enc_busy ^ enc_empty ^ enc_error;
        end
    endgenerate

    generate
        if (ENABLE_CAPTURE_ENCODER_FIFO == 0) begin : gen_no_stream
            assign csi_stream_start = 1'b0;
            assign csi_stream_payload_word = 16'd0;
            assign csi_stream_payload_valid = 1'b0;
            assign csi_reg_rdata = 8'd0;
            assign csi_reg_rdata_valid = 1'b0;
            assign csi_external_irq = 1'b0;
            assign csi_external_tx_enable = 1'b0;
        end
    endgenerate

    pb_csi2_custom_tx_shell #(
        .BUILD_ID(BUILD_ID),
        .LANE_RATE_MBPS(16'd1000),
        .BYTECLK_KHZ(24'd125000),
        .BYTECLK_MHZ(8'd125),
        .LPX_CYCLES(8),
        .HS_PREP_CYCLES(8),
        .HS_ZERO_CYCLES(32),
        .CLK_PREP_CYCLES(8),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(16),
        .HS_EXIT_CYCLES(16),
        .ENABLE_LINK_TELEMETRY(ENABLE_CSI_TELEMETRY),
        .PAYLOAD_BYTES(16'd1920),
        .LINES_PER_FRAME(
            (ENABLE_CAPTURE_ENCODER_FIFO != 0) ? 10'd8 : 10'd546),
        .EXTERNAL_STREAM_MODE(ENABLE_CAPTURE_ENCODER_FIFO)
    ) u_csi_shell (
        .osc_50m(osc_50m),
        .clk_bit_raw(csi_clk_bit_raw),
        .clk_bit_90_raw(csi_clk_bit_90_raw),
        .byteclk(csi_byteclk),
        .pll_lock(csi_pll_lock),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .ext_core_start(csi_stream_start),
        .ext_payload_word(csi_stream_payload_word),
        .ext_payload_valid(csi_stream_payload_valid),
        .ext_payload_ready(csi_stream_payload_ready),
        .ext_payload_line_start(csi_stream_payload_line_start),
        .ext_frame_done(csi_stream_frame_done),
        .ext_core_busy(csi_stream_core_busy),
        .ext_stream_reset_n(csi_stream_reset_n),
        .ext_payload_underflow(csi_stream_payload_underflow),
        .ext_reg_wr_en(csi_reg_wr_en),
        .ext_reg_rd_en(csi_reg_rd_en),
        .ext_reg_addr(csi_reg_addr),
        .ext_reg_wdata(csi_reg_wdata),
        .ext_reg_rdata(csi_reg_rdata),
        .ext_reg_rdata_valid(csi_reg_rdata_valid),
        .ext_irq(csi_external_irq),
        .ext_tx_enable(csi_external_tx_enable),
        .csi_lp_clk_n(csi_lp_clk_n),
        .csi_lp_clk_p(csi_lp_clk_p),
        .csi_lp_d0_n(csi_lp_d0_n),
        .csi_lp_d0_p(csi_lp_d0_p),
        .csi_lp_d1_n(csi_lp_d1_n),
        .csi_lp_d1_p(csi_lp_d1_p),
        .csi_hs_clk_n(csi_hs_clk_n),
        .csi_hs_clk_p(csi_hs_clk_p),
        .csi_hs_d0_n(csi_hs_d0_n),
        .csi_hs_d0_p(csi_hs_d0_p),
        .csi_hs_d1_n(csi_hs_d1_n),
        .csi_hs_d1_p(csi_hs_d1_p),
        .dbg_pin23(),
        .dbg_pin24(),
        .dbg_pin25(),
        .dbg_pin26(),
        .dbg_pin27(),
        .dbg_pin28(),
        .dbg_pin29(),
        .dbg_pin30()
    );

    wire unused_status = sample_clock_ready ^ sample_pll_lock ^
                         sample_pll_reset ^ sample_clock_busy ^
                         sample_cfg_accepted ^ sample_cfg_rejected ^
                         (^sample_active_idsel) ^ (^sample_active_fbdsel) ^
                         (^sample_active_odsel) ^ (^channel_major);
endmodule

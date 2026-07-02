`timescale 1ns/1ps

module la_bank128_replay_packet_selftest_lq144 (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,
    output reg  [15:0] par_d,
    output wire        par_clk,
    output reg         par_valid,
    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor
);
    localparam [15:0] RAW_MASK = 16'hb5a3;
    localparam [7:0] CHUNKS = 8'd8;
    localparam [9:0] TOTAL_UNITS = 10'd72;

    wire pll_fclk;
    wire pll_clkoutd;
    wire pll_lock;
    wire par_clk_d;
    wire reset = ~reset_n | ~pll_lock;

    reg [15:0] sample_base;
    wire [127:0] sample_major;
    wire [127:0] channel_major;
    reg [6:0] capture_frames;
    reg capture_done;
    reg capture_enable_q;
    wire capture_enable = capture_enable_q;

    wire bank_rd_ready;
    wire bank_rd_issued;
    wire bank_rd_valid;
    wire [5:0] bank_rd_chunk;
    wire [2:0] bank_rd_pair;
    wire [127:0] bank_rd_data;
    wire capture_overflow;
    wire [15:0] rd_crc;
    wire [7:0] committed_chunks;

    wire unit_ready;
    wire unit_valid;
    wire [5:0] unit_chunk;
    wire [3:0] unit_ch;
    wire [63:0] unit_data;
    wire row_fifo_overflow;
    wire [2:0] row_fifo_level;
    wire [2:0] outstanding_level;

    reg packet_started;
    reg packet_start;
    wire packet_busy;
    wire packet_out_valid;
    wire [15:0] packet_out_data;
    wire protocol_error;

    genvar sample_idx;
    genvar ch_idx;

    assign par_clk = par_clk_d;
    assign status_lock = pll_lock;
    assign status_overflow = capture_overflow | row_fifo_overflow | protocol_error;

    gowin_rpll_50m_to_500m pll_pclk (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local clkdiv_pclk (
        .hclkin(pll_fclk),
        .reset(~pll_lock),
        .clkout(par_clk_d)
    );

    generate
        for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin : gen_sample_word
            wire [15:0] sample_word = sample_base + sample_idx[15:0];
            for (ch_idx = 0; ch_idx < 16; ch_idx = ch_idx + 1) begin : gen_sample_bit
                assign sample_major[sample_idx * 16 + ch_idx] = sample_word[ch_idx];
            end
        end
    endgenerate

    la_sample_to_channel_major transpose (
        .pclk(par_clk_d),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    la_channel_tile64_bank128 bank (
        .pclk(par_clk_d),
        .reset(reset),
        .capture_enable(capture_enable),
        .channel_major(channel_major),
        .rd_ready(bank_rd_ready),
        .rd_issued(bank_rd_issued),
        .capture_overflow(capture_overflow),
        .rd_valid(bank_rd_valid),
        .rd_chunk(bank_rd_chunk),
        .rd_pair(bank_rd_pair),
        .rd_data(bank_rd_data),
        .rd_crc(rd_crc),
        .committed_chunks(committed_chunks)
    );

    la_bank128_replay_stage64 replay (
        .clk(par_clk_d),
        .reset(reset),
        .bank_rd_ready(bank_rd_ready),
        .bank_rd_issued(bank_rd_issued),
        .bank_rd_valid(bank_rd_valid),
        .bank_rd_chunk(bank_rd_chunk),
        .bank_rd_pair(bank_rd_pair),
        .bank_rd_data(bank_rd_data),
        .active_mask(RAW_MASK),
        .emit_ready(unit_ready),
        .emit_valid(unit_valid),
        .emit_chunk(unit_chunk),
        .emit_ch(unit_ch),
        .emit_data(unit_data),
        .row_fifo_overflow(row_fifo_overflow),
        .row_fifo_level(row_fifo_level),
        .outstanding_level(outstanding_level)
    );

    la_cm64_packet16 packet (
        .clk(par_clk_d),
        .reset(reset),
        .start(packet_start),
        .seq(16'd0),
        .raw_mask(RAW_MASK),
        .chunk_count(CHUNKS),
        .total_units(TOTAL_UNITS),
        .unit_ready(unit_ready),
        .unit_valid(unit_valid),
        .unit_chunk(unit_chunk),
        .unit_ch(unit_ch),
        .unit_data(unit_data),
        .out_ready(1'b1),
        .out_valid(packet_out_valid),
        .out_data(packet_out_data),
        .busy(packet_busy),
        .protocol_error(protocol_error)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            sample_base <= 16'd0;
            capture_frames <= 7'd0;
            capture_done <= 1'b0;
            capture_enable_q <= 1'b0;
            packet_started <= 1'b0;
            packet_start <= 1'b0;
            par_d <= 16'd0;
            par_valid <= 1'b0;
            status_input_xor <= 1'b0;
        end else begin
            packet_start <= 1'b0;
            capture_enable_q <= test_mode && !capture_done;

            if (capture_enable) begin
                sample_base <= sample_base + 16'd8;
                if (capture_frames == 7'd63) begin
                    capture_done <= 1'b1;
                end
                capture_frames <= capture_frames + 7'd1;
            end

            if (!packet_started && (committed_chunks >= CHUNKS)) begin
                packet_start <= 1'b1;
                packet_started <= 1'b1;
            end

            par_valid <= packet_out_valid;
            par_d <= packet_out_data;
            status_input_xor <= status_input_xor ^ packet_out_valid ^
                                capture_overflow ^ row_fifo_overflow ^
                                protocol_error;
        end
    end
endmodule

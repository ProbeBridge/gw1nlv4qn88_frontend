`timescale 1ns/1ps

module hb_mix32_encoder_perf_top_lq144 #(
    parameter integer STAGE_PAGES = 4,
    parameter integer FRAME_INPUT_WORDS = 96,
    parameter integer TOTAL_INPUT_WORDS = 1024
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire        test_mode,

    output wire        par_clk,
    output reg         par_valid,
    output reg  [15:0] par_d,

    output wire        status_lock,
    output wire        status_overflow,
    output reg         status_input_xor
);
    localparam [15:0] TOTAL_INPUT_WORDS_16 = TOTAL_INPUT_WORDS;

    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire clk_125m;
    wire reset = ~reset_n | ~pll_lock;

    reg [8:0] fill_addr;
    reg       fill_done;
    reg [8:0] src_rd_addr;
    reg       src_rd_pending;
    reg       src_rd_pending_last;
    reg [3:0] src_rd_pending_ch;
    reg [15:0] words_issued;
    reg [15:0] words_sent;
    reg        source_hold_valid;
    reg [31:0] source_hold_data;
    reg [3:0]  source_hold_ch;
    reg        source_hold_last;
    reg [3:0]  stat_mux;

    wire [35:0] source_rd_word;
    wire source_consume;
    wire source_can_accept_return;
    wire source_issue;

    wire core_in_ready;
    wire core_done;
    wire core_overflow;
    wire [31:0] core_input_words;
    wire [31:0] core_payload_words;
    wire [31:0] core_stage_words;
    wire [15:0] core_frames_committed;
    wire [2:0] core_max_queue_level;
    wire [1:0] core_current_page;

    wire stage_wr_en;
    wire [1:0] stage_wr_page;
    wire [8:0] stage_wr_index;
    wire [3:0] stage_wr_tag;
    wire [31:0] stage_wr_data;
    wire stage_commit_en;
    wire [1:0] stage_commit_page;
    wire [8:0] stage_commit_words;
    wire [3:0] stage_page_busy;
    wire stage_drain_valid;
    wire [1:0] stage_drain_page;
    wire [8:0] stage_drain_index;
    wire [3:0] stage_drain_tag;
    wire [31:0] stage_drain_data;
    wire [15:0] stage_frames_drained;
    wire [31:0] stage_words_drained;

    assign par_clk = clk_125m;
    assign status_lock = pll_lock;
    assign status_overflow = core_overflow;
    assign source_consume = source_hold_valid && core_in_ready;
    assign source_can_accept_return = !source_hold_valid || source_consume;
    assign source_issue = fill_done && !src_rd_pending && source_can_accept_return &&
                          (words_issued < TOTAL_INPUT_WORDS_16);

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(clk_125m)
    );

    function [31:0] source_pattern;
        input [8:0] addr;
        input mode;
        reg [31:0] x;
        begin
            x = {addr, 7'h35, addr[7:0], 8'ha7};
            x = x ^ {x[15:0], x[31:16]};
            if (!mode) begin
                source_pattern = x ^ 32'h6d2b_79f5;
            end else begin
                case (addr[8:7])
                    2'd0: source_pattern = 32'h0000_0000;
                    2'd1: source_pattern = 32'hffff_ffff;
                    2'd2: source_pattern = addr[0] ? 32'haaaa_aaaa : 32'h5555_5555;
                    default: source_pattern = x ^ 32'h9e37_79b9;
                endcase
            end
        end
    endfunction

    la_board_sdp36 source_ram (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(!fill_done),
        .wr_addr(fill_addr),
        .wr_data({4'd0, source_pattern(fill_addr, test_mode)}),
        .rd_addr(src_rd_addr),
        .rd_data(source_rd_word)
    );

    hb_mix32_encoder_core #(
        .STAGE_PAGES(STAGE_PAGES),
        .FRAME_INPUT_WORDS(FRAME_INPUT_WORDS)
    ) encoder (
        .clk(clk_125m),
        .reset(reset),
        .in_valid(source_hold_valid),
        .in_ready(core_in_ready),
        .in_data(source_hold_data),
        .in_ch(source_hold_ch),
        .in_last(source_hold_last),
        .stage_page_busy(stage_page_busy),
        .stage_wr_en(stage_wr_en),
        .stage_wr_page(stage_wr_page),
        .stage_wr_index(stage_wr_index),
        .stage_wr_tag(stage_wr_tag),
        .stage_wr_data(stage_wr_data),
        .stage_commit_en(stage_commit_en),
        .stage_commit_page(stage_commit_page),
        .stage_commit_words(stage_commit_words),
        .done(core_done),
        .overflow(core_overflow),
        .input_words(core_input_words),
        .payload_words(core_payload_words),
        .stage_words(core_stage_words),
        .frames_committed(core_frames_committed),
        .max_queue_level(core_max_queue_level),
        .current_page(core_current_page)
    );

    hb_mix32_stage_sdpb_pages #(
        .STAGE_PAGES(STAGE_PAGES)
    ) stage_buffer (
        .clk(clk_125m),
        .reset(reset),
        .wr_en(stage_wr_en),
        .wr_page(stage_wr_page),
        .wr_index(stage_wr_index),
        .wr_tag(stage_wr_tag),
        .wr_data(stage_wr_data),
        .commit_en(stage_commit_en),
        .commit_page(stage_commit_page),
        .commit_words(stage_commit_words),
        .page_busy(stage_page_busy),
        .drain_valid(stage_drain_valid),
        .drain_page(stage_drain_page),
        .drain_index(stage_drain_index),
        .drain_tag(stage_drain_tag),
        .drain_data(stage_drain_data),
        .frames_drained(stage_frames_drained),
        .words_drained(stage_words_drained)
    );

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            fill_addr <= 9'd0;
            fill_done <= 1'b0;
            src_rd_addr <= 9'd0;
            src_rd_pending <= 1'b0;
            src_rd_pending_last <= 1'b0;
            src_rd_pending_ch <= 4'd0;
            words_issued <= 16'd0;
            words_sent <= 16'd0;
            source_hold_valid <= 1'b0;
            source_hold_data <= 32'd0;
            source_hold_ch <= 4'd0;
            source_hold_last <= 1'b0;
        end else begin
            if (!fill_done) begin
                if (fill_addr == 9'd511) begin
                    fill_done <= 1'b1;
                end else begin
                    fill_addr <= fill_addr + 9'd1;
                end
            end

            if (source_consume) begin
                source_hold_valid <= 1'b0;
                words_sent <= words_sent + 16'd1;
            end

            if (src_rd_pending) begin
                source_hold_valid <= 1'b1;
                source_hold_data <= source_rd_word[31:0];
                source_hold_ch <= src_rd_pending_ch;
                source_hold_last <= src_rd_pending_last;
                src_rd_pending <= 1'b0;
            end

            if (source_issue) begin
                src_rd_addr <= words_issued[8:0];
                src_rd_pending <= 1'b1;
                src_rd_pending_last <= (words_issued == (TOTAL_INPUT_WORDS_16 - 16'd1));
                src_rd_pending_ch <= test_mode ? words_issued[3:0] : 4'd0;
                words_issued <= words_issued + 16'd1;
            end
        end
    end

    always @(posedge clk_125m or posedge reset) begin
        if (reset) begin
            par_valid <= 1'b0;
            par_d <= 16'd0;
            stat_mux <= 4'd0;
            status_input_xor <= 1'b0;
        end else begin
            par_valid <= core_done || core_overflow || stage_drain_valid;
            stat_mux <= stat_mux + 4'd1;
            case (stat_mux)
                4'd0: par_d <= core_input_words[15:0];
                4'd1: par_d <= core_payload_words[15:0];
                4'd2: par_d <= core_stage_words[15:0];
                4'd3: par_d <= core_frames_committed;
                4'd4: par_d <= stage_frames_drained;
                4'd5: par_d <= stage_words_drained[15:0];
                4'd6: par_d <= {12'd0, core_max_queue_level, core_current_page[0]};
                default: par_d <= {stage_drain_tag, stage_drain_page, stage_drain_index[8:0], core_done};
            endcase
            status_input_xor <= status_input_xor ^ par_valid ^ ^par_d ^
                                core_done ^ core_overflow ^ stage_drain_valid ^
                                ^stage_drain_data;
        end
    end
endmodule

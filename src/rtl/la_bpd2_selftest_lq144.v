`timescale 1ns/1ps

module la_bpd2_selftest_lq144 #(
    parameter integer FRAME_GROUPS = 1024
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
    localparam [2:0] S_WARMUP  = 3'd0;
    localparam [2:0] S_START   = 3'd1;
    localparam [2:0] S_HEADER  = 3'd2;
    localparam [2:0] S_PAYLOAD = 3'd3;
    localparam [2:0] S_END     = 3'd4;
    localparam [2:0] S_GAP     = 3'd5;
    localparam [9:0] FRAME_LAST_GROUP = FRAME_GROUPS - 1;

    wire pll_fclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire par_clk_d;
    wire reset;

    reg [2:0] state;
    reg [7:0] warmup_count;
    reg [9:0] group_count;
    reg [7:0] gap_count;
    reg [15:0] frame_seq;
    reg [7:0] ch0_byte;
    reg [7:0] ch1_byte;
    reg start_frame;
    reg end_frame;
    reg in_valid;
    reg [127:0] channel_major;

    wire enc_valid;
    wire [15:0] enc_data;
    wire enc_overflow;
    wire enc_frame_active;
    wire enc_frame_done;
    wire [31:0] enc_in_groups;
    wire [31:0] enc_out_words;
    wire [3:0] enc_fifo_level;

    assign reset = ~reset_n | ~pll_lock;
    assign status_lock = pll_lock;
    assign status_overflow = enc_overflow;
    assign par_clk = par_clk_d;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(pll_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(pll_fclk),
        .reset(reset),
        .clkout(par_clk_d)
    );

    la_bpd2_fixed2_encoder16 encoder (
        .clk(par_clk_d),
        .reset(reset),
        .start_frame(start_frame),
        .end_frame(end_frame),
        .in_valid(in_valid),
        .channel_major(channel_major),
        .ch0(4'd0),
        .ch1(4'd1),
        .fixed_mask(16'h0003),
        .frame_groups(FRAME_GROUPS[15:0]),
        .out_ready(1'b1),
        .out_valid(enc_valid),
        .out_data(enc_data),
        .overflow(enc_overflow),
        .frame_active(enc_frame_active),
        .frame_done(enc_frame_done),
        .in_groups(enc_in_groups),
        .out_words(enc_out_words),
        .fifo_level(enc_fifo_level)
    );

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            state <= S_WARMUP;
            warmup_count <= 8'd0;
            group_count <= 16'd0;
            gap_count <= 8'd0;
            frame_seq <= 16'd0;
            ch0_byte <= 8'd0;
            ch1_byte <= 8'd0;
            start_frame <= 1'b0;
            end_frame <= 1'b0;
            in_valid <= 1'b0;
            channel_major <= 128'd0;
            status_input_xor <= 1'b0;
        end else begin
            start_frame <= 1'b0;
            end_frame <= 1'b0;
            in_valid <= 1'b0;

            status_input_xor <= test_mode ^ frame_seq[0] ^ enc_frame_active ^ enc_frame_done ^
                                enc_fifo_level[0];

            case (state)
                S_WARMUP: begin
                    warmup_count <= warmup_count + 1'b1;
                    if (warmup_count == 8'h3f) begin
                        state <= S_START;
                    end
                end

                S_START: begin
                    if (!enc_overflow) begin
                        start_frame <= 1'b1;
                        group_count <= 10'd0;
                        ch0_byte <= frame_seq[7:0];
                        ch1_byte <= frame_seq[7:0];
                        gap_count <= 8'd0;
                        state <= S_HEADER;
                    end
                end

                S_HEADER: begin
                    gap_count <= gap_count + 1'b1;
                    if (gap_count == 8'd5) begin
                        state <= S_PAYLOAD;
                    end
                end

                S_PAYLOAD: begin
                    in_valid <= 1'b1;
                    channel_major <= 128'd0;
                    channel_major[0 * 8 +: 8] <= ch0_byte;
                    channel_major[1 * 8 +: 8] <= ch1_byte;
                    ch0_byte <= ch0_byte + 8'd1;
                    ch1_byte <= ch1_byte + 8'd3;

                    if (group_count == FRAME_LAST_GROUP) begin
                        group_count <= 10'd0;
                        state <= S_END;
                    end else begin
                        group_count <= group_count + 1'b1;
                    end
                end

                S_END: begin
                    end_frame <= 1'b1;
                    gap_count <= 8'd0;
                    frame_seq <= frame_seq + 1'b1;
                    state <= S_GAP;
                end

                S_GAP: begin
                    gap_count <= gap_count + 1'b1;
                    if (gap_count == 8'h3f) begin
                        state <= S_START;
                    end
                end

                default: state <= S_WARMUP;
            endcase
        end
    end

    always @(posedge par_clk_d or posedge reset) begin
        if (reset) begin
            par_d <= 16'd0;
            par_valid <= 1'b0;
        end else begin
            par_d <= enc_data;
            par_valid <= enc_valid;
        end
    end
endmodule

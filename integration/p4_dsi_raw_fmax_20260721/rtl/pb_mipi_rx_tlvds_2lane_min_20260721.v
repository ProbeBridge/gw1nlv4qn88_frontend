`timescale 1ns / 1ps

// Byte-clock-domain B8 aligner for two raw IDES8 lanes.  Each lane acquires
// B8 independently, then a two-byte elastic queue removes up to one raw-byte
// interval of lane skew.  This keeps all startup state off the raw HS clock.
module pb_dsi_b8_aligner_2lane_20260721 (
    input  wire       byte_clk,
    input  wire       reset_n,
    input  wire       enable,
    input  wire [7:0] raw_data0,
    input  wire [7:0] raw_data1,
    output reg  [7:0] data_out0,
    output reg  [7:0] data_out1,
    output reg        locked
);
    reg [7:0] previous0;
    reg [7:0] previous1;
    reg       have_previous;
    reg [2:0] shift0;
    reg [2:0] shift1;
    reg       acquired0;
    reg       acquired1;
    reg       emit_sync0;
    reg       emit_sync1;
    reg [7:0] aligned_pending0;
    reg [7:0] aligned_pending1;
    reg [15:0] align_window0;
    reg [15:0] align_window1;
    reg [7:0] match0_q;
    reg [7:0] match1_q;
    reg [7:0] lane_stream0;
    reg [7:0] lane_stream1;
    reg       lane_stream_valid0;
    reg       lane_stream_valid1;
    reg [7:0] fifo_head0;
    reg [7:0] fifo_tail0;
    reg [7:0] fifo_head1;
    reg [7:0] fifo_tail1;
    reg [1:0] fifo_count0;
    reg [1:0] fifo_count1;

    wire [15:0] window0 = {raw_data0, previous0};
    wire [15:0] window1 = {raw_data1, previous1};

    wire [7:0] match0;
    wire [7:0] match1;
    genvar match_index;
    generate
        for (match_index = 0; match_index < 8;
             match_index = match_index + 1) begin : gen_b8_match
            assign match0[match_index] =
                window0[match_index +: 8] == 8'hb8;
            assign match1[match_index] =
                window1[match_index +: 8] == 8'hb8;
        end
    endgenerate

    wire found0 = |match0_q;
    wire found1 = |match1_q;
    // A valid D-PHY sync byte is unique in this 15-bit search window.  The
    // direct OR encoder avoids an eight-deep priority chain on acquisition.
    wire [2:0] found_shift0 = {
        |match0_q[7:4],
        |{match0_q[7:6], match0_q[3:2]},
        |{match0_q[7], match0_q[5], match0_q[3], match0_q[1]}
    };
    wire [2:0] found_shift1 = {
        |match1_q[7:4],
        |{match1_q[7:6], match1_q[3:2]},
        |{match1_q[7], match1_q[5], match1_q[3], match1_q[1]}
    };
    wire [7:0] aligned_data0 = align_window0[shift0 +: 8];
    wire [7:0] aligned_data1 = align_window1[shift1 +: 8];
    wire pair_ready = (fifo_count0 != 2'd0) &&
                      (fifo_count1 != 2'd0);

    always @(posedge byte_clk or negedge reset_n or negedge enable) begin
        if (!reset_n || !enable) begin
            previous0 <= 8'd0;
            previous1 <= 8'd0;
            have_previous <= 1'b0;
            shift0 <= 3'd0;
            shift1 <= 3'd0;
            data_out0 <= 8'd0;
            data_out1 <= 8'd0;
            acquired0 <= 1'b0;
            acquired1 <= 1'b0;
            emit_sync0 <= 1'b0;
            emit_sync1 <= 1'b0;
            aligned_pending0 <= 8'd0;
            aligned_pending1 <= 8'd0;
            align_window0 <= 16'd0;
            align_window1 <= 16'd0;
            match0_q <= 8'd0;
            match1_q <= 8'd0;
            lane_stream0 <= 8'd0;
            lane_stream1 <= 8'd0;
            lane_stream_valid0 <= 1'b0;
            lane_stream_valid1 <= 1'b0;
            fifo_head0 <= 8'd0;
            fifo_tail0 <= 8'd0;
            fifo_head1 <= 8'd0;
            fifo_tail1 <= 8'd0;
            fifo_count0 <= 2'd0;
            fifo_count1 <= 2'd0;
            locked <= 1'b0;
        end else begin
            previous0 <= raw_data0;
            previous1 <= raw_data1;
            have_previous <= 1'b1;
            align_window0 <= window0;
            align_window1 <= window1;
            match0_q <= match0;
            match1_q <= match1;
            if (!acquired0) begin
                lane_stream_valid0 <= 1'b0;
                if (have_previous && found0) begin
                    shift0 <= found_shift0;
                    acquired0 <= 1'b1;
                    emit_sync0 <= 1'b1;
                end
            end else if (emit_sync0) begin
                lane_stream0 <= 8'hb8;
                lane_stream_valid0 <= 1'b1;
                aligned_pending0 <= aligned_data0;
                emit_sync0 <= 1'b0;
            end else begin
                lane_stream0 <= aligned_pending0;
                lane_stream_valid0 <= 1'b1;
                aligned_pending0 <= aligned_data0;
            end

            if (!acquired1) begin
                lane_stream_valid1 <= 1'b0;
                if (have_previous && found1) begin
                    shift1 <= found_shift1;
                    acquired1 <= 1'b1;
                    emit_sync1 <= 1'b1;
                end
            end else if (emit_sync1) begin
                lane_stream1 <= 8'hb8;
                lane_stream_valid1 <= 1'b1;
                aligned_pending1 <= aligned_data1;
                emit_sync1 <= 1'b0;
            end else begin
                lane_stream1 <= aligned_pending1;
                lane_stream_valid1 <= 1'b1;
                aligned_pending1 <= aligned_data1;
            end

            // The queues receive the independently aligned lane streams and
            // advance together.  With one-byte skew the early lane reaches a
            // count of two exactly when the later lane supplies its B8.
            case ({lane_stream_valid0, pair_ready})
                2'b10: begin
                    if (fifo_count0 == 2'd0)
                        fifo_head0 <= lane_stream0;
                    else if (fifo_count0 == 2'd1)
                        fifo_tail0 <= lane_stream0;
                    if (fifo_count0 != 2'd2)
                        fifo_count0 <= fifo_count0 + 1'b1;
                end
                2'b01: begin
                    if (fifo_count0 == 2'd2)
                        fifo_head0 <= fifo_tail0;
                    fifo_count0 <= fifo_count0 - 1'b1;
                end
                2'b11: begin
                    if (fifo_count0 == 2'd1) begin
                        fifo_head0 <= lane_stream0;
                    end else begin
                        fifo_head0 <= fifo_tail0;
                        fifo_tail0 <= lane_stream0;
                    end
                end
                default: begin
                end
            endcase

            case ({lane_stream_valid1, pair_ready})
                2'b10: begin
                    if (fifo_count1 == 2'd0)
                        fifo_head1 <= lane_stream1;
                    else if (fifo_count1 == 2'd1)
                        fifo_tail1 <= lane_stream1;
                    if (fifo_count1 != 2'd2)
                        fifo_count1 <= fifo_count1 + 1'b1;
                end
                2'b01: begin
                    if (fifo_count1 == 2'd2)
                        fifo_head1 <= fifo_tail1;
                    fifo_count1 <= fifo_count1 - 1'b1;
                end
                2'b11: begin
                    if (fifo_count1 == 2'd1) begin
                        fifo_head1 <= lane_stream1;
                    end else begin
                        fifo_head1 <= fifo_tail1;
                        fifo_tail1 <= lane_stream1;
                    end
                end
                default: begin
                end
            endcase

            if (pair_ready) begin
                data_out0 <= fifo_head0;
                data_out1 <= fifo_head1;
                locked <= 1'b1;
            end else if (!locked) begin
                data_out0 <= 8'd0;
                data_out1 <= 8'd0;
            end
        end
    end
endmodule

// Experimental two-lane TLVDS D-PHY receive front end.  The high-speed
// forwarded clock only feeds dedicated clock primitives; unlike the vendor
// MIPI RX IP, there are no fabric flip-flops clocked directly by HS_CLK.
module pb_mipi_rx_tlvds_2lane_min_20260721 #(
    parameter integer DATA0_DLY = 0,
    parameter integer DATA1_DLY = 0,
    parameter integer CLOCK_DLY = 0,
    parameter integer DYNAMIC_DELAY = 0
) (
    input  wire       reset_n,
    input  wire [1:0] delay_sdtap,
    input  wire [1:0] delay_setn,
    input  wire [1:0] delay_value,
    output wire [1:0] delay_flag,
    input  wire       HS_CLK_P,
    input  wire       HS_CLK_N,
    output wire       clk_byte_out,
    input  wire       HS_DATA1_P,
    input  wire       HS_DATA1_N,
    output wire [7:0] data_out1,
    input  wire       HS_DATA0_P,
    input  wire       HS_DATA0_N,
    output wire [7:0] data_out0,
    inout  wire [1:0] LP_CLK,
    output wire [1:0] lp_clk_out,
    input  wire [1:0] lp_clk_in,
    input  wire       lp_clk_dir,
    inout  wire [1:0] LP_DATA1,
    output wire [1:0] lp_data1_out,
    input  wire [1:0] lp_data1_in,
    input  wire       lp_data1_dir,
    inout  wire [1:0] LP_DATA0,
    output wire [1:0] lp_data0_out,
    input  wire [1:0] lp_data0_in,
    input  wire       lp_data0_dir,
    input  wire       clk_hs_en,
    input  wire       data_hs_en,
    input  wire       clk_term_en,
    input  wire       data_term_en,
    output wire [3:0] ready
);
    wire hs_clk_input;
    wire hs_clk_delayed;
    wire hs_fclk;
    wire hs_data0_input;
    wire hs_data1_input;
    wire hs_data0_delayed;
    wire hs_data1_delayed;
    wire hs_data0_delay_flag;
    wire hs_data1_delay_flag;
    wire [7:0] raw_data0;
    wire [7:0] raw_data1;
    wire align_locked;
    wire [1:0] iodelay_sdtap = DYNAMIC_DELAY ? delay_sdtap : 2'b00;
    wire [1:0] iodelay_setn = DYNAMIC_DELAY ? delay_setn : 2'b00;
    wire [1:0] iodelay_value = DYNAMIC_DELAY ? delay_value : 2'b00;

    TLVDS_IBUF u_hs_clk_ibuf (
        .O(hs_clk_input),
        .I(HS_CLK_P),
        .IB(HS_CLK_N)
    );

    generate
        if (CLOCK_DLY == 0) begin : g_hs_clk_delay_bypass
            assign hs_clk_delayed = hs_clk_input;
        end else begin : g_hs_clk_delay
            wire unused_delay_flag;
            IODELAY u_hs_clk_delay (
                .DO(hs_clk_delayed),
                .DF(unused_delay_flag),
                .DI(hs_clk_input),
                .SDTAP(1'b0),
                .SETN(1'b0),
                .VALUE(1'b0)
            );
            defparam u_hs_clk_delay.C_STATIC_DLY = CLOCK_DLY;
        end
    endgenerate

    // DHCEN CE is active high disable.  Keeping it low removes the vendor
    // opensync ring from the raw-HS timing domain for this Fmax experiment.
    DHCEN u_hs_clock_enable (
        .CLKOUT(hs_fclk),
        .CLKIN(hs_clk_delayed),
        .CE(1'b0)
    );

    CLKDIV u_byte_clock_divider (
        .CLKOUT(clk_byte_out),
        .CALIB(1'b0),
        .HCLKIN(hs_fclk),
        .RESETN(reset_n)
    );
    defparam u_byte_clock_divider.GSREN = "false";
    defparam u_byte_clock_divider.DIV_MODE = "4";

    TLVDS_IBUF u_hs_data0_ibuf (
        .O(hs_data0_input),
        .I(HS_DATA0_P),
        .IB(HS_DATA0_N)
    );
    TLVDS_IBUF u_hs_data1_ibuf (
        .O(hs_data1_input),
        .I(HS_DATA1_P),
        .IB(HS_DATA1_N)
    );

    IODELAY u_hs_data0_delay (
        .DO(hs_data0_delayed),
        .DF(hs_data0_delay_flag),
        .DI(hs_data0_input),
        .SDTAP(iodelay_sdtap[0]),
        .SETN(iodelay_setn[0]),
        .VALUE(iodelay_value[0])
    );
    defparam u_hs_data0_delay.C_STATIC_DLY = DATA0_DLY;

    IODELAY u_hs_data1_delay (
        .DO(hs_data1_delayed),
        .DF(hs_data1_delay_flag),
        .DI(hs_data1_input),
        .SDTAP(iodelay_sdtap[1]),
        .SETN(iodelay_setn[1]),
        .VALUE(iodelay_value[1])
    );
    defparam u_hs_data1_delay.C_STATIC_DLY = DATA1_DLY;

    IDES8 u_hs_data0_ides8 (
        .Q0(raw_data0[0]),
        .Q1(raw_data0[1]),
        .Q2(raw_data0[2]),
        .Q3(raw_data0[3]),
        .Q4(raw_data0[4]),
        .Q5(raw_data0[5]),
        .Q6(raw_data0[6]),
        .Q7(raw_data0[7]),
        .D(hs_data0_delayed),
        .CALIB(1'b0),
        .PCLK(clk_byte_out),
        .FCLK(hs_fclk),
        .RESET(!reset_n)
    );
    defparam u_hs_data0_ides8.GSREN = "false";
    defparam u_hs_data0_ides8.LSREN = "true";

    IDES8 u_hs_data1_ides8 (
        .Q0(raw_data1[0]),
        .Q1(raw_data1[1]),
        .Q2(raw_data1[2]),
        .Q3(raw_data1[3]),
        .Q4(raw_data1[4]),
        .Q5(raw_data1[5]),
        .Q6(raw_data1[6]),
        .Q7(raw_data1[7]),
        .D(hs_data1_delayed),
        .CALIB(1'b0),
        .PCLK(clk_byte_out),
        .FCLK(hs_fclk),
        .RESET(!reset_n)
    );
    defparam u_hs_data1_ides8.GSREN = "false";
    defparam u_hs_data1_ides8.LSREN = "true";

    pb_dsi_b8_aligner_2lane_20260721 u_b8_aligner (
        .byte_clk(clk_byte_out),
        .reset_n(reset_n),
        .enable(data_hs_en),
        .raw_data0(raw_data0),
        .raw_data1(raw_data1),
        .data_out0(data_out0),
        .data_out1(data_out1),
        .locked(align_locked)
    );

    // Match the vendor TLVDS IP's LP termination behavior: OEN=1 leaves the
    // LP pin as an input, while term_en drives both wires low in HS mode.
    wire lp_clk_oen = !clk_term_en && !lp_clk_dir;
    wire lp_data0_oen = !data_term_en && !lp_data0_dir;
    wire lp_data1_oen = !data_term_en && !lp_data1_dir;
    wire [1:0] lp_clk_drive = {2{!clk_term_en}} & lp_clk_in;
    wire [1:0] lp_data0_drive = {2{!data_term_en}} & lp_data0_in;
    wire [1:0] lp_data1_drive = {2{!data_term_en}} & lp_data1_in;

    IOBUF u_lp_clk0 (
        .O(lp_clk_out[0]), .IO(LP_CLK[0]),
        .I(lp_clk_drive[0]), .OEN(lp_clk_oen)
    );
    IOBUF u_lp_clk1 (
        .O(lp_clk_out[1]), .IO(LP_CLK[1]),
        .I(lp_clk_drive[1]), .OEN(lp_clk_oen)
    );
    IOBUF u_lp_data0_0 (
        .O(lp_data0_out[0]), .IO(LP_DATA0[0]),
        .I(lp_data0_drive[0]), .OEN(lp_data0_oen)
    );
    IOBUF u_lp_data0_1 (
        .O(lp_data0_out[1]), .IO(LP_DATA0[1]),
        .I(lp_data0_drive[1]), .OEN(lp_data0_oen)
    );
    IOBUF u_lp_data1_0 (
        .O(lp_data1_out[0]), .IO(LP_DATA1[0]),
        .I(lp_data1_drive[0]), .OEN(lp_data1_oen)
    );
    IOBUF u_lp_data1_1 (
        .O(lp_data1_out[1]), .IO(LP_DATA1[1]),
        .I(lp_data1_drive[1]), .OEN(lp_data1_oen)
    );

    assign ready = {2'b00, align_locked, align_locked};
    assign delay_flag = {hs_data1_delay_flag, hs_data0_delay_flag};
    wire unused_controls = clk_hs_en;
endmodule

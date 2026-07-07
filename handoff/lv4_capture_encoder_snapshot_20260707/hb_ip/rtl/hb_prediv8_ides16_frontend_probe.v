`timescale 1ns/1ps

/*
 * Real-front-end probe for the fixed majority-8 decimator path.
 *
 * Clocking/data path:
 *   50 MHz board oscillator -> rPLL 500 MHz -> CLKDIV/4 125 MHz pclk
 *   16x one-bit IDES8 lanes -> 16-channel prediv8 majority filter
 *
 * This probe intentionally stops before the encoder/FIFO. It keeps a small
 * pclk-domain digest so PnR cannot trim the IDES/filter datapath away.
 */

module hb_prediv8_ides16_frontend_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [7:0]  status
);
    wire ides_fclk;
    wire ides_pclk;
    wire pll_lock;
    wire reset;

    wire [127:0] ides_bytes;
    wire [15:0]  byte_valid;
    wire [127:0] byte_out;

    reg [3:0] warmup_count;
    reg       warmup_done;
    reg [31:0] digest;
    reg [15:0] out_count;
    reg [7:0] status_r;
    reg       pclk_heartbeat;
    reg       ref_xor_q;

    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(ides_fclk),
        .clkoutd(),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk)
    );

    genvar ch;
    generate
        for (ch = 0; ch < 16; ch = ch + 1) begin : gen_ides_lane
            Gowin_DDR ides8_1bit (
                .din(la_din_p[ch +: 1]),
                .fclk(ides_fclk),
                .pclk(ides_pclk),
                .reset(reset),
                .calib(1'b0),
                .q(ides_bytes[ch*8 +: 8])
            );
        end
    endgenerate

    hb_16ch_prediv8_majority_filter filter16 (
        .clk(ides_pclk),
        .reset(reset),
        .clear(~warmup_done),
        .in_valid(warmup_done),
        .in_bytes(ides_bytes),
        .byte_valid(byte_valid),
        .byte_out(byte_out)
    );

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
            digest <= 32'd0;
            out_count <= 16'd0;
            status_r <= 8'd0;
            pclk_heartbeat <= 1'b0;
            ref_xor_q <= 1'b0;
        end else begin
            pclk_heartbeat <= ~pclk_heartbeat;
            ref_xor_q <= ^la_ref_n;

            if (!warmup_done) begin
                warmup_count <= warmup_count + 4'd1;
                if (warmup_count == 4'd15) begin
                    warmup_done <= 1'b1;
                end
            end

            if (byte_valid[0]) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          byte_out[31:0] ^
                          byte_out[63:32] ^
                          byte_out[95:64] ^
                          byte_out[127:96] ^
                          {16'd0, out_count};
                out_count <= out_count + 16'd1;
            end

            status_r <= {
                digest[31] ^ digest[23] ^ digest[15] ^ digest[7],
                digest[30] ^ digest[22] ^ digest[14] ^ digest[6],
                digest[29] ^ digest[21] ^ digest[13] ^ digest[5],
                out_count[8],
                out_count[0],
                ref_xor_q,
                pclk_heartbeat,
                pll_lock
            };
        end
    end

    assign status = status_r;
endmodule

module hb_prediv8_ides4_frontend_group (
    input  wire       ides_fclk,
    input  wire       ides_pclk,
    input  wire       reset,
    input  wire [3:0] la_din_p,
    input  wire [3:0] la_ref_n,
    output reg  [1:0] status
);
    wire [31:0] ides_bytes;
    wire [3:0] byte_valid;
    wire [7:0] byte_ch0;
    wire [7:0] byte_ch1;
    wire [7:0] byte_ch2;
    wire [7:0] byte_ch3;

    reg [3:0] warmup_count;
    reg       warmup_done;
    reg [31:0] digest;
    reg [15:0] out_count;
    reg       pclk_heartbeat;
    reg       ref_xor_q;

    genvar ch;
    generate
        for (ch = 0; ch < 4; ch = ch + 1) begin : gen_ides_lane
            Gowin_DDR ides8_1bit (
                .din(la_din_p[ch +: 1]),
                .fclk(ides_fclk),
                .pclk(ides_pclk),
                .reset(reset),
                .calib(1'b0),
                .q(ides_bytes[ch*8 +: 8])
            );
        end
    endgenerate

    hb_group4_prediv8_majority_filter filter4 (
        .clk(ides_pclk),
        .reset(reset),
        .clear(~warmup_done),
        .in_valid(warmup_done),
        .in_ch0(ides_bytes[7:0]),
        .in_ch1(ides_bytes[15:8]),
        .in_ch2(ides_bytes[23:16]),
        .in_ch3(ides_bytes[31:24]),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3)
    );

    always @(posedge ides_pclk or posedge reset) begin
        if (reset) begin
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
            digest <= 32'd0;
            out_count <= 16'd0;
            pclk_heartbeat <= 1'b0;
            ref_xor_q <= 1'b0;
            status <= 2'b00;
        end else begin
            pclk_heartbeat <= ~pclk_heartbeat;
            ref_xor_q <= ^la_ref_n;

            if (!warmup_done) begin
                warmup_count <= warmup_count + 4'd1;
                if (warmup_count == 4'd15) begin
                    warmup_done <= 1'b1;
                end
            end

            if (byte_valid[0]) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          {byte_ch3, byte_ch2, byte_ch1, byte_ch0} ^
                          {16'd0, out_count};
                out_count <= out_count + 16'd1;
            end

            status <= {
                digest[31] ^ digest[23] ^ digest[15] ^ digest[7] ^ out_count[0],
                pclk_heartbeat ^ ref_xor_q
            };
        end
    end
endmodule

module hb_prediv8_ides4x4_frontend_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [7:0]  status
);
    wire ides_fclk;
    wire ides_pclk0;
    wire ides_pclk1;
    wire ides_pclk2;
    wire ides_pclk3;
    wire pll_lock;
    wire reset;

    wire [1:0] group0_status;
    wire [1:0] group1_status;
    wire [1:0] group2_status;
    wire [1:0] group3_status;

    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(ides_fclk),
        .clkoutd(),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_clkdiv0 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk0)
    );

    gowin_clkdiv4_local pclk_clkdiv1 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk1)
    );

    gowin_clkdiv4_local pclk_clkdiv2 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk2)
    );

    gowin_clkdiv4_local pclk_clkdiv3 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk3)
    );

    hb_prediv8_ides4_frontend_group group0 (
        .ides_fclk(ides_fclk),
        .ides_pclk(ides_pclk0),
        .reset(reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .status(group0_status)
    );

    hb_prediv8_ides4_frontend_group group1 (
        .ides_fclk(ides_fclk),
        .ides_pclk(ides_pclk1),
        .reset(reset),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(la_ref_n[7:4]),
        .status(group1_status)
    );

    hb_prediv8_ides4_frontend_group group2 (
        .ides_fclk(ides_fclk),
        .ides_pclk(ides_pclk2),
        .reset(reset),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(la_ref_n[11:8]),
        .status(group2_status)
    );

    hb_prediv8_ides4_frontend_group group3 (
        .ides_fclk(ides_fclk),
        .ides_pclk(ides_pclk3),
        .reset(reset),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(la_ref_n[15:12]),
        .status(group3_status)
    );

    assign status = {group3_status, group2_status, group1_status, group0_status};
endmodule

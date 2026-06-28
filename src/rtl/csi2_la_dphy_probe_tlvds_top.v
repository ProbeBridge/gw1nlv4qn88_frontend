`timescale 1ns/1ps

module csi2_la_dphy_probe_tlvds_top (
    input  wire       reset_n,
    input  wire       byteclk,
    input  wire       clk_bit,
    input  wire       clk_bit_90,
    output wire       HS_CLK_P,
    output wire       HS_CLK_N,
    output wire       HS_DATA0_P,
    output wire       HS_DATA0_N,
    output wire       HS_DATA1_P,
    output wire       HS_DATA1_N,
    inout  wire [1:0] LP_CLK,
    inout  wire [1:0] LP_DATA0,
    inout  wire [1:0] LP_DATA1,
    output wire       frame_active,
    output wire       probe
);
    localparam [15:0] PAYLOAD_WORDS = 16'd32;

    reg [9:0]  idle_count;
    reg        start_frame;
    reg [15:0] payload_counter;

    wire       payload_ready;
    wire       pkt_busy;
    wire       frame_done;
    wire       hs_clk_en;
    wire       hs_data_en;
    wire [7:0] hs_clk_data;
    wire [7:0] hs_data0;
    wire [7:0] hs_data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data0_out;
    wire [1:0] lp_data1_out;
    wire [3:0] state_dbg;
    wire [1:0] lp_clk_in;
    wire [1:0] lp_data0_in;
    wire [1:0] lp_data1_in;
    wire       hs_ready;

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            idle_count      <= 10'd0;
            start_frame     <= 1'b0;
            payload_counter <= 16'd0;
        end else begin
            start_frame <= 1'b0;

            if (payload_ready) begin
                payload_counter <= payload_counter + 16'h0101;
            end

            if (!pkt_busy) begin
                payload_counter <= 16'h0000;
                idle_count <= idle_count + 10'd1;
                if (&idle_count) begin
                    start_frame <= 1'b1;
                    idle_count  <= 10'd0;
                end
            end
        end
    end

    csi2_la_packetizer #(
        .PAYLOAD_BYTES(PAYLOAD_WORDS * 2),
        .VC(2'b00),
        .DATA_TYPE(6'h30)
    ) u_packetizer (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start_frame),
        .payload_word(payload_counter),
        .payload_valid(1'b1),
        .payload_ready(payload_ready),
        .busy(pkt_busy),
        .frame_done(frame_done),
        .hs_clk_en(hs_clk_en),
        .hs_data_en(hs_data_en),
        .hs_clk(hs_clk_data),
        .hs_data0(hs_data0),
        .hs_data1(hs_data1),
        .lp_clk_out(lp_clk_out),
        .lp_data0_out(lp_data0_out),
        .lp_data1_out(lp_data1_out),
        .state_dbg(state_dbg)
    );

    MIPI_TX_Advance_TLVDS_Top u_mipi_tx (
        .reset_n(reset_n),
        .HS_CLK_P(HS_CLK_P),
        .HS_CLK_N(HS_CLK_N),
        .clk_data(hs_clk_data),
        .clk_bit(clk_bit),
        .clk_bit_90(clk_bit_90),
        .sclk(byteclk),
        .clk_lock(1'b1),
        .hs_ready(hs_ready),
        .HS_DATA1_P(HS_DATA1_P),
        .HS_DATA1_N(HS_DATA1_N),
        .data_in1(hs_data1),
        .HS_DATA0_P(HS_DATA0_P),
        .HS_DATA0_N(HS_DATA0_N),
        .data_in0(hs_data0),
        .LP_CLK(LP_CLK),
        .lp_clk_out(lp_clk_out),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(1'b1),
        .LP_DATA1(LP_DATA1),
        .lp_data1_out(lp_data1_out),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(1'b1),
        .LP_DATA0(LP_DATA0),
        .lp_data0_out(lp_data0_out),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(1'b1),
        .hs_clk_en(hs_clk_en),
        .hs_data_en(hs_data_en)
    );

    assign frame_active = pkt_busy || hs_data_en;
    assign probe = hs_ready ^ frame_done ^ hs_clk_en ^ hs_data_en ^
                   hs_data0[0] ^ hs_data1[0] ^ state_dbg[0] ^
                   lp_clk_in[0] ^ lp_data0_in[0] ^ lp_data1_in[0];
endmodule

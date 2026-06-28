`timescale 1ns/1ps

module mipi_tx_qn88_probe_top (
    input  wire       reset_n,
    input  wire       sclk,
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
    output wire       probe
);
    reg [7:0] data0;
    reg [7:0] data1;
    reg [7:0] warmup;

    always @(posedge sclk or negedge reset_n) begin
        if (!reset_n) begin
            data0 <= 8'h00;
            data1 <= 8'hff;
            warmup <= 8'h00;
        end else begin
            data0 <= data0 + 8'h1d;
            data1 <= {data1[6:0], data1[7] ^ data1[5]};
            if (!warmup[7]) begin
                warmup <= warmup + 8'd1;
            end
        end
    end

    wire [1:0] lp_clk_in;
    wire [1:0] lp_data0_in;
    wire [1:0] lp_data1_in;
    wire       hs_ready;

    MIPI_TX_QN88 u_mipi_tx (
        .reset_n(reset_n),
        .HS_CLK_P(HS_CLK_P),
        .HS_CLK_N(HS_CLK_N),
        .clk_data(8'h55),
        .clk_bit(clk_bit),
        .clk_bit_90(clk_bit_90),
        .sclk(sclk),
        .clk_lock(1'b1),
        .hs_ready(hs_ready),
        .HS_DATA1_P(HS_DATA1_P),
        .HS_DATA1_N(HS_DATA1_N),
        .data_in1(data1),
        .HS_DATA0_P(HS_DATA0_P),
        .HS_DATA0_N(HS_DATA0_N),
        .data_in0(data0),
        .LP_CLK(LP_CLK),
        .lp_clk_out(2'b11),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(1'b1),
        .LP_DATA1(LP_DATA1),
        .lp_data1_out(2'b11),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(1'b1),
        .LP_DATA0(LP_DATA0),
        .lp_data0_out(2'b11),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(1'b1),
        .hs_clk_en(warmup[7]),
        .hs_data_en(warmup[7])
    );

    assign probe = hs_ready ^ data0[0] ^ data1[0] ^
                   lp_clk_in[0] ^ lp_data0_in[0] ^ lp_data1_in[0];
endmodule

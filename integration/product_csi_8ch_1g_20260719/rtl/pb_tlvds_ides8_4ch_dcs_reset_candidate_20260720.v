`timescale 1ns / 1ps

// The legacy module name records the earlier DCS experiment. In the selected
// design, sample_fclk is held low by the sample rPLL RESET_P input while reset
// deasserts, then remains stopped for four external-reference clock cycles.
module pb_tlvds_ides8_4ch_dcs_reset_candidate_20260720 (
    input  wire        sample_fclk,
    input  wire        sample_pclk,
    input  wire        reset,
    input  wire        calib,
    input  wire [3:0]  la_din_p,
    input  wire [3:0]  la_ref_n,
    output wire [31:0] channel_major
);
`ifdef SIM
    reg [31:0] sim_sample_major = 32'd0;
    reg [31:0] sim_channel_major = 32'd0;
    integer sim_phase = 0;
    integer sim_ch;
    integer sim_sample;
    assign channel_major = sim_channel_major;
    always @(posedge sample_fclk or negedge sample_fclk or posedge reset) begin
        if (reset) begin
            sim_sample_major = 32'd0;
            sim_channel_major = 32'd0;
            sim_phase = 0;
        end else begin
            sim_sample_major[sim_phase * 4 +: 4] = la_din_p & ~la_ref_n;
            if (sim_phase == 7) begin
                for (sim_ch = 0; sim_ch < 4; sim_ch = sim_ch + 1)
                    for (sim_sample = 0; sim_sample < 8;
                         sim_sample = sim_sample + 1)
                        sim_channel_major[sim_ch * 8 + sim_sample] =
                            sim_sample_major[sim_sample * 4 + sim_ch];
                sim_phase = 0;
            end else begin
                sim_phase = sim_phase + 1;
            end
        end
    end
    wire sim_pclk_unused = sample_pclk;
    wire sim_calib_unused = calib;
`else
    genvar ch;
    generate
        for (ch = 0; ch < 4; ch = ch + 1) begin : gen_ides_lane
            wire tlvds_data;
            TLVDS_IBUF u_tlvds_ibuf (
                .O(tlvds_data),
                .I(la_din_p[ch]),
                .IB(la_ref_n[ch])
            );
            IDES8 u_ides8 (
                .Q0(channel_major[ch * 8 + 0]),
                .Q1(channel_major[ch * 8 + 1]),
                .Q2(channel_major[ch * 8 + 2]),
                .Q3(channel_major[ch * 8 + 3]),
                .Q4(channel_major[ch * 8 + 4]),
                .Q5(channel_major[ch * 8 + 5]),
                .Q6(channel_major[ch * 8 + 6]),
                .Q7(channel_major[ch * 8 + 7]),
                .D(tlvds_data),
                .FCLK(sample_fclk),
                .PCLK(sample_pclk),
                .CALIB(calib),
                .RESET(reset)
            );
            defparam u_ides8.GSREN = "false";
            defparam u_ides8.LSREN = "true";
        end
    endgenerate
`endif
endmodule

`timescale 1ns / 1ps

// Sixteen true-differential inputs sampled by one shared IDES8 clock pair.
// Each output byte is one channel, with sample 0 in bit 0 and sample 7 in bit 7.
module pb_tlvds_ides8_8ch_20260712 (
    input  wire         sample_fclk,
    input  wire         sample_pclk,
    input  wire         reset,
    input  wire         calib,
    input  wire [7:0]   la_din_p,
    input  wire [7:0]   la_ref_n,
    output wire [63:0]  channel_major
);
`ifdef SIM
    reg [63:0] sim_sample_major = 64'd0;
    reg [63:0] sim_channel_major = 64'd0;
    integer sim_phase = 0;
    integer sim_ch;
    integer sim_sample;

    assign channel_major = sim_channel_major;

    // Model the eight DDR sample edges that form one IDES8 output word.
    // The output changes after the eighth edge, matching the primitive's
    // word-level behavior; downstream PCLK logic observes a fixed latency.
    always @(posedge sample_fclk or negedge sample_fclk or posedge reset) begin
        if (reset) begin
            sim_sample_major = 64'd0;
            sim_channel_major = 64'd0;
            sim_phase = 0;
        end else begin
            sim_sample_major[sim_phase * 8 +: 8] = la_din_p & ~la_ref_n;

            if (sim_phase == 7) begin
                for (sim_ch = 0; sim_ch < 8; sim_ch = sim_ch + 1) begin
                    for (sim_sample = 0; sim_sample < 8; sim_sample = sim_sample + 1) begin
                        sim_channel_major[sim_ch * 8 + sim_sample] =
                            sim_sample_major[sim_sample * 8 + sim_ch];
                    end
                end
                sim_phase = 0;
            end else begin
                sim_phase = sim_phase + 1;
            end
        end
    end

    // Keep the external parallel clock visible to lint and waveform users.
    wire sim_pclk_unused = sample_pclk;
    wire sim_calib_unused = calib;
`else
    genvar ch;
    generate
        for (ch = 0; ch < 8; ch = ch + 1) begin : gen_ides_lane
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

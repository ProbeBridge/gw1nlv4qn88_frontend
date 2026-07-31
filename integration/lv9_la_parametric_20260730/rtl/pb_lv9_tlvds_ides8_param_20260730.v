`timescale 1ns / 1ps

// Parametric true-differential input bank for the LV9 LA builds.
// Each output byte is one channel. Bit 0 is the earliest sample and bit 7 is
// the latest sample in the IDES8 word.
module pb_lv9_tlvds_ides8_param_20260730 #(
    parameter integer NUM_CHANNELS = 8
) (
    input  wire                          sample_fclk,
    input  wire                          sample_pclk,
    input  wire                          reset,
    input  wire                          calib,
    input  wire [NUM_CHANNELS-1:0]       la_din_p,
    input  wire [NUM_CHANNELS-1:0]       la_ref_n,
    output wire [(NUM_CHANNELS * 8)-1:0] channel_major
);
    localparam integer NUM_GROUPS = NUM_CHANNELS / 4;

    genvar group_index;
    genvar lane_index;
    generate
        if ((NUM_CHANNELS == 8) ||
            (NUM_CHANNELS == 12) ||
            (NUM_CHANNELS == 16)) begin : gen_supported_width
            for (group_index = 0;
                 group_index < NUM_GROUPS;
                 group_index = group_index + 1) begin : gen_group
                for (lane_index = 0;
                     lane_index < 4;
                     lane_index = lane_index + 1) begin : gen_lane
                    localparam integer CHANNEL_INDEX =
                        (group_index * 4) + lane_index;
                    wire tlvds_data;

                    TLVDS_IBUF u_tlvds_ibuf (
                        .O(tlvds_data),
                        .I(la_din_p[CHANNEL_INDEX]),
                        .IB(la_ref_n[CHANNEL_INDEX])
                    );

                    IDES8 u_ides8 (
                        .Q0(channel_major[(CHANNEL_INDEX * 8) + 0]),
                        .Q1(channel_major[(CHANNEL_INDEX * 8) + 1]),
                        .Q2(channel_major[(CHANNEL_INDEX * 8) + 2]),
                        .Q3(channel_major[(CHANNEL_INDEX * 8) + 3]),
                        .Q4(channel_major[(CHANNEL_INDEX * 8) + 4]),
                        .Q5(channel_major[(CHANNEL_INDEX * 8) + 5]),
                        .Q6(channel_major[(CHANNEL_INDEX * 8) + 6]),
                        .Q7(channel_major[(CHANNEL_INDEX * 8) + 7]),
                        .D(tlvds_data),
                        .FCLK(sample_fclk),
                        .PCLK(sample_pclk),
                        .CALIB(calib),
                        .RESET(reset)
                    );
                    defparam u_ides8.GSREN = "false";
                    defparam u_ides8.LSREN = "true";
                end
            end
        end else begin : gen_unsupported_width
            // Deliberately undefined: invalid widths must fail elaboration in
            // both simulation and synthesis instead of silently truncating.
            PB_LV9_NUM_CHANNELS_MUST_BE_8_12_OR_16 u_invalid_config ();
        end
    endgenerate
endmodule

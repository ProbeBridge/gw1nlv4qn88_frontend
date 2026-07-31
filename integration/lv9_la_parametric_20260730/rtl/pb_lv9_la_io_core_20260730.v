`timescale 1ns / 1ps

// Minimal parameterized LA input core. This stage intentionally ends at the
// channel-major IDES8 boundary; raw rings and transport logic are downstream.
module pb_lv9_la_io_core_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer ENABLE_DIAGNOSTICS = 1
) (
    input  wire                          sample_fclk,
    input  wire                          sample_pclk,
    input  wire                          reset,
    input  wire                          calib,
    input  wire [NUM_CHANNELS-1:0]       la_din_p,
    input  wire [NUM_CHANNELS-1:0]       la_ref_n,
    output wire [(NUM_CHANNELS * 8)-1:0] channel_major,
    output wire [15:0]                   sample_checksum,
    output wire [15:0]                   sample_activity
);
    wire [(NUM_CHANNELS * 8)-1:0] ides_channel_major;

    pb_lv9_tlvds_ides8_param_20260730 #(
        .NUM_CHANNELS(NUM_CHANNELS)
    ) u_tlvds_ides8 (
        .sample_fclk(sample_fclk),
        .sample_pclk(sample_pclk),
        .reset(reset),
        .calib(calib),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(ides_channel_major)
    );

    (* syn_keep = "true", syn_preserve = 1 *)
    reg [(NUM_CHANNELS * 8)-1:0] capture_stage_q;
    assign channel_major = capture_stage_q;

    genvar parity_channel;
    generate
        if (ENABLE_DIAGNOSTICS != 0) begin : gen_diagnostics
            (* syn_keep = "true" *)
            wire [NUM_CHANNELS-1:0] lane_parity;
            for (parity_channel = 0;
                 parity_channel < NUM_CHANNELS;
                 parity_channel = parity_channel + 1) begin : gen_lane_parity
                assign lane_parity[parity_channel] =
                    ^capture_stage_q[parity_channel * 8 +: 8];
            end

            wire [15:0] parity_word =
                {{(16 - NUM_CHANNELS){1'b0}}, lane_parity};
            (* syn_keep = "true", syn_preserve = 1 *)
            reg [15:0] parity_stage_q;
            (* syn_keep = "true", syn_preserve = 1 *)
            reg [15:0] checksum_q;
            (* syn_keep = "true", syn_preserve = 1 *)
            reg [15:0] previous_parity_q;
            (* syn_keep = "true", syn_preserve = 1 *)
            reg [15:0] activity_q;

            always @(posedge sample_pclk or posedge reset) begin
                if (reset) begin
                    parity_stage_q <= 16'd0;
                    checksum_q <= 16'h1d0f;
                    previous_parity_q <= 16'd0;
                    activity_q <= 16'd0;
                end else begin
                    parity_stage_q <= parity_word;
                    checksum_q <=
                        {checksum_q[14:0], checksum_q[15]} ^
                        parity_stage_q;
                    previous_parity_q <= parity_stage_q;
                    activity_q <= activity_q ^
                                  (parity_stage_q ^ previous_parity_q);
                end
            end

            assign sample_checksum = checksum_q;
            assign sample_activity = activity_q;
        end else begin : gen_no_diagnostics
            assign sample_checksum = 16'd0;
            assign sample_activity = 16'd0;
        end
    endgenerate

    always @(posedge sample_pclk or posedge reset) begin
        if (reset)
            capture_stage_q <= {(NUM_CHANNELS * 8){1'b0}};
        else
            capture_stage_q <= ides_channel_major;
    end
endmodule

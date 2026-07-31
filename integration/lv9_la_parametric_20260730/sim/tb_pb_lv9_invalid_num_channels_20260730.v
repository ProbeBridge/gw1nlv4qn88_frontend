`timescale 1ns / 1ps

module tb_pb_lv9_invalid_num_channels_20260730;
    wire [79:0] channel_major;
    wire [15:0] sample_checksum;
    wire [15:0] sample_activity;

    pb_lv9_la_io_core_20260730 #(
        .NUM_CHANNELS(10)
    ) dut (
        .sample_fclk(1'b0),
        .sample_pclk(1'b0),
        .reset(1'b1),
        .calib(1'b0),
        .la_din_p(10'd0),
        .la_ref_n(10'd0),
        .channel_major(channel_major),
        .sample_checksum(sample_checksum),
        .sample_activity(sample_activity)
    );
endmodule

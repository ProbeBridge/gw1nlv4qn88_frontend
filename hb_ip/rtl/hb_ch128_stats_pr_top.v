`timescale 1ns/1ps

module hb_ch128_stats_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire reset = !reset_n;

    reg [127:0] sm_lfsr;
    wire lfsr_feedback =
        sm_lfsr[127] ^ sm_lfsr[125] ^ sm_lfsr[100] ^ sm_lfsr[98];

    wire cm_valid;
    wire [2:0] cm_row;
    wire [127:0] cm_data;
    wire cm_tile_start;

    wire stat_valid;
    wire [15:0] stat_mode_map;
    wire stat_sync_error;

    reg [31:0] digest0;
    reg [31:0] digest1;
    reg [15:0] stat_count;

    sm128_to_cm128_tile8 converter (
        .clk(clk),
        .reset(reset),
        .ce(1'b1),
        .sm_data(sm_lfsr),
        .cm_valid(cm_valid),
        .cm_row(cm_row),
        .cm_data(cm_data),
        .tile_start(cm_tile_start)
    );

    hb_ch128_rle_raw_stats #(
        .BLOCK_TILES(16),
        .ENABLE_SYNC_CHECK(1'b0)
    ) stats (
        .clk(clk),
        .reset(reset),
        .in_valid(cm_valid),
        .in_tile_start(cm_tile_start),
        .in_row(cm_row),
        .in_data(cm_data),
        .stat_valid(stat_valid),
        .stat_mode_map(stat_mode_map),
        .stat_sync_error(stat_sync_error)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            sm_lfsr <= 128'h1357_9bdf_2468_ace0_f00d_cafe_55aa_aa55;
            digest0 <= 32'd0;
            digest1 <= 32'd0;
            stat_count <= 16'd0;
        end else begin
            sm_lfsr <= {sm_lfsr[126:0], lfsr_feedback};
            if (cm_valid) begin
                digest0 <= digest0 ^ cm_data[31:0] ^ cm_data[95:64];
                digest1 <= digest1 ^ cm_data[63:32] ^ cm_data[127:96];
            end
            if (stat_valid) begin
                stat_count <= stat_count + 16'd1;
            end
        end
    end

    assign status[0] = ^digest0;
    assign status[1] = ^digest1;
    assign status[2] = ^stat_mode_map[7:0];
    assign status[3] = ^stat_mode_map[15:8];
    assign status[4] = cm_valid;
    assign status[5] = stat_valid;
    assign status[6] = stat_sync_error;
    assign status[7] = stat_count[4] ^ stat_count[0] ^ cm_row[0];
endmodule

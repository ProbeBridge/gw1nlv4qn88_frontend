`timescale 1ns/1ps

module sm128_to_cm128_tile8_pr_top (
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
    wire tile_start;

    reg [31:0] digest0;
    reg [31:0] digest1;
    reg [31:0] digest2;
    reg [31:0] digest3;
    reg [15:0] valid_count;

    sm128_to_cm128_tile8 dut (
        .clk(clk),
        .reset(reset),
        .ce(1'b1),
        .sm_data(sm_lfsr),
        .cm_valid(cm_valid),
        .cm_row(cm_row),
        .cm_data(cm_data),
        .tile_start(tile_start)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            sm_lfsr <= 128'h1357_9bdf_2468_ace0_f00d_cafe_55aa_aa55;
            digest0 <= 32'd0;
            digest1 <= 32'd0;
            digest2 <= 32'd0;
            digest3 <= 32'd0;
            valid_count <= 16'd0;
        end else begin
            sm_lfsr <= {sm_lfsr[126:0], lfsr_feedback};

            if (cm_valid) begin
                digest0 <= digest0 ^ cm_data[31:0];
                digest1 <= digest1 ^ cm_data[63:32];
                digest2 <= digest2 ^ cm_data[95:64];
                digest3 <= digest3 ^ cm_data[127:96];
                valid_count <= valid_count + 16'd1;
            end
        end
    end

    assign status[0] = ^digest0;
    assign status[1] = ^digest1;
    assign status[2] = ^digest2;
    assign status[3] = ^digest3;
    assign status[4] = cm_valid;
    assign status[5] = tile_start;
    assign status[6] = cm_row[2];
    assign status[7] = valid_count[8] ^ valid_count[4] ^ cm_row[0];
endmodule

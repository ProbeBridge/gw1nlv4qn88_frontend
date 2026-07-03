`timescale 1ns/1ps

module la_codec_candidate_selector #(
    parameter integer CANDIDATES = 4,
    parameter integer COST_WIDTH = 16,
    parameter integer META_WIDTH = 32
) (
    input wire clk,
    input wire reset,

    input wire in_valid,
    input wire [CANDIDATES-1:0] cand_valid,
    input wire [CANDIDATES-1:0] cand_realtime_ok,
    input wire [CANDIDATES*COST_WIDTH-1:0] cand_cost_flat,
    input wire [CANDIDATES*META_WIDTH-1:0] cand_meta_flat,

    output reg decision_valid,
    output reg select_valid,
    output reg [1:0] select_id,
    output reg [CANDIDATES-1:0] select_onehot,
    output reg [COST_WIDTH-1:0] select_cost,
    output reg [META_WIDTH-1:0] select_meta,
    output reg overflow_required
);
    wire cand0_ok_in = in_valid && cand_valid[0] && cand_realtime_ok[0];
    wire cand1_ok_in = in_valid && cand_valid[1] && cand_realtime_ok[1];
    wire cand2_ok_in = in_valid && cand_valid[2] && cand_realtime_ok[2];
    wire cand3_ok_in = in_valid && cand_valid[3] && cand_realtime_ok[3];

    reg pre_valid;
    reg [3:0] pre_ok;
    reg [COST_WIDTH-1:0] pre_cost0;
    reg [COST_WIDTH-1:0] pre_cost1;
    reg [COST_WIDTH-1:0] pre_cost2;
    reg [COST_WIDTH-1:0] pre_cost3;
    reg [META_WIDTH-1:0] pre_meta0;
    reg [META_WIDTH-1:0] pre_meta1;
    reg [META_WIDTH-1:0] pre_meta2;
    reg [META_WIDTH-1:0] pre_meta3;

    wire cand0_ok = pre_valid && pre_ok[0];
    wire cand1_ok = pre_valid && pre_ok[1];
    wire cand2_ok = pre_valid && pre_ok[2];
    wire cand3_ok = pre_valid && pre_ok[3];

    wire [COST_WIDTH-1:0] cand0_cost = pre_cost0;
    wire [COST_WIDTH-1:0] cand1_cost = pre_cost1;
    wire [COST_WIDTH-1:0] cand2_cost = pre_cost2;
    wire [COST_WIDTH-1:0] cand3_cost = pre_cost3;

    wire [META_WIDTH-1:0] cand0_meta = pre_meta0;
    wire [META_WIDTH-1:0] cand1_meta = pre_meta1;
    wire [META_WIDTH-1:0] cand2_meta = pre_meta2;
    wire [META_WIDTH-1:0] cand3_meta = pre_meta3;

    wire pair01_take1 = cand1_ok && (!cand0_ok || (cand1_cost < cand0_cost));
    wire pair23_take3 = cand3_ok && (!cand2_ok || (cand3_cost < cand2_cost));

    wire pair01_valid = cand0_ok || cand1_ok;
    wire pair23_valid = cand2_ok || cand3_ok;
    wire [1:0] pair01_id = pair01_take1 ? 2'd1 : 2'd0;
    wire [1:0] pair23_id = pair23_take3 ? 2'd3 : 2'd2;
    wire [CANDIDATES-1:0] pair01_onehot = pair01_take1 ? 4'b0010 : 4'b0001;
    wire [CANDIDATES-1:0] pair23_onehot = pair23_take3 ? 4'b1000 : 4'b0100;
    wire [COST_WIDTH-1:0] pair01_cost = pair01_take1 ? cand1_cost : cand0_cost;
    wire [COST_WIDTH-1:0] pair23_cost = pair23_take3 ? cand3_cost : cand2_cost;
    wire [META_WIDTH-1:0] pair01_meta = pair01_take1 ? cand1_meta : cand0_meta;
    wire [META_WIDTH-1:0] pair23_meta = pair23_take3 ? cand3_meta : cand2_meta;

    reg stage1_valid;
    reg stage1_pair01_valid;
    reg stage1_pair23_valid;
    reg [1:0] stage1_pair01_id;
    reg [1:0] stage1_pair23_id;
    reg [CANDIDATES-1:0] stage1_pair01_onehot;
    reg [CANDIDATES-1:0] stage1_pair23_onehot;
    reg [COST_WIDTH-1:0] stage1_pair01_cost;
    reg [COST_WIDTH-1:0] stage1_pair23_cost;
    reg [META_WIDTH-1:0] stage1_pair01_meta;
    reg [META_WIDTH-1:0] stage1_pair23_meta;

    wire take_pair23 = stage1_pair23_valid &&
                       (!stage1_pair01_valid ||
                        (stage1_pair23_cost < stage1_pair01_cost));
    wire stage2_select_valid = stage1_pair01_valid || stage1_pair23_valid;

    reg stage2_valid;
    reg stage2_select_valid_r;
    reg stage2_take_pair23;
    reg [1:0] stage2_pair01_id;
    reg [1:0] stage2_pair23_id;
    reg [CANDIDATES-1:0] stage2_pair01_onehot;
    reg [CANDIDATES-1:0] stage2_pair23_onehot;
    reg [COST_WIDTH-1:0] stage2_pair01_cost;
    reg [COST_WIDTH-1:0] stage2_pair23_cost;
    reg [META_WIDTH-1:0] stage2_pair01_meta;
    reg [META_WIDTH-1:0] stage2_pair23_meta;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pre_valid <= 1'b0;
            pre_ok <= 4'd0;
            pre_cost0 <= {COST_WIDTH{1'b0}};
            pre_cost1 <= {COST_WIDTH{1'b0}};
            pre_cost2 <= {COST_WIDTH{1'b0}};
            pre_cost3 <= {COST_WIDTH{1'b0}};
            pre_meta0 <= {META_WIDTH{1'b0}};
            pre_meta1 <= {META_WIDTH{1'b0}};
            pre_meta2 <= {META_WIDTH{1'b0}};
            pre_meta3 <= {META_WIDTH{1'b0}};
            stage1_valid <= 1'b0;
            stage1_pair01_valid <= 1'b0;
            stage1_pair23_valid <= 1'b0;
            stage1_pair01_id <= 2'd0;
            stage1_pair23_id <= 2'd0;
            stage1_pair01_onehot <= {CANDIDATES{1'b0}};
            stage1_pair23_onehot <= {CANDIDATES{1'b0}};
            stage1_pair01_cost <= {COST_WIDTH{1'b0}};
            stage1_pair23_cost <= {COST_WIDTH{1'b0}};
            stage1_pair01_meta <= {META_WIDTH{1'b0}};
            stage1_pair23_meta <= {META_WIDTH{1'b0}};
            stage2_valid <= 1'b0;
            stage2_select_valid_r <= 1'b0;
            stage2_take_pair23 <= 1'b0;
            stage2_pair01_id <= 2'd0;
            stage2_pair23_id <= 2'd0;
            stage2_pair01_onehot <= {CANDIDATES{1'b0}};
            stage2_pair23_onehot <= {CANDIDATES{1'b0}};
            stage2_pair01_cost <= {COST_WIDTH{1'b0}};
            stage2_pair23_cost <= {COST_WIDTH{1'b0}};
            stage2_pair01_meta <= {META_WIDTH{1'b0}};
            stage2_pair23_meta <= {META_WIDTH{1'b0}};
            decision_valid <= 1'b0;
            select_valid <= 1'b0;
            select_id <= 2'd0;
            select_onehot <= {CANDIDATES{1'b0}};
            select_cost <= {COST_WIDTH{1'b0}};
            select_meta <= {META_WIDTH{1'b0}};
            overflow_required <= 1'b0;
        end else begin
            pre_valid <= in_valid;
            pre_ok <= {cand3_ok_in, cand2_ok_in, cand1_ok_in, cand0_ok_in};
            pre_cost0 <= cand_cost_flat[0*COST_WIDTH +: COST_WIDTH];
            pre_cost1 <= cand_cost_flat[1*COST_WIDTH +: COST_WIDTH];
            pre_cost2 <= cand_cost_flat[2*COST_WIDTH +: COST_WIDTH];
            pre_cost3 <= cand_cost_flat[3*COST_WIDTH +: COST_WIDTH];
            pre_meta0 <= cand_meta_flat[0*META_WIDTH +: META_WIDTH];
            pre_meta1 <= cand_meta_flat[1*META_WIDTH +: META_WIDTH];
            pre_meta2 <= cand_meta_flat[2*META_WIDTH +: META_WIDTH];
            pre_meta3 <= cand_meta_flat[3*META_WIDTH +: META_WIDTH];

            stage1_valid <= pre_valid;
            stage1_pair01_valid <= pair01_valid;
            stage1_pair23_valid <= pair23_valid;
            stage1_pair01_id <= pair01_id;
            stage1_pair23_id <= pair23_id;
            stage1_pair01_onehot <= pair01_valid ? pair01_onehot : {CANDIDATES{1'b0}};
            stage1_pair23_onehot <= pair23_valid ? pair23_onehot : {CANDIDATES{1'b0}};
            stage1_pair01_cost <= pair01_valid ? pair01_cost : {COST_WIDTH{1'b0}};
            stage1_pair23_cost <= pair23_valid ? pair23_cost : {COST_WIDTH{1'b0}};
            stage1_pair01_meta <= pair01_valid ? pair01_meta : {META_WIDTH{1'b0}};
            stage1_pair23_meta <= pair23_valid ? pair23_meta : {META_WIDTH{1'b0}};

            stage2_valid <= stage1_valid;
            stage2_select_valid_r <= stage2_select_valid;
            stage2_take_pair23 <= take_pair23;
            stage2_pair01_id <= stage1_pair01_id;
            stage2_pair23_id <= stage1_pair23_id;
            stage2_pair01_onehot <= stage1_pair01_onehot;
            stage2_pair23_onehot <= stage1_pair23_onehot;
            stage2_pair01_cost <= stage1_pair01_cost;
            stage2_pair23_cost <= stage1_pair23_cost;
            stage2_pair01_meta <= stage1_pair01_meta;
            stage2_pair23_meta <= stage1_pair23_meta;

            decision_valid <= stage2_valid;
            select_valid <= stage2_valid && stage2_select_valid_r;
            overflow_required <= stage2_valid && !stage2_select_valid_r;

            if (stage2_valid && stage2_select_valid_r) begin
                select_id <= stage2_take_pair23 ? stage2_pair23_id :
                                                   stage2_pair01_id;
                select_onehot <= stage2_take_pair23 ? stage2_pair23_onehot :
                                                       stage2_pair01_onehot;
                select_cost <= stage2_take_pair23 ? stage2_pair23_cost :
                                                     stage2_pair01_cost;
                select_meta <= stage2_take_pair23 ? stage2_pair23_meta :
                                                     stage2_pair01_meta;
            end else begin
                select_id <= 2'd0;
                select_onehot <= {CANDIDATES{1'b0}};
                select_cost <= {COST_WIDTH{1'b0}};
                select_meta <= {META_WIDTH{1'b0}};
            end
        end
    end
endmodule

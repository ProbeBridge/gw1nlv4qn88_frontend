`timescale 1ns/1ps

module la_codec_candidate_selector8 (
    input  wire         clk,
    input  wire         reset,

    input  wire         in_valid,
    input  wire [7:0]   cand_valid,
    input  wire [7:0]   cand_realtime_ok,
    input  wire [127:0] cand_cost_flat,
    input  wire [127:0] cand_cycles_flat,
    input  wire [255:0] cand_meta_flat,

    output reg          decision_valid,
    output reg          select_valid,
    output reg  [2:0]   select_id,
    output reg  [7:0]   select_onehot,
    output reg  [15:0]  select_cost,
    output reg  [15:0]  select_cycles,
    output reg  [31:0]  select_meta,
    output reg          overflow_required
);
    reg        s0_valid;
    reg [7:0]  s0_ok;
    reg [15:0] s0_cost0;
    reg [15:0] s0_cost1;
    reg [15:0] s0_cost2;
    reg [15:0] s0_cost3;
    reg [15:0] s0_cost4;
    reg [15:0] s0_cost5;
    reg [15:0] s0_cost6;
    reg [15:0] s0_cost7;
    reg [15:0] s0_cycles0;
    reg [15:0] s0_cycles1;
    reg [15:0] s0_cycles2;
    reg [15:0] s0_cycles3;
    reg [15:0] s0_cycles4;
    reg [15:0] s0_cycles5;
    reg [15:0] s0_cycles6;
    reg [15:0] s0_cycles7;
    reg [31:0] s0_meta0;
    reg [31:0] s0_meta1;
    reg [31:0] s0_meta2;
    reg [31:0] s0_meta3;
    reg [31:0] s0_meta4;
    reg [31:0] s0_meta5;
    reg [31:0] s0_meta6;
    reg [31:0] s0_meta7;

    wire take01 = s0_ok[1] && (!s0_ok[0] || (s0_cost1 < s0_cost0));
    wire take23 = s0_ok[3] && (!s0_ok[2] || (s0_cost3 < s0_cost2));
    wire take45 = s0_ok[5] && (!s0_ok[4] || (s0_cost5 < s0_cost4));
    wire take67 = s0_ok[7] && (!s0_ok[6] || (s0_cost7 < s0_cost6));

    reg        s1_valid;
    reg [3:0]  s1_pair_valid;
    reg [3:0]  s1_pair_take_hi;
    reg [15:0] s1_cost0;
    reg [15:0] s1_cost1;
    reg [15:0] s1_cost2;
    reg [15:0] s1_cost3;
    reg [15:0] s1_cost4;
    reg [15:0] s1_cost5;
    reg [15:0] s1_cost6;
    reg [15:0] s1_cost7;
    reg [15:0] s1_cycles0;
    reg [15:0] s1_cycles1;
    reg [15:0] s1_cycles2;
    reg [15:0] s1_cycles3;
    reg [15:0] s1_cycles4;
    reg [15:0] s1_cycles5;
    reg [15:0] s1_cycles6;
    reg [15:0] s1_cycles7;
    reg [31:0] s1_meta0;
    reg [31:0] s1_meta1;
    reg [31:0] s1_meta2;
    reg [31:0] s1_meta3;
    reg [31:0] s1_meta4;
    reg [31:0] s1_meta5;
    reg [31:0] s1_meta6;
    reg [31:0] s1_meta7;

    reg        s2_valid;
    reg [3:0]  s2_pair_valid;
    reg [2:0]  s2_id0;
    reg [2:0]  s2_id1;
    reg [2:0]  s2_id2;
    reg [2:0]  s2_id3;
    reg [15:0] s2_cost0;
    reg [15:0] s2_cost1;
    reg [15:0] s2_cost2;
    reg [15:0] s2_cost3;
    reg [15:0] s2_cycles0;
    reg [15:0] s2_cycles1;
    reg [15:0] s2_cycles2;
    reg [15:0] s2_cycles3;
    reg [31:0] s2_meta0;
    reg [31:0] s2_meta1;
    reg [31:0] s2_meta2;
    reg [31:0] s2_meta3;

    wire take0123 = s2_pair_valid[1] &&
                    (!s2_pair_valid[0] || (s2_cost1 < s2_cost0));
    wire take4567 = s2_pair_valid[3] &&
                    (!s2_pair_valid[2] || (s2_cost3 < s2_cost2));

    reg        s3_valid;
    reg [1:0]  s3_quad_valid;
    reg [1:0]  s3_quad_take_hi;
    reg [2:0]  s3_id0;
    reg [2:0]  s3_id1;
    reg [2:0]  s3_id2;
    reg [2:0]  s3_id3;
    reg [15:0] s3_cost0;
    reg [15:0] s3_cost1;
    reg [15:0] s3_cost2;
    reg [15:0] s3_cost3;
    reg [15:0] s3_cycles0;
    reg [15:0] s3_cycles1;
    reg [15:0] s3_cycles2;
    reg [15:0] s3_cycles3;
    reg [31:0] s3_meta0;
    reg [31:0] s3_meta1;
    reg [31:0] s3_meta2;
    reg [31:0] s3_meta3;

    reg        s4_valid;
    reg [1:0]  s4_quad_valid;
    reg [2:0]  s4_id0;
    reg [2:0]  s4_id1;
    reg [15:0] s4_cost0;
    reg [15:0] s4_cost1;
    reg [15:0] s4_cycles0;
    reg [15:0] s4_cycles1;
    reg [31:0] s4_meta0;
    reg [31:0] s4_meta1;

    wire take_final = s4_quad_valid[1] &&
                      (!s4_quad_valid[0] || (s4_cost1 < s4_cost0));

    reg        s5_valid;
    reg        s5_select_valid;
    reg        s5_take_hi;
    reg [2:0]  s5_id0;
    reg [2:0]  s5_id1;
    reg [15:0] s5_cost0;
    reg [15:0] s5_cost1;
    reg [15:0] s5_cycles0;
    reg [15:0] s5_cycles1;
    reg [31:0] s5_meta0;
    reg [31:0] s5_meta1;

    reg        s6_valid;
    reg        s6_select_valid;
    reg [2:0]  s6_select_id;
    reg [7:0]  s6_select_onehot;
    reg [15:0] s6_select_cost;
    reg [15:0] s6_select_cycles;
    reg [31:0] s6_select_meta;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            s0_valid <= 1'b0;
            s0_ok <= 8'd0;
            s0_cost0 <= 16'd0; s0_cost1 <= 16'd0; s0_cost2 <= 16'd0; s0_cost3 <= 16'd0;
            s0_cost4 <= 16'd0; s0_cost5 <= 16'd0; s0_cost6 <= 16'd0; s0_cost7 <= 16'd0;
            s0_cycles0 <= 16'd0; s0_cycles1 <= 16'd0; s0_cycles2 <= 16'd0; s0_cycles3 <= 16'd0;
            s0_cycles4 <= 16'd0; s0_cycles5 <= 16'd0; s0_cycles6 <= 16'd0; s0_cycles7 <= 16'd0;
            s0_meta0 <= 32'd0; s0_meta1 <= 32'd0; s0_meta2 <= 32'd0; s0_meta3 <= 32'd0;
            s0_meta4 <= 32'd0; s0_meta5 <= 32'd0; s0_meta6 <= 32'd0; s0_meta7 <= 32'd0;
            s1_valid <= 1'b0;
            s1_pair_valid <= 4'd0;
            s1_pair_take_hi <= 4'd0;
            s1_cost0 <= 16'd0; s1_cost1 <= 16'd0; s1_cost2 <= 16'd0; s1_cost3 <= 16'd0;
            s1_cost4 <= 16'd0; s1_cost5 <= 16'd0; s1_cost6 <= 16'd0; s1_cost7 <= 16'd0;
            s1_cycles0 <= 16'd0; s1_cycles1 <= 16'd0; s1_cycles2 <= 16'd0; s1_cycles3 <= 16'd0;
            s1_cycles4 <= 16'd0; s1_cycles5 <= 16'd0; s1_cycles6 <= 16'd0; s1_cycles7 <= 16'd0;
            s1_meta0 <= 32'd0; s1_meta1 <= 32'd0; s1_meta2 <= 32'd0; s1_meta3 <= 32'd0;
            s1_meta4 <= 32'd0; s1_meta5 <= 32'd0; s1_meta6 <= 32'd0; s1_meta7 <= 32'd0;
            s2_valid <= 1'b0;
            s2_pair_valid <= 4'd0;
            s2_id0 <= 3'd0; s2_id1 <= 3'd0; s2_id2 <= 3'd0; s2_id3 <= 3'd0;
            s2_cost0 <= 16'd0; s2_cost1 <= 16'd0; s2_cost2 <= 16'd0; s2_cost3 <= 16'd0;
            s2_cycles0 <= 16'd0; s2_cycles1 <= 16'd0; s2_cycles2 <= 16'd0; s2_cycles3 <= 16'd0;
            s2_meta0 <= 32'd0; s2_meta1 <= 32'd0; s2_meta2 <= 32'd0; s2_meta3 <= 32'd0;
            s3_valid <= 1'b0;
            s3_quad_valid <= 2'd0;
            s3_quad_take_hi <= 2'd0;
            s3_id0 <= 3'd0; s3_id1 <= 3'd0; s3_id2 <= 3'd0; s3_id3 <= 3'd0;
            s3_cost0 <= 16'd0; s3_cost1 <= 16'd0; s3_cost2 <= 16'd0; s3_cost3 <= 16'd0;
            s3_cycles0 <= 16'd0; s3_cycles1 <= 16'd0; s3_cycles2 <= 16'd0; s3_cycles3 <= 16'd0;
            s3_meta0 <= 32'd0; s3_meta1 <= 32'd0; s3_meta2 <= 32'd0; s3_meta3 <= 32'd0;
            s4_valid <= 1'b0;
            s4_quad_valid <= 2'd0;
            s4_id0 <= 3'd0; s4_id1 <= 3'd0;
            s4_cost0 <= 16'd0; s4_cost1 <= 16'd0;
            s4_cycles0 <= 16'd0; s4_cycles1 <= 16'd0;
            s4_meta0 <= 32'd0; s4_meta1 <= 32'd0;
            s5_valid <= 1'b0;
            s5_select_valid <= 1'b0;
            s5_take_hi <= 1'b0;
            s5_id0 <= 3'd0; s5_id1 <= 3'd0;
            s5_cost0 <= 16'd0; s5_cost1 <= 16'd0;
            s5_cycles0 <= 16'd0; s5_cycles1 <= 16'd0;
            s5_meta0 <= 32'd0; s5_meta1 <= 32'd0;
            s6_valid <= 1'b0;
            s6_select_valid <= 1'b0;
            s6_select_id <= 3'd0;
            s6_select_onehot <= 8'd0;
            s6_select_cost <= 16'd0;
            s6_select_cycles <= 16'd0;
            s6_select_meta <= 32'd0;
            decision_valid <= 1'b0;
            select_valid <= 1'b0;
            select_id <= 3'd0;
            select_onehot <= 8'd0;
            select_cost <= 16'd0;
            select_cycles <= 16'd0;
            select_meta <= 32'd0;
            overflow_required <= 1'b0;
        end else begin
            s0_valid <= in_valid;
            s0_ok <= cand_valid & cand_realtime_ok;
            s0_cost0 <= cand_cost_flat[0*16 +: 16];
            s0_cost1 <= cand_cost_flat[1*16 +: 16];
            s0_cost2 <= cand_cost_flat[2*16 +: 16];
            s0_cost3 <= cand_cost_flat[3*16 +: 16];
            s0_cost4 <= cand_cost_flat[4*16 +: 16];
            s0_cost5 <= cand_cost_flat[5*16 +: 16];
            s0_cost6 <= cand_cost_flat[6*16 +: 16];
            s0_cost7 <= cand_cost_flat[7*16 +: 16];
            s0_cycles0 <= cand_cycles_flat[0*16 +: 16];
            s0_cycles1 <= cand_cycles_flat[1*16 +: 16];
            s0_cycles2 <= cand_cycles_flat[2*16 +: 16];
            s0_cycles3 <= cand_cycles_flat[3*16 +: 16];
            s0_cycles4 <= cand_cycles_flat[4*16 +: 16];
            s0_cycles5 <= cand_cycles_flat[5*16 +: 16];
            s0_cycles6 <= cand_cycles_flat[6*16 +: 16];
            s0_cycles7 <= cand_cycles_flat[7*16 +: 16];
            s0_meta0 <= cand_meta_flat[0*32 +: 32];
            s0_meta1 <= cand_meta_flat[1*32 +: 32];
            s0_meta2 <= cand_meta_flat[2*32 +: 32];
            s0_meta3 <= cand_meta_flat[3*32 +: 32];
            s0_meta4 <= cand_meta_flat[4*32 +: 32];
            s0_meta5 <= cand_meta_flat[5*32 +: 32];
            s0_meta6 <= cand_meta_flat[6*32 +: 32];
            s0_meta7 <= cand_meta_flat[7*32 +: 32];

            s1_valid <= s0_valid;
            s1_pair_valid <= {
                s0_ok[6] || s0_ok[7],
                s0_ok[4] || s0_ok[5],
                s0_ok[2] || s0_ok[3],
                s0_ok[0] || s0_ok[1]
            };
            s1_pair_take_hi <= {take67, take45, take23, take01};
            s1_cost0 <= s0_cost0; s1_cost1 <= s0_cost1; s1_cost2 <= s0_cost2; s1_cost3 <= s0_cost3;
            s1_cost4 <= s0_cost4; s1_cost5 <= s0_cost5; s1_cost6 <= s0_cost6; s1_cost7 <= s0_cost7;
            s1_cycles0 <= s0_cycles0; s1_cycles1 <= s0_cycles1; s1_cycles2 <= s0_cycles2; s1_cycles3 <= s0_cycles3;
            s1_cycles4 <= s0_cycles4; s1_cycles5 <= s0_cycles5; s1_cycles6 <= s0_cycles6; s1_cycles7 <= s0_cycles7;
            s1_meta0 <= s0_meta0; s1_meta1 <= s0_meta1; s1_meta2 <= s0_meta2; s1_meta3 <= s0_meta3;
            s1_meta4 <= s0_meta4; s1_meta5 <= s0_meta5; s1_meta6 <= s0_meta6; s1_meta7 <= s0_meta7;

            s2_valid <= s1_valid;
            s2_pair_valid <= s1_pair_valid;
            s2_id0 <= s1_pair_take_hi[0] ? 3'd1 : 3'd0;
            s2_id1 <= s1_pair_take_hi[1] ? 3'd3 : 3'd2;
            s2_id2 <= s1_pair_take_hi[2] ? 3'd5 : 3'd4;
            s2_id3 <= s1_pair_take_hi[3] ? 3'd7 : 3'd6;
            s2_cost0 <= s1_pair_take_hi[0] ? s1_cost1 : s1_cost0;
            s2_cost1 <= s1_pair_take_hi[1] ? s1_cost3 : s1_cost2;
            s2_cost2 <= s1_pair_take_hi[2] ? s1_cost5 : s1_cost4;
            s2_cost3 <= s1_pair_take_hi[3] ? s1_cost7 : s1_cost6;
            s2_cycles0 <= s1_pair_take_hi[0] ? s1_cycles1 : s1_cycles0;
            s2_cycles1 <= s1_pair_take_hi[1] ? s1_cycles3 : s1_cycles2;
            s2_cycles2 <= s1_pair_take_hi[2] ? s1_cycles5 : s1_cycles4;
            s2_cycles3 <= s1_pair_take_hi[3] ? s1_cycles7 : s1_cycles6;
            s2_meta0 <= s1_pair_take_hi[0] ? s1_meta1 : s1_meta0;
            s2_meta1 <= s1_pair_take_hi[1] ? s1_meta3 : s1_meta2;
            s2_meta2 <= s1_pair_take_hi[2] ? s1_meta5 : s1_meta4;
            s2_meta3 <= s1_pair_take_hi[3] ? s1_meta7 : s1_meta6;

            s3_valid <= s2_valid;
            s3_quad_valid <= {
                s2_pair_valid[2] || s2_pair_valid[3],
                s2_pair_valid[0] || s2_pair_valid[1]
            };
            s3_quad_take_hi <= {take4567, take0123};
            s3_id0 <= s2_id0; s3_id1 <= s2_id1; s3_id2 <= s2_id2; s3_id3 <= s2_id3;
            s3_cost0 <= s2_cost0; s3_cost1 <= s2_cost1; s3_cost2 <= s2_cost2; s3_cost3 <= s2_cost3;
            s3_cycles0 <= s2_cycles0; s3_cycles1 <= s2_cycles1; s3_cycles2 <= s2_cycles2; s3_cycles3 <= s2_cycles3;
            s3_meta0 <= s2_meta0; s3_meta1 <= s2_meta1; s3_meta2 <= s2_meta2; s3_meta3 <= s2_meta3;

            s4_valid <= s3_valid;
            s4_quad_valid <= s3_quad_valid;
            s4_id0 <= s3_quad_take_hi[0] ? s3_id1 : s3_id0;
            s4_id1 <= s3_quad_take_hi[1] ? s3_id3 : s3_id2;
            s4_cost0 <= s3_quad_take_hi[0] ? s3_cost1 : s3_cost0;
            s4_cost1 <= s3_quad_take_hi[1] ? s3_cost3 : s3_cost2;
            s4_cycles0 <= s3_quad_take_hi[0] ? s3_cycles1 : s3_cycles0;
            s4_cycles1 <= s3_quad_take_hi[1] ? s3_cycles3 : s3_cycles2;
            s4_meta0 <= s3_quad_take_hi[0] ? s3_meta1 : s3_meta0;
            s4_meta1 <= s3_quad_take_hi[1] ? s3_meta3 : s3_meta2;

            s5_valid <= s4_valid;
            s5_select_valid <= s4_quad_valid[0] || s4_quad_valid[1];
            s5_take_hi <= take_final;
            s5_id0 <= s4_id0;
            s5_id1 <= s4_id1;
            s5_cost0 <= s4_cost0;
            s5_cost1 <= s4_cost1;
            s5_cycles0 <= s4_cycles0;
            s5_cycles1 <= s4_cycles1;
            s5_meta0 <= s4_meta0;
            s5_meta1 <= s4_meta1;

            s6_valid <= s5_valid;
            s6_select_valid <= s5_select_valid;
            s6_select_id <= s5_take_hi ? s5_id1 : s5_id0;
            s6_select_onehot <= 8'b0000_0001 << (s5_take_hi ? s5_id1 : s5_id0);
            s6_select_cost <= s5_take_hi ? s5_cost1 : s5_cost0;
            s6_select_cycles <= s5_take_hi ? s5_cycles1 : s5_cycles0;
            s6_select_meta <= s5_take_hi ? s5_meta1 : s5_meta0;

            decision_valid <= s6_valid;
            select_valid <= s6_valid && s6_select_valid;
            overflow_required <= s6_valid && !s6_select_valid;
            if (s6_valid && s6_select_valid) begin
                select_id <= s6_select_id;
                select_onehot <= s6_select_onehot;
                select_cost <= s6_select_cost;
                select_cycles <= s6_select_cycles;
                select_meta <= s6_select_meta;
            end else begin
                select_id <= 3'd0;
                select_onehot <= 8'd0;
                select_cost <= 16'd0;
                select_cycles <= 16'd0;
                select_meta <= 32'd0;
            end
        end
    end
endmodule

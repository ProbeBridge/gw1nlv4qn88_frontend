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
    integer i;

    reg best_valid_comb;
    reg [1:0] best_id_comb;
    reg [CANDIDATES-1:0] best_onehot_comb;
    reg [COST_WIDTH-1:0] best_cost_comb;
    reg [META_WIDTH-1:0] best_meta_comb;
    reg [COST_WIDTH-1:0] cand_cost;
    reg [META_WIDTH-1:0] cand_meta;

`ifdef SIM
    initial begin
        best_valid_comb = 1'b0;
        best_id_comb = 2'd0;
        best_onehot_comb = {CANDIDATES{1'b0}};
        best_cost_comb = {COST_WIDTH{1'b0}};
        best_meta_comb = {META_WIDTH{1'b0}};
        cand_cost = {COST_WIDTH{1'b0}};
        cand_meta = {META_WIDTH{1'b0}};
    end
`endif

    always @(in_valid or cand_valid or cand_realtime_ok or cand_cost_flat or cand_meta_flat) begin
        best_valid_comb = 1'b0;
        best_id_comb = 2'd0;
        best_onehot_comb = {CANDIDATES{1'b0}};
        best_cost_comb = {COST_WIDTH{1'b1}};
        best_meta_comb = {META_WIDTH{1'b0}};

        for (i = 0; i < CANDIDATES; i = i + 1) begin
            cand_cost = cand_cost_flat[i*COST_WIDTH +: COST_WIDTH];
            cand_meta = cand_meta_flat[i*META_WIDTH +: META_WIDTH];

            if (cand_valid[i] && cand_realtime_ok[i] &&
                (!best_valid_comb || (cand_cost < best_cost_comb))) begin
                best_valid_comb = 1'b1;
                best_id_comb = i[1:0];
                best_onehot_comb = {CANDIDATES{1'b0}};
                best_onehot_comb[i] = 1'b1;
                best_cost_comb = cand_cost;
                best_meta_comb = cand_meta;
            end
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            decision_valid <= 1'b0;
            select_valid <= 1'b0;
            select_id <= 2'd0;
            select_onehot <= {CANDIDATES{1'b0}};
            select_cost <= {COST_WIDTH{1'b0}};
            select_meta <= {META_WIDTH{1'b0}};
            overflow_required <= 1'b0;
        end else begin
            decision_valid <= in_valid;
            select_valid <= in_valid && best_valid_comb;
            overflow_required <= in_valid && !best_valid_comb;

            if (in_valid && best_valid_comb) begin
                select_id <= best_id_comb;
                select_onehot <= best_onehot_comb;
                select_cost <= best_cost_comb;
                select_meta <= best_meta_comb;
            end else if (in_valid) begin
                select_id <= 2'd0;
                select_onehot <= {CANDIDATES{1'b0}};
                select_cost <= {COST_WIDTH{1'b0}};
                select_meta <= {META_WIDTH{1'b0}};
            end else begin
                select_id <= 2'd0;
                select_onehot <= {CANDIDATES{1'b0}};
                select_cost <= {COST_WIDTH{1'b0}};
                select_meta <= {META_WIDTH{1'b0}};
            end
        end
    end
endmodule

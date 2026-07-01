`timescale 1ns/1ps

module la_bpd2_candidate_estimator16 #(
    parameter integer REALTIME_WORD_BUDGET = 1,
    parameter integer RAW_ESCAPE_WORDS = 8
) (
    input wire clk,
    input wire reset,

    input wire in_valid,
    input wire fixed2_enable,
    input wire event_enable,
    input wire event_vcd_enable,
    input wire bus_counter16_enable,
    input wire raw_escape_enable,
    input wire event_run_pending,
    input wire [7:0] realtime_credit_words,
    input wire [127:0] prev_channel_major,
    input wire [127:0] channel_major,
    input wire [15:0] fixed_mask,
    input wire [15:0] bus_prev_sample,
    input wire [15:0] bus_curr_sample,
    input wire [15:0] bus_expected_sample,

    input wire external_valid,
    input wire external_realtime_ok,
    input wire [15:0] external_cost,
    input wire [31:0] external_meta,

    output wire decision_valid,
    output wire selected_valid,
    output wire [1:0] selected_id,
    output wire [3:0] selected_mode,
    output wire [3:0] selected_count,
    output wire [15:0] selected_cost,
    output wire [31:0] selected_meta,
    output wire overflow_required,

    output wire [3:0] candidate_valid,
    output wire [3:0] candidate_realtime_ok,
    output wire [63:0] candidate_cost_flat,
    output wire [127:0] candidate_meta_flat,
    output wire [15:0] event_mask
);
    localparam [3:0] MODE_FIXED2     = 4'h1;
    localparam [3:0] MODE_EVENT      = 4'h2;
    localparam [3:0] MODE_RAW_ESCAPE = 4'h3;
    localparam [3:0] MODE_EVENT_VCD  = 4'h4;
    localparam [3:0] MODE_COUNTER16  = 4'h5;

    reg [15:0] event_mask_r;
    assign event_mask = event_mask_r;

    wire [15:0] event_mask_comb;
    genvar event_i;
    generate
        for (event_i = 0; event_i < 16; event_i = event_i + 1) begin : gen_event_mask
            assign event_mask_comb[event_i] =
                channel_major[event_i*8 +: 8] != prev_channel_major[event_i*8 +: 8];
        end
    endgenerate

    wire [1:0] fixed_pair0 = {1'b0, fixed_mask[0]} + {1'b0, fixed_mask[1]};
    wire [1:0] fixed_pair1 = {1'b0, fixed_mask[2]} + {1'b0, fixed_mask[3]};
    wire [1:0] fixed_pair2 = {1'b0, fixed_mask[4]} + {1'b0, fixed_mask[5]};
    wire [1:0] fixed_pair3 = {1'b0, fixed_mask[6]} + {1'b0, fixed_mask[7]};
    wire [1:0] fixed_pair4 = {1'b0, fixed_mask[8]} + {1'b0, fixed_mask[9]};
    wire [1:0] fixed_pair5 = {1'b0, fixed_mask[10]} + {1'b0, fixed_mask[11]};
    wire [1:0] fixed_pair6 = {1'b0, fixed_mask[12]} + {1'b0, fixed_mask[13]};
    wire [1:0] fixed_pair7 = {1'b0, fixed_mask[14]} + {1'b0, fixed_mask[15]};
    wire [2:0] fixed_quad0 = {1'b0, fixed_pair0} + {1'b0, fixed_pair1};
    wire [2:0] fixed_quad1 = {1'b0, fixed_pair2} + {1'b0, fixed_pair3};
    wire [2:0] fixed_quad2 = {1'b0, fixed_pair4} + {1'b0, fixed_pair5};
    wire [2:0] fixed_quad3 = {1'b0, fixed_pair6} + {1'b0, fixed_pair7};
    wire [3:0] fixed_oct0 = {1'b0, fixed_quad0} + {1'b0, fixed_quad1};
    wire [3:0] fixed_oct1 = {1'b0, fixed_quad2} + {1'b0, fixed_quad3};
    wire [4:0] fixed_count = {1'b0, fixed_oct0} + {1'b0, fixed_oct1};

    wire [1:0] event_pair0 = {1'b0, event_mask_comb[0]} + {1'b0, event_mask_comb[1]};
    wire [1:0] event_pair1 = {1'b0, event_mask_comb[2]} + {1'b0, event_mask_comb[3]};
    wire [1:0] event_pair2 = {1'b0, event_mask_comb[4]} + {1'b0, event_mask_comb[5]};
    wire [1:0] event_pair3 = {1'b0, event_mask_comb[6]} + {1'b0, event_mask_comb[7]};
    wire [1:0] event_pair4 = {1'b0, event_mask_comb[8]} + {1'b0, event_mask_comb[9]};
    wire [1:0] event_pair5 = {1'b0, event_mask_comb[10]} + {1'b0, event_mask_comb[11]};
    wire [1:0] event_pair6 = {1'b0, event_mask_comb[12]} + {1'b0, event_mask_comb[13]};
    wire [1:0] event_pair7 = {1'b0, event_mask_comb[14]} + {1'b0, event_mask_comb[15]};
    wire [2:0] event_quad0 = {1'b0, event_pair0} + {1'b0, event_pair1};
    wire [2:0] event_quad1 = {1'b0, event_pair2} + {1'b0, event_pair3};
    wire [2:0] event_quad2 = {1'b0, event_pair4} + {1'b0, event_pair5};
    wire [2:0] event_quad3 = {1'b0, event_pair6} + {1'b0, event_pair7};
    wire [3:0] event_oct0 = {1'b0, event_quad0} + {1'b0, event_quad1};
    wire [3:0] event_oct1 = {1'b0, event_quad2} + {1'b0, event_quad3};
    wire [4:0] event_count = {1'b0, event_oct0} + {1'b0, event_oct1};
    wire [15:0] realtime_capacity = {8'd0, realtime_credit_words} + REALTIME_WORD_BUDGET;
    wire [15:0] bus_step = bus_curr_sample - bus_prev_sample;

    wire fixed2_valid = fixed2_enable && (fixed_count == 5'd2);
    wire [15:0] fixed2_cost = 16'd1;
    wire fixed2_realtime_ok = fixed2_valid && (fixed2_cost <= REALTIME_WORD_BUDGET);
    wire [31:0] fixed2_meta = {MODE_FIXED2, 4'd2, 8'd0, fixed_mask};

    reg event_valid;
    reg [15:0] event_cost;

    always @(in_valid or event_enable or event_count or event_run_pending) begin
        event_valid = event_enable;
        event_cost = 16'hffff;

        if (event_count == 5'd0) begin
            event_cost = 16'd0;
        end else if (event_count == 5'd1) begin
            event_cost = event_run_pending ? 16'd2 : 16'd1;
        end else if (event_count == 5'd2) begin
            event_cost = event_run_pending ? 16'd3 : 16'd2;
        end else begin
            event_valid = 1'b0;
        end
    end

    wire event_realtime_ok = event_valid && (event_cost <= realtime_capacity);
    wire [31:0] event_meta = {
        MODE_EVENT,
        event_count[3:0],
        7'd0,
        event_run_pending,
        event_mask_r
    };

    wire [15:0] event_vcd_cost_base = 16'd1 + {11'd0, ((event_count + 5'd1) >> 1)};
    wire [15:0] event_vcd_cost = event_run_pending ? (event_vcd_cost_base + 16'd1) : event_vcd_cost_base;
    wire event_vcd_valid = event_vcd_enable && (event_count != 5'd0);
    wire event_vcd_realtime_ok = event_vcd_valid && (event_vcd_cost <= realtime_capacity);
    wire [31:0] event_vcd_meta = {
        MODE_EVENT_VCD,
        event_count[3:0],
        7'd0,
        event_run_pending,
        event_mask_r
    };

    wire counter16_valid = bus_counter16_enable && (bus_curr_sample == bus_expected_sample);
    wire [15:0] counter16_cost = 16'd0;
    wire counter16_realtime_ok = counter16_valid;
    wire [31:0] counter16_meta = {
        MODE_COUNTER16,
        4'd0,
        8'd0,
        bus_step
    };

    wire raw_escape_valid = raw_escape_enable;
    wire [15:0] raw_escape_cost = RAW_ESCAPE_WORDS;
    wire raw_escape_realtime_ok = raw_escape_valid && (raw_escape_cost <= realtime_capacity);
    wire [31:0] raw_escape_meta = {
        MODE_RAW_ESCAPE,
        event_count[3:0],
        8'd0,
        event_mask_r
    };

    wire aux_counter_wins = counter16_valid;
    wire aux_vcd_wins = !aux_counter_wins &&
                        event_vcd_valid &&
                        (!raw_escape_valid || (event_vcd_cost <= raw_escape_cost));
    wire aux_valid = counter16_valid || event_vcd_valid || raw_escape_valid;
    wire aux_realtime_ok = aux_counter_wins ? counter16_realtime_ok :
                            (aux_vcd_wins ? event_vcd_realtime_ok : raw_escape_realtime_ok);
    wire [15:0] aux_cost = aux_counter_wins ? counter16_cost :
                           (aux_vcd_wins ? event_vcd_cost : raw_escape_cost);
    wire [31:0] aux_meta = aux_counter_wins ? counter16_meta :
                           (aux_vcd_wins ? event_vcd_meta : raw_escape_meta);

    reg        candidate_stage_valid;
    reg [3:0]  candidate_valid_r;
    reg [3:0]  candidate_realtime_ok_r;
    reg [63:0] candidate_cost_flat_r;
    reg [127:0] candidate_meta_flat_r;

    wire [3:0] candidate_valid_comb = {
        external_valid,
        aux_valid,
        event_valid,
        fixed2_valid
    };
    wire [3:0] candidate_realtime_ok_comb = {
        external_valid && external_realtime_ok,
        aux_realtime_ok,
        event_realtime_ok,
        fixed2_realtime_ok
    };
    wire [63:0] candidate_cost_flat_comb = {
        external_cost,
        aux_cost,
        event_cost,
        fixed2_cost
    };
    wire [127:0] candidate_meta_flat_comb = {
        external_meta,
        aux_meta,
        event_meta,
        fixed2_meta
    };

    assign candidate_valid = candidate_valid_r;
    assign candidate_realtime_ok = candidate_realtime_ok_r;
    assign candidate_cost_flat = candidate_cost_flat_r;
    assign candidate_meta_flat = candidate_meta_flat_r;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            candidate_stage_valid <= 1'b0;
            candidate_valid_r <= 4'd0;
            candidate_realtime_ok_r <= 4'd0;
            candidate_cost_flat_r <= 64'd0;
            candidate_meta_flat_r <= 128'd0;
            event_mask_r <= 16'd0;
        end else begin
            candidate_stage_valid <= in_valid;

            if (in_valid) begin
                candidate_valid_r <= candidate_valid_comb;
                candidate_realtime_ok_r <= candidate_realtime_ok_comb;
                candidate_cost_flat_r <= candidate_cost_flat_comb;
                candidate_meta_flat_r <= candidate_meta_flat_comb;
                event_mask_r <= event_mask_comb;
            end else if (!candidate_stage_valid) begin
                candidate_valid_r <= 4'd0;
                candidate_realtime_ok_r <= 4'd0;
                candidate_cost_flat_r <= 64'd0;
                candidate_meta_flat_r <= 128'd0;
                event_mask_r <= 16'd0;
            end
        end
    end

    la_codec_candidate_selector #(
        .CANDIDATES(4),
        .COST_WIDTH(16),
        .META_WIDTH(32)
    ) selector (
        .clk(clk),
        .reset(reset),
        .in_valid(candidate_stage_valid),
        .cand_valid(candidate_valid_r),
        .cand_realtime_ok(candidate_realtime_ok_r),
        .cand_cost_flat(candidate_cost_flat_r),
        .cand_meta_flat(candidate_meta_flat_r),
        .decision_valid(decision_valid),
        .select_valid(selected_valid),
        .select_id(selected_id),
        .select_onehot(),
        .select_cost(selected_cost),
        .select_meta(selected_meta),
        .overflow_required(overflow_required)
    );

    assign selected_mode = selected_meta[31:28];
    assign selected_count = selected_meta[27:24];
endmodule

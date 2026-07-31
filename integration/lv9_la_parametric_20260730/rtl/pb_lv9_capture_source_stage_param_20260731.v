`timescale 1ns / 1ps

// Registered source selector at the sample/capture boundary. Source select is
// replicated per physical four-channel group so a single configuration bit
// does not drive a NUM_CHANNELS*8-wide data mux. A selection change inserts
// one invalid beat while the local leaves catch up; data, valid, and source
// metadata therefore remain aligned.
module pb_lv9_capture_source_stage_param_20260731 #(
    parameter integer NUM_CHANNELS = 8
) (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         clear,
    input  wire                         source_select,
    input  wire                         synthetic_valid,
    input  wire [NUM_CHANNELS*8-1:0]    synthetic_channel_major,
    input  wire                         external_valid,
    input  wire [NUM_CHANNELS*8-1:0]    external_channel_major,
    output reg                          output_valid,
    output reg                          output_source,
    output reg  [NUM_CHANNELS*8-1:0]    output_channel_major
);
    localparam integer GROUPS = NUM_CHANNELS / 4;

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display(
                "ERROR capture source stage: NUM_CHANNELS must be 8, 12, or 16"
            );
            $finish;
        end
    end
`endif

    (* syn_preserve = 1 *) reg [GROUPS-1:0] source_select_leaf_q;
    wire selection_stable =
        source_select_leaf_q[0] == source_select;
    wire selected_valid =
        source_select_leaf_q[0] ? synthetic_valid : external_valid;

    always @(posedge clk or posedge reset) begin
        if (reset)
            source_select_leaf_q <= {GROUPS{1'b1}};
        else
            source_select_leaf_q <= {GROUPS{source_select}};
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            output_valid <= 1'b0;
            output_source <= 1'b1;
        end else begin
            output_valid <= !clear && selection_stable && selected_valid;
            output_source <= source_select_leaf_q[0];
        end
    end

    genvar group_index;
    generate
        for (group_index = 0; group_index < GROUPS;
             group_index = group_index + 1) begin : gen_source_group
            always @(posedge clk) begin
                if (source_select_leaf_q[group_index])
                    output_channel_major[group_index*32 +: 32] <=
                        synthetic_channel_major[group_index*32 +: 32];
                else
                    output_channel_major[group_index*32 +: 32] <=
                        external_channel_major[group_index*32 +: 32];
            end
        end
    endgenerate
endmodule

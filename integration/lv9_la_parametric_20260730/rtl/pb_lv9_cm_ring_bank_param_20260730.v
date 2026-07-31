`timescale 1ns / 1ps

// Parameterized bank of independent four-channel, eight-slot raw rings.
// Each group owns two 512x36 memories. The packed read buses expose every
// group's physical read port; fast_rd_group_sel is only a combinational view.
module pb_lv9_cm_ring_bank_param_20260730 #(
    parameter integer NUM_CHANNELS = 8,
    parameter integer PREQUALIFIED_SOURCE = 0,
    parameter integer KEEP_SCHEDULER_CHECKS = 1,
    parameter integer REGISTER_SOURCE = 0
) (
    input  wire                         cap_clk,
    input  wire                         fast_clk,
    input  wire                         cap_reset,
    input  wire                         fast_reset,
    input  wire                         cap_clear,
    input  wire                         fast_clear,

    input  wire                         capture_enable,
    input  wire [(NUM_CHANNELS/4)-1:0]  slot_available,
    input  wire [(NUM_CHANNELS/4)-1:0]  next_block_permit,
    input  wire [NUM_CHANNELS-1:0]       channel_enable,
    input  wire                         source_valid,
    input  wire [NUM_CHANNELS*8-1:0]    channel_major,
    input  wire [NUM_CHANNELS-1:0]       byte_changed,

    output wire [(NUM_CHANNELS/4)-1:0]  input_block_done,
    output wire [(NUM_CHANNELS/4)-1:0]  block_commit,
    output wire [(NUM_CHANNELS/4)*3-1:0] capture_slot,
    output wire [(NUM_CHANNELS/4)-1:0]  sample_accept,
    output wire [(NUM_CHANNELS/4)-1:0]  capacity_stop,
    output wire [(NUM_CHANNELS/4)-1:0]  error,

    input  wire [(NUM_CHANNELS/4)-1:0]  fast_rd_en,
    input  wire [(NUM_CHANNELS/4)*10-1:0] fast_rd_addr,
    output wire [(NUM_CHANNELS/4)*36-1:0] fast_rd_data,
    output wire [(NUM_CHANNELS/4)-1:0]  fast_rd_valid,

    input  wire [1:0]                   fast_rd_group_sel,
    output reg  [35:0]                  fast_rd_selected_data,
    output reg                          fast_rd_selected_valid
);
    localparam integer GROUPS = NUM_CHANNELS / 4;

`ifndef SYNTHESIS
    initial begin
        if (NUM_CHANNELS != 8 && NUM_CHANNELS != 12 &&
            NUM_CHANNELS != 16) begin
            $display("ERROR pb_lv9_cm_ring_bank_param_20260730: NUM_CHANNELS must be 8, 12, or 16");
            $finish;
        end
    end
`endif

    genvar group_index;
    generate
        for (group_index = 0; group_index < GROUPS;
             group_index = group_index + 1) begin : gen_ring_group
            wire [3:0] group_channel_enable =
                channel_enable[group_index*4 +: 4];
            // Keep the session clear local to each physical 4-channel ring.
            // The upstream clear is held for many cycles, so this extra
            // synchronous leaf does not change session semantics.
            (* syn_preserve = 1 *) reg group_cap_clear_q;
            always @(posedge cap_clk or posedge cap_reset) begin
                if (cap_reset)
                    group_cap_clear_q <= 1'b1;
                else
                    group_cap_clear_q <= cap_clear;
            end

            pb_lv9_cm_ring_stats_4ch_8slot_20260730 #(
                .PREQUALIFIED_SOURCE(PREQUALIFIED_SOURCE),
                .KEEP_SCHEDULER_CHECKS(KEEP_SCHEDULER_CHECKS),
                .REGISTER_SOURCE(REGISTER_SOURCE)
            ) u_ring (
                .cap_clk(cap_clk),
                .fast_clk(fast_clk),
                .cap_reset(cap_reset),
                .fast_reset(fast_reset),
                .cap_clear(group_cap_clear_q),
                .fast_clear(fast_clear),
                .capture_enable(capture_enable),
                .slot_available(slot_available[group_index]),
                .next_block_permit(next_block_permit[group_index]),
                .channel_enable(group_channel_enable),
                .channel_any_enabled(|group_channel_enable),
                .source_valid(source_valid),
                .channel_major(channel_major[group_index*32 +: 32]),
                .byte_changed(byte_changed[group_index*4 +: 4]),
                .input_block_done(input_block_done[group_index]),
                .block_commit(block_commit[group_index]),
                .capture_slot(capture_slot[group_index*3 +: 3]),
                .sample_accept(sample_accept[group_index]),
                .capacity_stop(capacity_stop[group_index]),
                .error(error[group_index]),
                .fast_rd_en(fast_rd_en[group_index]),
                .fast_rd_addr(fast_rd_addr[group_index*10 +: 10]),
                .fast_rd_data(fast_rd_data[group_index*36 +: 36]),
                .fast_rd_valid(fast_rd_valid[group_index])
            );
        end
    endgenerate

    integer select_index;
    always @* begin
        fast_rd_selected_data = 36'd0;
        fast_rd_selected_valid = 1'b0;
        for (select_index = 0; select_index < GROUPS;
             select_index = select_index + 1) begin
            if (fast_rd_group_sel == select_index[1:0]) begin
                fast_rd_selected_data =
                    fast_rd_data[select_index*36 +: 36];
                fast_rd_selected_valid = fast_rd_valid[select_index];
            end
        end
    end
endmodule

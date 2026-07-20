`timescale 1ns / 1ps

// Minimal product-compatible control page for the LV4 CSI build. Trigger
// configuration is written before capture; ARM and ACK remain available while
// the continuous CSI stream is active.
module pb_capture_reg_bank_csi_lean_20260719 #(
    parameter [7:0] VERSION_VALUE = 8'hc8,
    parameter [7:0] BUILD_ID_VALUE = 8'hc4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        reg_wr_en,
    input  wire        reg_rd_en,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    output reg  [7:0]  reg_rdata,
    input  wire        pll_lock,
    input  wire        pll_busy,
    input  wire        force_stop,
    input  wire        trigger_armed,
    input  wire        trigger_fired,
    input  wire        trigger_complete,
    input  wire [15:0] trigger_block_id,
    input  wire [9:0]  trigger_sample_offset,

    output reg         capture_active,
    output wire [1:0]  mode_shadow,
    output wire [15:0] channel_enable,
    output wire        input_source_synthetic,
    output wire [7:0]  pll_idsel_shadow,
    output wire [7:0]  pll_fbdsel_shadow,
    output wire [7:0]  pll_odsel_shadow,
    output wire [7:0]  pll_profile_tag,
    output wire        fclk_div_path,
    output wire        trigger_enable,
    output wire [1:0]  trigger_mode,
    output wire [15:0] trigger_mask,
    output wire [15:0] trigger_value,
    output wire [1:0]  trigger_pre_blocks,
    output wire [1:0]  trigger_post_blocks,
    output reg         trigger_arm_req_toggle,
    output reg         trigger_ack_req_toggle,
    output reg         pll_reconfig_req_toggle,
    output wire        invalid_start_cfg,
    output wire [7:0]  invalid_cfg
);
    reg [7:0] scratch;
    reg [7:0] channel_mask;
    reg source_synthetic;
    reg [7:0] trigger_ctrl_q;
    reg [15:0] trigger_mask_q;
    reg [7:0] trigger_value_q;
    reg trigger_arm_pending_q;

    assign mode_shadow = 2'b00;
    assign channel_enable = {12'h000, channel_mask[3:0]};
    assign input_source_synthetic = source_synthetic;
    assign pll_idsel_shadow = 8'h3b;
    assign pll_fbdsel_shadow = 8'h38;
    assign pll_odsel_shadow = 8'h3c;
    assign pll_profile_tag = 8'h80;
    assign fclk_div_path = 1'b0;
    assign trigger_enable = trigger_ctrl_q[0];
    assign trigger_mode = trigger_ctrl_q[2:1];
    assign trigger_mask = trigger_mask_q;
    assign trigger_value = {8'd0, trigger_value_q};
    assign trigger_pre_blocks = 2'd0;
    assign trigger_post_blocks = 2'd0;
    assign invalid_start_cfg = 1'b0;
    assign invalid_cfg = 8'd0;
    wire trigger_config_legal = trigger_ctrl_q[0] &&
        (trigger_ctrl_q[2:1] != 2'b11) &&
        (trigger_mask_q[3:0] != 4'd0) &&
        (trigger_mask_q[15:4] == 12'd0);
    wire trigger_channels_legal =
        (trigger_mask_q[3:0] & ~channel_mask[3:0]) == 4'd0;

    always @* begin
        case (reg_addr)
            8'h00: reg_rdata = VERSION_VALUE;
            8'h01: reg_rdata = BUILD_ID_VALUE;
            8'h02: reg_rdata = scratch;
            8'h03: reg_rdata = {3'b000, force_stop, 1'b0,
                                 pll_busy, capture_active, pll_lock};
            8'h04: reg_rdata = {7'd0, capture_active};
            8'h05: reg_rdata = channel_mask;
            8'h06: reg_rdata = 8'h00;
            8'h07: reg_rdata = {7'd0, source_synthetic};
            8'h10: reg_rdata = 8'h3b;
            8'h11: reg_rdata = 8'h38;
            8'h12: reg_rdata = 8'h3c;
            8'h13: reg_rdata = 8'h00;
            8'h14: reg_rdata = 8'h80;
            8'h15: reg_rdata = 8'h04;
            8'h18: reg_rdata = trigger_ctrl_q;
            8'h19: reg_rdata = trigger_mask_q[7:0];
            8'h1a: reg_rdata = trigger_mask_q[15:8];
            8'h1b: reg_rdata = trigger_value_q;
            8'h1c: reg_rdata = 8'h00;
            8'h1d: reg_rdata = {5'd0, trigger_complete,
                                 trigger_fired, trigger_armed};
            8'h1e: reg_rdata = trigger_block_id[7:0];
            8'h1f: reg_rdata = trigger_block_id[15:8];
            8'h20: reg_rdata = trigger_sample_offset[7:0];
            8'h21: reg_rdata = {6'd0, trigger_sample_offset[9:8]};
            8'h22, 8'h23: reg_rdata = 8'h00;
            default: reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scratch <= 8'h00;
            channel_mask <= 8'h0f;
            source_synthetic <= 1'b1;
            trigger_ctrl_q <= 8'h00;
            trigger_mask_q <= 16'h0001;
            trigger_value_q <= 8'h00;
            trigger_arm_pending_q <= 1'b0;
            capture_active <= 1'b0;
            trigger_arm_req_toggle <= 1'b0;
            trigger_ack_req_toggle <= 1'b0;
            pll_reconfig_req_toggle <= 1'b0;
        end else begin
            if (force_stop)
                capture_active <= 1'b0;
            if (reg_wr_en) begin
                case (reg_addr)
                    8'h02: scratch <= reg_wdata;
                    8'h04: begin
                        if (!reg_wdata[0]) begin
                            capture_active <= 1'b0;
                        end else if (!capture_active && !force_stop &&
                                     pll_lock && !pll_busy &&
                                      channel_mask[3:0] != 4'h0 &&
                                     reg_wdata[7:1] == 7'd0) begin
                            capture_active <= 1'b1;
                        end
                    end
                    8'h05: if (!capture_active)
                        channel_mask <= reg_wdata & 8'h0f;
                    8'h07: if (!capture_active)
                        source_synthetic <= reg_wdata[0];
                    8'h18: if (!trigger_arm_pending_q &&
                                  !trigger_armed && !trigger_fired)
                        trigger_ctrl_q <= {5'd0, reg_wdata[2:0]};
                    8'h19: if (!trigger_arm_pending_q &&
                                  !trigger_armed && !trigger_fired)
                        trigger_mask_q[7:0] <= reg_wdata;
                    8'h1a: if (!trigger_arm_pending_q &&
                                  !trigger_armed && !trigger_fired)
                        trigger_mask_q[15:8] <= reg_wdata;
                    8'h1b: if (!trigger_arm_pending_q &&
                                  !trigger_armed && !trigger_fired)
                        trigger_value_q <= reg_wdata;
                    8'h22: begin
                        if (reg_wdata[1]) begin
                            trigger_ack_req_toggle <=
                                ~trigger_ack_req_toggle;
                            trigger_arm_pending_q <= 1'b0;
                        end
                        else if (reg_wdata[0] && capture_active &&
                                 trigger_config_legal &&
                                 trigger_channels_legal &&
                                 !trigger_arm_pending_q &&
                                 !trigger_armed && !trigger_fired) begin
                            trigger_arm_req_toggle <=
                                ~trigger_arm_req_toggle;
                            trigger_arm_pending_q <= 1'b1;
                        end
                    end
                    default: begin end
                endcase
            end
        end
    end

    wire unused_inputs = reg_rd_en;
endmodule

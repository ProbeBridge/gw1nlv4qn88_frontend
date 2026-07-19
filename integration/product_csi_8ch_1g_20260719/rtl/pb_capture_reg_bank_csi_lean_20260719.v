`timescale 1ns / 1ps

// Minimal product-compatible control page for the LV4 CSI validation build.
// Dynamic sample-rate and trigger writes are intentionally unavailable.
module pb_capture_reg_bank_csi_lean_20260719 #(
    parameter [7:0] VERSION_VALUE = 8'hc8,
    parameter [7:0] BUILD_ID_VALUE = 8'hc2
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
    output reg         pll_reconfig_req_toggle,
    output wire        invalid_start_cfg,
    output wire [7:0]  invalid_cfg
);
    reg [7:0] scratch;
    reg [7:0] channel_mask;
    reg source_synthetic;

    assign mode_shadow = 2'b00;
    assign channel_enable = {8'h00, channel_mask};
    assign input_source_synthetic = source_synthetic;
    assign pll_idsel_shadow = 8'h3b;
    assign pll_fbdsel_shadow = 8'h38;
    assign pll_odsel_shadow = 8'h3c;
    assign pll_profile_tag = 8'h80;
    assign fclk_div_path = 1'b0;
    assign trigger_enable = 1'b0;
    assign trigger_mode = 2'b00;
    assign trigger_mask = 16'd0;
    assign trigger_value = 16'd0;
    assign trigger_pre_blocks = 2'd0;
    assign trigger_post_blocks = 2'd0;
    assign invalid_start_cfg = 1'b0;
    assign invalid_cfg = 8'd0;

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
            8'h18, 8'h19, 8'h1a, 8'h1b, 8'h1c,
            8'h1d, 8'h1e, 8'h1f, 8'h20, 8'h21,
            8'h23: reg_rdata = 8'h00;
            default: reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scratch <= 8'h00;
            channel_mask <= 8'hff;
            source_synthetic <= 1'b1;
            capture_active <= 1'b0;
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
                                     channel_mask != 8'h00 &&
                                     reg_wdata[7:1] == 7'd0) begin
                            capture_active <= 1'b1;
                        end
                    end
                    8'h05: if (!capture_active)
                        channel_mask <= reg_wdata;
                    8'h07: if (!capture_active)
                        source_synthetic <= reg_wdata[0];
                    default: begin end
                endcase
            end
        end
    end

    wire unused_inputs = reg_rd_en | trigger_armed | trigger_fired |
        trigger_complete | trigger_block_id[0] | trigger_sample_offset[0];
endmodule

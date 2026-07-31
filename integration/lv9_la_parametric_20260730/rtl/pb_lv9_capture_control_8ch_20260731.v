`timescale 1ns / 1ps

// Product-compatible control page used by the P4 capture firmware. CSI link
// diagnostics remain in the shell; this block overlays only the established
// capture/trigger addresses.
module pb_lv9_capture_control_8ch_20260731 #(
    parameter integer NUM_CHANNELS = 8
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        reg_wr_en,
    input  wire        reg_rd_en,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    output reg  [7:0]  reg_rdata,
    output wire        reg_rdata_valid,

    input  wire        sample_pll_lock,
    input  wire        force_stop,
    input  wire        trigger_armed,
    input  wire        trigger_fired,
    input  wire        trigger_complete,
    input  wire [15:0] trigger_block_id,
    // [7:0] = CSI, frame underflow, frame overflow, integration,
    //         encoder error, encoder capacity, capture error,
    //         capture capacity.
    input  wire [7:0]  fault_status,

    output reg         capture_active,
    output wire        capture_clear,
    output wire [15:0] channel_enable,
    output wire        input_source_synthetic,
    output wire [2:0]  trigger_mode,
    output wire [15:0] trigger_mask,
    output wire [15:0] trigger_value,
    output reg         trigger_arm_req_toggle,
    output reg         trigger_ack_req_toggle
);
    localparam [15:0] VALID_CHANNEL_MASK =
        16'hffff >> (16-NUM_CHANNELS);

    reg [15:0] channel_mask_q;
    reg source_synthetic_q;
    reg [7:0] trigger_ctrl_q;
    reg [15:0] trigger_mask_q;
    reg [15:0] trigger_value_q;
    reg trigger_arm_pending_q;
    reg [5:0] clear_hold_q;

    wire trigger_config_legal =
        trigger_ctrl_q[0] &&
        trigger_ctrl_q[2:1] != 2'b11 &&
        (trigger_mask_q & VALID_CHANNEL_MASK) != 16'd0 &&
        (trigger_mask_q & ~VALID_CHANNEL_MASK) == 16'd0 &&
        (trigger_mask_q & ~channel_mask_q) == 16'd0;

    assign capture_clear = clear_hold_q != 6'd0;
    assign channel_enable = channel_mask_q;
    assign input_source_synthetic = source_synthetic_q;
    assign trigger_mask = trigger_mask_q;
    assign trigger_value = trigger_value_q;
    assign trigger_mode =
        !trigger_ctrl_q[0] ? 3'd0 :
        (trigger_ctrl_q[2:1] == 2'b00) ? 3'd1 :
        (trigger_ctrl_q[2:1] == 2'b01) ? 3'd3 :
        (trigger_ctrl_q[2:1] == 2'b10) ? 3'd4 : 3'd0;

    assign reg_rdata_valid =
        (reg_addr >= 8'h04 && reg_addr <= 8'h07) ||
        (reg_addr >= 8'h18 && reg_addr <= 8'h23);

    always @* begin
        case (reg_addr)
            8'h04: reg_rdata = {7'd0, capture_active};
            8'h05: reg_rdata = channel_mask_q[7:0];
            8'h06: reg_rdata = channel_mask_q[15:8];
            8'h07: reg_rdata = {7'd0, source_synthetic_q};
            8'h18: reg_rdata = trigger_ctrl_q;
            8'h19: reg_rdata = trigger_mask_q[7:0];
            8'h1a: reg_rdata = trigger_mask_q[15:8];
            8'h1b: reg_rdata = trigger_value_q[7:0];
            8'h1c: reg_rdata = trigger_value_q[15:8];
            8'h1d: reg_rdata = {
                5'd0, trigger_complete, trigger_fired, trigger_armed
            };
            8'h1e: reg_rdata = trigger_block_id[7:0];
            8'h1f: reg_rdata = trigger_block_id[15:8];
            8'h20: reg_rdata = fault_status;
            8'h21, 8'h22, 8'h23: reg_rdata = 8'h00;
            default: reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            channel_mask_q <= VALID_CHANNEL_MASK;
            source_synthetic_q <= 1'b1;
            trigger_ctrl_q <= 8'h00;
            trigger_mask_q <= 16'h0001;
            trigger_value_q <= 16'h0000;
            trigger_arm_pending_q <= 1'b0;
            trigger_arm_req_toggle <= 1'b0;
            trigger_ack_req_toggle <= 1'b0;
            capture_active <= 1'b0;
            clear_hold_q <= 6'h3f;
        end else begin
            if (clear_hold_q != 6'd0)
                clear_hold_q <= clear_hold_q - 6'd1;
            if (force_stop)
                capture_active <= 1'b0;
            if (trigger_armed || trigger_fired)
                trigger_arm_pending_q <= 1'b0;

            if (reg_wr_en) begin
                case (reg_addr)
                    8'h04: begin
                        if (!reg_wdata[0]) begin
                            capture_active <= 1'b0;
                        end else if (reg_wdata[7:1] == 7'd0 &&
                                     channel_mask_q != 16'd0 &&
                                     sample_pll_lock) begin
                            clear_hold_q <= 6'h3f;
                            capture_active <= 1'b1;
                        end
                    end
                    8'h05: if (!capture_active)
                        channel_mask_q[7:0] <=
                            reg_wdata & VALID_CHANNEL_MASK[7:0];
                    8'h06: if (!capture_active)
                        channel_mask_q[15:8] <=
                            reg_wdata & VALID_CHANNEL_MASK[15:8];
                    8'h07: if (!capture_active)
                        source_synthetic_q <= reg_wdata[0];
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
                        trigger_value_q[7:0] <= reg_wdata;
                    8'h1c: if (!trigger_arm_pending_q &&
                                  !trigger_armed && !trigger_fired)
                        trigger_value_q[15:8] <= reg_wdata;
                    8'h22: begin
                        if (reg_wdata[1]) begin
                            trigger_ack_req_toggle <=
                                ~trigger_ack_req_toggle;
                            trigger_arm_pending_q <= 1'b0;
                        end else if (reg_wdata[0] && capture_active &&
                                     trigger_config_legal &&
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

    wire unused_reg_read = reg_rd_en;
endmodule

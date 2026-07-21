`timescale 1ns / 1ps

// Programs two Gowin IODELAY primitives from the external 50 MHz system
// clock.  Every accepted request first reloads C_STATIC_DLY=0, then emits
// one VALUE falling edge per requested tap while SETN selects increment.
module pb_iodelay_dynamic_ctrl_2lane_20260721 (
    input  wire       clk,
    input  wire       reset,
    input  wire       apply_allowed,
    input  wire       request_toggle,
    input  wire [6:0] target0,
    input  wire [6:0] target1,

    output reg        busy,
    output reg        ack_toggle,
    output reg        reject_toggle,
    output reg  [6:0] applied0,
    output reg  [6:0] applied1,
    output reg  [1:0] sdtap,
    output wire [1:0] setn,
    output reg  [1:0] value
);
    localparam [1:0] STATE_IDLE = 2'd0;
    localparam [1:0] STATE_LOAD_STATIC = 2'd1;
    localparam [1:0] STATE_PULSE_FALL = 2'd2;
    localparam [1:0] STATE_PULSE_RISE = 2'd3;

    reg [1:0] state;
    reg       request_seen;
    reg       active_request_toggle;
    reg [6:0] target0_latched;
    reg [6:0] target1_latched;
    reg [1:0] pulse_mask;

    assign setn = 2'b00;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= STATE_IDLE;
            request_seen <= 1'b0;
            active_request_toggle <= 1'b0;
            target0_latched <= 7'd0;
            target1_latched <= 7'd0;
            pulse_mask <= 2'b00;
            busy <= 1'b0;
            ack_toggle <= 1'b0;
            reject_toggle <= 1'b0;
            applied0 <= 7'd0;
            applied1 <= 7'd0;
            sdtap <= 2'b00;
            value <= 2'b11;
        end else begin
            if (request_toggle != request_seen) begin
                request_seen <= request_toggle;
                if ((state == STATE_IDLE) && apply_allowed) begin
                    active_request_toggle <= request_toggle;
                    target0_latched <= target0;
                    target1_latched <= target1;
                    pulse_mask <= 2'b00;
                    busy <= 1'b1;
                    applied0 <= 7'd0;
                    applied1 <= 7'd0;
                    sdtap <= 2'b00;
                    value <= 2'b11;
                    state <= STATE_LOAD_STATIC;
                end else begin
                    reject_toggle <= ~reject_toggle;
                end
            end else case (state)
                STATE_IDLE: begin
                    // Keep dynamic mode selected after programming. A new
                    // accepted request overrides this with a static reload.
                    sdtap <= 2'b11;
                    value <= 2'b11;
                    pulse_mask <= 2'b00;
                end

                STATE_LOAD_STATIC: begin
                    // One complete sys_clk period with SDTAP low reloads tap 0.
                    sdtap <= 2'b11;
                    value <= 2'b11;
                    state <= STATE_PULSE_FALL;
                end

                STATE_PULSE_FALL: begin
                    if ((applied0 == target0_latched) &&
                        (applied1 == target1_latched)) begin
                        busy <= 1'b0;
                        ack_toggle <= active_request_toggle;
                        value <= 2'b11;
                        pulse_mask <= 2'b00;
                        state <= STATE_IDLE;
                    end else begin
                        pulse_mask[0] <= applied0 != target0_latched;
                        pulse_mask[1] <= applied1 != target1_latched;
                        value[0] <= applied0 == target0_latched;
                        value[1] <= applied1 == target1_latched;
                        state <= STATE_PULSE_RISE;
                    end
                end

                STATE_PULSE_RISE: begin
                    value <= 2'b11;
                    if (pulse_mask[0]) begin
                        applied0 <= applied0 + 7'd1;
                    end
                    if (pulse_mask[1]) begin
                        applied1 <= applied1 + 7'd1;
                    end
                    state <= STATE_PULSE_FALL;
                end

                default: begin
                    state <= STATE_IDLE;
                    busy <= 1'b0;
                    sdtap <= 2'b00;
                    value <= 2'b11;
                end
            endcase
        end
    end
endmodule

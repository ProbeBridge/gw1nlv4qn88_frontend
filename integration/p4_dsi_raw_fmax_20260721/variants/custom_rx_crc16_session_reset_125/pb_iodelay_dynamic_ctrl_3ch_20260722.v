`timescale 1ns / 1ps

// Programs the two data IODELAYs and the forwarded-clock IODELAY as one
// transaction. The receiver remains in reset while busy is asserted by the
// caller, including four sys_clk cycles after the final programming edge.
module pb_iodelay_dynamic_ctrl_3ch_20260722 (
    input  wire       clk,
    input  wire       reset,
    input  wire       apply_allowed,
    input  wire       request_toggle,
    input  wire [6:0] target0,
    input  wire [6:0] target1,
    input  wire [6:0] target_clock,

    output reg        busy,
    output reg        ack_toggle,
    output reg        reject_toggle,
    output reg  [6:0] applied0,
    output reg  [6:0] applied1,
    output reg  [6:0] applied_clock,
    output reg  [2:0] sdtap,
    output wire [2:0] setn,
    output reg  [2:0] value
);
    localparam [2:0] STATE_IDLE = 3'd0;
    localparam [2:0] STATE_LOAD_STATIC = 3'd1;
    localparam [2:0] STATE_PULSE_FALL = 3'd2;
    localparam [2:0] STATE_PULSE_RISE = 3'd3;
    localparam [2:0] STATE_SETTLE = 3'd4;
    reg [2:0] state;
    reg       request_seen;
    reg       active_request_toggle;
    reg [6:0] target0_latched;
    reg [6:0] target1_latched;
    reg [6:0] target_clock_latched;
    reg [2:0] pulse_mask;
    reg [1:0] settle_count;

    // SETN=0 selects tap increment in the Gowin IODELAY primitive.
    assign setn = 3'b000;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= STATE_IDLE;
            request_seen <= 1'b0;
            active_request_toggle <= 1'b0;
            target0_latched <= 7'd0;
            target1_latched <= 7'd0;
            target_clock_latched <= 7'd0;
            pulse_mask <= 3'b000;
            settle_count <= 2'd0;
            busy <= 1'b0;
            ack_toggle <= 1'b0;
            reject_toggle <= 1'b0;
            applied0 <= 7'd0;
            applied1 <= 7'd0;
            applied_clock <= 7'd0;
            sdtap <= 3'b000;
            value <= 3'b111;
        end else begin
            if (request_toggle != request_seen) begin
                request_seen <= request_toggle;
                if ((state == STATE_IDLE) && apply_allowed) begin
                    active_request_toggle <= request_toggle;
                    target0_latched <= target0;
                    target1_latched <= target1;
                    target_clock_latched <= target_clock;
                    pulse_mask <= 3'b000;
                    settle_count <= 2'd0;
                    busy <= 1'b1;
                    applied0 <= 7'd0;
                    applied1 <= 7'd0;
                    applied_clock <= 7'd0;
                    sdtap <= 3'b000;
                    value <= 3'b111;
                    state <= STATE_LOAD_STATIC;
                end else begin
                    reject_toggle <= ~reject_toggle;
                end
            end else case (state)
                STATE_IDLE: begin
                    sdtap <= 3'b111;
                    value <= 3'b111;
                    pulse_mask <= 3'b000;
                end

                STATE_LOAD_STATIC: begin
                    // SDTAP remained low for a complete sys_clk period, so all
                    // three primitives have reloaded C_STATIC_DLY=0.
                    sdtap <= 3'b111;
                    value <= 3'b111;
                    state <= STATE_PULSE_FALL;
                end

                STATE_PULSE_FALL: begin
                    if ((applied0 == target0_latched) &&
                        (applied1 == target1_latched) &&
                        (applied_clock == target_clock_latched)) begin
                        settle_count <= 2'd0;
                        value <= 3'b111;
                        pulse_mask <= 3'b000;
                        state <= STATE_SETTLE;
                    end else begin
                        pulse_mask[0] <= applied0 != target0_latched;
                        pulse_mask[1] <= applied1 != target1_latched;
                        pulse_mask[2] <=
                            applied_clock != target_clock_latched;
                        value[0] <= applied0 == target0_latched;
                        value[1] <= applied1 == target1_latched;
                        value[2] <=
                            applied_clock == target_clock_latched;
                        state <= STATE_PULSE_RISE;
                    end
                end

                STATE_PULSE_RISE: begin
                    value <= 3'b111;
                    if (pulse_mask[0]) applied0 <= applied0 + 7'd1;
                    if (pulse_mask[1]) applied1 <= applied1 + 7'd1;
                    if (pulse_mask[2])
                        applied_clock <= applied_clock + 7'd1;
                    state <= STATE_PULSE_FALL;
                end

                STATE_SETTLE: begin
                    sdtap <= 3'b111;
                    value <= 3'b111;
                    if (settle_count == 2'd3) begin
                        busy <= 1'b0;
                        ack_toggle <= active_request_toggle;
                        state <= STATE_IDLE;
                    end else begin
                        settle_count <= settle_count + 1'b1;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    busy <= 1'b0;
                    sdtap <= 3'b000;
                    value <= 3'b111;
                end
            endcase
        end
    end
endmodule

`timescale 1ns/1ps

module la_iir_glitch_filter_ch #(
    parameter integer ACC_BITS = 5
) (
    input  wire       pclk,
    input  wire       reset,
    input  wire       enable,
    input  wire [7:0] din,
    input  wire [1:0] rate_sel,
    output reg  [7:0] dout
);
    localparam integer ACC_MAX = (1 << ACC_BITS) - 1;
    localparam integer ACC_MID = (1 << (ACC_BITS - 1));
    localparam [ACC_BITS-1:0] ACC_MAX_VALUE = {ACC_BITS{1'b1}};
    localparam [ACC_BITS-1:0] ACC_MID_VALUE = (1 << (ACC_BITS - 1));

    reg [ACC_BITS-1:0] acc;
    reg initialized;

    function [3:0] pop2;
        input [1:0] v;
        begin
            pop2 = {3'd0, v[0]} + {3'd0, v[1]};
        end
    endfunction

    function [3:0] pop4;
        input [3:0] v;
        begin
            pop4 = {3'd0, v[0]} + {3'd0, v[1]} + {3'd0, v[2]} + {3'd0, v[3]};
        end
    endfunction

    function [3:0] pop8;
        input [7:0] v;
        begin
            pop8 = {3'd0, v[0]} + {3'd0, v[1]} + {3'd0, v[2]} + {3'd0, v[3]} +
                   {3'd0, v[4]} + {3'd0, v[5]} + {3'd0, v[6]} + {3'd0, v[7]};
        end
    endfunction

    function [ACC_BITS-1:0] update_acc;
        input [ACC_BITS-1:0] acc_in;
        input [3:0] ones;
        input [3:0] width;
        reg signed [8:0] delta;
        reg signed [9:0] next_val;
        begin
            delta = $signed({1'b0, ones, 1'b0}) - $signed({5'd0, width});
            next_val = $signed({1'b0, acc_in}) + delta;
            if (next_val <= 0) begin
                update_acc = {ACC_BITS{1'b0}};
            end else if (next_val >= ACC_MAX) begin
                update_acc = ACC_MAX_VALUE;
            end else begin
                update_acc = next_val[ACC_BITS-1:0];
            end
        end
    endfunction

    function filtered_bit;
        input [ACC_BITS-1:0] acc_in;
        begin
            filtered_bit = (acc_in >= ACC_MID_VALUE);
        end
    endfunction

    reg [ACC_BITS-1:0] acc_v;
    reg [7:0] dout_v;
    reg bit_v;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            acc <= {ACC_BITS{1'b0}};
            initialized <= 1'b0;
            dout <= 8'd0;
        end else if (enable) begin
            if (!initialized) begin
                initialized <= 1'b1;
                if (rate_sel == 2'd0) begin
                    acc <= din[7] ? ACC_MAX_VALUE : {ACC_BITS{1'b0}};
                    dout <= din;
                end else if (pop8(din) >= 4'd4) begin
                    acc <= ACC_MAX_VALUE;
                    dout <= 8'hff;
                end else begin
                    acc <= {ACC_BITS{1'b0}};
                    dout <= 8'h00;
                end
            end else begin
                case (rate_sel)
                    2'd0: begin
                        dout <= din;
                        acc <= din[7] ? ACC_MAX_VALUE : {ACC_BITS{1'b0}};
                    end

                    2'd1: begin
                        acc_v = acc;
                        dout_v = 8'd0;
                        acc_v = update_acc(acc_v, pop2(din[1:0]), 4'd2);
                        bit_v = filtered_bit(acc_v);
                        dout_v[1:0] = {2{bit_v}};
                        acc_v = update_acc(acc_v, pop2(din[3:2]), 4'd2);
                        bit_v = filtered_bit(acc_v);
                        dout_v[3:2] = {2{bit_v}};
                        acc_v = update_acc(acc_v, pop2(din[5:4]), 4'd2);
                        bit_v = filtered_bit(acc_v);
                        dout_v[5:4] = {2{bit_v}};
                        acc_v = update_acc(acc_v, pop2(din[7:6]), 4'd2);
                        bit_v = filtered_bit(acc_v);
                        dout_v[7:6] = {2{bit_v}};
                        acc <= acc_v;
                        dout <= dout_v;
                    end

                    2'd2: begin
                        acc_v = acc;
                        dout_v = 8'd0;
                        acc_v = update_acc(acc_v, pop4(din[3:0]), 4'd4);
                        bit_v = filtered_bit(acc_v);
                        dout_v[3:0] = {4{bit_v}};
                        acc_v = update_acc(acc_v, pop4(din[7:4]), 4'd4);
                        bit_v = filtered_bit(acc_v);
                        dout_v[7:4] = {4{bit_v}};
                        acc <= acc_v;
                        dout <= dout_v;
                    end

                    default: begin
                        acc_v = update_acc(acc, pop8(din), 4'd8);
                        bit_v = filtered_bit(acc_v);
                        acc <= acc_v;
                        dout <= {8{bit_v}};
                    end
                endcase
            end
        end
    end
endmodule

module la_iir_glitch_filter16 #(
    parameter integer ACC_BITS = 5
) (
    input  wire         pclk,
    input  wire         reset,
    input  wire         enable,
    input  wire [127:0] channel_major_in,
    input  wire [31:0]  rate_sel_flat,
    output wire [127:0] channel_major_out
);
    genvar ch;

    generate
        for (ch = 0; ch < 16; ch = ch + 1) begin : gen_filter_ch
            la_iir_glitch_filter_ch #(
                .ACC_BITS(ACC_BITS)
            ) filter_ch (
                .pclk(pclk),
                .reset(reset),
                .enable(enable),
                .din(channel_major_in[ch * 8 +: 8]),
                .rate_sel(rate_sel_flat[ch * 2 +: 2]),
                .dout(channel_major_out[ch * 8 +: 8])
            );
        end
    endgenerate
endmodule

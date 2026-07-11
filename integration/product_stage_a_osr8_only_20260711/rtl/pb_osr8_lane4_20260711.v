`timescale 1ns / 1ps

module pb_osr8_lane4_20260711 (
    input  wire        clk,
    input  wire        reset,
    input  wire        enable,
    input  wire [1:0]  osr_mode,
    input  wire [3:0]  channel_enable,
    input  wire        sample_valid,
    input  wire [7:0]  sample_ch0,
    input  wire [7:0]  sample_ch1,
    input  wire [7:0]  sample_ch2,
    input  wire [7:0]  sample_ch3,

    output reg  [3:0]  byte_valid,
    output reg  [7:0]  byte_ch0,
    output reg  [7:0]  byte_ch1,
    output reg  [7:0]  byte_ch2,
    output reg  [7:0]  byte_ch3,
    output reg  [15:0] valid_count0,
    output reg  [7:0]  last_byte0,
    output reg         valid_toggle0,
    output wire        mode_active
);
    localparam [1:0] OSR1_BYPASS = 2'd0;
    localparam [1:0] OSR8_FILTER = 2'd3;

    reg [2:0] pack_count;
    reg [7:0] pack_ch0;
    reg [7:0] pack_ch1;
    reg [7:0] pack_ch2;
    reg [7:0] pack_ch3;
    reg [3:0] hold_bits;

    wire bypass_mode = (osr_mode == OSR1_BYPASS);
    wire osr8_mode = (osr_mode == OSR8_FILTER);
    wire accept_sample = enable && sample_valid && (bypass_mode || osr8_mode);

    wire filt0;
    wire filt1;
    wire filt2;
    wire filt3;
    wire tie0;
    wire tie1;
    wire tie2;
    wire tie3;

    pb_osr8_filter_20260711 u_filter0 (
        .sample_byte(sample_ch0),
        .hold_bit(hold_bits[0]),
        .filtered_bit(filt0),
        .tie(tie0)
    );

    pb_osr8_filter_20260711 u_filter1 (
        .sample_byte(sample_ch1),
        .hold_bit(hold_bits[1]),
        .filtered_bit(filt1),
        .tie(tie1)
    );

    pb_osr8_filter_20260711 u_filter2 (
        .sample_byte(sample_ch2),
        .hold_bit(hold_bits[2]),
        .filtered_bit(filt2),
        .tie(tie2)
    );

    pb_osr8_filter_20260711 u_filter3 (
        .sample_byte(sample_ch3),
        .hold_bit(hold_bits[3]),
        .filtered_bit(filt3),
        .tie(tie3)
    );

    assign mode_active = enable && (bypass_mode || osr8_mode);

    always @(posedge clk) begin
        if (reset) begin
            byte_valid <= 4'h0;
            byte_ch0 <= 8'h00;
            byte_ch1 <= 8'h00;
            byte_ch2 <= 8'h00;
            byte_ch3 <= 8'h00;
            valid_count0 <= 16'h0000;
            last_byte0 <= 8'h00;
            valid_toggle0 <= 1'b0;
            pack_count <= 3'd0;
            pack_ch0 <= 8'h00;
            pack_ch1 <= 8'h00;
            pack_ch2 <= 8'h00;
            pack_ch3 <= 8'h00;
            hold_bits <= 4'h0;
        end else begin
            byte_valid <= 4'h0;

            if (!enable) begin
                pack_count <= 3'd0;
                pack_ch0 <= 8'h00;
                pack_ch1 <= 8'h00;
                pack_ch2 <= 8'h00;
                pack_ch3 <= 8'h00;
                hold_bits <= 4'h0;
                valid_count0 <= 16'h0000;
                last_byte0 <= 8'h00;
                valid_toggle0 <= 1'b0;
            end else if (accept_sample) begin
                if (bypass_mode) begin
                    byte_valid <= channel_enable;
                    byte_ch0 <= sample_ch0;
                    byte_ch1 <= sample_ch1;
                    byte_ch2 <= sample_ch2;
                    byte_ch3 <= sample_ch3;
                    pack_count <= 3'd0;
                    pack_ch0 <= 8'h00;
                    pack_ch1 <= 8'h00;
                    pack_ch2 <= 8'h00;
                    pack_ch3 <= 8'h00;
                    if (channel_enable[0]) begin
                        valid_count0 <= valid_count0 + 16'd1;
                        last_byte0 <= sample_ch0;
                        valid_toggle0 <= ~valid_toggle0;
                    end
                end else begin
                    hold_bits <= {filt3, filt2, filt1, filt0};
                    pack_ch0 <= {pack_ch0[6:0], filt0};
                    pack_ch1 <= {pack_ch1[6:0], filt1};
                    pack_ch2 <= {pack_ch2[6:0], filt2};
                    pack_ch3 <= {pack_ch3[6:0], filt3};

                    if (pack_count == 3'd7) begin
                        byte_valid <= channel_enable;
                        byte_ch0 <= {pack_ch0[6:0], filt0};
                        byte_ch1 <= {pack_ch1[6:0], filt1};
                        byte_ch2 <= {pack_ch2[6:0], filt2};
                        byte_ch3 <= {pack_ch3[6:0], filt3};
                        pack_count <= 3'd0;
                        if (channel_enable[0]) begin
                            valid_count0 <= valid_count0 + 16'd1;
                            last_byte0 <= {pack_ch0[6:0], filt0};
                            valid_toggle0 <= ~valid_toggle0;
                        end
                    end else begin
                        pack_count <= pack_count + 3'd1;
                    end
                end
            end
        end
    end

    wire unused_tie = tie0 | tie1 | tie2 | tie3;
endmodule

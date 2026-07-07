`timescale 1ns/1ps

/*
 * Four-channel fixed majority-8 filter for pre-divided sampling modes.
 *
 * The upstream clocking/IDES path is expected to sample each channel at
 * 8x the desired output sample rate and present one 8-sample byte per channel
 * on each pclk cycle. This block reduces each byte to one majority bit
 * (threshold 5-of-8, tie low) and packs the resulting bit stream into bytes.
 */

module hb_prediv8_majority_lane (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] in_byte,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [7:0] pack_byte;
    reg [2:0] pack_count;
    reg       sample_valid;
    reg [7:0] sample_byte;
    reg       pop_valid;
    reg [3:0] low_q;
    reg [3:0] high_q;
    reg       maj_valid;
    reg       maj_bit;

    reg       maj_bit_v;
    reg [3:0] ones_v;
    reg [3:0] low_v;
    reg [3:0] high_v;

    function automatic [3:0] pop4;
        input [3:0] bits;
        reg [1:0] s01;
        reg [1:0] s23;
        begin
            s01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            s23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            pop4 = {2'd0, s01} + {2'd0, s23};
        end
    endfunction

    always @(posedge clk) begin
        if (reset || clear) begin
            pack_byte <= 8'd0;
            pack_count <= 3'd0;
            sample_valid <= 1'b0;
            sample_byte <= 8'd0;
            pop_valid <= 1'b0;
            low_q <= 4'd0;
            high_q <= 4'd0;
            maj_valid <= 1'b0;
            maj_bit <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;

            sample_valid <= in_valid;
            sample_byte <= in_byte;

            pop_valid <= sample_valid;
            low_q <= pop4(sample_byte[3:0]);
            high_q <= pop4(sample_byte[7:4]);

            ones_v = low_q + high_q;
            maj_bit_v = (ones_v >= 4'd5);
            maj_valid <= pop_valid;
            maj_bit <= maj_bit_v;

            if (maj_valid) begin
                if (pack_count == 3'd7) begin
                    byte_out <= {maj_bit, pack_byte[6:0]};
                    byte_valid <= 1'b1;
                    pack_byte <= 8'd0;
                    pack_count <= 3'd0;
                end else begin
                    pack_byte[pack_count] <= maj_bit;
                    pack_count <= pack_count + 3'd1;
                end
            end
        end
    end
endmodule

module hb_group4_prediv8_majority_filter (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] in_ch0,
    input  wire [7:0] in_ch1,
    input  wire [7:0] in_ch2,
    input  wire [7:0] in_ch3,
    output wire [3:0] byte_valid,
    output wire [7:0] byte_ch0,
    output wire [7:0] byte_ch1,
    output wire [7:0] byte_ch2,
    output wire [7:0] byte_ch3
);
    hb_prediv8_majority_lane ch0 (
        .clk(clk), .reset(reset), .clear(clear),
        .in_valid(in_valid), .in_byte(in_ch0),
        .byte_valid(byte_valid[0]), .byte_out(byte_ch0)
    );

    hb_prediv8_majority_lane ch1 (
        .clk(clk), .reset(reset), .clear(clear),
        .in_valid(in_valid), .in_byte(in_ch1),
        .byte_valid(byte_valid[1]), .byte_out(byte_ch1)
    );

    hb_prediv8_majority_lane ch2 (
        .clk(clk), .reset(reset), .clear(clear),
        .in_valid(in_valid), .in_byte(in_ch2),
        .byte_valid(byte_valid[2]), .byte_out(byte_ch2)
    );

    hb_prediv8_majority_lane ch3 (
        .clk(clk), .reset(reset), .clear(clear),
        .in_valid(in_valid), .in_byte(in_ch3),
        .byte_valid(byte_valid[3]), .byte_out(byte_ch3)
    );
endmodule

module hb_16ch_prediv8_majority_filter (
    input  wire         clk,
    input  wire         reset,
    input  wire         clear,
    input  wire         in_valid,
    input  wire [127:0] in_bytes,
    output wire [15:0]  byte_valid,
    output wire [127:0] byte_out
);
    genvar ch;
    generate
        for (ch = 0; ch < 16; ch = ch + 1) begin : gen_lane
            hb_prediv8_majority_lane lane (
                .clk(clk),
                .reset(reset),
                .clear(clear),
                .in_valid(in_valid),
                .in_byte(in_bytes[ch*8 +: 8]),
                .byte_valid(byte_valid[ch]),
                .byte_out(byte_out[ch*8 +: 8])
            );
        end
    endgenerate
endmodule

module hb_group4_prediv8_majority_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire reset = !reset_n;

    reg [31:0] lfsr0;
    reg [31:0] lfsr1;
    reg [31:0] lfsr2;
    reg [31:0] lfsr3;
    reg [7:0] in0_reg;
    reg [7:0] in1_reg;
    reg [7:0] in2_reg;
    reg [7:0] in3_reg;
    reg [31:0] digest;
    reg [15:0] out_count;

    wire [3:0] byte_valid;
    wire [7:0] byte_ch0;
    wire [7:0] byte_ch1;
    wire [7:0] byte_ch2;
    wire [7:0] byte_ch3;

    hb_group4_prediv8_majority_filter dut (
        .clk(clk),
        .reset(reset),
        .clear(1'b0),
        .in_valid(1'b1),
        .in_ch0(in0_reg),
        .in_ch1(in1_reg),
        .in_ch2(in2_reg),
        .in_ch3(in3_reg),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            lfsr0 <= 32'h1357_9bdf;
            lfsr1 <= 32'h2468_ace1;
            lfsr2 <= 32'h1020_4081;
            lfsr3 <= 32'h55aa_33cc;
            in0_reg <= 8'd0;
            in1_reg <= 8'd0;
            in2_reg <= 8'd0;
            in3_reg <= 8'd0;
            digest <= 32'd0;
            out_count <= 16'd0;
        end else begin
            lfsr0 <= {lfsr0[30:0], lfsr0[31] ^ lfsr0[21] ^ lfsr0[1] ^ lfsr0[0]};
            lfsr1 <= {lfsr1[30:0], lfsr1[31] ^ lfsr1[21] ^ lfsr1[1] ^ lfsr1[0]};
            lfsr2 <= {lfsr2[30:0], lfsr2[31] ^ lfsr2[21] ^ lfsr2[1] ^ lfsr2[0]};
            lfsr3 <= {lfsr3[30:0], lfsr3[31] ^ lfsr3[21] ^ lfsr3[1] ^ lfsr3[0]};

            in0_reg <= lfsr0[7:0] ^ lfsr0[23:16];
            in1_reg <= lfsr1[7:0] ^ lfsr1[23:16];
            in2_reg <= lfsr2[7:0] ^ lfsr2[23:16];
            in3_reg <= lfsr3[7:0] ^ lfsr3[23:16];

            if (byte_valid[0]) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          {byte_ch3, byte_ch2, byte_ch1, byte_ch0} ^
                          {16'd0, out_count};
                out_count <= out_count + 16'd1;
            end
        end
    end

    assign status = digest[7:0] ^ digest[15:8] ^ digest[23:16] ^ digest[31:24] ^
                    out_count[7:0] ^ out_count[15:8];
endmodule

module hb_16ch_prediv8_majority_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire reset = !reset_n;

    reg [127:0] lfsr;
    reg [127:0] in_regs;
    reg [31:0] digest;
    reg [15:0] out_count;

    wire [15:0] byte_valid;
    wire [127:0] byte_out;

    hb_16ch_prediv8_majority_filter dut (
        .clk(clk),
        .reset(reset),
        .clear(1'b0),
        .in_valid(1'b1),
        .in_bytes(in_regs),
        .byte_valid(byte_valid),
        .byte_out(byte_out)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            lfsr <= 128'h1357_9bdf_2468_ace1_1020_4081_55aa_33cc;
            in_regs <= 128'd0;
            digest <= 32'd0;
            out_count <= 16'd0;
        end else begin
            lfsr <= {lfsr[126:0],
                     lfsr[127] ^ lfsr[93] ^ lfsr[62] ^ lfsr[31] ^ lfsr[0]};
            in_regs <= lfsr ^
                       {lfsr[63:0], lfsr[127:64]} ^
                       {lfsr[31:0], lfsr[127:32]} ^
                       128'ha596_3c5d_5a69_c3a5_f0e1_d2c3_0f1e_2d3c;

            if (byte_valid[0]) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          byte_out[31:0] ^
                          byte_out[63:32] ^
                          byte_out[95:64] ^
                          byte_out[127:96] ^
                          {16'd0, out_count};
                out_count <= out_count + 16'd1;
            end
        end
    end

    assign status = digest[7:0] ^ digest[15:8] ^ digest[23:16] ^ digest[31:24] ^
                    out_count[7:0] ^ out_count[15:8];
endmodule

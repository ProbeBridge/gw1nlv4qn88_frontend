`timescale 1ns/1ps

/*
 * 4-channel capture-side validation slice:
 *
 *   sample-major sm128
 *     -> per-channel integer decimation/filter lane
 *     -> per-channel byte/run statistics
 *     -> 16-deep 36-bit stat FIFO ({valid[3:0], byte3..byte0})
 *     -> CM4 packer
 *     -> one 512x36 RAW block-ring BSRAM
 *
 * Config register word addresses:
 *   0x00..0x03: chN {threshold[11:0], decim_n[19:0]}
 *                decim_n=0 is treated as 1. sample_rate = 1GHz / decim_n.
 *                threshold=0 selects majority threshold.
 *   0x04:       filter mode, 2 bits per channel.
 *                0 = PICK_LAST, 1 = THRESHOLD/MAJORITY, 2 = ANY_HIGH, 3 = ALL_HIGH.
 *   0x05:       control/status. Write bit0=1 to clear runtime pipeline/ring state.
 *   0x10..0x13: optional full 20-bit threshold override for chN.
 *
 * RAW ring layout:
 *   addr[8:0]   = {ch[1:0], slot[1:0], word_idx[4:0]}
 *   data[31:0] = four chronological filtered/decimated bytes for that channel
 *   data[35:32] = {2'b00, ch[1:0]}
 *
 * The sample-rate front end accepts product-rate decimators built from
 * 2^p * 5^q, up to 1,000,000 = 2^6 * 5^6 (1GHz -> 1kHz). Runtime filtering is
 * implemented as a pipelined cascade of small /2 and /5 stages, so the 125MHz
 * path does not carry a 20-bit arbitrary divider or full-window majority.
 */

module hb_decim2_stage (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire        in_valid,
    input  wire [7:0]  in_bits,
    input  wire [3:0]  in_count,
    input  wire [1:0]  filter_mode,
    output reg         out_valid,
    output reg  [7:0]  out_bits,
    output reg  [3:0]  out_count
);
    localparam [1:0] FILTER_PICK_LAST = 2'd0;
    localparam [1:0] FILTER_THRESHOLD = 2'd1;
    localparam [1:0] FILTER_ANY_HIGH  = 2'd2;
    localparam [1:0] FILTER_ALL_HIGH  = 2'd3;

    reg hold_valid;
    reg hold_bit;
    reg hold_valid_v;
    reg hold_bit_v;
    reg [7:0] bits_v;
    reg [3:0] count_v;

    function automatic filter2_bit;
        input [1:0] mode;
        input       a;
        input       b;
        begin
            case (mode)
                FILTER_THRESHOLD: filter2_bit = a & b;
                FILTER_ANY_HIGH:  filter2_bit = a | b;
                FILTER_ALL_HIGH:  filter2_bit = a & b;
                default:          filter2_bit = b;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (reset || clear) begin
            hold_valid <= 1'b0;
            hold_bit <= 1'b0;
            out_valid <= 1'b0;
            out_bits <= 8'd0;
            out_count <= 4'd0;
        end else if (!enable) begin
            hold_valid <= 1'b0;
            hold_bit <= 1'b0;
            out_valid <= in_valid && (in_count != 4'd0);
            out_bits <= in_bits;
            out_count <= in_count;
        end else begin
            bits_v = 8'd0;
            count_v = 4'd0;
            hold_valid_v = hold_valid;
            hold_bit_v = hold_bit;

            if (in_valid) begin
                if (hold_valid) begin
                    case (in_count)
                        4'd1: begin
                            bits_v[0] = filter2_bit(filter_mode, hold_bit, in_bits[0]);
                            count_v = 4'd1;
                            hold_valid_v = 1'b0;
                        end
                        4'd2: begin
                            bits_v[0] = filter2_bit(filter_mode, hold_bit, in_bits[0]);
                            count_v = 4'd1;
                            hold_bit_v = in_bits[1];
                        end
                        4'd4: begin
                            bits_v[0] = filter2_bit(filter_mode, hold_bit, in_bits[0]);
                            bits_v[1] = filter2_bit(filter_mode, in_bits[1], in_bits[2]);
                            count_v = 4'd2;
                            hold_bit_v = in_bits[3];
                        end
                        4'd8: begin
                            bits_v[0] = filter2_bit(filter_mode, hold_bit, in_bits[0]);
                            bits_v[1] = filter2_bit(filter_mode, in_bits[1], in_bits[2]);
                            bits_v[2] = filter2_bit(filter_mode, in_bits[3], in_bits[4]);
                            bits_v[3] = filter2_bit(filter_mode, in_bits[5], in_bits[6]);
                            count_v = 4'd4;
                            hold_bit_v = in_bits[7];
                        end
                        default: begin
                            count_v = 4'd0;
                        end
                    endcase
                end else begin
                    case (in_count)
                        4'd1: begin
                            hold_valid_v = 1'b1;
                            hold_bit_v = in_bits[0];
                        end
                        4'd2: begin
                            bits_v[0] = filter2_bit(filter_mode, in_bits[0], in_bits[1]);
                            count_v = 4'd1;
                        end
                        4'd4: begin
                            bits_v[0] = filter2_bit(filter_mode, in_bits[0], in_bits[1]);
                            bits_v[1] = filter2_bit(filter_mode, in_bits[2], in_bits[3]);
                            count_v = 4'd2;
                        end
                        4'd8: begin
                            bits_v[0] = filter2_bit(filter_mode, in_bits[0], in_bits[1]);
                            bits_v[1] = filter2_bit(filter_mode, in_bits[2], in_bits[3]);
                            bits_v[2] = filter2_bit(filter_mode, in_bits[4], in_bits[5]);
                            bits_v[3] = filter2_bit(filter_mode, in_bits[6], in_bits[7]);
                            count_v = 4'd4;
                        end
                        default: begin
                            count_v = 4'd0;
                        end
                    endcase
                end
            end

            hold_valid <= hold_valid_v;
            hold_bit <= hold_bit_v;
            out_valid <= (count_v != 4'd0);
            out_bits <= bits_v;
            out_count <= count_v;
        end
    end
endmodule

module hb_decim5_stage (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire        in_valid,
    input  wire [7:0]  in_bits,
    input  wire [3:0]  in_count,
    input  wire [1:0]  filter_mode,
    output reg         out_valid,
    output reg  [7:0]  out_bits,
    output reg  [3:0]  out_count
);
    localparam [1:0] FILTER_PICK_LAST = 2'd0;
    localparam [1:0] FILTER_THRESHOLD = 2'd1;
    localparam [1:0] FILTER_ANY_HIGH  = 2'd2;
    localparam [1:0] FILTER_ALL_HIGH  = 2'd3;

    reg [2:0] grp_count;
    reg [3:0] grp_ones;
    reg       grp_last;
    reg [2:0] grp_count_v;
    reg [3:0] grp_ones_v;
    reg       grp_last_v;
    reg [7:0] bits_v;
    reg [1:0] emit_count;
    reg [1:0] emit_count_v;
    reg [3:0] emit_ones0;
    reg [3:0] emit_ones1;
    reg       emit_pick0;
    reg       emit_pick1;
    reg [3:0] emit_ones0_v;
    reg [3:0] emit_ones1_v;
    reg       emit_pick0_v;
    reg       emit_pick1_v;

    function automatic filter5_bit;
        input [1:0] mode;
        input [3:0] ones;
        input       picked;
        begin
            case (mode)
                FILTER_THRESHOLD: filter5_bit = (ones >= 4'd3);
                FILTER_ANY_HIGH:  filter5_bit = (ones != 4'd0);
                FILTER_ALL_HIGH:  filter5_bit = (ones == 4'd5);
                default:          filter5_bit = picked;
            endcase
        end
    endfunction

    function automatic [3:0] pop2;
        input [1:0] x;
        begin
            pop2 = {3'd0, x[0]} + {3'd0, x[1]};
        end
    endfunction

    function automatic [3:0] pop3;
        input [2:0] x;
        reg [1:0] lo;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            pop3 = {2'd0, lo} + {3'd0, x[2]};
        end
    endfunction

    function automatic [3:0] pop4;
        input [3:0] x;
        reg [1:0] lo;
        reg [1:0] hi;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            hi = {1'b0, x[2]} + {1'b0, x[3]};
            pop4 = {2'd0, lo} + {2'd0, hi};
        end
    endfunction

    function automatic [3:0] pop5;
        input [4:0] x;
        reg [1:0] lo;
        reg [1:0] mid;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            mid = {1'b0, x[2]} + {1'b0, x[3]};
            pop5 = {2'd0, lo} + {2'd0, mid} + {3'd0, x[4]};
        end
    endfunction

    always @(posedge clk) begin
        if (reset || clear) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            grp_last <= 1'b0;
            emit_count <= 2'd0;
            emit_ones0 <= 4'd0;
            emit_ones1 <= 4'd0;
            emit_pick0 <= 1'b0;
            emit_pick1 <= 1'b0;
            out_valid <= 1'b0;
            out_bits <= 8'd0;
            out_count <= 4'd0;
        end else if (!enable) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            grp_last <= 1'b0;
            emit_count <= 2'd0;
            emit_ones0 <= 4'd0;
            emit_ones1 <= 4'd0;
            emit_pick0 <= 1'b0;
            emit_pick1 <= 1'b0;
            out_valid <= in_valid && (in_count != 4'd0);
            out_bits <= in_bits;
            out_count <= in_count;
        end else begin
            bits_v = 8'd0;
            if (emit_count != 2'd0) begin
                bits_v[0] = filter5_bit(filter_mode, emit_ones0, emit_pick0);
            end
            if (emit_count == 2'd2) begin
                bits_v[1] = filter5_bit(filter_mode, emit_ones1, emit_pick1);
            end
            out_valid <= (emit_count != 2'd0);
            out_bits <= bits_v;
            out_count <= {2'd0, emit_count};

            grp_count_v = grp_count;
            grp_ones_v = grp_ones;
            grp_last_v = grp_last;
            emit_count_v = 2'd0;
            emit_ones0_v = 4'd0;
            emit_ones1_v = 4'd0;
            emit_pick0_v = 1'b0;
            emit_pick1_v = 1'b0;

            if (in_valid) begin
                case (in_count)
                    4'd1: begin
                        if (grp_count == 3'd4) begin
                            emit_count_v = 2'd1;
                            emit_ones0_v = grp_ones + {3'd0, in_bits[0]};
                            emit_pick0_v = in_bits[0];
                            grp_count_v = 3'd0;
                            grp_ones_v = 4'd0;
                        end else begin
                            grp_count_v = grp_count + 3'd1;
                            grp_ones_v = grp_ones + {3'd0, in_bits[0]};
                            grp_last_v = in_bits[0];
                        end
                    end
                    4'd2: begin
                        case (grp_count)
                            3'd3: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + pop2(in_bits[1:0]);
                                emit_pick0_v = in_bits[1];
                                grp_count_v = 3'd0;
                                grp_ones_v = 4'd0;
                            end
                            3'd4: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + {3'd0, in_bits[0]};
                                emit_pick0_v = in_bits[0];
                                grp_count_v = 3'd1;
                                grp_ones_v = {3'd0, in_bits[1]};
                                grp_last_v = in_bits[1];
                            end
                            default: begin
                                grp_count_v = grp_count + 3'd2;
                                grp_ones_v = grp_ones + pop2(in_bits[1:0]);
                                grp_last_v = in_bits[1];
                            end
                        endcase
                    end
                    4'd4: begin
                        case (grp_count)
                            3'd0: begin
                                grp_count_v = 3'd4;
                                grp_ones_v = pop4(in_bits[3:0]);
                                grp_last_v = in_bits[3];
                            end
                            3'd1: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + pop4(in_bits[3:0]);
                                emit_pick0_v = in_bits[3];
                                grp_count_v = 3'd0;
                                grp_ones_v = 4'd0;
                            end
                            3'd2: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + pop3(in_bits[2:0]);
                                emit_pick0_v = in_bits[2];
                                grp_count_v = 3'd1;
                                grp_ones_v = {3'd0, in_bits[3]};
                                grp_last_v = in_bits[3];
                            end
                            3'd3: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + pop2(in_bits[1:0]);
                                emit_pick0_v = in_bits[1];
                                grp_count_v = 3'd2;
                                grp_ones_v = pop2(in_bits[3:2]);
                                grp_last_v = in_bits[3];
                            end
                            default: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + {3'd0, in_bits[0]};
                                emit_pick0_v = in_bits[0];
                                grp_count_v = 3'd3;
                                grp_ones_v = pop3(in_bits[3:1]);
                                grp_last_v = in_bits[3];
                            end
                        endcase
                    end
                    4'd8: begin
                        case (grp_count)
                            3'd0: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = pop5(in_bits[4:0]);
                                emit_pick0_v = in_bits[4];
                                grp_count_v = 3'd3;
                                grp_ones_v = pop3(in_bits[7:5]);
                                grp_last_v = in_bits[7];
                            end
                            3'd1: begin
                                emit_count_v = 2'd1;
                                emit_ones0_v = grp_ones + pop4(in_bits[3:0]);
                                emit_pick0_v = in_bits[3];
                                grp_count_v = 3'd4;
                                grp_ones_v = pop4(in_bits[7:4]);
                                grp_last_v = in_bits[7];
                            end
                            3'd2: begin
                                emit_count_v = 2'd2;
                                emit_ones0_v = grp_ones + pop3(in_bits[2:0]);
                                emit_pick0_v = in_bits[2];
                                emit_ones1_v = pop5(in_bits[7:3]);
                                emit_pick1_v = in_bits[7];
                                grp_count_v = 3'd0;
                                grp_ones_v = 4'd0;
                            end
                            3'd3: begin
                                emit_count_v = 2'd2;
                                emit_ones0_v = grp_ones + pop2(in_bits[1:0]);
                                emit_pick0_v = in_bits[1];
                                emit_ones1_v = pop5(in_bits[6:2]);
                                emit_pick1_v = in_bits[6];
                                grp_count_v = 3'd1;
                                grp_ones_v = {3'd0, in_bits[7]};
                                grp_last_v = in_bits[7];
                            end
                            default: begin
                                emit_count_v = 2'd2;
                                emit_ones0_v = grp_ones + {3'd0, in_bits[0]};
                                emit_pick0_v = in_bits[0];
                                emit_ones1_v = pop5(in_bits[5:1]);
                                emit_pick1_v = in_bits[5];
                                grp_count_v = 3'd2;
                                grp_ones_v = pop2(in_bits[7:6]);
                                grp_last_v = in_bits[7];
                            end
                        endcase
                    end
                    default: begin
                        emit_count_v = 2'd0;
                    end
                endcase
            end

            grp_count <= grp_count_v;
            grp_ones <= grp_ones_v;
            grp_last <= grp_last_v;
            emit_count <= emit_count_v;
            emit_ones0 <= emit_ones0_v;
            emit_ones1 <= emit_ones1_v;
            emit_pick0 <= emit_pick0_v;
            emit_pick1 <= emit_pick1_v;
        end
    end
endmodule

module hb_decim5_stage8 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire        in_valid,
    input  wire [7:0]  in_bits,
    input  wire [1:0]  filter_mode,
    output reg         out_valid,
    output reg  [7:0]  out_bits,
    output reg  [3:0]  out_count
);
    localparam [1:0] FILTER_PICK_LAST = 2'd0;
    localparam [1:0] FILTER_THRESHOLD = 2'd1;
    localparam [1:0] FILTER_ANY_HIGH  = 2'd2;
    localparam [1:0] FILTER_ALL_HIGH  = 2'd3;

    reg [2:0] grp_count;
    reg [3:0] grp_ones;
    reg [2:0] grp_count_v;
    reg [3:0] grp_ones_v;
    reg [1:0] emit_count;
    reg [1:0] emit_count_v;
    reg [3:0] emit_ones0;
    reg [3:0] emit_ones1;
    reg       emit_pick0;
    reg       emit_pick1;
    reg [3:0] emit_ones0_v;
    reg [3:0] emit_ones1_v;
    reg       emit_pick0_v;
    reg       emit_pick1_v;
    reg [7:0] bits_v;
    reg       pre_valid;
    reg [7:0] pre_bits;
    reg [3:0] pre_pop5_40;
    reg [3:0] pre_pop4_30;
    reg [3:0] pre_pop3_20;
    reg [3:0] pre_pop2_10;
    reg [3:0] pre_pop3_75;
    reg [3:0] pre_pop4_74;
    reg [3:0] pre_pop5_73;
    reg [3:0] pre_pop5_62;
    reg [3:0] pre_pop5_51;
    reg [3:0] pre_pop2_76;

    function automatic filter5_bit;
        input [1:0] mode;
        input [3:0] ones;
        input       picked;
        begin
            case (mode)
                FILTER_THRESHOLD: filter5_bit = (ones >= 4'd3);
                FILTER_ANY_HIGH:  filter5_bit = (ones != 4'd0);
                FILTER_ALL_HIGH:  filter5_bit = (ones == 4'd5);
                default:          filter5_bit = picked;
            endcase
        end
    endfunction

    function automatic [3:0] pop2;
        input [1:0] x;
        begin
            pop2 = {3'd0, x[0]} + {3'd0, x[1]};
        end
    endfunction

    function automatic [3:0] pop3;
        input [2:0] x;
        reg [1:0] lo;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            pop3 = {2'd0, lo} + {3'd0, x[2]};
        end
    endfunction

    function automatic [3:0] pop4;
        input [3:0] x;
        reg [1:0] lo;
        reg [1:0] hi;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            hi = {1'b0, x[2]} + {1'b0, x[3]};
            pop4 = {2'd0, lo} + {2'd0, hi};
        end
    endfunction

    function automatic [3:0] pop5;
        input [4:0] x;
        reg [1:0] lo;
        reg [1:0] mid;
        begin
            lo = {1'b0, x[0]} + {1'b0, x[1]};
            mid = {1'b0, x[2]} + {1'b0, x[3]};
            pop5 = {2'd0, lo} + {2'd0, mid} + {3'd0, x[4]};
        end
    endfunction

    always @(posedge clk) begin
        if (reset || clear) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            emit_count <= 2'd0;
            emit_ones0 <= 4'd0;
            emit_ones1 <= 4'd0;
            emit_pick0 <= 1'b0;
            emit_pick1 <= 1'b0;
            pre_valid <= 1'b0;
            pre_bits <= 8'd0;
            pre_pop5_40 <= 4'd0;
            pre_pop4_30 <= 4'd0;
            pre_pop3_20 <= 4'd0;
            pre_pop2_10 <= 4'd0;
            pre_pop3_75 <= 4'd0;
            pre_pop4_74 <= 4'd0;
            pre_pop5_73 <= 4'd0;
            pre_pop5_62 <= 4'd0;
            pre_pop5_51 <= 4'd0;
            pre_pop2_76 <= 4'd0;
            out_valid <= 1'b0;
            out_bits <= 8'd0;
            out_count <= 4'd0;
        end else if (!enable) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            emit_count <= 2'd0;
            emit_ones0 <= 4'd0;
            emit_ones1 <= 4'd0;
            emit_pick0 <= 1'b0;
            emit_pick1 <= 1'b0;
            pre_valid <= 1'b0;
            pre_bits <= 8'd0;
            pre_pop5_40 <= 4'd0;
            pre_pop4_30 <= 4'd0;
            pre_pop3_20 <= 4'd0;
            pre_pop2_10 <= 4'd0;
            pre_pop3_75 <= 4'd0;
            pre_pop4_74 <= 4'd0;
            pre_pop5_73 <= 4'd0;
            pre_pop5_62 <= 4'd0;
            pre_pop5_51 <= 4'd0;
            pre_pop2_76 <= 4'd0;
            out_valid <= in_valid;
            out_bits <= in_bits;
            out_count <= in_valid ? 4'd8 : 4'd0;
        end else begin
            bits_v = 8'd0;
            if (emit_count != 2'd0) begin
                bits_v[0] = filter5_bit(filter_mode, emit_ones0, emit_pick0);
            end
            if (emit_count == 2'd2) begin
                bits_v[1] = filter5_bit(filter_mode, emit_ones1, emit_pick1);
            end
            out_valid <= (emit_count != 2'd0);
            out_bits <= bits_v;
            out_count <= {2'd0, emit_count};

            grp_count_v = grp_count;
            grp_ones_v = grp_ones;
            emit_count_v = 2'd0;
            emit_ones0_v = 4'd0;
            emit_ones1_v = 4'd0;
            emit_pick0_v = 1'b0;
            emit_pick1_v = 1'b0;

            if (pre_valid) begin
                case (grp_count)
                    3'd0: begin
                        emit_count_v = 2'd1;
                        emit_ones0_v = pre_pop5_40;
                        emit_pick0_v = pre_bits[4];
                        grp_count_v = 3'd3;
                        grp_ones_v = pre_pop3_75;
                    end
                    3'd1: begin
                        emit_count_v = 2'd1;
                        emit_ones0_v = grp_ones + pre_pop4_30;
                        emit_pick0_v = pre_bits[3];
                        grp_count_v = 3'd4;
                        grp_ones_v = pre_pop4_74;
                    end
                    3'd2: begin
                        emit_count_v = 2'd2;
                        emit_ones0_v = grp_ones + pre_pop3_20;
                        emit_pick0_v = pre_bits[2];
                        emit_ones1_v = pre_pop5_73;
                        emit_pick1_v = pre_bits[7];
                        grp_count_v = 3'd0;
                        grp_ones_v = 4'd0;
                    end
                    3'd3: begin
                        emit_count_v = 2'd2;
                        emit_ones0_v = grp_ones + pre_pop2_10;
                        emit_pick0_v = pre_bits[1];
                        emit_ones1_v = pre_pop5_62;
                        emit_pick1_v = pre_bits[6];
                        grp_count_v = 3'd1;
                        grp_ones_v = {3'd0, pre_bits[7]};
                    end
                    default: begin
                        emit_count_v = 2'd2;
                        emit_ones0_v = grp_ones + {3'd0, pre_bits[0]};
                        emit_pick0_v = pre_bits[0];
                        emit_ones1_v = pre_pop5_51;
                        emit_pick1_v = pre_bits[5];
                        grp_count_v = 3'd2;
                        grp_ones_v = pre_pop2_76;
                    end
                endcase
            end

            grp_count <= grp_count_v;
            grp_ones <= grp_ones_v;
            emit_count <= emit_count_v;
            emit_ones0 <= emit_ones0_v;
            emit_ones1 <= emit_ones1_v;
            emit_pick0 <= emit_pick0_v;
            emit_pick1 <= emit_pick1_v;

            pre_valid <= in_valid;
            if (in_valid) begin
                pre_bits <= in_bits;
                pre_pop5_40 <= pop5(in_bits[4:0]);
                pre_pop4_30 <= pop4(in_bits[3:0]);
                pre_pop3_20 <= pop3(in_bits[2:0]);
                pre_pop2_10 <= pop2(in_bits[1:0]);
                pre_pop3_75 <= pop3(in_bits[7:5]);
                pre_pop4_74 <= pop4(in_bits[7:4]);
                pre_pop5_73 <= pop5(in_bits[7:3]);
                pre_pop5_62 <= pop5(in_bits[6:2]);
                pre_pop5_51 <= pop5(in_bits[5:1]);
                pre_pop2_76 <= pop2(in_bits[7:6]);
            end
        end
    end
endmodule

module hb_decim5_stage2 (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        enable,
    input  wire        in_valid,
    input  wire [7:0]  in_bits,
    input  wire [3:0]  in_count,
    input  wire [1:0]  filter_mode,
    output reg         out_valid,
    output reg  [7:0]  out_bits,
    output reg  [3:0]  out_count
);
    localparam [1:0] FILTER_PICK_LAST = 2'd0;
    localparam [1:0] FILTER_THRESHOLD = 2'd1;
    localparam [1:0] FILTER_ANY_HIGH  = 2'd2;
    localparam [1:0] FILTER_ALL_HIGH  = 2'd3;

    reg [2:0] grp_count;
    reg [3:0] grp_ones;
    reg [2:0] grp_count_v;
    reg [3:0] grp_ones_v;
    reg       emit_valid;
    reg       emit_valid_v;
    reg [3:0] emit_ones;
    reg [3:0] emit_ones_v;
    reg       emit_pick;
    reg       emit_pick_v;
    reg [7:0] bits_v;

    function automatic filter5_bit;
        input [1:0] mode;
        input [3:0] ones;
        input       picked;
        begin
            case (mode)
                FILTER_THRESHOLD: filter5_bit = (ones >= 4'd3);
                FILTER_ANY_HIGH:  filter5_bit = (ones != 4'd0);
                FILTER_ALL_HIGH:  filter5_bit = (ones == 4'd5);
                default:          filter5_bit = picked;
            endcase
        end
    endfunction

    function automatic [3:0] pop2;
        input [1:0] x;
        begin
            pop2 = {3'd0, x[0]} + {3'd0, x[1]};
        end
    endfunction

    always @(posedge clk) begin
        if (reset || clear) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            emit_valid <= 1'b0;
            emit_ones <= 4'd0;
            emit_pick <= 1'b0;
            out_valid <= 1'b0;
            out_bits <= 8'd0;
            out_count <= 4'd0;
        end else if (!enable) begin
            grp_count <= 3'd0;
            grp_ones <= 4'd0;
            emit_valid <= 1'b0;
            emit_ones <= 4'd0;
            emit_pick <= 1'b0;
            out_valid <= in_valid && (in_count != 4'd0);
            out_bits <= in_bits;
            out_count <= in_count;
        end else begin
            bits_v = 8'd0;
            bits_v[0] = filter5_bit(filter_mode, emit_ones, emit_pick);
            out_valid <= emit_valid;
            out_bits <= bits_v;
            out_count <= emit_valid ? 4'd1 : 4'd0;

            grp_count_v = grp_count;
            grp_ones_v = grp_ones;
            emit_valid_v = 1'b0;
            emit_ones_v = 4'd0;
            emit_pick_v = 1'b0;

            if (in_valid) begin
                case (in_count)
                    4'd1: begin
                        if (grp_count == 3'd4) begin
                            emit_valid_v = 1'b1;
                            emit_ones_v = grp_ones + {3'd0, in_bits[0]};
                            emit_pick_v = in_bits[0];
                            grp_count_v = 3'd0;
                            grp_ones_v = 4'd0;
                        end else begin
                            grp_count_v = grp_count + 3'd1;
                            grp_ones_v = grp_ones + {3'd0, in_bits[0]};
                        end
                    end
                    4'd2: begin
                        case (grp_count)
                            3'd3: begin
                                emit_valid_v = 1'b1;
                                emit_ones_v = grp_ones + pop2(in_bits[1:0]);
                                emit_pick_v = in_bits[1];
                                grp_count_v = 3'd0;
                                grp_ones_v = 4'd0;
                            end
                            3'd4: begin
                                emit_valid_v = 1'b1;
                                emit_ones_v = grp_ones + {3'd0, in_bits[0]};
                                emit_pick_v = in_bits[0];
                                grp_count_v = 3'd1;
                                grp_ones_v = {3'd0, in_bits[1]};
                            end
                            default: begin
                                grp_count_v = grp_count + 3'd2;
                                grp_ones_v = grp_ones + pop2(in_bits[1:0]);
                            end
                        endcase
                    end
                    default: begin
                        emit_valid_v = 1'b0;
                    end
                endcase
            end

            grp_count <= grp_count_v;
            grp_ones <= grp_ones_v;
            emit_valid <= emit_valid_v;
            emit_ones <= emit_ones_v;
            emit_pick <= emit_pick_v;
        end
    end
endmodule

module hb_bit_byte_packer (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] in_bits,
    input  wire [3:0] in_count,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [7:0] pack_byte;
    reg [2:0] pack_count;
    reg [7:0] pack_v;
    reg [2:0] count_v;
    reg       valid_v;
    reg [7:0] byte_v;

    always @(posedge clk) begin
        if (reset || clear) begin
            pack_byte <= 8'd0;
            pack_count <= 3'd0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            pack_v = pack_byte;
            count_v = pack_count;
            valid_v = 1'b0;
            byte_v = 8'd0;

            if (in_valid) begin
                case (in_count)
                    4'd8: begin
                        valid_v = 1'b1;
                        byte_v = in_bits;
                        pack_v = 8'd0;
                        count_v = 3'd0;
                    end
                    4'd4: begin
                        case (pack_count)
                            3'd0: begin pack_v = {4'd0, in_bits[3:0]}; count_v = 3'd4; end
                            3'd1: begin pack_v = {3'd0, in_bits[3:0], pack_byte[0]}; count_v = 3'd5; end
                            3'd2: begin pack_v = {2'd0, in_bits[3:0], pack_byte[1:0]}; count_v = 3'd6; end
                            3'd3: begin pack_v = {1'd0, in_bits[3:0], pack_byte[2:0]}; count_v = 3'd7; end
                            3'd4: begin valid_v = 1'b1; byte_v = {in_bits[3:0], pack_byte[3:0]}; pack_v = 8'd0; count_v = 3'd0; end
                            3'd5: begin valid_v = 1'b1; byte_v = {in_bits[2:0], pack_byte[4:0]}; pack_v = {7'd0, in_bits[3]}; count_v = 3'd1; end
                            3'd6: begin valid_v = 1'b1; byte_v = {in_bits[1:0], pack_byte[5:0]}; pack_v = {6'd0, in_bits[3:2]}; count_v = 3'd2; end
                            default: begin valid_v = 1'b1; byte_v = {in_bits[0], pack_byte[6:0]}; pack_v = {5'd0, in_bits[3:1]}; count_v = 3'd3; end
                        endcase
                    end
                    4'd2: begin
                        case (pack_count)
                            3'd0: begin pack_v = {6'd0, in_bits[1:0]}; count_v = 3'd2; end
                            3'd1: begin pack_v = {5'd0, in_bits[1:0], pack_byte[0]}; count_v = 3'd3; end
                            3'd2: begin pack_v = {4'd0, in_bits[1:0], pack_byte[1:0]}; count_v = 3'd4; end
                            3'd3: begin pack_v = {3'd0, in_bits[1:0], pack_byte[2:0]}; count_v = 3'd5; end
                            3'd4: begin pack_v = {2'd0, in_bits[1:0], pack_byte[3:0]}; count_v = 3'd6; end
                            3'd5: begin pack_v = {1'd0, in_bits[1:0], pack_byte[4:0]}; count_v = 3'd7; end
                            3'd6: begin valid_v = 1'b1; byte_v = {in_bits[1:0], pack_byte[5:0]}; pack_v = 8'd0; count_v = 3'd0; end
                            default: begin valid_v = 1'b1; byte_v = {in_bits[0], pack_byte[6:0]}; pack_v = {7'd0, in_bits[1]}; count_v = 3'd1; end
                        endcase
                    end
                    4'd1: begin
                        case (pack_count)
                            3'd0: begin pack_v = {7'd0, in_bits[0]}; count_v = 3'd1; end
                            3'd1: begin pack_v = {6'd0, in_bits[0], pack_byte[0]}; count_v = 3'd2; end
                            3'd2: begin pack_v = {5'd0, in_bits[0], pack_byte[1:0]}; count_v = 3'd3; end
                            3'd3: begin pack_v = {4'd0, in_bits[0], pack_byte[2:0]}; count_v = 3'd4; end
                            3'd4: begin pack_v = {3'd0, in_bits[0], pack_byte[3:0]}; count_v = 3'd5; end
                            3'd5: begin pack_v = {2'd0, in_bits[0], pack_byte[4:0]}; count_v = 3'd6; end
                            3'd6: begin pack_v = {1'd0, in_bits[0], pack_byte[5:0]}; count_v = 3'd7; end
                            default: begin valid_v = 1'b1; byte_v = {in_bits[0], pack_byte[6:0]}; pack_v = 8'd0; count_v = 3'd0; end
                        endcase
                    end
                    default: begin
                        pack_v = pack_byte;
                        count_v = pack_count;
                    end
                endcase
            end

            pack_byte <= pack_v;
            pack_count <= count_v;
            byte_valid <= valid_v;
            byte_out <= byte_v;
        end
    end
endmodule

module hb_sm4ch_decim_lane (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        in_valid,
    input  wire [7:0]  in_byte,

    input  wire        cfg_rate_we,
    input  wire        cfg_thresh_we,
    input  wire        cfg_mode_we,
    input  wire [31:0] cfg_rate_word,
    input  wire [31:0] cfg_thresh_word,
    input  wire [1:0]  cfg_mode_word,
    output wire [31:0] cfg_rate_rdata,
    output wire [31:0] cfg_thresh_rdata,

    output wire        byte_valid,
    output wire [7:0]  byte_out
);
    localparam [1:0] FILTER_PICK_LAST = 2'd0;

    reg [19:0] cfg_decim;
    reg [19:0] cfg_thresh;
    reg [1:0]  cfg_mode;
    reg [2:0]  cfg_pow2;
    reg [2:0]  cfg_pow5;
    wire [5:0] decoded_rate = decode_rate(cfg_rate_word[19:0]);
    wire [19:0] decoded_decim = product_decim(cfg_rate_word[19:0]);

    wire       s0_valid;
    wire [7:0] s0_bits;
    wire [3:0] s0_count;
    wire       s1_valid;
    wire [7:0] s1_bits;
    wire [3:0] s1_count;
    wire       s2_valid;
    wire [7:0] s2_bits;
    wire [3:0] s2_count;
    wire       s3_valid;
    wire [7:0] s3_bits;
    wire [3:0] s3_count;
    wire       s4_valid;
    wire [7:0] s4_bits;
    wire [3:0] s4_count;
    wire       s5_valid;
    wire [7:0] s5_bits;
    wire [3:0] s5_count;
    wire       s6_valid;
    wire [7:0] s6_bits;
    wire [3:0] s6_count;
    wire       s7_valid;
    wire [7:0] s7_bits;
    wire [3:0] s7_count;
    wire       s8_valid;
    wire [7:0] s8_bits;
    wire [3:0] s8_count;
    wire       s9_valid;
    wire [7:0] s9_bits;
    wire [3:0] s9_count;
    wire       s10_valid;
    wire [7:0] s10_bits;
    wire [3:0] s10_count;
    wire       s11_valid;
    wire [7:0] s11_bits;
    wire [3:0] s11_count;

    function automatic [5:0] decode_rate;
        input [19:0] raw_decim;
        reg [19:0] n;
        begin
            n = (raw_decim == 20'd0) ? 20'd1 : raw_decim;
            case (n)
                20'd1:       decode_rate = {3'd0, 3'd0};
                20'd2:       decode_rate = {3'd0, 3'd1};
                20'd4:       decode_rate = {3'd0, 3'd2};
                20'd8:       decode_rate = {3'd0, 3'd3};
                20'd16:      decode_rate = {3'd0, 3'd4};
                20'd32:      decode_rate = {3'd0, 3'd5};
                20'd64:      decode_rate = {3'd0, 3'd6};
                20'd5:       decode_rate = {3'd1, 3'd0};
                20'd10:      decode_rate = {3'd1, 3'd1};
                20'd20:      decode_rate = {3'd1, 3'd2};
                20'd40:      decode_rate = {3'd1, 3'd3};
                20'd80:      decode_rate = {3'd1, 3'd4};
                20'd160:     decode_rate = {3'd1, 3'd5};
                20'd320:     decode_rate = {3'd1, 3'd6};
                20'd25:      decode_rate = {3'd2, 3'd0};
                20'd50:      decode_rate = {3'd2, 3'd1};
                20'd100:     decode_rate = {3'd2, 3'd2};
                20'd200:     decode_rate = {3'd2, 3'd3};
                20'd400:     decode_rate = {3'd2, 3'd4};
                20'd800:     decode_rate = {3'd2, 3'd5};
                20'd1600:    decode_rate = {3'd2, 3'd6};
                20'd125:     decode_rate = {3'd3, 3'd0};
                20'd250:     decode_rate = {3'd3, 3'd1};
                20'd500:     decode_rate = {3'd3, 3'd2};
                20'd1000:    decode_rate = {3'd3, 3'd3};
                20'd2000:    decode_rate = {3'd3, 3'd4};
                20'd4000:    decode_rate = {3'd3, 3'd5};
                20'd8000:    decode_rate = {3'd3, 3'd6};
                20'd625:     decode_rate = {3'd4, 3'd0};
                20'd1250:    decode_rate = {3'd4, 3'd1};
                20'd2500:    decode_rate = {3'd4, 3'd2};
                20'd5000:    decode_rate = {3'd4, 3'd3};
                20'd10000:   decode_rate = {3'd4, 3'd4};
                20'd20000:   decode_rate = {3'd4, 3'd5};
                20'd40000:   decode_rate = {3'd4, 3'd6};
                20'd3125:    decode_rate = {3'd5, 3'd0};
                20'd6250:    decode_rate = {3'd5, 3'd1};
                20'd12500:   decode_rate = {3'd5, 3'd2};
                20'd25000:   decode_rate = {3'd5, 3'd3};
                20'd50000:   decode_rate = {3'd5, 3'd4};
                20'd100000:  decode_rate = {3'd5, 3'd5};
                20'd200000:  decode_rate = {3'd5, 3'd6};
                20'd15625:   decode_rate = {3'd6, 3'd0};
                20'd31250:   decode_rate = {3'd6, 3'd1};
                20'd62500:   decode_rate = {3'd6, 3'd2};
                20'd125000:  decode_rate = {3'd6, 3'd3};
                20'd250000:  decode_rate = {3'd6, 3'd4};
                20'd500000:  decode_rate = {3'd6, 3'd5};
                20'd1000000: decode_rate = {3'd6, 3'd6};
                default:     decode_rate = {3'd0, 3'd0};
            endcase
        end
    endfunction

    function automatic [19:0] product_decim;
        input [19:0] raw_decim;
        begin
            case (decode_rate(raw_decim))
                {3'd0, 3'd0}: product_decim = 20'd1;
                {3'd0, 3'd1}: product_decim = 20'd2;
                {3'd0, 3'd2}: product_decim = 20'd4;
                {3'd0, 3'd3}: product_decim = 20'd8;
                {3'd0, 3'd4}: product_decim = 20'd16;
                {3'd0, 3'd5}: product_decim = 20'd32;
                {3'd0, 3'd6}: product_decim = 20'd64;
                {3'd1, 3'd0}: product_decim = 20'd5;
                {3'd1, 3'd1}: product_decim = 20'd10;
                {3'd1, 3'd2}: product_decim = 20'd20;
                {3'd1, 3'd3}: product_decim = 20'd40;
                {3'd1, 3'd4}: product_decim = 20'd80;
                {3'd1, 3'd5}: product_decim = 20'd160;
                {3'd1, 3'd6}: product_decim = 20'd320;
                {3'd2, 3'd0}: product_decim = 20'd25;
                {3'd2, 3'd1}: product_decim = 20'd50;
                {3'd2, 3'd2}: product_decim = 20'd100;
                {3'd2, 3'd3}: product_decim = 20'd200;
                {3'd2, 3'd4}: product_decim = 20'd400;
                {3'd2, 3'd5}: product_decim = 20'd800;
                {3'd2, 3'd6}: product_decim = 20'd1600;
                {3'd3, 3'd0}: product_decim = 20'd125;
                {3'd3, 3'd1}: product_decim = 20'd250;
                {3'd3, 3'd2}: product_decim = 20'd500;
                {3'd3, 3'd3}: product_decim = 20'd1000;
                {3'd3, 3'd4}: product_decim = 20'd2000;
                {3'd3, 3'd5}: product_decim = 20'd4000;
                {3'd3, 3'd6}: product_decim = 20'd8000;
                {3'd4, 3'd0}: product_decim = 20'd625;
                {3'd4, 3'd1}: product_decim = 20'd1250;
                {3'd4, 3'd2}: product_decim = 20'd2500;
                {3'd4, 3'd3}: product_decim = 20'd5000;
                {3'd4, 3'd4}: product_decim = 20'd10000;
                {3'd4, 3'd5}: product_decim = 20'd20000;
                {3'd4, 3'd6}: product_decim = 20'd40000;
                {3'd5, 3'd0}: product_decim = 20'd3125;
                {3'd5, 3'd1}: product_decim = 20'd6250;
                {3'd5, 3'd2}: product_decim = 20'd12500;
                {3'd5, 3'd3}: product_decim = 20'd25000;
                {3'd5, 3'd4}: product_decim = 20'd50000;
                {3'd5, 3'd5}: product_decim = 20'd100000;
                {3'd5, 3'd6}: product_decim = 20'd200000;
                {3'd6, 3'd0}: product_decim = 20'd15625;
                {3'd6, 3'd1}: product_decim = 20'd31250;
                {3'd6, 3'd2}: product_decim = 20'd62500;
                {3'd6, 3'd3}: product_decim = 20'd125000;
                {3'd6, 3'd4}: product_decim = 20'd250000;
                {3'd6, 3'd5}: product_decim = 20'd500000;
                {3'd6, 3'd6}: product_decim = 20'd1000000;
                default:       product_decim = 20'd1;
            endcase
        end
    endfunction

    assign cfg_rate_rdata = {cfg_thresh[11:0], cfg_decim};
    assign cfg_thresh_rdata = {12'd0, cfg_thresh};

    always @(posedge clk) begin
        if (reset) begin
            cfg_decim <= 20'd1;
            cfg_thresh <= 20'd0;
            cfg_mode <= FILTER_PICK_LAST;
            cfg_pow2 <= 3'd0;
            cfg_pow5 <= 3'd0;
        end else begin
            if (cfg_rate_we) begin
                cfg_decim <= decoded_decim;
                cfg_thresh <= {8'd0, cfg_rate_word[31:20]};
                cfg_pow2 <= decoded_rate[2:0];
                cfg_pow5 <= decoded_rate[5:3];
            end
            if (cfg_thresh_we) begin
                cfg_thresh <= cfg_thresh_word[19:0];
            end
            if (cfg_mode_we) begin
                cfg_mode <= cfg_mode_word;
            end
        end
    end

    hb_decim5_stage8 div5_0 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd1),
        .in_valid(in_valid), .in_bits(in_byte), .filter_mode(cfg_mode),
        .out_valid(s0_valid), .out_bits(s0_bits), .out_count(s0_count));
    hb_decim5_stage2 div5_1 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd2),
        .in_valid(s0_valid), .in_bits(s0_bits), .in_count(s0_count), .filter_mode(cfg_mode),
        .out_valid(s1_valid), .out_bits(s1_bits), .out_count(s1_count));
    hb_decim5_stage2 div5_2 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd3),
        .in_valid(s1_valid), .in_bits(s1_bits), .in_count(s1_count), .filter_mode(cfg_mode),
        .out_valid(s2_valid), .out_bits(s2_bits), .out_count(s2_count));
    hb_decim5_stage2 div5_3 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd4),
        .in_valid(s2_valid), .in_bits(s2_bits), .in_count(s2_count), .filter_mode(cfg_mode),
        .out_valid(s3_valid), .out_bits(s3_bits), .out_count(s3_count));
    hb_decim5_stage2 div5_4 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd5),
        .in_valid(s3_valid), .in_bits(s3_bits), .in_count(s3_count), .filter_mode(cfg_mode),
        .out_valid(s4_valid), .out_bits(s4_bits), .out_count(s4_count));
    hb_decim5_stage2 div5_5 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow5 >= 3'd6),
        .in_valid(s4_valid), .in_bits(s4_bits), .in_count(s4_count), .filter_mode(cfg_mode),
        .out_valid(s5_valid), .out_bits(s5_bits), .out_count(s5_count));

    hb_decim2_stage div2_0 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd1),
        .in_valid(s5_valid), .in_bits(s5_bits), .in_count(s5_count), .filter_mode(cfg_mode),
        .out_valid(s6_valid), .out_bits(s6_bits), .out_count(s6_count));
    hb_decim2_stage div2_1 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd2),
        .in_valid(s6_valid), .in_bits(s6_bits), .in_count(s6_count), .filter_mode(cfg_mode),
        .out_valid(s7_valid), .out_bits(s7_bits), .out_count(s7_count));
    hb_decim2_stage div2_2 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd3),
        .in_valid(s7_valid), .in_bits(s7_bits), .in_count(s7_count), .filter_mode(cfg_mode),
        .out_valid(s8_valid), .out_bits(s8_bits), .out_count(s8_count));
    hb_decim2_stage div2_3 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd4),
        .in_valid(s8_valid), .in_bits(s8_bits), .in_count(s8_count), .filter_mode(cfg_mode),
        .out_valid(s9_valid), .out_bits(s9_bits), .out_count(s9_count));
    hb_decim2_stage div2_4 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd5),
        .in_valid(s9_valid), .in_bits(s9_bits), .in_count(s9_count), .filter_mode(cfg_mode),
        .out_valid(s10_valid), .out_bits(s10_bits), .out_count(s10_count));
    hb_decim2_stage div2_5 (.clk(clk), .reset(reset), .clear(clear), .enable(cfg_pow2 >= 3'd6),
        .in_valid(s10_valid), .in_bits(s10_bits), .in_count(s10_count), .filter_mode(cfg_mode),
        .out_valid(s11_valid), .out_bits(s11_bits), .out_count(s11_count));

    hb_bit_byte_packer packer (
        .clk(clk), .reset(reset), .clear(clear),
        .in_valid(s11_valid), .in_bits(s11_bits), .in_count(s11_count),
        .byte_valid(byte_valid), .byte_out(byte_out)
    );
endmodule

module hb_sm4ch_filter_stat_cm_ring (
    input  wire         clk,
    input  wire         reset,
    input  wire         sm_valid,
    input  wire [127:0] sm_data,

    input  wire         cfg_we,
    input  wire [5:0]   cfg_addr,
    input  wire [31:0]  cfg_wdata,
    output reg  [31:0]  cfg_rdata,

    input  wire [8:0]   dbg_rd_addr,
    output reg  [35:0]  dbg_rd_data,

    output reg  [3:0]   block_done,
    output reg  [7:0]   block_ch0_count,
    output reg  [7:0]   block_ch1_count,
    output reg  [7:0]   block_ch2_count,
    output reg  [7:0]   block_ch3_count,
    output reg  [15:0]  fifo_overflow_count,
    output reg  [15:0]  raw_overflow_count,
    output reg  [15:0]  raw_word_count,
    output reg  [4:0]   fifo_level
);
    reg [35:0] raw_mem [0:511];
    reg [35:0] stat_fifo [0:15];

    reg        in_valid;
    reg [7:0]  in_byte0;
    reg [7:0]  in_byte1;
    reg [7:0]  in_byte2;
    reg [7:0]  in_byte3;

    wire       byte_valid0;
    wire       byte_valid1;
    wire       byte_valid2;
    wire       byte_valid3;
    wire [7:0] byte_out0;
    wire [7:0] byte_out1;
    wire [7:0] byte_out2;
    wire [7:0] byte_out3;
    wire [31:0] cfg_rate0_rdata;
    wire [31:0] cfg_rate1_rdata;
    wire [31:0] cfg_rate2_rdata;
    wire [31:0] cfg_rate3_rdata;
    wire [31:0] cfg_thresh0_rdata;
    wire [31:0] cfg_thresh1_rdata;
    wire [31:0] cfg_thresh2_rdata;
    wire [31:0] cfg_thresh3_rdata;

    reg [7:0]  stat_byte_count0;
    reg [7:0]  stat_byte_count1;
    reg [7:0]  stat_byte_count2;
    reg [7:0]  stat_byte_count3;
    reg [7:0]  stat_prev0;
    reg [7:0]  stat_prev1;
    reg [7:0]  stat_prev2;
    reg [7:0]  stat_prev3;
    reg [7:0]  stat_run_count0;
    reg [7:0]  stat_run_count1;
    reg [7:0]  stat_run_count2;
    reg [7:0]  stat_run_count3;
    reg [3:0]  byte_valid_s;
    reg [7:0]  byte0_s;
    reg [7:0]  byte1_s;
    reg [7:0]  byte2_s;
    reg [7:0]  byte3_s;
    reg [3:0]  byte_valid_v;
    reg [7:0]  byte0_v;
    reg [7:0]  byte1_v;
    reg [7:0]  byte2_v;
    reg [7:0]  byte3_v;
    reg [3:0]  fifo_wr_ptr;
    reg [3:0]  fifo_rd_ptr;
    reg        fifo_rd_valid;
    reg [35:0] fifo_rd_word;

    reg [31:0] cm_pack0;
    reg [31:0] cm_pack1;
    reg [31:0] cm_pack2;
    reg [31:0] cm_pack3;
    reg [1:0]  cm_phase0;
    reg [1:0]  cm_phase1;
    reg [1:0]  cm_phase2;
    reg [1:0]  cm_phase3;
    reg [1:0]  slot0;
    reg [1:0]  slot1;
    reg [1:0]  slot2;
    reg [1:0]  slot3;
    reg [4:0]  word_idx0;
    reg [4:0]  word_idx1;
    reg [4:0]  word_idx2;
    reg [4:0]  word_idx3;

    reg [3:0]  new_valid;
    reg [3:0]  new_last;
    reg [35:0] new_word0;
    reg [35:0] new_word1;
    reg [35:0] new_word2;
    reg [35:0] new_word3;
    reg [8:0]  new_addr0;
    reg [8:0]  new_addr1;
    reg [8:0]  new_addr2;
    reg [8:0]  new_addr3;
    reg [3:0]  pend_valid;
    reg [3:0]  pend_last;
    reg [35:0] pend_word0;
    reg [35:0] pend_word1;
    reg [35:0] pend_word2;
    reg [35:0] pend_word3;
    reg [8:0]  pend_addr0;
    reg [8:0]  pend_addr1;
    reg [8:0]  pend_addr2;
    reg [8:0]  pend_addr3;
    reg        wr_fire;
    reg [1:0]  wr_sel;
    reg [8:0]  wr_addr;
    reg [35:0] wr_data;
    reg        wr_last;
    reg [7:0]  cfg_mode_shadow;

    wire runtime_clear = cfg_we && (cfg_addr == 6'h05) && cfg_wdata[0];

    function automatic [7:0] ch_byte;
        input [127:0] sm;
        input [3:0] ch;
        integer ii;
        begin
            for (ii = 0; ii < 8; ii = ii + 1) begin
                ch_byte[ii] = sm[ii * 16 + ch];
            end
        end
    endfunction

    function automatic [31:0] pack_next;
        input [31:0] old_word;
        input [7:0] byte_in;
        input [1:0] phase;
        begin
            case (phase)
                2'd0: pack_next = {24'd0, byte_in};
                2'd1: pack_next = {16'd0, byte_in, old_word[7:0]};
                2'd2: pack_next = {8'd0, byte_in, old_word[15:0]};
                default: pack_next = {byte_in, old_word[23:0]};
            endcase
        end
    endfunction

    task automatic update_stats;
        inout [7:0] byte_count;
        inout [7:0] prev_byte;
        inout [7:0] run_count;
        input [7:0] cur_byte;
        begin
            if (byte_count == 8'd0) begin
                run_count = 8'd1;
                prev_byte = cur_byte;
            end else begin
                if ((cur_byte != prev_byte) && (run_count != 8'hff)) begin
                    run_count = run_count + 8'd1;
                end
                prev_byte = cur_byte;
            end

            if (byte_count == 8'd127) begin
                byte_count = 8'd0;
            end else begin
                byte_count = byte_count + 8'd1;
            end
        end
    endtask

    hb_sm4ch_decim_lane lane0 (
        .clk(clk), .reset(reset), .clear(runtime_clear), .in_valid(in_valid), .in_byte(in_byte0),
        .cfg_rate_we(cfg_we && (cfg_addr == 6'h00)),
        .cfg_thresh_we(cfg_we && (cfg_addr == 6'h10)),
        .cfg_mode_we(cfg_we && (cfg_addr == 6'h04)),
        .cfg_rate_word(cfg_wdata), .cfg_thresh_word(cfg_wdata), .cfg_mode_word(cfg_wdata[1:0]),
        .cfg_rate_rdata(cfg_rate0_rdata), .cfg_thresh_rdata(cfg_thresh0_rdata),
        .byte_valid(byte_valid0), .byte_out(byte_out0)
    );

    hb_sm4ch_decim_lane lane1 (
        .clk(clk), .reset(reset), .clear(runtime_clear), .in_valid(in_valid), .in_byte(in_byte1),
        .cfg_rate_we(cfg_we && (cfg_addr == 6'h01)),
        .cfg_thresh_we(cfg_we && (cfg_addr == 6'h11)),
        .cfg_mode_we(cfg_we && (cfg_addr == 6'h04)),
        .cfg_rate_word(cfg_wdata), .cfg_thresh_word(cfg_wdata), .cfg_mode_word(cfg_wdata[3:2]),
        .cfg_rate_rdata(cfg_rate1_rdata), .cfg_thresh_rdata(cfg_thresh1_rdata),
        .byte_valid(byte_valid1), .byte_out(byte_out1)
    );

    hb_sm4ch_decim_lane lane2 (
        .clk(clk), .reset(reset), .clear(runtime_clear), .in_valid(in_valid), .in_byte(in_byte2),
        .cfg_rate_we(cfg_we && (cfg_addr == 6'h02)),
        .cfg_thresh_we(cfg_we && (cfg_addr == 6'h12)),
        .cfg_mode_we(cfg_we && (cfg_addr == 6'h04)),
        .cfg_rate_word(cfg_wdata), .cfg_thresh_word(cfg_wdata), .cfg_mode_word(cfg_wdata[5:4]),
        .cfg_rate_rdata(cfg_rate2_rdata), .cfg_thresh_rdata(cfg_thresh2_rdata),
        .byte_valid(byte_valid2), .byte_out(byte_out2)
    );

    hb_sm4ch_decim_lane lane3 (
        .clk(clk), .reset(reset), .clear(runtime_clear), .in_valid(in_valid), .in_byte(in_byte3),
        .cfg_rate_we(cfg_we && (cfg_addr == 6'h03)),
        .cfg_thresh_we(cfg_we && (cfg_addr == 6'h13)),
        .cfg_mode_we(cfg_we && (cfg_addr == 6'h04)),
        .cfg_rate_word(cfg_wdata), .cfg_thresh_word(cfg_wdata), .cfg_mode_word(cfg_wdata[7:6]),
        .cfg_rate_rdata(cfg_rate3_rdata), .cfg_thresh_rdata(cfg_thresh3_rdata),
        .byte_valid(byte_valid3), .byte_out(byte_out3)
    );

    always @* begin
        case (cfg_addr)
            6'h00: cfg_rdata = cfg_rate0_rdata;
            6'h01: cfg_rdata = cfg_rate1_rdata;
            6'h02: cfg_rdata = cfg_rate2_rdata;
            6'h03: cfg_rdata = cfg_rate3_rdata;
            6'h04: cfg_rdata = {24'd0, cfg_mode_shadow};
            6'h05: cfg_rdata = {10'd0, fifo_level, |raw_overflow_count, |fifo_overflow_count,
                                 block_ch3_count[0], block_ch2_count[0],
                                 block_ch1_count[0], block_ch0_count[0],
                                 8'd0};
            6'h08: cfg_rdata = {block_ch3_count, block_ch2_count, block_ch1_count, block_ch0_count};
            6'h09: cfg_rdata = {fifo_overflow_count, raw_overflow_count};
            6'h0a: cfg_rdata = {16'd0, raw_word_count};
            6'h10: cfg_rdata = cfg_thresh0_rdata;
            6'h11: cfg_rdata = cfg_thresh1_rdata;
            6'h12: cfg_rdata = cfg_thresh2_rdata;
            6'h13: cfg_rdata = cfg_thresh3_rdata;
            default: cfg_rdata = 32'd0;
        endcase
    end

    always @(posedge clk) begin
        dbg_rd_data <= raw_mem[dbg_rd_addr];
    end

    always @(posedge clk) begin
        if (reset) begin
            cfg_mode_shadow <= 8'd0;
        end else if (cfg_we && (cfg_addr == 6'h04)) begin
            cfg_mode_shadow <= cfg_wdata[7:0];
        end
    end

    always @(posedge clk) begin
        if (reset || runtime_clear) begin
            in_valid <= 1'b0;
            in_byte0 <= 8'd0;
            in_byte1 <= 8'd0;
            in_byte2 <= 8'd0;
            in_byte3 <= 8'd0;
        end else begin
            in_valid <= sm_valid;
            if (sm_valid) begin
                in_byte0 <= ch_byte(sm_data, 4'd0);
                in_byte1 <= ch_byte(sm_data, 4'd1);
                in_byte2 <= ch_byte(sm_data, 4'd2);
                in_byte3 <= ch_byte(sm_data, 4'd3);
            end
        end
    end

    always @(posedge clk) begin
        if (reset || runtime_clear) begin
            stat_byte_count0 <= 8'd0;
            stat_byte_count1 <= 8'd0;
            stat_byte_count2 <= 8'd0;
            stat_byte_count3 <= 8'd0;
            stat_prev0 <= 8'd0;
            stat_prev1 <= 8'd0;
            stat_prev2 <= 8'd0;
            stat_prev3 <= 8'd0;
            stat_run_count0 <= 8'd0;
            stat_run_count1 <= 8'd0;
            stat_run_count2 <= 8'd0;
            stat_run_count3 <= 8'd0;
            byte_valid_s <= 4'd0;
            byte0_s <= 8'd0;
            byte1_s <= 8'd0;
            byte2_s <= 8'd0;
            byte3_s <= 8'd0;
        end else begin
            byte_valid_v = 4'd0;
            byte0_v = 8'd0;
            byte1_v = 8'd0;
            byte2_v = 8'd0;
            byte3_v = 8'd0;

            if (byte_valid0) begin
                byte_valid_v[0] = 1'b1;
                byte0_v = byte_out0;
                update_stats(stat_byte_count0, stat_prev0, stat_run_count0, byte_out0);
            end

            if (byte_valid1) begin
                byte_valid_v[1] = 1'b1;
                byte1_v = byte_out1;
                update_stats(stat_byte_count1, stat_prev1, stat_run_count1, byte_out1);
            end

            if (byte_valid2) begin
                byte_valid_v[2] = 1'b1;
                byte2_v = byte_out2;
                update_stats(stat_byte_count2, stat_prev2, stat_run_count2, byte_out2);
            end

            if (byte_valid3) begin
                byte_valid_v[3] = 1'b1;
                byte3_v = byte_out3;
                update_stats(stat_byte_count3, stat_prev3, stat_run_count3, byte_out3);
            end

            byte_valid_s <= byte_valid_v;
            byte0_s <= byte0_v;
            byte1_s <= byte1_v;
            byte2_s <= byte2_v;
            byte3_s <= byte3_v;
        end
    end

    always @(posedge clk) begin
        if (reset || runtime_clear) begin
            fifo_wr_ptr <= 4'd0;
            fifo_rd_ptr <= 4'd0;
            fifo_level <= 5'd0;
            fifo_rd_valid <= 1'b0;
            fifo_rd_word <= 36'd0;
            fifo_overflow_count <= 16'd0;
        end else begin
            fifo_rd_valid <= (fifo_level != 5'd0);
            if (fifo_level != 5'd0) begin
                fifo_rd_word <= stat_fifo[fifo_rd_ptr];
                fifo_rd_ptr <= fifo_rd_ptr + 4'd1;
            end else begin
                fifo_rd_word <= 36'd0;
            end

            if (|byte_valid_s) begin
                stat_fifo[fifo_wr_ptr] <= {byte_valid_s, byte3_s, byte2_s, byte1_s, byte0_s};
                fifo_wr_ptr <= fifo_wr_ptr + 4'd1;
            end

            case ({|byte_valid_s, fifo_level != 5'd0})
                2'b10: fifo_level <= fifo_level + 5'd1;
                2'b01: fifo_level <= fifo_level - 5'd1;
                default: fifo_level <= fifo_level;
            endcase
        end
    end

    always @(posedge clk) begin
        if (reset || runtime_clear) begin
            cm_pack0 <= 32'd0;
            cm_pack1 <= 32'd0;
            cm_pack2 <= 32'd0;
            cm_pack3 <= 32'd0;
            cm_phase0 <= 2'd0;
            cm_phase1 <= 2'd0;
            cm_phase2 <= 2'd0;
            cm_phase3 <= 2'd0;
            slot0 <= 2'd0;
            slot1 <= 2'd0;
            slot2 <= 2'd0;
            slot3 <= 2'd0;
            word_idx0 <= 5'd0;
            word_idx1 <= 5'd0;
            word_idx2 <= 5'd0;
            word_idx3 <= 5'd0;
            new_valid <= 4'd0;
            new_last <= 4'd0;
            new_word0 <= 36'd0;
            new_word1 <= 36'd0;
            new_word2 <= 36'd0;
            new_word3 <= 36'd0;
            new_addr0 <= 9'd0;
            new_addr1 <= 9'd0;
            new_addr2 <= 9'd0;
            new_addr3 <= 9'd0;
        end else begin
            new_valid <= 4'd0;
            new_last <= 4'd0;
            if (fifo_rd_valid) begin
                if (fifo_rd_word[32]) begin
                    cm_pack0 <= pack_next(cm_pack0, fifo_rd_word[7:0], cm_phase0);
                    if (cm_phase0 == 2'd3) begin
                        new_valid[0] <= 1'b1;
                        new_word0 <= {4'd0, pack_next(cm_pack0, fifo_rd_word[7:0], cm_phase0)};
                        new_addr0 <= {2'd0, slot0, word_idx0};
                        new_last[0] <= (word_idx0 == 5'd31);
                        word_idx0 <= word_idx0 + 5'd1;
                        if (word_idx0 == 5'd31) begin
                            slot0 <= slot0 + 2'd1;
                        end
                    end
                    cm_phase0 <= cm_phase0 + 2'd1;
                end
                if (fifo_rd_word[33]) begin
                    cm_pack1 <= pack_next(cm_pack1, fifo_rd_word[15:8], cm_phase1);
                    if (cm_phase1 == 2'd3) begin
                        new_valid[1] <= 1'b1;
                        new_word1 <= {4'd1, pack_next(cm_pack1, fifo_rd_word[15:8], cm_phase1)};
                        new_addr1 <= {2'd1, slot1, word_idx1};
                        new_last[1] <= (word_idx1 == 5'd31);
                        word_idx1 <= word_idx1 + 5'd1;
                        if (word_idx1 == 5'd31) begin
                            slot1 <= slot1 + 2'd1;
                        end
                    end
                    cm_phase1 <= cm_phase1 + 2'd1;
                end
                if (fifo_rd_word[34]) begin
                    cm_pack2 <= pack_next(cm_pack2, fifo_rd_word[23:16], cm_phase2);
                    if (cm_phase2 == 2'd3) begin
                        new_valid[2] <= 1'b1;
                        new_word2 <= {4'd2, pack_next(cm_pack2, fifo_rd_word[23:16], cm_phase2)};
                        new_addr2 <= {2'd2, slot2, word_idx2};
                        new_last[2] <= (word_idx2 == 5'd31);
                        word_idx2 <= word_idx2 + 5'd1;
                        if (word_idx2 == 5'd31) begin
                            slot2 <= slot2 + 2'd1;
                        end
                    end
                    cm_phase2 <= cm_phase2 + 2'd1;
                end
                if (fifo_rd_word[35]) begin
                    cm_pack3 <= pack_next(cm_pack3, fifo_rd_word[31:24], cm_phase3);
                    if (cm_phase3 == 2'd3) begin
                        new_valid[3] <= 1'b1;
                        new_word3 <= {4'd3, pack_next(cm_pack3, fifo_rd_word[31:24], cm_phase3)};
                        new_addr3 <= {2'd3, slot3, word_idx3};
                        new_last[3] <= (word_idx3 == 5'd31);
                        word_idx3 <= word_idx3 + 5'd1;
                        if (word_idx3 == 5'd31) begin
                            slot3 <= slot3 + 2'd1;
                        end
                    end
                    cm_phase3 <= cm_phase3 + 2'd1;
                end
            end
        end
    end

    always @* begin
        wr_fire = 1'b0;
        wr_sel = 2'd0;
        wr_addr = pend_addr0;
        wr_data = pend_word0;
        wr_last = pend_last[0];
        if (pend_valid[0]) begin
            wr_fire = 1'b1;
            wr_sel = 2'd0;
            wr_addr = pend_addr0;
            wr_data = pend_word0;
            wr_last = pend_last[0];
        end else if (pend_valid[1]) begin
            wr_fire = 1'b1;
            wr_sel = 2'd1;
            wr_addr = pend_addr1;
            wr_data = pend_word1;
            wr_last = pend_last[1];
        end else if (pend_valid[2]) begin
            wr_fire = 1'b1;
            wr_sel = 2'd2;
            wr_addr = pend_addr2;
            wr_data = pend_word2;
            wr_last = pend_last[2];
        end else if (pend_valid[3]) begin
            wr_fire = 1'b1;
            wr_sel = 2'd3;
            wr_addr = pend_addr3;
            wr_data = pend_word3;
            wr_last = pend_last[3];
        end
    end

    always @(posedge clk) begin
        if (reset || runtime_clear) begin
            pend_valid <= 4'd0;
            pend_last <= 4'd0;
            pend_word0 <= 36'd0;
            pend_word1 <= 36'd0;
            pend_word2 <= 36'd0;
            pend_word3 <= 36'd0;
            pend_addr0 <= 9'd0;
            pend_addr1 <= 9'd0;
            pend_addr2 <= 9'd0;
            pend_addr3 <= 9'd0;
            block_done <= 4'd0;
            block_ch0_count <= 8'd0;
            block_ch1_count <= 8'd0;
            block_ch2_count <= 8'd0;
            block_ch3_count <= 8'd0;
            raw_overflow_count <= 16'd0;
            raw_word_count <= 16'd0;
        end else begin
            block_done <= 4'd0;

            if (wr_fire) begin
                raw_mem[wr_addr] <= wr_data;
                raw_word_count <= raw_word_count + 16'd1;
                if (wr_last) begin
                    block_done[wr_sel] <= 1'b1;
                    case (wr_sel)
                        2'd0: block_ch0_count <= block_ch0_count + 8'd1;
                        2'd1: block_ch1_count <= block_ch1_count + 8'd1;
                        2'd2: block_ch2_count <= block_ch2_count + 8'd1;
                        default: block_ch3_count <= block_ch3_count + 8'd1;
                    endcase
                end
            end

            if (new_valid[0]) begin
                if (!pend_valid[0] || (wr_fire && (wr_sel == 2'd0))) begin
                    pend_valid[0] <= 1'b1;
                    pend_word0 <= new_word0;
                    pend_addr0 <= new_addr0;
                    pend_last[0] <= new_last[0];
                end else begin
                    raw_overflow_count <= raw_overflow_count + 16'd1;
                end
            end else if (wr_fire && (wr_sel == 2'd0)) begin
                pend_valid[0] <= 1'b0;
            end

            if (new_valid[1]) begin
                if (!pend_valid[1] || (wr_fire && (wr_sel == 2'd1))) begin
                    pend_valid[1] <= 1'b1;
                    pend_word1 <= new_word1;
                    pend_addr1 <= new_addr1;
                    pend_last[1] <= new_last[1];
                end else begin
                    raw_overflow_count <= raw_overflow_count + 16'd1;
                end
            end else if (wr_fire && (wr_sel == 2'd1)) begin
                pend_valid[1] <= 1'b0;
            end

            if (new_valid[2]) begin
                if (!pend_valid[2] || (wr_fire && (wr_sel == 2'd2))) begin
                    pend_valid[2] <= 1'b1;
                    pend_word2 <= new_word2;
                    pend_addr2 <= new_addr2;
                    pend_last[2] <= new_last[2];
                end else begin
                    raw_overflow_count <= raw_overflow_count + 16'd1;
                end
            end else if (wr_fire && (wr_sel == 2'd2)) begin
                pend_valid[2] <= 1'b0;
            end

            if (new_valid[3]) begin
                if (!pend_valid[3] || (wr_fire && (wr_sel == 2'd3))) begin
                    pend_valid[3] <= 1'b1;
                    pend_word3 <= new_word3;
                    pend_addr3 <= new_addr3;
                    pend_last[3] <= new_last[3];
                end else begin
                    raw_overflow_count <= raw_overflow_count + 16'd1;
                end
            end else if (wr_fire && (wr_sel == 2'd3)) begin
                pend_valid[3] <= 1'b0;
            end
        end
    end
endmodule

module hb_sm4ch_filter_stat_cm_ring_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    output wire [3:0] status
);
    reg [15:0] sample_base;
    reg [127:0] sm_data;
    wire reset = !reset_n;
    wire [35:0] dbg_rd_data;
    wire [31:0] cfg_rdata;
    wire [3:0] block_done;
    wire [7:0] block_ch0_count;
    wire [7:0] block_ch1_count;
    wire [7:0] block_ch2_count;
    wire [7:0] block_ch3_count;
    wire [15:0] fifo_overflow_count;
    wire [15:0] raw_overflow_count;
    wire [15:0] raw_word_count;
    wire [4:0] fifo_level;
    reg [8:0] dbg_rd_addr;
    reg [15:0] checksum;
    reg [3:0] status_r;
    reg [3:0] cfg_state;
    reg cfg_we;
    reg [5:0] cfg_addr;
    reg [31:0] cfg_wdata;
    reg capture_enable;

    integer si;
    integer ch;
    reg [15:0] sample_word;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            sample_base <= 16'd0;
            sm_data <= 128'd0;
            dbg_rd_addr <= 9'd0;
            checksum <= 16'd0;
            status_r <= 4'd0;
            cfg_state <= 4'd0;
            cfg_we <= 1'b0;
            cfg_addr <= 6'd0;
            cfg_wdata <= 32'd0;
            capture_enable <= 1'b0;
        end else begin
            cfg_we <= 1'b0;
            case (cfg_state)
                4'd0: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h00;
                    cfg_wdata <= {12'd0, 20'd1};
                    cfg_state <= 4'd1;
                end
                4'd1: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h01;
                    cfg_wdata <= {12'd0, 20'd5};
                    cfg_state <= 4'd2;
                end
                4'd2: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h02;
                    cfg_wdata <= {12'd0, 20'd10};
                    cfg_state <= 4'd3;
                end
                4'd3: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h03;
                    cfg_wdata <= {12'd0, 20'd20};
                    cfg_state <= 4'd4;
                end
                4'd4: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h04;
                    cfg_wdata <= {24'd0, 2'd1, 2'd1, 2'd1, 2'd0};
                    cfg_state <= 4'd5;
                end
                4'd5: begin
                    cfg_we <= 1'b1;
                    cfg_addr <= 6'h05;
                    cfg_wdata <= 32'd1;
                    cfg_state <= 4'd6;
                end
                default: begin
                    capture_enable <= 1'b1;
                end
            endcase

            for (si = 0; si < 8; si = si + 1) begin
                sample_word = sample_base + si[15:0];
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    sm_data[si * 16 + ch] <= sample_word[ch] ^ sample_word[4] ^ ch[0];
                end
            end
            sample_base <= sample_base + 16'd8;
            dbg_rd_addr <= dbg_rd_addr + 9'd1;
            checksum <= checksum ^ dbg_rd_data[15:0] ^ dbg_rd_data[31:16] ^
                        {12'd0, dbg_rd_data[35:32]} ^ cfg_rdata[15:0];
            status_r <= {
                checksum[0] ^ raw_word_count[0],
                ^block_done ^ block_ch0_count[0] ^ block_ch1_count[0],
                fifo_level[0] ^ block_ch2_count[0] ^ block_ch3_count[0],
                |fifo_overflow_count ^ |raw_overflow_count
            };
        end
    end

    hb_sm4ch_filter_stat_cm_ring dut (
        .clk(clk),
        .reset(reset),
        .sm_valid(capture_enable),
        .sm_data(sm_data),
        .cfg_we(cfg_we),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .cfg_rdata(cfg_rdata),
        .dbg_rd_addr(dbg_rd_addr),
        .dbg_rd_data(dbg_rd_data),
        .block_done(block_done),
        .block_ch0_count(block_ch0_count),
        .block_ch1_count(block_ch1_count),
        .block_ch2_count(block_ch2_count),
        .block_ch3_count(block_ch3_count),
        .fifo_overflow_count(fifo_overflow_count),
        .raw_overflow_count(raw_overflow_count),
        .raw_word_count(raw_word_count),
        .fifo_level(fifo_level)
    );

    assign status = status_r;
endmodule

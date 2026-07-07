`timescale 1ns/1ps

/*
 * R800/R640 frontend using predivide-to-8x plus fixed majority8.
 *
 * For filter_N >= 8:
 *   tap_stride = filter_N / 8
 *   one shared 4ch group predivider selects 8 taps per output bit
 *   each channel runs a small fixed majority8 accumulator.
 *
 * filter_N = 1/2/4 keep direct fixed fast paths for the highest rates.
 */

module hb_prediv8_filter_lane_shared (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire [1:0]  mode,
    input  wire        in_valid,
    input  wire [7:0]  in_byte,
    input  wire [7:0]  tap_mask,
    input  wire [7:0]  take_mask,
    input  wire [7:0]  carry_mask,
    input  wire        window_done,
    output reg         byte_valid,
    output reg  [7:0]  byte_out
);
    localparam [1:0] MODE_FAST1 = 2'd0;
    localparam [1:0] MODE_FAST2 = 2'd1;
    localparam [1:0] MODE_FAST4 = 2'd2;
    localparam [1:0] MODE_PRE8  = 2'd3;

    reg        sample_valid_q;
    reg [7:0]  sample_byte_q;
    reg [7:0]  sample_tap_mask_q;
    reg [7:0]  sample_take_mask_q;
    reg [7:0]  sample_carry_mask_q;
    reg        sample_window_done_q;
    reg        proc_valid_q;
    reg        proc_window_done_q;
    reg [3:0]  proc_tap_sum_q;
    reg [3:0]  proc_take_sum_q;
    reg [3:0]  proc_carry_sum_q;

    reg [3:0]  maj_ones_q;
    reg [7:0]  pack_q;
    reg [2:0]  pack_count_q;
    reg [3:0]  fast2_half_q;
    reg        fast2_half_valid_q;
    reg [5:0]  fast4_pack_q;
    reg [1:0]  fast4_count_q;

    reg [3:0]  fast2_bits_v;
    reg [1:0]  fast4_bits_v;
    reg [4:0]  done_sum_v;
    reg [3:0]  carry_sum_v;
    reg [3:0]  accum_sum_v;
    reg        emit_bit_valid_v;
    reg        emit_bit_v;

    function [3:0] pop4;
        input [3:0] bits;
        reg [1:0] s01;
        reg [1:0] s23;
        begin
            s01 = {1'b0, bits[0]} + {1'b0, bits[1]};
            s23 = {1'b0, bits[2]} + {1'b0, bits[3]};
            pop4 = {2'd0, s01} + {2'd0, s23};
        end
    endfunction

    function [3:0] pop8;
        input [7:0] bits;
        begin
            pop8 = pop4(bits[3:0]) + pop4(bits[7:4]);
        end
    endfunction

    function majority2;
        input [1:0] bits;
        begin
            majority2 = bits[0] & bits[1];
        end
    endfunction

    function majority4;
        input [3:0] bits;
        begin
            majority4 = (pop4(bits) >= 4'd3);
        end
    endfunction

    initial begin
        sample_valid_q = 1'b0;
        sample_byte_q = 8'd0;
        sample_tap_mask_q = 8'd0;
        sample_take_mask_q = 8'd0;
        sample_carry_mask_q = 8'd0;
        sample_window_done_q = 1'b0;
        proc_valid_q = 1'b0;
        proc_window_done_q = 1'b0;
        proc_tap_sum_q = 4'd0;
        proc_take_sum_q = 4'd0;
        proc_carry_sum_q = 4'd0;
        maj_ones_q = 4'd0;
        pack_q = 8'd0;
        pack_count_q = 3'd0;
        fast2_half_q = 4'd0;
        fast2_half_valid_q = 1'b0;
        fast4_pack_q = 6'd0;
        fast4_count_q = 2'd0;
        byte_valid = 1'b0;
        byte_out = 8'd0;
    end

    always @(posedge clk) begin
        if (reset || clear) begin
            sample_valid_q <= 1'b0;
            sample_byte_q <= 8'd0;
            sample_tap_mask_q <= 8'd0;
            sample_take_mask_q <= 8'd0;
            sample_carry_mask_q <= 8'd0;
            sample_window_done_q <= 1'b0;
            proc_valid_q <= 1'b0;
            proc_window_done_q <= 1'b0;
            proc_tap_sum_q <= 4'd0;
            proc_take_sum_q <= 4'd0;
            proc_carry_sum_q <= 4'd0;
            maj_ones_q <= 4'd0;
            pack_q <= 8'd0;
            pack_count_q <= 3'd0;
            fast2_half_q <= 4'd0;
            fast2_half_valid_q <= 1'b0;
            fast4_pack_q <= 6'd0;
            fast4_count_q <= 2'd0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            emit_bit_valid_v = 1'b0;
            emit_bit_v = 1'b0;

            sample_valid_q <= in_valid;
            if (in_valid) begin
                sample_byte_q <= in_byte;
                sample_tap_mask_q <= tap_mask;
                sample_take_mask_q <= take_mask;
                sample_carry_mask_q <= carry_mask;
                sample_window_done_q <= window_done;
            end

            proc_valid_q <= sample_valid_q && (mode == MODE_PRE8);
            if (sample_valid_q && (mode == MODE_PRE8)) begin
                proc_window_done_q <= sample_window_done_q;
                proc_tap_sum_q <= pop8(sample_byte_q & sample_tap_mask_q);
                proc_take_sum_q <= pop8(sample_byte_q & sample_take_mask_q);
                proc_carry_sum_q <= pop8(sample_byte_q & sample_carry_mask_q);
            end

            if (sample_valid_q && (mode != MODE_PRE8)) begin
                case (mode)
                    MODE_FAST1: begin
                        byte_out <= sample_byte_q;
                        byte_valid <= 1'b1;
                    end

                    MODE_FAST2: begin
                        fast2_bits_v = {
                            majority2(sample_byte_q[7:6]),
                            majority2(sample_byte_q[5:4]),
                            majority2(sample_byte_q[3:2]),
                            majority2(sample_byte_q[1:0])
                        };
                        if (fast2_half_valid_q) begin
                            byte_out <= {fast2_bits_v, fast2_half_q};
                            byte_valid <= 1'b1;
                            fast2_half_valid_q <= 1'b0;
                        end else begin
                            fast2_half_q <= fast2_bits_v;
                            fast2_half_valid_q <= 1'b1;
                        end
                    end

                    MODE_FAST4: begin
                        fast4_bits_v = {
                            majority4(sample_byte_q[7:4]),
                            majority4(sample_byte_q[3:0])
                        };
                        case (fast4_count_q)
                            2'd0: begin
                                fast4_pack_q[1:0] <= fast4_bits_v;
                                fast4_count_q <= 2'd1;
                            end
                            2'd1: begin
                                fast4_pack_q[3:2] <= fast4_bits_v;
                                fast4_count_q <= 2'd2;
                            end
                            2'd2: begin
                                fast4_pack_q[5:4] <= fast4_bits_v;
                                fast4_count_q <= 2'd3;
                            end
                            default: begin
                                byte_out <= {fast4_bits_v[1], fast4_bits_v[0], fast4_pack_q};
                                byte_valid <= 1'b1;
                                fast4_count_q <= 2'd0;
                            end
                        endcase
                    end

                    default: begin
                    end
                endcase
            end

            if (proc_valid_q) begin
                if (proc_window_done_q) begin
                    done_sum_v = {1'b0, maj_ones_q} +
                                 {1'b0, proc_take_sum_q};
                    carry_sum_v = proc_carry_sum_q;
                    maj_ones_q <= carry_sum_v;
                    emit_bit_valid_v = 1'b1;
                    emit_bit_v = (done_sum_v >= 5'd5);
                end else begin
                    accum_sum_v = maj_ones_q + proc_tap_sum_q;
                    maj_ones_q <= accum_sum_v;
                end

                if (emit_bit_valid_v) begin
                    if (pack_count_q == 3'd7) begin
                        byte_out <= {emit_bit_v, pack_q[6:0]};
                        byte_valid <= 1'b1;
                        pack_q <= 8'd0;
                        pack_count_q <= 3'd0;
                    end else begin
                        pack_q[pack_count_q] <= emit_bit_v;
                        pack_count_q <= pack_count_q + 3'd1;
                    end
                end
            end
        end
    end
endmodule

module hb_prediv8_rate_filter_group4 #(
    parameter integer FILTER_N_INIT = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        cfg_we,
    input  wire [16:0] cfg_filter_n,
    input  wire        in_valid,
    input  wire [7:0]  in_ch0,
    input  wire [7:0]  in_ch1,
    input  wire [7:0]  in_ch2,
    input  wire [7:0]  in_ch3,
    output wire [3:0]  byte_valid,
    output wire [7:0]  byte_ch0,
    output wire [7:0]  byte_ch1,
    output wire [7:0]  byte_ch2,
    output wire [7:0]  byte_ch3,
    output reg  [16:0] active_filter_n
);
    localparam [1:0] MODE_FAST1 = 2'd0;
    localparam [1:0] MODE_FAST2 = 2'd1;
    localparam [1:0] MODE_FAST4 = 2'd2;
    localparam [1:0] MODE_PRE8  = 2'd3;
    localparam [2:0] STRIDE_1   = 3'd0;
    localparam [2:0] STRIDE_2   = 3'd1;
    localparam [2:0] STRIDE_4   = 3'd2;
    localparam [2:0] STRIDE_5   = 3'd3;
    localparam [2:0] STRIDE_GE8 = 3'd4;
    localparam [16:0] INIT_FILTER_N = FILTER_N_INIT;

    reg [1:0]  cfg_mode_q;
    reg [13:0] cfg_stride_q;
    reg [2:0]  cfg_stride_kind_q;
    reg [2:0]  phase5_q;
    reg [13:0] ge8_rem_q;
    reg [3:0]  maj_count_q;
    reg        in_valid_q;
    reg [7:0]  in_ch0_q;
    reg [7:0]  in_ch1_q;
    reg [7:0]  in_ch2_q;
    reg [7:0]  in_ch3_q;
    reg [7:0]  tap_mask_q;
    reg [7:0]  take_mask_q;
    reg [7:0]  carry_mask_q;
    reg        window_done_q;

    reg [16:0] norm_n_v;
    reg [1:0]  mode_v;
    reg [13:0] stride_v;
    reg [2:0]  stride_kind_v;

    wire       pre8_mode = (cfg_mode_q == MODE_PRE8);
    wire       pre8_fire = in_valid && pre8_mode;
    wire       stride1_active = pre8_mode && (cfg_stride_kind_q == STRIDE_1);
    wire       stride2_active = pre8_mode && (cfg_stride_kind_q == STRIDE_2);
    wire       stride4_active = pre8_mode && (cfg_stride_kind_q == STRIDE_4);
    wire       stride5_active = pre8_mode && (cfg_stride_kind_q == STRIDE_5);
    wire       ge8_active = pre8_mode && (cfg_stride_kind_q == STRIDE_GE8);
    wire [14:0] stride5_calc = stride5_taps(phase5_q);
    wire [2:0]  phase5_next_now = stride5_calc[14:12];
    wire [3:0]  stride5_count_now = stride5_calc[11:8];
    wire [7:0]  stride5_mask_now = stride5_calc[7:0];
    wire        ge8_tap_now = ge8_active &&
                              (ge8_rem_q != 14'd0) &&
                              (ge8_rem_q <= 14'd8);
    wire [7:0]  ge8_mask_now = ge8_tap_now ?
                                ge8_onehot(ge8_rem_q[2:0]) :
                                8'd0;
    wire [3:0]  ge8_count_now = ge8_tap_now ? 4'd1 : 4'd0;
    wire [13:0] ge8_used_after_tap_now = 14'd8 - ge8_rem_q;
    wire [13:0] ge8_rem_next_now = ge8_tap_now ?
                                    (cfg_stride_q - ge8_used_after_tap_now) :
                                    (ge8_rem_q - 14'd8);
    wire [7:0]  tap_mask_now = stride1_active ? 8'hff :
                                stride2_active ? 8'haa :
                                stride4_active ? 8'h88 :
                                stride5_active ? stride5_mask_now :
                                ge8_mask_now;
    wire [3:0]  tap_count_now = stride1_active ? 4'd8 :
                                 stride2_active ? 4'd4 :
                                 stride4_active ? 4'd2 :
                                 stride5_active ? stride5_count_now :
                                 ge8_count_now;
    wire [4:0]  maj_total_now = {1'b0, maj_count_q} + {1'b0, tap_count_now};
    wire [4:0]  maj_after_done_now = maj_total_now - 5'd8;
    wire        ge8_window_done_now = ge8_tap_now && (maj_count_q == 4'd7);
    wire        generic_window_done_now = pre8_mode &&
                                           !ge8_active &&
                                           (tap_count_now != 4'd0) &&
                                           (maj_total_now >= 5'd8);
    wire        window_done_now = ge8_active ?
                                  ge8_window_done_now :
                                  generic_window_done_now;
    wire        stride5_split_now = generic_window_done_now &&
                                    (cfg_stride_kind_q == STRIDE_5) &&
                                    (tap_count_now == 4'd2) &&
                                    (maj_count_q == 4'd7);
    wire [7:0]  take_mask_now = window_done_now ?
                                 (ge8_active ?
                                  ge8_mask_now :
                                  (stride5_split_now ?
                                  stride5_first_mask(phase5_q) :
                                  tap_mask_now)) :
                                 8'd0;
    wire [7:0]  carry_mask_now = stride5_split_now ?
                                  stride5_second_mask(phase5_q) :
                                  8'd0;
    wire [3:0]  maj_count_next_now = window_done_now ?
                                     maj_after_done_now[3:0] :
                                     maj_total_now[3:0];
    wire [3:0]  ge8_maj_count_next_now = !ge8_tap_now ?
                                          maj_count_q :
                                          (ge8_window_done_now ?
                                           4'd0 :
                                           (maj_count_q + 4'd1));
    wire        lane_clear = clear | cfg_we;

    function [7:0] ge8_onehot;
        input [2:0] rem_low;
        begin
            case (rem_low)
                3'd1: ge8_onehot = 8'h01;
                3'd2: ge8_onehot = 8'h02;
                3'd3: ge8_onehot = 8'h04;
                3'd4: ge8_onehot = 8'h08;
                3'd5: ge8_onehot = 8'h10;
                3'd6: ge8_onehot = 8'h20;
                3'd7: ge8_onehot = 8'h40;
                default: ge8_onehot = 8'h80;
            endcase
        end
    endfunction

    function [14:0] stride5_taps;
        input [2:0] phase;
        begin
            case (phase)
                3'd0: stride5_taps = {3'd3, 4'd1, 8'h10};
                3'd1: stride5_taps = {3'd4, 4'd1, 8'h08};
                3'd2: stride5_taps = {3'd0, 4'd2, 8'h84};
                3'd3: stride5_taps = {3'd1, 4'd2, 8'h42};
                default: stride5_taps = {3'd2, 4'd2, 8'h21};
            endcase
        end
    endfunction

    function [7:0] stride5_first_mask;
        input [2:0] phase;
        begin
            case (phase)
                3'd2: stride5_first_mask = 8'h04;
                3'd3: stride5_first_mask = 8'h02;
                default: stride5_first_mask = 8'h01;
            endcase
        end
    endfunction

    function [7:0] stride5_second_mask;
        input [2:0] phase;
        begin
            case (phase)
                3'd2: stride5_second_mask = 8'h80;
                3'd3: stride5_second_mask = 8'h40;
                default: stride5_second_mask = 8'h20;
            endcase
        end
    endfunction

    function [16:0] normalize_filter_n;
        input [16:0] raw_n;
        reg [13:0] stride_tmp;
        begin
            stride_tmp = raw_n[16:3];
            if (raw_n == 17'd0) begin
                normalize_filter_n = 17'd1;
            end else if ((raw_n == 17'd1) ||
                         (raw_n == 17'd2) ||
                         (raw_n == 17'd4)) begin
                normalize_filter_n = raw_n;
            end else if ((raw_n[2:0] == 3'b000) &&
                         ((stride_tmp == 14'd1) ||
                          (stride_tmp == 14'd2) ||
                          (stride_tmp == 14'd4) ||
                          (stride_tmp == 14'd5) ||
                          (stride_tmp >= 14'd8)) &&
                         (raw_n <= 17'd80000)) begin
                normalize_filter_n = raw_n;
            end else begin
                normalize_filter_n = 17'd8;
            end
        end
    endfunction

    function [1:0] mode_from_filter_n;
        input [16:0] n;
        begin
            case (n)
                17'd1: mode_from_filter_n = MODE_FAST1;
                17'd2: mode_from_filter_n = MODE_FAST2;
                17'd4: mode_from_filter_n = MODE_FAST4;
                default: mode_from_filter_n = MODE_PRE8;
            endcase
        end
    endfunction

    function [13:0] stride_from_filter_n;
        input [16:0] n;
        begin
            if (n <= 17'd8) begin
                stride_from_filter_n = 14'd1;
            end else begin
                stride_from_filter_n = n[16:3];
            end
        end
    endfunction

    function [2:0] stride_kind_from_stride;
        input [13:0] stride;
        begin
            case (stride)
                14'd1: stride_kind_from_stride = STRIDE_1;
                14'd2: stride_kind_from_stride = STRIDE_2;
                14'd4: stride_kind_from_stride = STRIDE_4;
                14'd5: stride_kind_from_stride = STRIDE_5;
                default: stride_kind_from_stride = STRIDE_GE8;
            endcase
        end
    endfunction

    task load_filter_config;
        input [16:0] raw_n;
        begin
            norm_n_v = normalize_filter_n(raw_n);
            mode_v = mode_from_filter_n(norm_n_v);
            stride_v = stride_from_filter_n(norm_n_v);
            stride_kind_v = stride_kind_from_stride(stride_v);
            active_filter_n <= norm_n_v;
            cfg_mode_q <= mode_v;
            cfg_stride_q <= stride_v;
            cfg_stride_kind_q <= stride_kind_v;
        end
    endtask

    initial begin
        active_filter_n = normalize_filter_n(INIT_FILTER_N);
        cfg_mode_q = mode_from_filter_n(active_filter_n);
        cfg_stride_q = stride_from_filter_n(active_filter_n);
        cfg_stride_kind_q = stride_kind_from_stride(cfg_stride_q);
        phase5_q = 3'd0;
        ge8_rem_q = cfg_stride_q;
        maj_count_q = 4'd0;
        in_valid_q = 1'b0;
        in_ch0_q = 8'd0;
        in_ch1_q = 8'd0;
        in_ch2_q = 8'd0;
        in_ch3_q = 8'd0;
        tap_mask_q = 8'd0;
        take_mask_q = 8'd0;
        carry_mask_q = 8'd0;
        window_done_q = 1'b0;
    end

    always @(posedge clk) begin
        if (reset) begin
            load_filter_config(INIT_FILTER_N);
            phase5_q <= 3'd0;
            ge8_rem_q <= stride_v;
            maj_count_q <= 4'd0;
            in_valid_q <= 1'b0;
            in_ch0_q <= 8'd0;
            in_ch1_q <= 8'd0;
            in_ch2_q <= 8'd0;
            in_ch3_q <= 8'd0;
            tap_mask_q <= 8'd0;
            take_mask_q <= 8'd0;
            carry_mask_q <= 8'd0;
            window_done_q <= 1'b0;
        end else if (clear) begin
            phase5_q <= 3'd0;
            ge8_rem_q <= cfg_stride_q;
            maj_count_q <= 4'd0;
            in_valid_q <= 1'b0;
            tap_mask_q <= 8'd0;
            take_mask_q <= 8'd0;
            carry_mask_q <= 8'd0;
            window_done_q <= 1'b0;
        end else if (cfg_we) begin
            load_filter_config(cfg_filter_n);
            phase5_q <= 3'd0;
            ge8_rem_q <= stride_v;
            maj_count_q <= 4'd0;
            in_valid_q <= 1'b0;
            tap_mask_q <= 8'd0;
            take_mask_q <= 8'd0;
            carry_mask_q <= 8'd0;
            window_done_q <= 1'b0;
        end else begin
            in_valid_q <= in_valid;
            if (in_valid) begin
                in_ch0_q <= in_ch0;
                in_ch1_q <= in_ch1;
                in_ch2_q <= in_ch2;
                in_ch3_q <= in_ch3;
            end

            if (in_valid) begin
                tap_mask_q <= tap_mask_now;
                take_mask_q <= take_mask_now;
                carry_mask_q <= carry_mask_now;
                window_done_q <= window_done_now;
            end

            if (pre8_fire) begin
                if (stride5_active) begin
                    phase5_q <= phase5_next_now;
                end
                if (ge8_active) begin
                    ge8_rem_q <= ge8_rem_next_now;
                end
                maj_count_q <= ge8_active ?
                               ge8_maj_count_next_now :
                               maj_count_next_now;
            end
        end
    end

    hb_prediv8_filter_lane_shared ch0 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .in_valid(in_valid_q), .in_byte(in_ch0_q),
        .tap_mask(tap_mask_q), .take_mask(take_mask_q),
        .carry_mask(carry_mask_q), .window_done(window_done_q),
        .byte_valid(byte_valid[0]), .byte_out(byte_ch0)
    );

    hb_prediv8_filter_lane_shared ch1 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .in_valid(in_valid_q), .in_byte(in_ch1_q),
        .tap_mask(tap_mask_q), .take_mask(take_mask_q),
        .carry_mask(carry_mask_q), .window_done(window_done_q),
        .byte_valid(byte_valid[1]), .byte_out(byte_ch1)
    );

    hb_prediv8_filter_lane_shared ch2 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .in_valid(in_valid_q), .in_byte(in_ch2_q),
        .tap_mask(tap_mask_q), .take_mask(take_mask_q),
        .carry_mask(carry_mask_q), .window_done(window_done_q),
        .byte_valid(byte_valid[2]), .byte_out(byte_ch2)
    );

    hb_prediv8_filter_lane_shared ch3 (
        .clk(clk), .reset(reset), .clear(lane_clear),
        .mode(cfg_mode_q), .in_valid(in_valid_q), .in_byte(in_ch3_q),
        .tap_mask(tap_mask_q), .take_mask(take_mask_q),
        .carry_mask(carry_mask_q), .window_done(window_done_q),
        .byte_valid(byte_valid[3]), .byte_out(byte_ch3)
    );
endmodule

module hb_frontend_ring_group4_prediv8 #(
    parameter [1:0] GROUP_ID = 2'd0,
    parameter integer FILTER_DIV = 1
) (
    input  wire        fclk,
    input  wire        pclk,
    input  wire        reset,
    input  wire        cfg_filter_we,
    input  wire [16:0] cfg_filter_n,
    input  wire [3:0]  la_din_p,
    input  wire [3:0]  la_ref_n,
    output reg  [15:0] block_count,
    output reg  [31:0] digest,
    output wire [16:0] active_filter_n,
    output wire        raw_tap
);
    wire [31:0] ides_bytes;
    wire [3:0]  filtered_byte_valid;
    wire [7:0]  filtered_byte_ch0;
    wire [7:0]  filtered_byte_ch1;
    wire [7:0]  filtered_byte_ch2;
    wire [7:0]  filtered_byte_ch3;

    wire        word_valid = (filtered_byte_valid == 4'hf);
    wire [31:0] word_data = {filtered_byte_ch3, filtered_byte_ch2,
                             filtered_byte_ch1, filtered_byte_ch0};
    reg [3:0] warmup_count;
    reg       warmup_done;

    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_ides_lane
            hb_tlvds_ides8_1bit ides8_1bit (
                .din_p(la_din_p[lane]),
                .ref_n(la_ref_n[lane]),
                .fclk(fclk),
                .pclk(pclk),
                .reset(reset),
                .q(ides_bytes[lane*8 +: 8])
            );
        end
    endgenerate

    hb_prediv8_rate_filter_group4 #(
        .FILTER_N_INIT(FILTER_DIV)
    ) rate_filter (
        .clk(pclk),
        .reset(reset),
        .clear(1'b0),
        .cfg_we(cfg_filter_we),
        .cfg_filter_n(cfg_filter_n),
        .in_valid(warmup_done),
        .in_ch0(ides_bytes[7:0]),
        .in_ch1(ides_bytes[15:8]),
        .in_ch2(ides_bytes[23:16]),
        .in_ch3(ides_bytes[31:24]),
        .byte_valid(filtered_byte_valid),
        .byte_ch0(filtered_byte_ch0),
        .byte_ch1(filtered_byte_ch1),
        .byte_ch2(filtered_byte_ch2),
        .byte_ch3(filtered_byte_ch3),
        .active_filter_n(active_filter_n)
    );

    reg        word_valid_q;
    reg [31:0] word_data_q;
    reg        ram_wr_en;
    reg [8:0]  ram_wr_addr;
    reg [35:0] ram_wr_data;
    reg [1:0]  wr_slot;
    reg [6:0]  wr_index;
    reg [8:0]  rd_addr;
    reg        rd_enable;
    wire [35:0] rd_data;

    la_board_sdp36 raw_ring (
        .clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );
    assign raw_tap = ^{rd_data, rd_addr};

    initial begin
        word_valid_q = 1'b0;
        word_data_q = 32'd0;
        ram_wr_en = 1'b0;
        ram_wr_addr = 9'd0;
        ram_wr_data = 36'd0;
        wr_slot = 2'd0;
        wr_index = 7'd0;
        rd_addr = 9'd0;
        rd_enable = 1'b0;
        warmup_count = 4'd0;
        warmup_done = 1'b0;
        block_count = 16'd0;
        digest = {16'hcafe, 14'd0, GROUP_ID};
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            word_valid_q <= 1'b0;
            word_data_q <= 32'd0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 36'd0;
            wr_slot <= 2'd0;
            wr_index <= 7'd0;
            rd_addr <= 9'd0;
            rd_enable <= 1'b0;
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
            block_count <= 16'd0;
            digest <= {16'hcafe, 14'd0, GROUP_ID};
        end else begin
            if (!warmup_done) begin
                warmup_count <= warmup_count + 4'd1;
                if (warmup_count == 4'd15) begin
                    warmup_done <= 1'b1;
                end
            end

            word_valid_q <= word_valid;
            word_data_q <= word_data;
            ram_wr_en <= word_valid_q;
            ram_wr_addr <= {wr_slot, wr_index};
            ram_wr_data <= {GROUP_ID, wr_slot, word_data_q};

            if (rd_enable) begin
                rd_addr <= rd_addr + 9'd1;
            end

            if (word_valid_q) begin
                digest <= {digest[26:0], digest[31:27]} ^
                          word_data_q ^
                          {23'd0, wr_slot, wr_index};
                if (wr_index == 7'd127) begin
                    wr_index <= 7'd0;
                    wr_slot <= wr_slot + 2'd1;
                    block_count <= block_count + 16'd1;
                    rd_enable <= 1'b1;
                end else begin
                    wr_index <= wr_index + 7'd1;
                end
            end
        end
    end
endmodule

module hb_rpll2_r800_r640_prediv8_frontend_pr_top #(
    parameter [11:0] CFG_PERIOD = 12'h3ff
) (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [1:0]  bank33_anchor,
    output wire [7:0]  status
);
    wire reset = ~reset_n;

    wire fclk_800;
    wire fclk_640;
    wire lock_800;
    wire lock_640;

    hb_rpll_50m_to_400m rpll_800 (
        .clkin(osc_50m),
        .clkout(fclk_800),
        .lock(lock_800)
    );

    hb_rpll_50m_to_320m rpll_640 (
        .clkin(osc_50m),
        .clkout(fclk_640),
        .lock(lock_640)
    );

    wire clocks_ready = lock_800 & lock_640;
    wire split_reset = reset | ~clocks_ready;
    wire fclk_4ch;
    wire pclk_4ch;
    wire fclk_12ch;
    wire pclk_12ch;

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b1)) cluster_4ch (
        .fclk_h(fclk_800),
        .fclk_l(fclk_640),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_4ch),
        .cluster_pclk(pclk_4ch)
    );

    hb_dcs_frontend_clock_cluster #(.SEL_HIGH(1'b0)) cluster_12ch (
        .fclk_h(fclk_800),
        .fclk_l(fclk_640),
        .disable_clk(1'b0),
        .reset(split_reset),
        .cluster_fclk(fclk_12ch),
        .cluster_pclk(pclk_12ch)
    );

    reg [11:0] cfg_count_4ch;
    reg [11:0] cfg_count_12ch;
    reg [5:0]  rate_idx_4ch;
    reg [5:0]  rate_idx_12ch;
    reg        cfg_we_4ch;
    reg        cfg_we_12ch;
    reg [16:0] cfg_filter_n_4ch;
    reg [16:0] cfg_filter_n_12ch;

    initial begin
        cfg_count_4ch = 12'd0;
        cfg_count_12ch = 12'd0;
        rate_idx_4ch = 6'd0;
        rate_idx_12ch = 6'd0;
        cfg_we_4ch = 1'b0;
        cfg_we_12ch = 1'b0;
        cfg_filter_n_4ch = 17'd1;
        cfg_filter_n_12ch = 17'd1;
    end

    function [16:0] r800_probe_filter_n;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: r800_probe_filter_n = 17'd1;
                3'd1: r800_probe_filter_n = 17'd2;
                3'd2: r800_probe_filter_n = 17'd4;
                3'd3: r800_probe_filter_n = 17'd8;
                3'd4: r800_probe_filter_n = 17'd40;
                3'd5: r800_probe_filter_n = 17'd800;
                3'd6: r800_probe_filter_n = 17'd10000;
                default: r800_probe_filter_n = 17'd80000;
            endcase
        end
    endfunction

    function [16:0] r640_probe_filter_n;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: r640_probe_filter_n = 17'd1;
                3'd1: r640_probe_filter_n = 17'd2;
                3'd2: r640_probe_filter_n = 17'd4;
                3'd3: r640_probe_filter_n = 17'd8;
                3'd4: r640_probe_filter_n = 17'd32;
                3'd5: r640_probe_filter_n = 17'd640;
                3'd6: r640_probe_filter_n = 17'd8000;
                default: r640_probe_filter_n = 17'd64000;
            endcase
        end
    endfunction

    always @(posedge pclk_4ch or posedge split_reset) begin
        if (split_reset) begin
            cfg_count_4ch <= 12'd0;
            rate_idx_4ch <= 6'd0;
            cfg_filter_n_4ch <= 17'd1;
            cfg_we_4ch <= 1'b1;
        end else begin
            cfg_we_4ch <= 1'b0;
            cfg_count_4ch <= cfg_count_4ch + 12'd1;
            if (cfg_count_4ch == CFG_PERIOD) begin
                cfg_count_4ch <= 12'd0;
                rate_idx_4ch <= (rate_idx_4ch == 6'd7) ? 6'd0 : (rate_idx_4ch + 6'd1);
                cfg_filter_n_4ch <= r800_probe_filter_n((rate_idx_4ch == 6'd7) ? 3'd0 : (rate_idx_4ch[2:0] + 3'd1));
                cfg_we_4ch <= 1'b1;
            end
        end
    end

    always @(posedge pclk_12ch or posedge split_reset) begin
        if (split_reset) begin
            cfg_count_12ch <= 12'd0;
            rate_idx_12ch <= 6'd0;
            cfg_filter_n_12ch <= 17'd1;
            cfg_we_12ch <= 1'b1;
        end else begin
            cfg_we_12ch <= 1'b0;
            cfg_count_12ch <= cfg_count_12ch + 12'd1;
            if (cfg_count_12ch == CFG_PERIOD) begin
                cfg_count_12ch <= 12'd0;
                rate_idx_12ch <= (rate_idx_12ch == 6'd7) ? 6'd0 : (rate_idx_12ch + 6'd1);
                cfg_filter_n_12ch <= r640_probe_filter_n((rate_idx_12ch == 6'd7) ? 3'd0 : (rate_idx_12ch[2:0] + 3'd1));
                cfg_we_12ch <= 1'b1;
            end
        end
    end

    wire [15:0] blocks0;
    wire [15:0] blocks1;
    wire [15:0] blocks2;
    wire [15:0] blocks3;
    wire [31:0] digest0;
    wire [31:0] digest1;
    wire [31:0] digest2;
    wire [31:0] digest3;
    wire [16:0] active_n0;
    wire [16:0] active_n1;
    wire [16:0] active_n2;
    wire [16:0] active_n3;
    wire raw_tap0;
    wire raw_tap1;
    wire raw_tap2;
    wire raw_tap3;

    hb_frontend_ring_group4_prediv8 #(.GROUP_ID(2'd0), .FILTER_DIV(1)) group0 (
        .fclk(fclk_4ch),
        .pclk(pclk_4ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_4ch),
        .cfg_filter_n(cfg_filter_n_4ch),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .block_count(blocks0),
        .digest(digest0),
        .active_filter_n(active_n0),
        .raw_tap(raw_tap0)
    );

    hb_frontend_ring_group4_prediv8 #(.GROUP_ID(2'd1), .FILTER_DIV(1)) group1 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(la_ref_n[7:4]),
        .block_count(blocks1),
        .digest(digest1),
        .active_filter_n(active_n1),
        .raw_tap(raw_tap1)
    );

    hb_frontend_ring_group4_prediv8 #(.GROUP_ID(2'd2), .FILTER_DIV(1)) group2 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(la_ref_n[11:8]),
        .block_count(blocks2),
        .digest(digest2),
        .active_filter_n(active_n2),
        .raw_tap(raw_tap2)
    );

    hb_frontend_ring_group4_prediv8 #(.GROUP_ID(2'd3), .FILTER_DIV(1)) group3 (
        .fclk(fclk_12ch),
        .pclk(pclk_12ch),
        .reset(split_reset),
        .cfg_filter_we(cfg_we_12ch),
        .cfg_filter_n(cfg_filter_n_12ch),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(la_ref_n[15:12]),
        .block_count(blocks3),
        .digest(digest3),
        .active_filter_n(active_n3),
        .raw_tap(raw_tap3)
    );

    assign status[0] = lock_800;
    assign status[1] = lock_640;
    assign status[2] = clocks_ready;
    assign status[3] = cfg_we_4ch ^ cfg_we_12ch;
    assign status[4] = |blocks0;
    assign status[5] = |(blocks1 | blocks2 | blocks3);
    assign status[6] = ^{active_n0, active_n1, active_n2, active_n3};
    assign status[7] = ^{digest0, digest1, digest2, digest3,
                         raw_tap0, raw_tap1, raw_tap2, raw_tap3,
                         rate_idx_4ch, rate_idx_12ch};
    assign bank33_anchor[0] = digest2[4] ^ active_n2[3];
    assign bank33_anchor[1] = digest0[4] ^ active_n0[3];
endmodule

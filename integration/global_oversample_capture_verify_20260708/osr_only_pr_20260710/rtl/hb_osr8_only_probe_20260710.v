`timescale 1ns/1ps

module hb_osr_filter_pipe_20260710 #(
    // 0=OSR1 fixed, 1=OSR2 fixed, 2=OSR4 fixed, 3=OSR8 fixed, 4=global dynamic mode.
    parameter integer MODE_PROFILE = 4
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire [1:0] osr_mode,
    input  wire [7:0] ides_byte,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    function pair_filter;
        input [1:0] p;
        input       hold_value;
        begin
            if (p == 2'b00) begin
                pair_filter = 1'b0;
            end else if (p == 2'b11) begin
                pair_filter = 1'b1;
            end else begin
                pair_filter = hold_value;
            end
        end
    endfunction

    function win4_filter;
        input [3:0] w;
        reg [2:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3];
            if (ones > 3'd2) begin
                win4_filter = 1'b1;
            end else if (ones < 3'd2) begin
                win4_filter = 1'b0;
            end else begin
                win4_filter = w[3];
            end
        end
    endfunction

    generate
        if (MODE_PROFILE == 0) begin : g_osr1
            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else begin
                    if (clear) begin
                        byte_valid <= 1'b0;
                        byte_out <= 8'd0;
                    end else begin
                        byte_valid <= 1'b1;
                        byte_out <= ides_byte;
                    end
                end
            end
        end else if (MODE_PROFILE == 1) begin : g_osr2
            reg [3:0] pack_q;
            reg       half_q;
            reg       last_filtered;

            wire b0 = pair_filter(ides_byte[1:0], last_filtered);
            wire b1 = pair_filter(ides_byte[3:2], b0);
            wire b2 = pair_filter(ides_byte[5:4], b1);
            wire b3 = pair_filter(ides_byte[7:6], b2);
            wire [3:0] bits = {b3, b2, b1, b0};

            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    pack_q <= 4'd0;
                    half_q <= 1'b0;
                    last_filtered <= 1'b0;
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else begin
                    byte_valid <= 1'b0;
                    if (clear) begin
                        pack_q <= 4'd0;
                        half_q <= 1'b0;
                        last_filtered <= 1'b0;
                        byte_out <= 8'd0;
                    end else begin
                        last_filtered <= b3;
                        if (!half_q) begin
                            pack_q <= bits;
                            half_q <= 1'b1;
                        end else begin
                            byte_out <= {bits, pack_q};
                            byte_valid <= 1'b1;
                            half_q <= 1'b0;
                        end
                    end
                end
            end
        end else if (MODE_PROFILE == 2) begin : g_osr4
            reg [5:0] pack_q;
            reg [1:0] phase_q;
            reg       last_filtered;

            wire b0 = win4_filter(ides_byte[3:0]);
            wire b1 = win4_filter(ides_byte[7:4]);
            wire [1:0] bits = {b1, b0};

            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    pack_q <= 6'd0;
                    phase_q <= 2'd0;
                    last_filtered <= 1'b0;
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else begin
                    byte_valid <= 1'b0;
                    if (clear) begin
                        pack_q <= 6'd0;
                        phase_q <= 2'd0;
                        last_filtered <= 1'b0;
                        byte_out <= 8'd0;
                    end else begin
                        last_filtered <= b1;
                        case (phase_q)
                            2'd0: begin
                                pack_q[1:0] <= bits;
                                phase_q <= 2'd1;
                            end
                            2'd1: begin
                                pack_q[3:2] <= bits;
                                phase_q <= 2'd2;
                            end
                            2'd2: begin
                                pack_q[5:4] <= bits;
                                phase_q <= 2'd3;
                            end
                            default: begin
                                byte_out <= {bits, pack_q};
                                byte_valid <= 1'b1;
                                phase_q <= 2'd0;
                            end
                        endcase
                    end
                end
            end
        end else if (MODE_PROFILE == 3) begin : g_osr8
            reg [6:0] pack_q;
            reg [2:0] phase_q;
            reg       last_filtered;
            reg       class_valid;
            reg       gt4_q;
            reg       lt4_q;

            wire [1:0] sum01 = {1'b0, ides_byte[0]} + {1'b0, ides_byte[1]};
            wire [1:0] sum23 = {1'b0, ides_byte[2]} + {1'b0, ides_byte[3]};
            wire [1:0] sum45 = {1'b0, ides_byte[4]} + {1'b0, ides_byte[5]};
            wire [1:0] sum67 = {1'b0, ides_byte[6]} + {1'b0, ides_byte[7]};
            wire [2:0] sum03 = {1'b0, sum01} + {1'b0, sum23};
            wire [2:0] sum47 = {1'b0, sum45} + {1'b0, sum67};
            wire [3:0] sum08 = {1'b0, sum03} + {1'b0, sum47};
            wire       gt4 = sum08[3] || (sum08[2] && (sum08[1] || sum08[0]));
            wire       lt4 = !sum08[3] && !sum08[2];
            wire       bit_next = gt4_q ? 1'b1 : (lt4_q ? 1'b0 : last_filtered);

            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    pack_q <= 7'd0;
                    phase_q <= 3'd0;
                    last_filtered <= 1'b0;
                    class_valid <= 1'b0;
                    gt4_q <= 1'b0;
                    lt4_q <= 1'b1;
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else begin
                    byte_valid <= 1'b0;
                    if (clear) begin
                        pack_q <= 7'd0;
                        phase_q <= 3'd0;
                        last_filtered <= 1'b0;
                        class_valid <= 1'b0;
                        gt4_q <= 1'b0;
                        lt4_q <= 1'b1;
                        byte_out <= 8'd0;
                    end else begin
                        if (class_valid) begin
                            last_filtered <= bit_next;
                            case (phase_q)
                                3'd0: begin pack_q[0] <= bit_next; phase_q <= 3'd1; end
                                3'd1: begin pack_q[1] <= bit_next; phase_q <= 3'd2; end
                                3'd2: begin pack_q[2] <= bit_next; phase_q <= 3'd3; end
                                3'd3: begin pack_q[3] <= bit_next; phase_q <= 3'd4; end
                                3'd4: begin pack_q[4] <= bit_next; phase_q <= 3'd5; end
                                3'd5: begin pack_q[5] <= bit_next; phase_q <= 3'd6; end
                                3'd6: begin pack_q[6] <= bit_next; phase_q <= 3'd7; end
                                default: begin
                                    byte_out <= {bit_next, pack_q};
                                    byte_valid <= 1'b1;
                                    phase_q <= 3'd0;
                                end
                            endcase
                        end

                        gt4_q <= gt4;
                        lt4_q <= lt4;
                        class_valid <= 1'b1;
                    end
                end
            end
        end else begin : g_dynamic
            wire       osr1_valid;
            wire [7:0] osr1_byte;
            wire       osr2_valid;
            wire [7:0] osr2_byte;
            wire       osr4_valid;
            wire [7:0] osr4_byte;
            wire       osr8_valid;
            wire [7:0] osr8_byte;

            hb_osr_filter_pipe_20260710 #(.MODE_PROFILE(0)) u_osr1 (
                .clk(clk),
                .reset(reset),
                .clear(clear),
                .osr_mode(2'd0),
                .ides_byte(ides_byte),
                .byte_valid(osr1_valid),
                .byte_out(osr1_byte)
            );

            hb_osr_filter_pipe_20260710 #(.MODE_PROFILE(1)) u_osr2 (
                .clk(clk),
                .reset(reset),
                .clear(clear),
                .osr_mode(2'd1),
                .ides_byte(ides_byte),
                .byte_valid(osr2_valid),
                .byte_out(osr2_byte)
            );

            hb_osr_filter_pipe_20260710 #(.MODE_PROFILE(2)) u_osr4 (
                .clk(clk),
                .reset(reset),
                .clear(clear),
                .osr_mode(2'd2),
                .ides_byte(ides_byte),
                .byte_valid(osr4_valid),
                .byte_out(osr4_byte)
            );

            hb_osr_filter_pipe_20260710 #(.MODE_PROFILE(3)) u_osr8 (
                .clk(clk),
                .reset(reset),
                .clear(clear),
                .osr_mode(2'd3),
                .ides_byte(ides_byte),
                .byte_valid(osr8_valid),
                .byte_out(osr8_byte)
            );

            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else if (clear) begin
                    byte_valid <= 1'b0;
                    byte_out <= 8'd0;
                end else begin
                    case (osr_mode)
                        2'd0: begin
                            byte_valid <= osr1_valid;
                            byte_out <= osr1_byte;
                        end
                        2'd1: begin
                            byte_valid <= osr2_valid;
                            byte_out <= osr2_byte;
                        end
                        2'd2: begin
                            byte_valid <= osr4_valid;
                            byte_out <= osr4_byte;
                        end
                        default: begin
                            byte_valid <= osr8_valid;
                            byte_out <= osr8_byte;
                        end
                    endcase
                end
            end
        end
    endgenerate
endmodule

module hb_osr_probe_core_20260710 #(
    parameter integer CHANNELS = 4,
    parameter integer MODE_PROFILE = 4
) (
    input  wire       clk,
    input  wire       reset,
    input  wire [1:0] osr_mode,
    output reg  [7:0] status
);
    localparam integer FOLD_GROUPS = (CHANNELS + 3) / 4;

    wire [(CHANNELS*8)-1:0] sink_vec;
    reg [(FOLD_GROUPS*8)-1:0] fold_stage_q;
    reg [(FOLD_GROUPS*8)-1:0] fold_stage_next;
    reg [7:0] fold_final;

    function [7:0] ch_init;
        input integer idx;
        integer value;
        begin
            value = 8'h5a ^ (idx * 8'h17);
            ch_init = value[7:0];
        end
    endfunction

    function [7:0] ch_xor;
        input integer idx;
        integer value;
        begin
            value = 8'h1d + idx;
            ch_xor = value[7:0];
        end
    endfunction

    genvar gi;
    generate
        for (gi = 0; gi < CHANNELS; gi = gi + 1) begin : g_ch
            localparam [7:0] CH_INIT = ch_init(gi);
            localparam [7:0] CH_XOR = ch_xor(gi);

            reg [7:0] ides_q;
            reg [7:0] sink_q;
            wire filter_valid;
            wire [7:0] filter_byte;
            wire feedback = ides_q[7] ^ ides_q[5] ^ ides_q[4] ^ ides_q[3];
            assign sink_vec[(gi*8)+7:(gi*8)] = sink_q;

            always @(posedge clk or posedge reset) begin
                if (reset) begin
                    ides_q <= CH_INIT;
                    sink_q <= CH_INIT ^ 8'ha5;
                end else begin
                    ides_q <= {ides_q[6:0], feedback} ^ CH_XOR;
                    if (filter_valid) begin
                        sink_q <= sink_q ^ filter_byte ^ CH_XOR;
                    end
                end
            end

            hb_osr_filter_pipe_20260710 #(
                .MODE_PROFILE(MODE_PROFILE)
            ) u_filter (
                .clk(clk),
                .reset(reset),
                .clear(1'b0),
                .osr_mode(osr_mode),
                .ides_byte(ides_q),
                .byte_valid(filter_valid),
                .byte_out(filter_byte)
            );
        end
    endgenerate

    integer fg;
    integer fj;
    integer ch_idx;
    always @* begin
        fold_stage_next = {FOLD_GROUPS{8'd0}};
        for (fg = 0; fg < FOLD_GROUPS; fg = fg + 1) begin
            for (fj = 0; fj < 4; fj = fj + 1) begin
                ch_idx = (fg * 4) + fj;
                if (ch_idx < CHANNELS) begin
                    fold_stage_next[(fg*8)+:8] =
                        fold_stage_next[(fg*8)+:8] ^ sink_vec[(ch_idx*8)+:8];
                end
            end
        end
    end

    always @* begin
        fold_final = 8'd0;
        for (fg = 0; fg < FOLD_GROUPS; fg = fg + 1) begin
            fold_final = fold_final ^ fold_stage_q[(fg*8)+:8];
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            fold_stage_q <= {FOLD_GROUPS{8'd0}};
            status <= 8'd0;
        end else begin
            fold_stage_q <= fold_stage_next;
            status <= fold_final;
        end
    end
endmodule

module hb_osr_probe_dynamic_mode_20260710 (
    input  wire clk,
    input  wire reset,
    output reg [1:0] osr_mode
);
    reg [7:0] ctr_q;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            ctr_q <= 8'd0;
            osr_mode <= 2'd0;
        end else begin
            ctr_q <= ctr_q + 1'b1;
            osr_mode <= ctr_q[7:6];
        end
    end
endmodule

module hb_osr_probe_4ch_osr1_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(4), .MODE_PROFILE(0)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd0), .status(status)
    );
endmodule

module hb_osr_probe_4ch_osr2_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(4), .MODE_PROFILE(1)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd1), .status(status)
    );
endmodule

module hb_osr_probe_4ch_osr4_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(4), .MODE_PROFILE(2)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd2), .status(status)
    );
endmodule

module hb_osr_probe_4ch_osr8_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(4), .MODE_PROFILE(3)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd3), .status(status)
    );
endmodule

module hb_osr_probe_4ch_dyn_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire [1:0] osr_mode;
    hb_osr_probe_dynamic_mode_20260710 u_mode (
        .clk(clk), .reset(!reset_n), .osr_mode(osr_mode)
    );
    hb_osr_probe_core_20260710 #(.CHANNELS(4), .MODE_PROFILE(4)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(osr_mode), .status(status)
    );
endmodule

module hb_osr_probe_16ch_osr1_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(16), .MODE_PROFILE(0)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd0), .status(status)
    );
endmodule

module hb_osr_probe_16ch_osr2_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(16), .MODE_PROFILE(1)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd1), .status(status)
    );
endmodule

module hb_osr_probe_16ch_osr4_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(16), .MODE_PROFILE(2)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd2), .status(status)
    );
endmodule

module hb_osr_probe_16ch_osr8_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_core_20260710 #(.CHANNELS(16), .MODE_PROFILE(3)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(2'd3), .status(status)
    );
endmodule

module hb_osr_probe_16ch_dyn_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire [1:0] osr_mode;
    hb_osr_probe_dynamic_mode_20260710 u_mode (
        .clk(clk), .reset(!reset_n), .osr_mode(osr_mode)
    );
    hb_osr_probe_core_20260710 #(.CHANNELS(16), .MODE_PROFILE(4)) u_core (
        .clk(clk), .reset(!reset_n), .osr_mode(osr_mode), .status(status)
    );
endmodule

module hb_osr8_only_probe_4ch_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_4ch_osr8_top_20260710 u_alias (
        .clk(clk),
        .reset_n(reset_n),
        .status(status)
    );
endmodule

module hb_osr8_only_probe_16ch_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr_probe_16ch_osr8_top_20260710 u_alias (
        .clk(clk),
        .reset_n(reset_n),
        .status(status)
    );
endmodule

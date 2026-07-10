`timescale 1ns/1ps

module hb_osr8_majority_filter_pipe_20260710 (
    input  wire       clk,
    input  wire       reset,
    input  wire       clear,
    input  wire [7:0] ides_byte,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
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
endmodule

module hb_osr8_only_probe_core_20260710 #(
    parameter integer CHANNELS = 4
) (
    input  wire       clk,
    input  wire       reset,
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

            hb_osr8_majority_filter_pipe_20260710 u_filter (
                .clk(clk),
                .reset(reset),
                .clear(1'b0),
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

module hb_osr8_only_probe_4ch_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr8_only_probe_core_20260710 #(
        .CHANNELS(4)
    ) u_core (
        .clk(clk),
        .reset(!reset_n),
        .status(status)
    );
endmodule

module hb_osr8_only_probe_16ch_top_20260710 (
    input  wire       clk,
    input  wire       reset_n,
    output wire [7:0] status
);
    hb_osr8_only_probe_core_20260710 #(
        .CHANNELS(16)
    ) u_core (
        .clk(clk),
        .reset(!reset_n),
        .status(status)
    );
endmodule

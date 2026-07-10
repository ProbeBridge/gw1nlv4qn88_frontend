`timescale 1ns/1ps

module hb_oversample_filter_decim_stopcfg_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] ides_byte,
    input  wire [1:0] osr_mode,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [1:0] mode_q;
    reg [7:0] pack_q;
    reg [2:0] phase_q;
    reg       last_filtered;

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

    function win8_filter;
        input [7:0] w;
        input       hold_value;
        reg [3:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3] +
                   w[4] + w[5] + w[6] + w[7];
            if (ones >= 4'd5) begin
                win8_filter = 1'b1;
            end else if (ones <= 4'd3) begin
                win8_filter = 1'b0;
            end else begin
                win8_filter = hold_value;
            end
        end
    endfunction

    task do_osr2;
        reg b0;
        reg b1;
        reg b2;
        reg b3;
        begin
            b0 = pair_filter(ides_byte[1:0], last_filtered);
            b1 = pair_filter(ides_byte[3:2], b0);
            b2 = pair_filter(ides_byte[5:4], b1);
            b3 = pair_filter(ides_byte[7:6], b2);
            last_filtered <= b3;
            if (phase_q[2] == 1'b0) begin
                pack_q[3:0] <= {b3, b2, b1, b0};
                phase_q <= 3'd4;
            end else begin
                byte_out <= {b3, b2, b1, b0, pack_q[3:0]};
                byte_valid <= 1'b1;
                phase_q <= 3'd0;
            end
        end
    endtask

    task do_osr4;
        reg b0;
        reg b1;
        begin
            b0 = win4_filter(ides_byte[3:0]);
            b1 = win4_filter(ides_byte[7:4]);
            last_filtered <= b1;
            case (phase_q[2:1])
                2'd0: begin
                    pack_q[1:0] <= {b1, b0};
                    phase_q <= 3'd2;
                end
                2'd1: begin
                    pack_q[3:2] <= {b1, b0};
                    phase_q <= 3'd4;
                end
                2'd2: begin
                    pack_q[5:4] <= {b1, b0};
                    phase_q <= 3'd6;
                end
                default: begin
                    byte_out <= {b1, b0, pack_q[5:0]};
                    byte_valid <= 1'b1;
                    phase_q <= 3'd0;
                end
            endcase
        end
    endtask

    task do_osr8;
        reg b0;
        begin
            b0 = win8_filter(ides_byte, last_filtered);
            last_filtered <= b0;
            case (phase_q)
                3'd0: begin pack_q[0] <= b0; phase_q <= 3'd1; end
                3'd1: begin pack_q[1] <= b0; phase_q <= 3'd2; end
                3'd2: begin pack_q[2] <= b0; phase_q <= 3'd3; end
                3'd3: begin pack_q[3] <= b0; phase_q <= 3'd4; end
                3'd4: begin pack_q[4] <= b0; phase_q <= 3'd5; end
                3'd5: begin pack_q[5] <= b0; phase_q <= 3'd6; end
                3'd6: begin pack_q[6] <= b0; phase_q <= 3'd7; end
                default: begin
                    byte_out <= {b0, pack_q[6:0]};
                    byte_valid <= 1'b1;
                    phase_q <= 3'd0;
                end
            endcase
        end
    endtask

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            mode_q <= 2'd0;
            pack_q <= 8'd0;
            phase_q <= 3'd0;
            last_filtered <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                mode_q <= osr_mode;
                pack_q <= 8'd0;
                phase_q <= 3'd0;
                last_filtered <= 1'b0;
                byte_out <= 8'd0;
            end else if (in_valid) begin
                case (mode_q)
                    2'd1: do_osr2;
                    2'd2: do_osr4;
                    default: do_osr8;
                endcase
            end
        end
    end
endmodule

module hb_oversample_filter_decim_osr8_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] ides_byte,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [6:0] pack_q;
    reg [2:0] phase_q;
    reg       last_filtered;
    reg       stage_valid;
    reg       stage_bit;

    wire [1:0] sum01 = {1'b0, ides_byte[0]} + {1'b0, ides_byte[1]};
    wire [1:0] sum23 = {1'b0, ides_byte[2]} + {1'b0, ides_byte[3]};
    wire [1:0] sum45 = {1'b0, ides_byte[4]} + {1'b0, ides_byte[5]};
    wire [1:0] sum67 = {1'b0, ides_byte[6]} + {1'b0, ides_byte[7]};
    wire [2:0] sum03 = {1'b0, sum01} + {1'b0, sum23};
    wire [2:0] sum47 = {1'b0, sum45} + {1'b0, sum67};
    wire [3:0] sum08 = {1'b0, sum03} + {1'b0, sum47};
    wire       gt4 = sum08[3] || (sum08[2] && (sum08[1] || sum08[0]));
    wire       lt4 = !sum08[3] && !sum08[2];
    wire       osr8_bit_next = gt4 ? 1'b1 : (lt4 ? 1'b0 : last_filtered);

    reg bit_next;
    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            pack_q <= 7'd0;
            phase_q <= 3'd0;
            last_filtered <= 1'b0;
            stage_valid <= 1'b0;
            stage_bit <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                pack_q <= 7'd0;
                phase_q <= 3'd0;
                last_filtered <= 1'b0;
                stage_valid <= 1'b0;
                stage_bit <= 1'b0;
                byte_out <= 8'd0;
            end else begin
                stage_valid <= 1'b1;
                bit_next = osr8_bit_next;
                stage_bit <= bit_next;
                last_filtered <= bit_next;

                if (stage_valid) begin
                    case (phase_q)
                    3'd0: begin pack_q[0] <= stage_bit; phase_q <= 3'd1; end
                    3'd1: begin pack_q[1] <= stage_bit; phase_q <= 3'd2; end
                    3'd2: begin pack_q[2] <= stage_bit; phase_q <= 3'd3; end
                    3'd3: begin pack_q[3] <= stage_bit; phase_q <= 3'd4; end
                    3'd4: begin pack_q[4] <= stage_bit; phase_q <= 3'd5; end
                    3'd5: begin pack_q[5] <= stage_bit; phase_q <= 3'd6; end
                    3'd6: begin pack_q[6] <= stage_bit; phase_q <= 3'd7; end
                    default: begin
                        byte_out <= {stage_bit, pack_q};
                        byte_valid <= 1'b1;
                        phase_q <= 3'd0;
                    end
                    endcase
                end
            end
        end
    end
endmodule

module spi_stage_a_filter_only_4ch_lq144_20260710_top #(
    parameter integer FILTER_PROFILE = 0
) (
    input  wire       osc_50m,
    input  wire [3:0] la_din_p,
    input  wire [3:0] la_ref_n,
    input  wire       spi_cs_n,
    input  wire       spi_sck,
    input  wire       spi_mosi,
    output wire       spi_miso,
    output wire       irq,

    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30,
    output wire dbg_pin38,
    output wire dbg_pin39,
    output wire dbg_pin40,
    output wire dbg_pin41,
    output wire dbg_pin42,
    output wire dbg_pin43,
    output wire dbg_pin44,
    output wire dbg_pin45
);
    wire sys_clk;
    assign sys_clk = osc_50m;

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = |por_shift;

    wire        bus_wr_en;
    wire        bus_rd_en;
    wire [7:0]  bus_addr;
    wire [7:0]  bus_wdata;
    wire [7:0]  bus_rdata;
    wire        spi_miso_dbg;
    wire        dbg_spi_req_toggle;
    wire        dbg_sys_wr_toggle;
    wire        dbg_sys_rd_toggle;

    spi_reg_bridge u_spi_reg_bridge (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq),
        .sys_wr_en(bus_wr_en),
        .sys_rd_en(bus_rd_en),
        .sys_addr(bus_addr),
        .sys_wdata(bus_wdata),
        .sys_rdata(bus_rdata),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    wire sample_pll_enable;
    wire capture_active_sys;
    wire [1:0] osr_mode_active;
    wire [15:0] channel_enable_active;
    wire [5:0] pll_idsel_active;
    wire [5:0] pll_fbdsel_active;
    wire [5:0] pll_odsel_active;
    wire [1:0] fclk_div_path_active;
    wire pll_reset_req_active;
    wire [7:0] status0;
    wire [7:0] status1;
    wire capture_fclk;
    wire capture_pclk;
    wire sample_pll_lock;
    wire sample_clock_ready;
    wire sample_pll_reset;
    wire sample_lock_stable;

    hb_capture_reg_bank_product_4ch_20260710 #(
        .WARMUP_CYCLES(32),
        .STOP_CYCLES(16)
    ) regs (
        .sys_clk(sys_clk),
        .reset(sys_reset),
        .reg_we(bus_wr_en),
        .reg_addr(bus_addr),
        .reg_wdata(bus_wdata),
        .reg_raddr(bus_addr),
        .reg_rdata(bus_rdata),
        .pll_sample_lock(sample_pll_lock),
        .capture_clock_ready(sample_clock_ready),
        .slot_busy_mask(16'd0),
        .desc_overflow_i(1'b0),
        .release_overflow_i(1'b0),
        .slot_overrun_i(1'b0),
        .cdc_error_i(1'b0),
        .sample_pll_enable(sample_pll_enable),
        .capture_active(capture_active_sys),
        .osr_mode_active(osr_mode_active),
        .channel_enable_active(channel_enable_active),
        .pll_idsel_active(pll_idsel_active),
        .pll_fbdsel_active(pll_fbdsel_active),
        .pll_odsel_active(pll_odsel_active),
        .fclk_div_path_active(fclk_div_path_active),
        .pll_reset_req_active(pll_reset_req_active),
        .start_pulse(),
        .stop_pulse(),
        .status0_dbg(status0),
        .status1_dbg(status1)
    );

    hb_global_sample_clock_select_sdiv4_20260710 u_sample_clock (
        .osc_50m(osc_50m),
        .sys_clk(sys_clk),
        .reset(sys_reset),
        .pll_enable(sample_pll_enable),
        .pll_idsel_active(pll_idsel_active),
        .pll_fbdsel_active(pll_fbdsel_active),
        .pll_odsel_active(pll_odsel_active),
        .fclk_div_path_active(fclk_div_path_active),
        .pll_reset_req_active(pll_reset_req_active),
        .capture_fclk(capture_fclk),
        .capture_pclk(capture_pclk),
        .pll_lock(sample_pll_lock),
        .capture_clock_ready(sample_clock_ready),
        .pll_reset_dbg(sample_pll_reset),
        .lock_stable_dbg(sample_lock_stable)
    );

    wire [7:0] ides_ch0;
    wire [7:0] ides_ch1;
    wire [7:0] ides_ch2;
    wire [7:0] ides_ch3;
    wire ides_reset = sys_reset || !sample_clock_ready;

    hb_tlvds_ides8_1bit_20260710 u_ides_ch0 (
        .din_p(la_din_p[0]),
        .ref_n(la_ref_n[0]),
        .fclk(capture_fclk),
        .pclk(capture_pclk),
        .reset(ides_reset),
        .q(ides_ch0)
    );

    hb_tlvds_ides8_1bit_20260710 u_ides_ch1 (
        .din_p(la_din_p[1]),
        .ref_n(la_ref_n[1]),
        .fclk(capture_fclk),
        .pclk(capture_pclk),
        .reset(ides_reset),
        .q(ides_ch1)
    );

    hb_tlvds_ides8_1bit_20260710 u_ides_ch2 (
        .din_p(la_din_p[2]),
        .ref_n(la_ref_n[2]),
        .fclk(capture_fclk),
        .pclk(capture_pclk),
        .reset(ides_reset),
        .q(ides_ch2)
    );

    hb_tlvds_ides8_1bit_20260710 u_ides_ch3 (
        .din_p(la_din_p[3]),
        .ref_n(la_ref_n[3]),
        .fclk(capture_fclk),
        .pclk(capture_pclk),
        .reset(ides_reset),
        .q(ides_ch3)
    );

    reg capture_active_meta;
    reg capture_active_pclk;
    reg clear_meta;
    reg clear_pclk;
    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            capture_active_meta <= 1'b0;
            capture_active_pclk <= 1'b0;
            clear_meta <= 1'b1;
            clear_pclk <= 1'b1;
        end else begin
            capture_active_meta <= capture_active_sys && sample_clock_ready;
            capture_active_pclk <= capture_active_meta;
            clear_meta <= !(capture_active_sys && sample_clock_ready);
            clear_pclk <= clear_meta;
        end
    end

    reg [7:0] ides_ch0_pclk;
    reg [7:0] ides_ch1_pclk;
    reg [7:0] ides_ch2_pclk;
    reg [7:0] ides_ch3_pclk;
    reg [1:0] osr_mode_pclk;
    reg [3:0] channel_enable_pclk;
    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            ides_ch0_pclk <= 8'd0;
            ides_ch1_pclk <= 8'd0;
            ides_ch2_pclk <= 8'd0;
            ides_ch3_pclk <= 8'd0;
            osr_mode_pclk <= 2'd0;
            channel_enable_pclk <= 4'd0;
        end else begin
            ides_ch0_pclk <= ides_ch0;
            ides_ch1_pclk <= ides_ch1;
            ides_ch2_pclk <= ides_ch2;
            ides_ch3_pclk <= ides_ch3;
            if (!capture_active_pclk) begin
                osr_mode_pclk <= osr_mode_active;
                channel_enable_pclk <= channel_enable_active[3:0];
            end
        end
    end

    wire f0_valid;
    wire f1_valid;
    wire f2_valid;
    wire f3_valid;
    wire [7:0] f0_byte;
    wire [7:0] f1_byte;
    wire [7:0] f2_byte;
    wire [7:0] f3_byte;
    wire profile_filter_selected = (FILTER_PROFILE == 3) ?
                                   (osr_mode_pclk == 2'd3) :
                                   (osr_mode_pclk != 2'd0);
    wire filter_enable = capture_active_pclk && profile_filter_selected;

    generate
        if (FILTER_PROFILE == 3) begin : g_osr8_profile
            hb_oversample_filter_decim_osr8_20260710 filter0 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch0_pclk),
                .byte_valid(f0_valid),
                .byte_out(f0_byte)
            );

            hb_oversample_filter_decim_osr8_20260710 filter1 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch1_pclk),
                .byte_valid(f1_valid),
                .byte_out(f1_byte)
            );

            hb_oversample_filter_decim_osr8_20260710 filter2 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch2_pclk),
                .byte_valid(f2_valid),
                .byte_out(f2_byte)
            );

            hb_oversample_filter_decim_osr8_20260710 filter3 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch3_pclk),
                .byte_valid(f3_valid),
                .byte_out(f3_byte)
            );
        end else begin : g_generic_profile
            hb_oversample_filter_decim_stopcfg_20260710 filter0 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch0_pclk),
                .osr_mode(osr_mode_pclk),
                .byte_valid(f0_valid),
                .byte_out(f0_byte)
            );

            hb_oversample_filter_decim_stopcfg_20260710 filter1 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch1_pclk),
                .osr_mode(osr_mode_pclk),
                .byte_valid(f1_valid),
                .byte_out(f1_byte)
            );

            hb_oversample_filter_decim_stopcfg_20260710 filter2 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch2_pclk),
                .osr_mode(osr_mode_pclk),
                .byte_valid(f2_valid),
                .byte_out(f2_byte)
            );

            hb_oversample_filter_decim_stopcfg_20260710 filter3 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(clear_pclk || !profile_filter_selected),
                .in_valid(filter_enable),
                .ides_byte(ides_ch3_pclk),
                .osr_mode(osr_mode_pclk),
                .byte_valid(f3_valid),
                .byte_out(f3_byte)
            );
        end
    endgenerate

    wire bypass_valid = capture_active_pclk && (osr_mode_pclk == 2'd0);
    wire [3:0] filtered_valid = (osr_mode_pclk == 2'd0) ?
                                ({4{bypass_valid}} & channel_enable_pclk) :
                                ({f3_valid, f2_valid, f1_valid, f0_valid} &
                                 channel_enable_pclk);
    wire [7:0] out_ch0 = (osr_mode_pclk == 2'd0) ? ides_ch0_pclk : f0_byte;
    wire [7:0] out_ch1 = (osr_mode_pclk == 2'd0) ? ides_ch1_pclk : f1_byte;
    wire [7:0] out_ch2 = (osr_mode_pclk == 2'd0) ? ides_ch2_pclk : f2_byte;
    wire [7:0] out_ch3 = (osr_mode_pclk == 2'd0) ? ides_ch3_pclk : f3_byte;

    reg [3:0] filtered_valid_dbg;
    reg [7:0] out_ch0_dbg;
    reg [7:0] out_ch1_dbg;
    reg [7:0] out_ch2_dbg;
    reg [7:0] out_ch3_dbg;
    reg [8:0] byte_count0;
    reg [8:0] byte_count1;
    reg [8:0] byte_count2;
    reg [8:0] byte_count3;
    reg [7:0] byte_xor0;
    reg [7:0] byte_xor1;
    reg [7:0] byte_xor2;
    reg [7:0] byte_xor3;

    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            byte_count0 <= 9'd0;
            byte_count1 <= 9'd0;
            byte_count2 <= 9'd0;
            byte_count3 <= 9'd0;
            byte_xor0 <= 8'd0;
            byte_xor1 <= 8'd0;
            byte_xor2 <= 8'd0;
            byte_xor3 <= 8'd0;
            filtered_valid_dbg <= 4'd0;
            out_ch0_dbg <= 8'd0;
            out_ch1_dbg <= 8'd0;
            out_ch2_dbg <= 8'd0;
            out_ch3_dbg <= 8'd0;
        end else if (clear_pclk) begin
            byte_count0 <= 9'd0;
            byte_count1 <= 9'd0;
            byte_count2 <= 9'd0;
            byte_count3 <= 9'd0;
            byte_xor0 <= 8'd0;
            byte_xor1 <= 8'd0;
            byte_xor2 <= 8'd0;
            byte_xor3 <= 8'd0;
            filtered_valid_dbg <= 4'd0;
            out_ch0_dbg <= 8'd0;
            out_ch1_dbg <= 8'd0;
            out_ch2_dbg <= 8'd0;
            out_ch3_dbg <= 8'd0;
        end else begin
            filtered_valid_dbg <= filtered_valid;
            out_ch0_dbg <= out_ch0;
            out_ch1_dbg <= out_ch1;
            out_ch2_dbg <= out_ch2;
            out_ch3_dbg <= out_ch3;
            if (filtered_valid_dbg[0]) begin
                byte_count0 <= byte_count0 + 1'b1;
                byte_xor0 <= byte_xor0 ^ out_ch0_dbg;
            end
            if (filtered_valid_dbg[1]) begin
                byte_count1 <= byte_count1 + 1'b1;
                byte_xor1 <= byte_xor1 ^ out_ch1_dbg;
            end
            if (filtered_valid_dbg[2]) begin
                byte_count2 <= byte_count2 + 1'b1;
                byte_xor2 <= byte_xor2 ^ out_ch2_dbg;
            end
            if (filtered_valid_dbg[3]) begin
                byte_count3 <= byte_count3 + 1'b1;
                byte_xor3 <= byte_xor3 ^ out_ch3_dbg;
            end
        end
    end

    assign dbg_pin23 = sample_pll_lock;
    assign dbg_pin24 = sample_clock_ready;
    assign dbg_pin25 = capture_active_pclk;
    assign dbg_pin26 = filtered_valid_dbg[0];
    assign dbg_pin27 = filtered_valid_dbg[1];
    assign dbg_pin28 = filtered_valid_dbg[2];
    assign dbg_pin29 = filtered_valid_dbg[3];
    assign dbg_pin30 = ^{byte_xor0, byte_xor1, byte_xor2, byte_xor3};
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = status0[2];
    assign dbg_pin44 = status0[0];
    assign dbg_pin45 = sample_pll_reset ^ sample_lock_stable ^
                       byte_count0[8] ^ byte_count1[8] ^
                       byte_count2[8] ^ byte_count3[8] ^ (|status1);
endmodule

module spi_stage_a_filter_only_4ch_lq144_osr8_20260710_top (
    input  wire       osc_50m,
    input  wire [3:0] la_din_p,
    input  wire [3:0] la_ref_n,
    input  wire       spi_cs_n,
    input  wire       spi_sck,
    input  wire       spi_mosi,
    output wire       spi_miso,
    output wire       irq,

    output wire dbg_pin23,
    output wire dbg_pin24,
    output wire dbg_pin25,
    output wire dbg_pin26,
    output wire dbg_pin27,
    output wire dbg_pin28,
    output wire dbg_pin29,
    output wire dbg_pin30,
    output wire dbg_pin38,
    output wire dbg_pin39,
    output wire dbg_pin40,
    output wire dbg_pin41,
    output wire dbg_pin42,
    output wire dbg_pin43,
    output wire dbg_pin44,
    output wire dbg_pin45
);
    spi_stage_a_filter_only_4ch_lq144_20260710_top #(
        .FILTER_PROFILE(3)
    ) u_top (
        .osc_50m(osc_50m),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30),
        .dbg_pin38(dbg_pin38),
        .dbg_pin39(dbg_pin39),
        .dbg_pin40(dbg_pin40),
        .dbg_pin41(dbg_pin41),
        .dbg_pin42(dbg_pin42),
        .dbg_pin43(dbg_pin43),
        .dbg_pin44(dbg_pin44),
        .dbg_pin45(dbg_pin45)
    );
endmodule

`timescale 1ns/1ps

module hb_osr8_filter_only_20260710 #(
    parameter INITIAL_FILTERED = 1'b0
) (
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
    wire       bit_next = gt4 ? 1'b1 : (lt4 ? 1'b0 : last_filtered);

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            pack_q <= 7'd0;
            phase_q <= 3'd0;
            last_filtered <= INITIAL_FILTERED;
            stage_valid <= 1'b0;
            stage_bit <= 1'b0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                pack_q <= 7'd0;
                phase_q <= 3'd0;
                last_filtered <= INITIAL_FILTERED;
                stage_valid <= 1'b0;
                stage_bit <= 1'b0;
                byte_out <= 8'd0;
            end else if (in_valid) begin
                stage_valid <= 1'b1;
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
            end else begin
                stage_valid <= 1'b0;
            end
        end
    end
endmodule

module hb_byte_block_stat128_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       byte_valid,
    input  wire [7:0] byte_in,
    output reg  [7:0] block_seq,
    output reg        block_valid,
    output reg  [7:0] run_count_out,
    output reg  [8:0] rle_payload_bytes,
    output reg  [8:0] selected_payload_bytes,
    output reg        mode_rle,
    output reg  [7:0] last_byte_out,
    output reg  [6:0] live_byte_count
);
    reg       byte_valid_q;
    reg [7:0] byte_q;
    reg       stage_valid;
    reg [7:0] stage_byte;
    reg       stage_is_first;
    reg       stage_is_last;
    reg       stage_new_run;
    reg [7:0] prev_byte;
    reg [7:0] run_count;
    reg       finalize_pending;

    wire       is_first_byte = (live_byte_count == 7'd0);
    wire       is_last_byte = (live_byte_count == 7'd127);
    wire [7:0] run_count_next = stage_is_first ? 8'd1 : (run_count + {7'd0, stage_new_run});
    wire [8:0] rle_bytes_from_latched_run = {run_count_out, 1'b0};
    wire       mode_rle_from_latched_run = (rle_bytes_from_latched_run < 9'd128);
    wire [8:0] selected_bytes_from_latched_run =
        mode_rle_from_latched_run ? rle_bytes_from_latched_run : 9'd128;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            block_seq <= 8'd0;
            block_valid <= 1'b0;
            run_count_out <= 8'd0;
            rle_payload_bytes <= 9'd0;
            selected_payload_bytes <= 9'd0;
            mode_rle <= 1'b0;
            last_byte_out <= 8'd0;
            live_byte_count <= 7'd0;
            byte_valid_q <= 1'b0;
            byte_q <= 8'd0;
            stage_valid <= 1'b0;
            stage_byte <= 8'd0;
            stage_is_first <= 1'b0;
            stage_is_last <= 1'b0;
            stage_new_run <= 1'b0;
            prev_byte <= 8'd0;
            run_count <= 8'd0;
            finalize_pending <= 1'b0;
        end else if (clear) begin
            block_seq <= 8'd0;
            block_valid <= 1'b0;
            run_count_out <= 8'd0;
            rle_payload_bytes <= 9'd0;
            selected_payload_bytes <= 9'd0;
            mode_rle <= 1'b0;
            last_byte_out <= 8'd0;
            live_byte_count <= 7'd0;
            byte_valid_q <= 1'b0;
            byte_q <= 8'd0;
            stage_valid <= 1'b0;
            stage_byte <= 8'd0;
            stage_is_first <= 1'b0;
            stage_is_last <= 1'b0;
            stage_new_run <= 1'b0;
            prev_byte <= 8'd0;
            run_count <= 8'd0;
            finalize_pending <= 1'b0;
        end else begin
            byte_valid_q <= byte_valid;
            byte_q <= byte_in;

            stage_valid <= byte_valid_q;
            if (byte_valid_q) begin
                stage_byte <= byte_q;
                stage_is_first <= is_first_byte;
                stage_is_last <= is_last_byte;
                stage_new_run <= is_first_byte || (byte_q != prev_byte);
                prev_byte <= byte_q;
                if (is_last_byte) begin
                    live_byte_count <= 7'd0;
                end else begin
                    live_byte_count <= live_byte_count + 7'd1;
                end
            end

            if (finalize_pending) begin
                rle_payload_bytes <= rle_bytes_from_latched_run;
                selected_payload_bytes <= selected_bytes_from_latched_run;
                mode_rle <= mode_rle_from_latched_run;
                block_valid <= 1'b1;
                finalize_pending <= 1'b0;
            end

            if (stage_valid) begin
            if (stage_is_last) begin
                block_seq <= block_seq + 8'd1;
                run_count_out <= run_count_next;
                last_byte_out <= stage_byte;
                run_count <= 8'd0;
                finalize_pending <= 1'b1;
            end else begin
                run_count <= run_count_next;
            end
            end
        end
    end
endmodule

module hb_stat4ch_bank_20260710 #(
    parameter integer BANK_INDEX = 0
) (
    input  wire        pclk,
    input  wire        reset,
    input  wire        start_edge,
    input  wire [1:0]  osr_mode_cfg,
    input  wire [1:0]  stat_pattern_cfg,
    input  wire [3:0]  lane_active,
    input  wire [7:0]  stat_pattern_index,
    input  wire [1:0]  rd_ch,
    input  wire [2:0]  rd_field,
    output reg  [7:0]  rd_data,
    output wire [3:0]  lane_valid,
    output wire [31:0] stat_last_byte_flat
);
    reg [1:0] bank_mode_q /* synthesis syn_keep=1 syn_preserve=1 */;
    reg [1:0] bank_stat_pattern_q /* synthesis syn_keep=1 syn_preserve=1 */;
    reg       bank_stat_clear_q /* synthesis syn_keep=1 syn_preserve=1 */;

    wire bypass_selected = (bank_mode_q == 2'd0);

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            bank_mode_q <= 2'd0;
            bank_stat_pattern_q <= 2'd0;
            bank_stat_clear_q <= 1'b0;
        end else if (start_edge) begin
            bank_mode_q <= osr_mode_cfg;
            bank_stat_pattern_q <= stat_pattern_cfg;
            bank_stat_clear_q <= 1'b1;
        end else begin
            bank_stat_clear_q <= 1'b0;
        end
    end

    wire [31:0] stat_block_seq_flat;
    wire [3:0]  stat_block_valid;
    wire [31:0] stat_run_count_flat;
    wire [31:0] stat_rle_payload_low_flat;
    wire [3:0]  stat_rle_payload_high;
    wire [31:0] stat_selected_payload_low_flat;
    wire [3:0]  stat_selected_payload_high;
    wire [3:0]  stat_mode_rle;
    wire [27:0] stat_live_count_flat;

    genvar li;
    generate
        for (li = 0; li < 4; li = li + 1) begin : g_lane
            localparam integer GLOBAL_CH = (BANK_INDEX * 4) + li;
            localparam integer KIND = GLOBAL_CH % 4;

            wire [7:0] pattern_byte =
                (KIND == 0) ? 8'hff :
                (KIND == 1) ? 8'h00 :
                (KIND == 2) ? 8'h0f : 8'hf0;

            wire [7:0] stat_test_byte =
                (KIND == 0) ? 8'hff :
                (KIND == 1) ? (stat_pattern_index[6] ? 8'hff : 8'h00) :
                (KIND == 2) ? (stat_pattern_index[0] ? 8'h55 : 8'haa) :
                              (stat_pattern_index[1] ? 8'hf0 : 8'h0f);

            wire osr8_valid;
            wire [7:0] osr8_byte;
            wire [7:0] lane_selected_byte = bypass_selected ? pattern_byte : osr8_byte;
            wire       stat_valid = bypass_selected ? 1'b1 : osr8_valid;
            wire [7:0] stat_selected_byte =
                (bank_stat_pattern_q == 2'd1) ? stat_test_byte : lane_selected_byte;
            wire [8:0] stat_rle_payload_bytes;
            wire [8:0] stat_selected_payload_bytes;
            wire [6:0] stat_live_byte_count;

            hb_osr8_filter_only_20260710 #(
                .INITIAL_FILTERED((KIND == 2) ? 1'b1 : 1'b0)
            ) u_osr8 (
                .pclk(pclk),
                .reset(reset),
                .clear(1'b0),
                .in_valid(1'b1),
                .ides_byte(pattern_byte),
                .byte_valid(osr8_valid),
                .byte_out(osr8_byte)
            );

            assign lane_valid[li] = lane_active[li] && (bypass_selected ? 1'b1 : osr8_valid);

            hb_byte_block_stat128_20260710 u_stat (
                .pclk(pclk),
                .reset(reset),
                .clear(bank_stat_clear_q),
                .byte_valid(stat_valid),
                .byte_in(stat_selected_byte),
                .block_seq(stat_block_seq_flat[(li*8)+:8]),
                .block_valid(stat_block_valid[li]),
                .run_count_out(stat_run_count_flat[(li*8)+:8]),
                .rle_payload_bytes(stat_rle_payload_bytes),
                .selected_payload_bytes(stat_selected_payload_bytes),
                .mode_rle(stat_mode_rle[li]),
                .last_byte_out(stat_last_byte_flat[(li*8)+:8]),
                .live_byte_count(stat_live_byte_count)
            );

            assign stat_rle_payload_low_flat[(li*8)+:8] = stat_rle_payload_bytes[7:0];
            assign stat_rle_payload_high[li] = stat_rle_payload_bytes[8];
            assign stat_selected_payload_low_flat[(li*8)+:8] = stat_selected_payload_bytes[7:0];
            assign stat_selected_payload_high[li] = stat_selected_payload_bytes[8];
            assign stat_live_count_flat[(li*7)+:7] = stat_live_byte_count;
        end
    endgenerate

    wire [7:0] stat_rd_seq =
        stat_block_seq_flat[(rd_ch * 8) +: 8];
    wire [7:0] stat_rd_run =
        stat_run_count_flat[(rd_ch * 8) +: 8];
    wire [7:0] stat_rd_rle_payload_low =
        stat_rle_payload_low_flat[(rd_ch * 8) +: 8];
    wire       stat_rd_rle_payload_high =
        stat_rle_payload_high[rd_ch];
    wire [7:0] stat_rd_selected_payload_low =
        stat_selected_payload_low_flat[(rd_ch * 8) +: 8];
    wire       stat_rd_selected_payload_high =
        stat_selected_payload_high[rd_ch];
    wire       stat_rd_mode_rle =
        stat_mode_rle[rd_ch];
    wire       stat_rd_block_valid =
        stat_block_valid[rd_ch];
    wire [7:0] stat_rd_last_byte =
        stat_last_byte_flat[(rd_ch * 8) +: 8];
    wire [6:0] stat_rd_live_count =
        stat_live_count_flat[(rd_ch * 7) +: 7];

    always @* begin
        case (rd_field)
            3'd0: rd_data = stat_rd_seq;
            3'd1: rd_data = stat_rd_run;
            3'd2: rd_data = stat_rd_rle_payload_low;
            3'd3: rd_data = {7'd0, stat_rd_rle_payload_high};
            3'd4: rd_data = stat_rd_selected_payload_low;
            3'd5: rd_data = {5'd0, stat_rd_mode_rle, stat_rd_selected_payload_high, stat_rd_block_valid};
            3'd6: rd_data = stat_rd_last_byte;
            default: rd_data = {1'b0, stat_rd_live_count};
        endcase
    end
endmodule

module spi_pll_osr16_lq144_top #(
    parameter [7:0] FW_VERSION = 8'h67,
    parameter integer CLKOUTD_SDIV = 4,
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire osc_50m,
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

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
    localparam [7:0] CLKOUTD_SDIV_U8 = CLKOUTD_SDIV;
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;

    wire sys_clk = osc_50m;

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = |por_shift;

    reg        clk_enable;
    reg [15:0] pll_reset_count;
    reg [16:0] lock_stable_count;
    reg [5:0]  pll_idsel;
    reg [5:0]  pll_fbdsel;
    reg [5:0]  pll_odsel;

    wire pll_reset = sys_reset || !clk_enable || (pll_reset_count != 16'd0);
    wire pll_clkout;
    wire pll_clkoutd;
    wire pll_lock;
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES_U17);
    wire clock_ready = clk_enable && pll_lock && lock_stable && !pll_reset;

    gowin_rpll_50m_dyn_id_fbd_sdiv2 #(
        .DEVICE("GW1N-4B"),
        .SDIV_SEL(CLKOUTD_SDIV)
    ) u_sample_rpll (
        .clkin(sys_clk),
        .reset(pll_reset),
        .idsel(pll_idsel),
        .fbdsel(pll_fbdsel),
        .odsel(pll_odsel),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

    wire capture_fclk = pll_clkout;
    wire capture_pclk = pll_clkoutd;

    wire        bus_wr_en;
    wire        bus_rd_en;
    wire [7:0]  bus_addr;
    wire [7:0]  bus_wdata;
    reg  [7:0]  bus_rdata;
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

    reg [7:0]  scratch;
    reg [7:0]  write_count;
    reg [7:0]  read_count;
    reg [7:0]  last_addr;
    reg [7:0]  last_wdata;
    reg [7:0]  config_tag;
    reg [31:0] target_rate_hz_shadow;
    reg [31:0] ides_fclk_hz_shadow;
    reg [31:0] pclk_hz_shadow;
    reg [31:0] pll_clkout_hz_shadow;

    reg        osr_enable_sys;
    reg [1:0]  osr_mode_sys;
    reg [15:0] channel_enable_sys;
    reg [1:0]  stat_pattern_sys;
    reg [7:0]  osr_status1;

    function osr_mode_is_supported;
        input [1:0] mode;
        begin
            osr_mode_is_supported = (mode == 2'd0) || (mode == 2'd3);
        end
    endfunction

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            clk_enable <= 1'b0;
            pll_reset_count <= RESET_HOLD_CYCLES_U16;
            lock_stable_count <= 17'd0;
            pll_idsel <= 6'd63;
            pll_fbdsel <= 6'd56;
            pll_odsel <= 6'b111111;
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            config_tag <= 8'd0;
            target_rate_hz_shadow <= 32'd0;
            ides_fclk_hz_shadow <= 32'd0;
            pclk_hz_shadow <= 32'd0;
            pll_clkout_hz_shadow <= 32'd0;
            osr_enable_sys <= 1'b0;
            osr_mode_sys <= 2'd0;
            channel_enable_sys <= 16'hffff;
            stat_pattern_sys <= 2'd0;
            osr_status1 <= 8'd0;
        end else begin
            if (pll_reset_count != 16'd0) begin
                pll_reset_count <= pll_reset_count - 16'd1;
            end

            if (pll_reset || !pll_lock) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end

            if (bus_rd_en) begin
                read_count <= read_count + 8'd1;
                last_addr <= bus_addr;
            end

            if (bus_wr_en) begin
                write_count <= write_count + 8'd1;
                last_addr <= bus_addr;
                last_wdata <= bus_wdata;
                case (bus_addr)
                    8'h02: scratch <= bus_wdata;
                    8'h20: begin
                        clk_enable <= bus_wdata[0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                        if (!bus_wdata[0]) begin
                            osr_enable_sys <= 1'b0;
                        end
                    end
                    8'h22: config_tag <= bus_wdata;
                    8'h24: target_rate_hz_shadow[7:0] <= bus_wdata;
                    8'h25: target_rate_hz_shadow[15:8] <= bus_wdata;
                    8'h26: target_rate_hz_shadow[23:16] <= bus_wdata;
                    8'h27: target_rate_hz_shadow[31:24] <= bus_wdata;
                    8'h28: ides_fclk_hz_shadow[7:0] <= bus_wdata;
                    8'h29: ides_fclk_hz_shadow[15:8] <= bus_wdata;
                    8'h2a: ides_fclk_hz_shadow[23:16] <= bus_wdata;
                    8'h2b: ides_fclk_hz_shadow[31:24] <= bus_wdata;
                    8'h2c: pclk_hz_shadow[7:0] <= bus_wdata;
                    8'h2d: pclk_hz_shadow[15:8] <= bus_wdata;
                    8'h2e: pclk_hz_shadow[23:16] <= bus_wdata;
                    8'h2f: pclk_hz_shadow[31:24] <= bus_wdata;
                    8'h30: begin
                        pll_idsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h31: begin
                        pll_fbdsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h33: begin
                        pll_odsel <= bus_wdata[5:0];
                        pll_reset_count <= RESET_HOLD_CYCLES_U16;
                    end
                    8'h34: begin
                        if (bus_wdata[0]) begin
                            pll_reset_count <= RESET_HOLD_CYCLES_U16;
                        end
                    end
                    8'h38: pll_clkout_hz_shadow[7:0] <= bus_wdata;
                    8'h39: pll_clkout_hz_shadow[15:8] <= bus_wdata;
                    8'h3a: pll_clkout_hz_shadow[23:16] <= bus_wdata;
                    8'h3b: pll_clkout_hz_shadow[31:24] <= bus_wdata;
                    8'h40: begin
                        if (!bus_wdata[0]) begin
                            osr_enable_sys <= 1'b0;
                        end else if (clock_ready &&
                                     osr_mode_is_supported(bus_wdata[2:1]) &&
                                     (channel_enable_sys != 16'd0)) begin
                            osr_mode_sys <= bus_wdata[2:1];
                            osr_enable_sys <= 1'b1;
                        end else begin
                            osr_status1[0] <= 1'b1;
                            osr_enable_sys <= 1'b0;
                        end
                    end
                    8'h41: begin
                        if (!osr_enable_sys) begin
                            channel_enable_sys[7:0] <= bus_wdata;
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    8'h42: begin
                        if (!osr_enable_sys) begin
                            channel_enable_sys[15:8] <= bus_wdata;
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    8'h45: osr_status1 <= osr_status1 & ~bus_wdata;
                    8'h46: begin
                        if (!osr_enable_sys) begin
                            stat_pattern_sys <= bus_wdata[1:0];
                        end else begin
                            osr_status1[1] <= 1'b1;
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

   reg        osr_enable_meta;
   reg        osr_enable_pclk;
   reg        osr_active_d;
   reg [1:0]  osr_mode_pclk;
   reg [1:0]  stat_pattern_pclk;
   reg [7:0]  stat_pattern_index;
   reg        stat_pattern_reset_pclk;
   reg [15:0] lane_active_pclk;
   reg [7:0]  pclk_count;
   reg [7:0]  ch0_byte_count;
   reg         ch0_valid_toggle;
    wire [31:0] total_byte_count_shadow = {20'd0, ch0_byte_count, 4'd0};

    wire osr_start_edge = osr_enable_pclk && !osr_active_d;
    wire osr_stop_edge = !osr_enable_pclk && osr_active_d;
   wire osr_active_pclk = |lane_active_pclk;
   wire [15:0] lane_valid;
   wire [127:0] stat_last_byte_flat;
   wire [31:0] stat_bank_rd_data_flat;

    genvar bi;
    generate
        for (bi = 0; bi < 4; bi = bi + 1) begin : g_stat_bank
            hb_stat4ch_bank_20260710 #(
                .BANK_INDEX(bi)
            ) u_bank (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .start_edge(osr_start_edge),
                .osr_mode_cfg(osr_mode_sys),
                .stat_pattern_cfg(stat_pattern_sys),
                .lane_active(lane_active_pclk[(bi*4)+:4]),
                .stat_pattern_index(stat_pattern_index),
                .rd_ch(bus_addr[4:3]),
                .rd_field(bus_addr[2:0]),
                .rd_data(stat_bank_rd_data_flat[(bi*8)+:8]),
                .lane_valid(lane_valid[(bi*4)+:4]),
                .stat_last_byte_flat(stat_last_byte_flat[(bi*32)+:32])
            );
        end
    endgenerate

    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            osr_enable_meta <= 1'b0;
            osr_enable_pclk <= 1'b0;
           osr_active_d <= 1'b0;
           osr_mode_pclk <= 2'd0;
           stat_pattern_pclk <= 2'd0;
           stat_pattern_index <= 8'd0;
           stat_pattern_reset_pclk <= 1'b0;
           lane_active_pclk <= 16'd0;
           pclk_count <= 8'd0;
           ch0_byte_count <= 8'd0;
           ch0_valid_toggle <= 1'b0;
        end else begin
           osr_enable_meta <= osr_enable_sys && clock_ready;
           osr_enable_pclk <= osr_enable_meta;
           osr_active_d <= osr_enable_pclk;
           stat_pattern_reset_pclk <= 1'b0;

            if (osr_start_edge) begin
                osr_mode_pclk <= osr_mode_sys;
                stat_pattern_pclk <= stat_pattern_sys;
                stat_pattern_index <= 8'd0;
                stat_pattern_reset_pclk <= 1'b1;
                lane_active_pclk <= channel_enable_sys;
                pclk_count <= 8'd0;
                ch0_byte_count <= 8'd0;
                ch0_valid_toggle <= 1'b0;
            end else if (stat_pattern_reset_pclk) begin
                stat_pattern_index <= 8'd0;
            end else if (osr_stop_edge) begin
                lane_active_pclk <= 16'd0;
            end else if (osr_active_pclk) begin
                pclk_count <= pclk_count + 8'd1;

                if (lane_valid[0]) begin
                    ch0_byte_count <= ch0_byte_count + 8'd1;
                    stat_pattern_index <= stat_pattern_index + 8'd1;
                    ch0_valid_toggle <= ~ch0_valid_toggle;
                end
            end
        end
    end

    wire [1:0] stat_rd_bank = bus_addr[6:5];
    wire [7:0] stat_rd_data =
        stat_bank_rd_data_flat[(stat_rd_bank * 8) +: 8];

    always @* begin
        if (bus_addr[7]) begin
            bus_rdata = stat_rd_data;
        end else begin
        case (bus_addr)
            8'h00: bus_rdata = 8'ha9;
            8'h01: bus_rdata = FW_VERSION;
            8'h02: bus_rdata = scratch;
            8'h03: bus_rdata = write_count;
            8'h04: bus_rdata = read_count;
            8'h05: bus_rdata = last_addr;
            8'h06: bus_rdata = last_wdata;
            8'h08: bus_rdata = {7'd0, irq};
            8'h20: bus_rdata = {7'd0, clk_enable};
            8'h21: bus_rdata = {4'd0, pll_reset, lock_stable, pll_lock, clk_enable};
            8'h22: bus_rdata = config_tag;
            8'h23: bus_rdata = 8'hd4;
            8'h24: bus_rdata = target_rate_hz_shadow[7:0];
            8'h25: bus_rdata = target_rate_hz_shadow[15:8];
            8'h26: bus_rdata = target_rate_hz_shadow[23:16];
            8'h27: bus_rdata = target_rate_hz_shadow[31:24];
            8'h28: bus_rdata = ides_fclk_hz_shadow[7:0];
            8'h29: bus_rdata = ides_fclk_hz_shadow[15:8];
            8'h2a: bus_rdata = ides_fclk_hz_shadow[23:16];
            8'h2b: bus_rdata = ides_fclk_hz_shadow[31:24];
            8'h2c: bus_rdata = pclk_hz_shadow[7:0];
            8'h2d: bus_rdata = pclk_hz_shadow[15:8];
            8'h2e: bus_rdata = pclk_hz_shadow[23:16];
            8'h2f: bus_rdata = pclk_hz_shadow[31:24];
            8'h30: bus_rdata = {2'd0, pll_idsel};
            8'h31: bus_rdata = {2'd0, pll_fbdsel};
            8'h32: bus_rdata = CLKOUTD_SDIV_U8;
            8'h33: bus_rdata = {2'd0, pll_odsel};
            8'h34: bus_rdata = 8'd0;
            8'h35: bus_rdata = lock_stable_count[7:0];
            8'h36: bus_rdata = lock_stable_count[15:8];
            8'h37: bus_rdata = {7'd0, lock_stable_count[16]};
            8'h38: bus_rdata = pll_clkout_hz_shadow[7:0];
            8'h39: bus_rdata = pll_clkout_hz_shadow[15:8];
            8'h3a: bus_rdata = pll_clkout_hz_shadow[23:16];
            8'h3b: bus_rdata = pll_clkout_hz_shadow[31:24];
            8'h3c: bus_rdata = 8'h16;
            8'h40: bus_rdata = {5'd0, osr_mode_sys, osr_enable_sys};
            8'h41: bus_rdata = channel_enable_sys[7:0];
            8'h42: bus_rdata = channel_enable_sys[15:8];
            8'h44: bus_rdata = {3'd0, osr_mode_pclk, osr_active_pclk, clock_ready, |osr_status1};
            8'h45: bus_rdata = osr_status1;
            8'h46: bus_rdata = {6'd0, stat_pattern_sys};
            8'h50: bus_rdata = pclk_count[7:0];
            8'h51: bus_rdata = 8'd0;
            8'h52: bus_rdata = 8'd0;
            8'h53: bus_rdata = 8'd0;
            8'h54: bus_rdata = ch0_byte_count[7:0];
            8'h55: bus_rdata = 8'd0;
            8'h56: bus_rdata = 8'd0;
            8'h57: bus_rdata = 8'd0;
            8'h58: bus_rdata = total_byte_count_shadow[7:0];
            8'h59: bus_rdata = total_byte_count_shadow[15:8];
            8'h5a: bus_rdata = total_byte_count_shadow[23:16];
            8'h5b: bus_rdata = total_byte_count_shadow[31:24];
            8'h70: bus_rdata = stat_last_byte_flat[7:0];
            8'h71: bus_rdata = stat_last_byte_flat[15:8];
            8'h72: bus_rdata = stat_last_byte_flat[23:16];
            8'h73: bus_rdata = stat_last_byte_flat[31:24];
            8'h74: bus_rdata = stat_last_byte_flat[39:32];
            8'h75: bus_rdata = stat_last_byte_flat[47:40];
            8'h76: bus_rdata = stat_last_byte_flat[55:48];
            8'h77: bus_rdata = stat_last_byte_flat[63:56];
            8'h78: bus_rdata = stat_last_byte_flat[71:64];
            8'h79: bus_rdata = stat_last_byte_flat[79:72];
            8'h7a: bus_rdata = stat_last_byte_flat[87:80];
            8'h7b: bus_rdata = stat_last_byte_flat[95:88];
            8'h7c: bus_rdata = stat_last_byte_flat[103:96];
            8'h7d: bus_rdata = stat_last_byte_flat[111:104];
            8'h7e: bus_rdata = stat_last_byte_flat[119:112];
            8'h7f: bus_rdata = stat_last_byte_flat[127:120];
            default: bus_rdata = 8'd0;
        endcase
        end
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = ch0_valid_toggle;
    assign dbg_pin25 = osr_active_pclk;
    assign dbg_pin26 = osr_mode_pclk[1];
   assign dbg_pin27 = stat_last_byte_flat[0];
   assign dbg_pin28 = stat_last_byte_flat[16];
    assign dbg_pin29 = |osr_status1;
    assign dbg_pin30 = clock_ready;
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = pll_lock;
    assign dbg_pin44 = lock_stable;
    assign dbg_pin45 = pll_reset ^ ch0_byte_count[4];
endmodule

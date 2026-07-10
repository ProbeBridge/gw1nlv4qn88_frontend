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

module spi_pll_osr16_lq144_top #(
    parameter [7:0] FW_VERSION = 8'h66,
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
    reg [15:0] lane_active_pclk;
    reg [7:0]  pclk_count;
    reg [7:0]  ch0_byte_count;
    reg [127:0] last_byte_flat;
    reg         ch0_valid_toggle;
    wire [31:0] total_byte_count_shadow = {20'd0, ch0_byte_count, 4'd0};

    wire osr_start_edge = osr_enable_pclk && !osr_active_d;
    wire osr_stop_edge = !osr_enable_pclk && osr_active_d;
    wire osr_active_pclk = |lane_active_pclk;
    wire [15:0] lane_valid;
    wire [127:0] lane_byte_flat;

    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_lane
            localparam integer KIND = gi % 4;
            wire [7:0] pattern_byte =
                (KIND == 0) ? 8'hff :
                (KIND == 1) ? 8'h00 :
                (KIND == 2) ? 8'h0f : 8'hf0;

            wire osr8_valid;
            wire [7:0] osr8_byte;
            wire bypass_selected = (osr_mode_pclk == 2'd0);
            wire lane_enabled = lane_active_pclk[gi];

            hb_osr8_filter_only_20260710 #(
                .INITIAL_FILTERED((KIND == 2) ? 1'b1 : 1'b0)
            ) u_osr8 (
                .pclk(capture_pclk),
                .reset(sys_reset),
                .clear(1'b0),
                .in_valid(1'b1),
                .ides_byte(pattern_byte),
                .byte_valid(osr8_valid),
                .byte_out(osr8_byte)
            );

            assign lane_valid[gi] = lane_enabled && (bypass_selected ? 1'b1 : osr8_valid);
            assign lane_byte_flat[(gi*8)+:8] = bypass_selected ? pattern_byte : osr8_byte;
        end
    endgenerate

    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            osr_enable_meta <= 1'b0;
            osr_enable_pclk <= 1'b0;
            osr_active_d <= 1'b0;
            osr_mode_pclk <= 2'd0;
            lane_active_pclk <= 16'd0;
            pclk_count <= 8'd0;
            ch0_byte_count <= 8'd0;
            last_byte_flat <= 128'd0;
            ch0_valid_toggle <= 1'b0;
        end else begin
            osr_enable_meta <= osr_enable_sys && clock_ready;
            osr_enable_pclk <= osr_enable_meta;
            osr_active_d <= osr_enable_pclk;

            if (osr_start_edge) begin
                osr_mode_pclk <= osr_mode_sys;
                lane_active_pclk <= channel_enable_sys;
                pclk_count <= 8'd0;
                ch0_byte_count <= 8'd0;
                last_byte_flat <= 128'd0;
                ch0_valid_toggle <= 1'b0;
            end else if (osr_stop_edge) begin
                lane_active_pclk <= 16'd0;
            end else if (osr_active_pclk) begin
                pclk_count <= pclk_count + 8'd1;

                if (lane_valid[0]) begin
                    ch0_byte_count <= ch0_byte_count + 8'd1;
                    ch0_valid_toggle <= ~ch0_valid_toggle;
                end

                if (lane_valid[0])  last_byte_flat[7:0]     <= lane_byte_flat[7:0];
                if (lane_valid[1])  last_byte_flat[15:8]    <= lane_byte_flat[15:8];
                if (lane_valid[2])  last_byte_flat[23:16]   <= lane_byte_flat[23:16];
                if (lane_valid[3])  last_byte_flat[31:24]   <= lane_byte_flat[31:24];
                if (lane_valid[4])  last_byte_flat[39:32]   <= lane_byte_flat[39:32];
                if (lane_valid[5])  last_byte_flat[47:40]   <= lane_byte_flat[47:40];
                if (lane_valid[6])  last_byte_flat[55:48]   <= lane_byte_flat[55:48];
                if (lane_valid[7])  last_byte_flat[63:56]   <= lane_byte_flat[63:56];
                if (lane_valid[8])  last_byte_flat[71:64]   <= lane_byte_flat[71:64];
                if (lane_valid[9])  last_byte_flat[79:72]   <= lane_byte_flat[79:72];
                if (lane_valid[10]) last_byte_flat[87:80]   <= lane_byte_flat[87:80];
                if (lane_valid[11]) last_byte_flat[95:88]   <= lane_byte_flat[95:88];
                if (lane_valid[12]) last_byte_flat[103:96]  <= lane_byte_flat[103:96];
                if (lane_valid[13]) last_byte_flat[111:104] <= lane_byte_flat[111:104];
                if (lane_valid[14]) last_byte_flat[119:112] <= lane_byte_flat[119:112];
                if (lane_valid[15]) last_byte_flat[127:120] <= lane_byte_flat[127:120];
            end
        end
    end

    always @* begin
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
            8'h70: bus_rdata = last_byte_flat[7:0];
            8'h71: bus_rdata = last_byte_flat[15:8];
            8'h72: bus_rdata = last_byte_flat[23:16];
            8'h73: bus_rdata = last_byte_flat[31:24];
            8'h74: bus_rdata = last_byte_flat[39:32];
            8'h75: bus_rdata = last_byte_flat[47:40];
            8'h76: bus_rdata = last_byte_flat[55:48];
            8'h77: bus_rdata = last_byte_flat[63:56];
            8'h78: bus_rdata = last_byte_flat[71:64];
            8'h79: bus_rdata = last_byte_flat[79:72];
            8'h7a: bus_rdata = last_byte_flat[87:80];
            8'h7b: bus_rdata = last_byte_flat[95:88];
            8'h7c: bus_rdata = last_byte_flat[103:96];
            8'h7d: bus_rdata = last_byte_flat[111:104];
            8'h7e: bus_rdata = last_byte_flat[119:112];
            8'h7f: bus_rdata = last_byte_flat[127:120];
            default: bus_rdata = 8'd0;
        endcase
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = ch0_valid_toggle;
    assign dbg_pin25 = osr_active_pclk;
    assign dbg_pin26 = osr_mode_pclk[1];
    assign dbg_pin27 = last_byte_flat[0];
    assign dbg_pin28 = last_byte_flat[16];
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

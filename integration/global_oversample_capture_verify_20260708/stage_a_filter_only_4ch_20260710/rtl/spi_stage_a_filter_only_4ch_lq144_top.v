`timescale 1ns/1ps

module spi_stage_a_filter_only_4ch_lq144_20260710_top (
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
    wire sys_pll_lock;

    gowin_rpll_50m_to_100m_20260710 u_sys_pll (
        .clkin(osc_50m),
        .clkout(sys_clk),
        .lock(sys_pll_lock)
    );

    reg [7:0] por_shift;
    always @(posedge sys_clk or negedge sys_pll_lock) begin
        if (!sys_pll_lock) begin
            por_shift <= 8'hff;
        end else begin
            por_shift <= {por_shift[6:0], 1'b0};
        end
    end
    wire sys_reset = !sys_pll_lock || |por_shift;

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
    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            ides_ch0_pclk <= 8'd0;
            ides_ch1_pclk <= 8'd0;
            ides_ch2_pclk <= 8'd0;
            ides_ch3_pclk <= 8'd0;
        end else begin
            ides_ch0_pclk <= ides_ch0;
            ides_ch1_pclk <= ides_ch1;
            ides_ch2_pclk <= ides_ch2;
            ides_ch3_pclk <= ides_ch3;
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
    wire filter_enable = capture_active_pclk && (osr_mode_active != 2'd0);

    hb_oversample_filter_decim_20260708 filter0 (
        .pclk(capture_pclk),
        .reset(sys_reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(filter_enable),
        .ides_byte(ides_ch0_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f0_valid),
        .byte_out(f0_byte)
    );

    hb_oversample_filter_decim_20260708 filter1 (
        .pclk(capture_pclk),
        .reset(sys_reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(filter_enable),
        .ides_byte(ides_ch1_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f1_valid),
        .byte_out(f1_byte)
    );

    hb_oversample_filter_decim_20260708 filter2 (
        .pclk(capture_pclk),
        .reset(sys_reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(filter_enable),
        .ides_byte(ides_ch2_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f2_valid),
        .byte_out(f2_byte)
    );

    hb_oversample_filter_decim_20260708 filter3 (
        .pclk(capture_pclk),
        .reset(sys_reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(filter_enable),
        .ides_byte(ides_ch3_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f3_valid),
        .byte_out(f3_byte)
    );

    wire bypass_valid = capture_active_pclk && (osr_mode_active == 2'd0);
    wire [3:0] filtered_valid = (osr_mode_active == 2'd0) ?
                                ({4{bypass_valid}} & channel_enable_active[3:0]) :
                                ({f3_valid, f2_valid, f1_valid, f0_valid} &
                                 channel_enable_active[3:0]);
    wire [7:0] out_ch0 = (osr_mode_active == 2'd0) ? ides_ch0_pclk : f0_byte;
    wire [7:0] out_ch1 = (osr_mode_active == 2'd0) ? ides_ch1_pclk : f1_byte;
    wire [7:0] out_ch2 = (osr_mode_active == 2'd0) ? ides_ch2_pclk : f2_byte;
    wire [7:0] out_ch3 = (osr_mode_active == 2'd0) ? ides_ch3_pclk : f3_byte;

    reg [31:0] byte_count0;
    reg [31:0] byte_count1;
    reg [31:0] byte_count2;
    reg [31:0] byte_count3;
    reg [7:0] byte_xor0;
    reg [7:0] byte_xor1;
    reg [7:0] byte_xor2;
    reg [7:0] byte_xor3;

    always @(posedge capture_pclk or posedge sys_reset) begin
        if (sys_reset) begin
            byte_count0 <= 32'd0;
            byte_count1 <= 32'd0;
            byte_count2 <= 32'd0;
            byte_count3 <= 32'd0;
            byte_xor0 <= 8'd0;
            byte_xor1 <= 8'd0;
            byte_xor2 <= 8'd0;
            byte_xor3 <= 8'd0;
        end else if (clear_pclk) begin
            byte_count0 <= 32'd0;
            byte_count1 <= 32'd0;
            byte_count2 <= 32'd0;
            byte_count3 <= 32'd0;
            byte_xor0 <= 8'd0;
            byte_xor1 <= 8'd0;
            byte_xor2 <= 8'd0;
            byte_xor3 <= 8'd0;
        end else begin
            if (filtered_valid[0]) begin
                byte_count0 <= byte_count0 + 1'b1;
                byte_xor0 <= byte_xor0 ^ out_ch0;
            end
            if (filtered_valid[1]) begin
                byte_count1 <= byte_count1 + 1'b1;
                byte_xor1 <= byte_xor1 ^ out_ch1;
            end
            if (filtered_valid[2]) begin
                byte_count2 <= byte_count2 + 1'b1;
                byte_xor2 <= byte_xor2 ^ out_ch2;
            end
            if (filtered_valid[3]) begin
                byte_count3 <= byte_count3 + 1'b1;
                byte_xor3 <= byte_xor3 ^ out_ch3;
            end
        end
    end

    assign dbg_pin23 = sample_pll_lock;
    assign dbg_pin24 = sample_clock_ready;
    assign dbg_pin25 = capture_active_pclk;
    assign dbg_pin26 = filtered_valid[0];
    assign dbg_pin27 = filtered_valid[1];
    assign dbg_pin28 = filtered_valid[2];
    assign dbg_pin29 = filtered_valid[3];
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

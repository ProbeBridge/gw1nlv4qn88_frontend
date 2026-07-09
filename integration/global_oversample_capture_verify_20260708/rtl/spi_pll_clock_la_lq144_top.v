`timescale 1ns/1ps

module spi_pll_clock_la_lq144_top #(
    parameter integer CLKOUTD_SDIV = 2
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

    wire sys_clk = osc_50m;

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = |por_shift;

    reg        clk_enable;
    reg [15:0] pll_reset_shift;
    reg [5:0]  pll_idsel;
    reg [5:0]  pll_fbdsel;
    reg [5:0]  pll_odsel;
    reg [1:0]  fclk_path_sel;

    wire pll_reset = sys_reset || !clk_enable || (|pll_reset_shift);
    wire pll_clkout;
    wire capture_fclk_base;
    wire capture_fclk_k10_div2;
    wire capture_fclk_k10;
    wire capture_fclk_k100_div2;
    wire capture_fclk_k100;
    wire capture_fclk_k200;
    wire capture_fclk;
    wire capture_pclk_raw;
    wire pll_lock;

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
        .clkoutd(capture_fclk_base),
        .lock(pll_lock)
    );

    gowin_clkdiv_local #(
        .DIV_MODE("2")
    ) u_fclk_k10_div2 (
        .hclkin(capture_fclk_base),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_fclk_k10_div2)
    );

    gowin_clkdiv_local #(
        .DIV_MODE("5")
    ) u_fclk_k10_div5 (
        .hclkin(capture_fclk_k10_div2),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_fclk_k10)
    );

    gowin_clkdiv_local #(
        .DIV_MODE("2")
    ) u_fclk_k100_div2 (
        .hclkin(capture_fclk_k10),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_fclk_k100_div2)
    );

    gowin_clkdiv_local #(
        .DIV_MODE("5")
    ) u_fclk_k100_div5 (
        .hclkin(capture_fclk_k100_div2),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_fclk_k100)
    );

    gowin_clkdiv_local #(
        .DIV_MODE("2")
    ) u_fclk_k200_div2 (
        .hclkin(capture_fclk_k100),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_fclk_k200)
    );

    wire [3:0] fclk_dcs_sel =
        (fclk_path_sel == 2'd0) ? 4'b0001 :
        (fclk_path_sel == 2'd1) ? 4'b0010 :
        (fclk_path_sel == 2'd2) ? 4'b0100 :
                                  4'b1000;

`ifdef SIM
    assign capture_fclk =
        (fclk_path_sel == 2'd0) ? capture_fclk_base :
        (fclk_path_sel == 2'd1) ? capture_fclk_k10 :
        (fclk_path_sel == 2'd2) ? capture_fclk_k100 :
                                  capture_fclk_k200;
`else
    wire gw_gnd_dcs = 1'b0;
    DCS u_capture_fclk_dcs (
        .CLKOUT(capture_fclk),
        .CLK0(capture_fclk_base),
        .CLK1(capture_fclk_k10),
        .CLK2(capture_fclk_k100),
        .CLK3(capture_fclk_k200),
        .CLKSEL(fclk_dcs_sel),
        .SELFORCE(gw_gnd_dcs)
    );
    defparam u_capture_fclk_dcs.DCS_MODE = "RISING";
`endif

    gowin_clkdiv4_local u_capture_pclk_div4 (
        .hclkin(capture_fclk),
        .reset(pll_reset || !pll_lock),
        .clkout(capture_pclk_raw)
    );

    wire capture_pclk = clk_enable && pll_lock ? capture_pclk_raw : 1'b0;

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
    reg [1:0]  sys_div_count;

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            clk_enable <= 1'b0;
            pll_idsel <= 6'd63;
            pll_fbdsel <= 6'd48;
            pll_odsel <= 6'b111111;
            fclk_path_sel <= 2'd0;
            pll_reset_shift <= 16'hffff;
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            config_tag <= 8'd0;
            target_rate_hz_shadow <= 32'd0;
            ides_fclk_hz_shadow <= 32'd0;
            pclk_hz_shadow <= 32'd0;
            sys_div_count <= 2'd0;
        end else begin
            sys_div_count <= sys_div_count + 2'd1;
            pll_reset_shift <= {1'b0, pll_reset_shift[15:1]};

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
                        pll_reset_shift <= 16'hffff;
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
                        pll_reset_shift <= 16'hffff;
                    end
                    8'h31: begin
                        pll_fbdsel <= bus_wdata[5:0];
                        pll_reset_shift <= 16'hffff;
                    end
                    8'h33: begin
                        pll_odsel <= bus_wdata[5:0];
                        pll_reset_shift <= 16'hffff;
                    end
                    8'h35: begin
                        fclk_path_sel <= bus_wdata[1:0];
                        pll_reset_shift <= 16'hffff;
                    end
                    8'h34: begin
                        if (bus_wdata[0]) begin
                            pll_reset_shift <= 16'hffff;
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

    always @* begin
        case (bus_addr)
            8'h00: bus_rdata = 8'ha9;
            8'h01: bus_rdata = 8'h62;
            8'h02: bus_rdata = scratch;
            8'h03: bus_rdata = write_count;
            8'h04: bus_rdata = read_count;
            8'h05: bus_rdata = last_addr;
            8'h06: bus_rdata = last_wdata;
            8'h08: bus_rdata = {7'd0, irq};
            8'h20: bus_rdata = {7'd0, clk_enable};
            8'h21: bus_rdata = {5'd0, pll_reset, pll_lock, clk_enable};
            8'h22: bus_rdata = config_tag;
            8'h23: bus_rdata = 8'd0;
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
            8'h35: bus_rdata = {6'd0, fclk_path_sel};
            8'h36: begin
                case (fclk_path_sel)
                    2'd0: bus_rdata = 8'd1;
                    2'd1: bus_rdata = 8'd10;
                    2'd2: bus_rdata = 8'd100;
                    default: bus_rdata = 8'd200;
                endcase
            end
            default: bus_rdata = 8'd0;
        endcase
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = clk_enable;
    assign dbg_pin25 = pll_lock;
    assign dbg_pin26 = fclk_path_sel[0];
    assign dbg_pin27 = fclk_path_sel[1];
    assign dbg_pin28 = config_tag[0];
    assign dbg_pin29 = config_tag[1];
    assign dbg_pin30 = config_tag[2];
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = pll_reset;
    assign dbg_pin41 = CLKOUTD_SDIV_U8[0];
    assign dbg_pin42 = CLKOUTD_SDIV_U8[1];
    assign dbg_pin43 = capture_fclk_k10;
    assign dbg_pin44 = capture_fclk_k100;
    assign dbg_pin45 = capture_fclk_k200;
endmodule

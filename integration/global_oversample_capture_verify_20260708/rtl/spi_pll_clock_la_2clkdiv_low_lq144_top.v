`timescale 1ns/1ps

module spi_pll_clock_la_2clkdiv_low_core #(
    parameter DEVICE = "GW1N-4B",
    parameter [7:0] FW_VERSION = 8'h63,
    parameter [7:0] PROFILE_ID = 8'h01,
    parameter integer CLKOUT_HZ = 5_000_000,
    parameter integer CLKOUTD_HZ = 2_500_000,
    parameter integer FCLK_HZ = 500_000,
    parameter integer PCLK_HZ = 125_000,
    parameter integer RPLL_IDIV_SEL = 9,
    parameter integer RPLL_FBDIV_SEL = 0,
    parameter integer RPLL_ODIV_SEL = 128,
    parameter integer RPLL_SDIV_SEL = 2,
    parameter PRE_DIV_MODE = "5",
    parameter integer PRE_DIV_VALUE = 5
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
    localparam [16:0] LOCK_STABLE_CYCLES = 17'd100000;

    wire sys_clk = osc_50m;

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end
    wire sys_reset = |por_shift;

    reg        clk_enable;
    reg [15:0] pll_reset_shift;
    reg [16:0] lock_stable_count;

    wire pll_reset = sys_reset || !clk_enable || (|pll_reset_shift);
    wire pll_clkout;
    wire pll_clkoutd;
    wire pll_lock;
    wire pll_hclk;
    wire capture_fclk_raw;
    wire capture_pclk_raw;
    wire lock_stable = (lock_stable_count == LOCK_STABLE_CYCLES);

    gowin_rpll_50m_static_low #(
        .DEVICE(DEVICE),
        .IDIV_SEL(RPLL_IDIV_SEL),
        .FBDIV_SEL(RPLL_FBDIV_SEL),
        .ODIV_SEL(RPLL_ODIV_SEL),
        .SDIV_SEL(RPLL_SDIV_SEL)
    ) u_low_rpll (
        .clkin(sys_clk),
        .reset(pll_reset),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

`ifdef SIM
    assign pll_hclk = pll_clkoutd;
`else
    DHCEN u_clkoutd_dhcen (
        .CLKIN(pll_clkoutd),
        .CE(1'b0),
        .CLKOUT(pll_hclk)
    );
`endif

    gowin_clkdiv_local #(
        .DIV_MODE(PRE_DIV_MODE)
    ) u_fclk_prediv (
        .hclkin(pll_hclk),
        .reset(pll_reset || !lock_stable),
        .clkout(capture_fclk_raw)
    );

    gowin_clkdiv4_local u_capture_pclk_div4 (
        .hclkin(capture_fclk_raw),
        .reset(pll_reset || !lock_stable),
        .clkout(capture_pclk_raw)
    );

    wire capture_fclk = clk_enable && lock_stable ? capture_fclk_raw : 1'b0;
    wire capture_pclk = clk_enable && lock_stable ? capture_pclk_raw : 1'b0;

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

    reg [7:0] scratch;
    reg [7:0] write_count;
    reg [7:0] read_count;
    reg [7:0] last_addr;
    reg [7:0] last_wdata;
    reg [1:0] sys_div_count;

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            clk_enable <= 1'b0;
            pll_reset_shift <= 16'hffff;
            lock_stable_count <= 17'd0;
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            sys_div_count <= 2'd0;
        end else begin
            sys_div_count <= sys_div_count + 2'd1;

            if (pll_reset) begin
                lock_stable_count <= 17'd0;
            end else if (!pll_lock) begin
                lock_stable_count <= 17'd0;
            end else if (!lock_stable) begin
                lock_stable_count <= lock_stable_count + 17'd1;
            end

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

    function [7:0] byte_at;
        input [31:0] value;
        input [1:0] index;
        begin
            case (index)
                2'd0: byte_at = value[7:0];
                2'd1: byte_at = value[15:8];
                2'd2: byte_at = value[23:16];
                default: byte_at = value[31:24];
            endcase
        end
    endfunction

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
            8'h22: bus_rdata = PROFILE_ID;
            8'h23: bus_rdata = PRE_DIV_VALUE[7:0];
            8'h24: bus_rdata = byte_at(CLKOUT_HZ, 2'd0);
            8'h25: bus_rdata = byte_at(CLKOUT_HZ, 2'd1);
            8'h26: bus_rdata = byte_at(CLKOUT_HZ, 2'd2);
            8'h27: bus_rdata = byte_at(CLKOUT_HZ, 2'd3);
            8'h28: bus_rdata = byte_at(CLKOUTD_HZ, 2'd0);
            8'h29: bus_rdata = byte_at(CLKOUTD_HZ, 2'd1);
            8'h2a: bus_rdata = byte_at(CLKOUTD_HZ, 2'd2);
            8'h2b: bus_rdata = byte_at(CLKOUTD_HZ, 2'd3);
            8'h2c: bus_rdata = byte_at(FCLK_HZ, 2'd0);
            8'h2d: bus_rdata = byte_at(FCLK_HZ, 2'd1);
            8'h2e: bus_rdata = byte_at(FCLK_HZ, 2'd2);
            8'h2f: bus_rdata = byte_at(FCLK_HZ, 2'd3);
            8'h30: bus_rdata = byte_at(PCLK_HZ, 2'd0);
            8'h31: bus_rdata = byte_at(PCLK_HZ, 2'd1);
            8'h32: bus_rdata = byte_at(PCLK_HZ, 2'd2);
            8'h33: bus_rdata = byte_at(PCLK_HZ, 2'd3);
            8'h34: bus_rdata = 8'd0;
            8'h35: bus_rdata = RPLL_IDIV_SEL[7:0];
            8'h36: bus_rdata = RPLL_FBDIV_SEL[7:0];
            8'h37: bus_rdata = RPLL_ODIV_SEL[7:0];
            8'h38: bus_rdata = RPLL_SDIV_SEL[7:0];
            8'h39: bus_rdata = lock_stable_count[7:0];
            8'h3a: bus_rdata = lock_stable_count[15:8];
            8'h3b: bus_rdata = {7'd0, lock_stable_count[16]};
            default: bus_rdata = 8'd0;
        endcase
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = clk_enable;
    assign dbg_pin25 = pll_lock;
    assign dbg_pin26 = lock_stable;
    assign dbg_pin27 = pll_reset;
    assign dbg_pin28 = PROFILE_ID[0];
    assign dbg_pin29 = PROFILE_ID[1];
    assign dbg_pin30 = PROFILE_ID[2];
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = capture_fclk;
    assign dbg_pin44 = clk_enable && lock_stable ? pll_clkoutd : 1'b0;
    assign dbg_pin45 = clk_enable && lock_stable ? pll_clkout : sys_div_count[1];
endmodule

module spi_pll_clock_la_2clkdiv_low_125k_lq144_top (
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
    spi_pll_clock_la_2clkdiv_low_core #(
        .FW_VERSION(8'h63),
        .PROFILE_ID(8'h15),
        .CLKOUT_HZ(5_000_000),
        .CLKOUTD_HZ(2_500_000),
        .FCLK_HZ(500_000),
        .PCLK_HZ(125_000),
        .RPLL_IDIV_SEL(9),
        .RPLL_FBDIV_SEL(0),
        .RPLL_ODIV_SEL(128),
        .RPLL_SDIV_SEL(2),
        .PRE_DIV_MODE("5"),
        .PRE_DIV_VALUE(5)
    ) u_core (
        .osc_50m(osc_50m),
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

module spi_pll_clock_la_2clkdiv_low_97k_lq144_top (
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
    spi_pll_clock_la_2clkdiv_low_core #(
        .FW_VERSION(8'h63),
        .PROFILE_ID(8'h97),
        .CLKOUT_HZ(3_125_000),
        .CLKOUTD_HZ(1_562_500),
        .FCLK_HZ(390_625),
        .PCLK_HZ(97_656),
        .RPLL_IDIV_SEL(15),
        .RPLL_FBDIV_SEL(0),
        .RPLL_ODIV_SEL(128),
        .RPLL_SDIV_SEL(2),
        .PRE_DIV_MODE("4"),
        .PRE_DIV_VALUE(4)
    ) u_core (
        .osc_50m(osc_50m),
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

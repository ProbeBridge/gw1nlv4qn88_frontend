`timescale 1ns/1ps

module spi_pll_sdiv4_direct_la_lq144_top #(
    parameter [7:0] FW_VERSION = 8'h65,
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

    wire capture_fclk = clock_ready ? pll_clkout : 1'b0;
    wire capture_pclk = clock_ready ? pll_clkoutd : 1'b0;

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
    reg [1:0]  sys_div_count;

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
            sys_div_count <= 2'd0;
        end else begin
            sys_div_count <= sys_div_count + 2'd1;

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
                    default: begin
                    end
                endcase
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
            default: bus_rdata = 8'd0;
        endcase
    end

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = capture_fclk;
    assign dbg_pin25 = pll_lock;
    assign dbg_pin26 = lock_stable;
    assign dbg_pin27 = pll_reset;
    assign dbg_pin28 = config_tag[0];
    assign dbg_pin29 = config_tag[1];
    assign dbg_pin30 = config_tag[2];
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = capture_fclk;
    assign dbg_pin44 = capture_pclk;
    assign dbg_pin45 = clock_ready ? pll_clkout : sys_div_count[1];
endmodule

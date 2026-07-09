`timescale 1ns / 1ps

module spi_ila_sys_lq144_top (
`ifdef SIM
    input  wire osc_20m,
`endif
    input  wire spi_cs_n,
    input  wire spi_sck,
    input  wire spi_mosi,
    output wire spi_miso,
    output wire irq,

    output wire dbg_pin15,
    output wire dbg_pin11,
    output wire dbg_pin9,
    output wire dbg_pin7,
    output wire dbg_pin142,
    output wire dbg_pin141
);
    wire sys_clk;

`ifdef SIM
    assign sys_clk = osc_20m;
`else
    OSC u_sys_osc (
        .OSCOUT(sys_clk)
    );
    defparam u_sys_osc.FREQ_DIV = 10;
    defparam u_sys_osc.DEVICE = "GW1N-4B";
`endif

    reg [7:0] por_shift = 8'hff;
    always @(posedge sys_clk) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end

    wire sys_reset = |por_shift;

    wire        bus_wr_en;
    wire        bus_rd_en;
    wire [31:0] bus_addr;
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
    reg [7:0] probe_sel;
    reg [31:0] trig_mask_lo;
    reg [31:0] trig_value_lo;
    reg [8:0] post_depth;
    reg [8:0] ila_rd_addr;
    reg [7:0] sys_sample_counter;
    reg bus_wr_seen_toggle;
    reg bus_rd_seen_toggle;

    reg ila_arm_pulse;
    reg ila_disarm_pulse;
    reg ila_clear_done_pulse;
    reg ila_force_trigger_pulse;

    wire [35:0] ila_probe_data;
    wire [35:0] ila_trig_mask = {4'd0, trig_mask_lo};
    wire [35:0] ila_trig_value = {4'd0, trig_value_lo};
    wire [35:0] ila_rd_data;
    wire ila_armed;
    wire ila_triggered;
    wire ila_done;
    wire [8:0] ila_trigger_addr;
    wire [8:0] ila_final_wr_addr;
    wire [8:0] ila_wr_addr;
    wire [8:0] ila_sample_count;

    assign ila_probe_data = {
        5'h15,
        sys_sample_counter,
        ila_done,
        ila_triggered,
        ila_armed,
        ila_force_trigger_pulse,
        ila_arm_pulse,
        bus_rd_en,
        bus_wr_en,
        last_wdata,
        last_addr
    };

    hb_ila_sdp36 u_ila_sys (
        .clk(sys_clk),
        .reset(sys_reset),
        .arm(ila_arm_pulse),
        .disarm(ila_disarm_pulse),
        .clear_done(ila_clear_done_pulse),
        .force_trigger(ila_force_trigger_pulse),
        .probe_data(ila_probe_data),
        .trig_mask(ila_trig_mask),
        .trig_value(ila_trig_value),
        .post_depth(post_depth),
        .rd_addr(ila_rd_addr),
        .rd_data(ila_rd_data),
        .armed(ila_armed),
        .triggered(ila_triggered),
        .done(ila_done),
        .trigger_addr(ila_trigger_addr),
        .final_wr_addr(ila_final_wr_addr),
        .wr_addr(ila_wr_addr),
        .sample_count(ila_sample_count)
    );

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            probe_sel <= 8'd0;
            trig_mask_lo <= 32'd0;
            trig_value_lo <= 32'd0;
            post_depth <= 9'd8;
            ila_rd_addr <= 9'd0;
            sys_sample_counter <= 8'd0;
            bus_wr_seen_toggle <= 1'b0;
            bus_rd_seen_toggle <= 1'b0;
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;
        end else begin
            sys_sample_counter <= sys_sample_counter + 8'd1;
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;

            if (bus_rd_en) begin
                read_count <= read_count + 8'd1;
                last_addr <= bus_addr[7:0];
                bus_rd_seen_toggle <= ~bus_rd_seen_toggle;
            end

            if (bus_wr_en) begin
                write_count <= write_count + 8'd1;
                last_addr <= bus_addr[7:0];
                last_wdata <= bus_wdata;
                bus_wr_seen_toggle <= ~bus_wr_seen_toggle;

                case (bus_addr[7:0])
                    8'h02: scratch <= bus_wdata;
                    8'h20: begin
                        ila_arm_pulse <= bus_wdata[0];
                        ila_disarm_pulse <= bus_wdata[1];
                        ila_clear_done_pulse <= bus_wdata[2];
                        ila_force_trigger_pulse <= bus_wdata[3];
                    end
                    8'h22: probe_sel <= bus_wdata;
                    8'h24: trig_mask_lo[7:0] <= bus_wdata;
                    8'h25: trig_mask_lo[15:8] <= bus_wdata;
                    8'h26: trig_mask_lo[23:16] <= bus_wdata;
                    8'h27: trig_mask_lo[31:24] <= bus_wdata;
                    8'h28: trig_value_lo[7:0] <= bus_wdata;
                    8'h29: trig_value_lo[15:8] <= bus_wdata;
                    8'h2a: trig_value_lo[23:16] <= bus_wdata;
                    8'h2b: trig_value_lo[31:24] <= bus_wdata;
                    8'h2c: post_depth[7:0] <= bus_wdata;
                    8'h2d: post_depth[8] <= bus_wdata[0];
                    8'h30: ila_rd_addr[7:0] <= bus_wdata;
                    8'h31: ila_rd_addr[8] <= bus_wdata[0];
                    default: begin
                    end
                endcase
            end
        end
    end

    always @* begin
        case (bus_addr[7:0])
            8'h00: bus_rdata = 8'ha6;
            8'h01: bus_rdata = 8'h10;
            8'h02: bus_rdata = scratch;
            8'h03: bus_rdata = write_count;
            8'h04: bus_rdata = read_count;
            8'h05: bus_rdata = last_addr;
            8'h06: bus_rdata = last_wdata;
            8'h08: bus_rdata = {7'd0, irq};
            8'h20: bus_rdata = 8'd0;
            8'h21: bus_rdata = {2'd0, ila_done, ila_triggered, ila_armed, 1'b0, 1'b0, 1'b0};
            8'h22: bus_rdata = probe_sel;
            8'h24: bus_rdata = trig_mask_lo[7:0];
            8'h25: bus_rdata = trig_mask_lo[15:8];
            8'h26: bus_rdata = trig_mask_lo[23:16];
            8'h27: bus_rdata = trig_mask_lo[31:24];
            8'h28: bus_rdata = trig_value_lo[7:0];
            8'h29: bus_rdata = trig_value_lo[15:8];
            8'h2a: bus_rdata = trig_value_lo[23:16];
            8'h2b: bus_rdata = trig_value_lo[31:24];
            8'h2c: bus_rdata = post_depth[7:0];
            8'h2d: bus_rdata = {7'd0, post_depth[8]};
            8'h30: bus_rdata = ila_rd_addr[7:0];
            8'h31: bus_rdata = {7'd0, ila_rd_addr[8]};
            8'h32: bus_rdata = ila_rd_data[7:0];
            8'h33: bus_rdata = ila_rd_data[15:8];
            8'h34: bus_rdata = ila_rd_data[23:16];
            8'h35: bus_rdata = ila_rd_data[31:24];
            8'h36: bus_rdata = ila_trigger_addr[7:0];
            8'h37: bus_rdata = {7'd0, ila_trigger_addr[8]};
            8'h38: bus_rdata = ila_final_wr_addr[7:0];
            8'h39: bus_rdata = {7'd0, ila_final_wr_addr[8]};
            8'h3a: bus_rdata = ila_wr_addr[7:0];
            8'h3b: bus_rdata = {7'd0, ila_wr_addr[8]};
            8'h3c: bus_rdata = ila_sample_count[7:0];
            8'h3d: bus_rdata = {7'd0, ila_sample_count[8]};
            default: bus_rdata = 8'd0;
        endcase
    end

    assign dbg_pin15 = ila_armed;
    assign dbg_pin11 = ila_triggered;
    assign dbg_pin9 = ila_done;
    assign dbg_pin7 = dbg_spi_req_toggle;
    assign dbg_pin142 = bus_wr_seen_toggle;
    assign dbg_pin141 = bus_rd_seen_toggle;
endmodule

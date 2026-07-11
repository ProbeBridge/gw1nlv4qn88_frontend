`timescale 1ns / 1ps

module qspi_ila_sys_lq144_top (
    input  wire       osc_20m,
    input  wire       qspi_cs_n,
    input  wire       qspi_sck,
    inout  wire [3:0] qspi_dq,
    output wire       irq
);
    reg [7:0] por_shift = 8'hff;
    always @(posedge osc_20m) begin
        por_shift <= {por_shift[6:0], 1'b0};
    end

    wire sys_clk = osc_20m;
    wire sys_reset = |por_shift;

    wire        bus_wr_en;
    wire        bus_rd_en;
    wire [31:0] bus_addr;
    wire [7:0]  bus_wdata;
    reg  [7:0]  bus_rdata;
    wire        dbg_qspi_req_toggle;
    wire        dbg_sys_wr_toggle;
    wire        dbg_sys_rd_toggle;
    wire [3:0]  dbg_dq_in;
    wire [3:0]  dbg_dq_out;
    wire [3:0]  dbg_dq_oe;
    wire [7:0]  dbg_opcode;
    wire [3:0]  dbg_state;

    qspi_reg_bridge u_qspi_reg_bridge (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .qspi_cs_n(qspi_cs_n),
        .qspi_sck(qspi_sck),
        .qspi_dq(qspi_dq),
        .irq(irq),
        .sys_wr_en(bus_wr_en),
        .sys_rd_en(bus_rd_en),
        .sys_addr(bus_addr),
        .sys_wdata(bus_wdata),
        .sys_rdata(bus_rdata),
        .dbg_qspi_req_toggle(dbg_qspi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle),
        .dbg_dq_in(dbg_dq_in),
        .dbg_dq_out(dbg_dq_out),
        .dbg_dq_oe(dbg_dq_oe),
        .dbg_opcode(dbg_opcode),
        .dbg_state(dbg_state)
    );

    reg [7:0] scratch;
    reg [7:0] scratch_window [0:63];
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

    reg ila_arm_pulse;
    reg ila_disarm_pulse;
    reg ila_clear_done_pulse;
    reg ila_force_trigger_pulse;
    reg [7:0] force_event_addr;
    reg [7:0] force_event_data;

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
    wire [7:0] probe_addr = ila_force_trigger_pulse ? force_event_addr :
                             ((bus_wr_en || bus_rd_en) ? bus_addr[7:0] : last_addr);
    wire [7:0] probe_data = ila_force_trigger_pulse ? force_event_data :
                             (bus_wr_en ? bus_wdata : last_wdata);

    assign ila_probe_data = {
        2'b10,
        dbg_state[2:0],
        dbg_dq_oe,
        dbg_dq_out,
        ila_done,
        ila_triggered,
        ila_armed,
        ila_force_trigger_pulse,
        ila_arm_pulse,
        bus_rd_en,
        bus_wr_en,
        probe_data,
        probe_addr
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

    integer init_i;
    initial begin
        for (init_i = 0; init_i < 64; init_i = init_i + 1) begin
            scratch_window[init_i] = 8'h00;
        end
    end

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
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;
            force_event_addr <= 8'd0;
            force_event_data <= 8'd0;
        end else begin
            sys_sample_counter <= sys_sample_counter + 8'd1;
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;

            if (bus_rd_en) begin
                read_count <= read_count + 8'd1;
                last_addr <= bus_addr[7:0];
            end

            if (bus_wr_en) begin
                write_count <= write_count + 8'd1;
                last_addr <= bus_addr[7:0];
                last_wdata <= bus_wdata;

                if ((bus_addr[7:6] == 2'b10) && (bus_addr[31:8] == 24'd0)) begin
                    scratch_window[bus_addr[5:0]] <= bus_wdata;
                end else begin
                    case (bus_addr[7:0])
                        8'h02: scratch <= bus_wdata;
                        8'h20: begin
                            ila_arm_pulse <= bus_wdata[0];
                            ila_disarm_pulse <= bus_wdata[1];
                            ila_clear_done_pulse <= bus_wdata[2];
                            ila_force_trigger_pulse <= bus_wdata[3];
                            if (bus_wdata[3]) begin
                                force_event_addr <= bus_addr[7:0];
                                force_event_data <= bus_wdata;
                            end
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
    end

    always @* begin
        if ((bus_addr[7:6] == 2'b10) && (bus_addr[31:8] == 24'd0)) begin
            bus_rdata = scratch_window[bus_addr[5:0]];
        end else begin
            case (bus_addr[7:0])
                8'h00: bus_rdata = 8'ha7;
                8'h01: bus_rdata = 8'h20;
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
    end
endmodule

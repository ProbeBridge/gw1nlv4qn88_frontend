`timescale 1ns / 1ps

module spi_stage_a_ila_lq144_top (
`ifdef SIM
    input  wire osc_20m,
`endif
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
    wire capture_pclk = sys_clk;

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
    reg [31:0] trig_mask_lo;
    reg [31:0] trig_value_lo;
    reg [8:0] post_depth;
    reg [8:0] ila_rd_addr;
    reg [7:0] synth_counter;
    reg bus_wr_seen_toggle;
    reg bus_rd_seen_toggle;

    reg ila_arm_pulse;
    reg ila_disarm_pulse;
    reg ila_clear_done_pulse;
    reg ila_force_trigger_pulse;

    wire        stage_reg_we = bus_wr_en && (bus_addr[7:0] >= 8'h40) && (bus_addr[7:0] <= 8'h5f);
    wire [7:0]  stage_reg_addr = bus_addr[7:0] - 8'h40;
    wire [7:0]  stage_reg_rdata;

    reg         desc_rd_en;
    wire [63:0] desc_rd_data;
    wire        desc_rd_valid;
    wire        desc_empty;
    wire        desc_full;
    reg         rel_wr_en;
    reg  [1:0]  rel_ch;
    reg  [1:0]  rel_slot;
    wire        rel_full;
    reg  [8:0]  raw_rd_addr;
    wire [35:0] raw_rd_data;
    wire [1:0]  osr_mode_active_dbg;
    wire [15:0] channel_enable_active_dbg;
    wire [5:0]  pll_idiv_sel_active_dbg;
    wire [5:0]  pll_fbdiv_sel_active_dbg;
    wire [3:0]  pll_odiv_code_active_dbg;
    wire        dbg_capture_active_pclk;
    wire [3:0]  dbg_byte_valid_to_ring;
    wire [15:0] dbg_slot_busy_mask;
    wire        dbg_raw_wr_en;
    wire [8:0]  dbg_raw_wr_addr;
    wire [35:0] dbg_raw_wr_data;
    wire        dbg_desc_wr_en;
    wire [63:0] dbg_desc_wr_data;
    wire [3:0]  dbg_wrq_level;
    wire [2:0]  dbg_desc_emit_count;
    wire        dbg_desc_overflow;
    wire        dbg_release_overflow;
    wire        dbg_slot_overrun;

    wire [7:0] synth_ch0 = synth_counter;
    wire [7:0] synth_ch1 = {synth_counter[6:0], synth_counter[7]};
    wire [7:0] synth_ch2 = synth_counter[0] ? 8'hff : 8'h00;
    wire [7:0] synth_ch3 = 8'ha5 ^ synth_counter;

    hb_global_oversample_stage_a_20260708 u_stage_a (
        .sys_clk(sys_clk),
        .capture_pclk(capture_pclk),
        .reset(sys_reset),
        .reg_we(stage_reg_we),
        .reg_addr(stage_reg_addr),
        .reg_wdata(bus_wdata),
        .reg_raddr(stage_reg_addr),
        .reg_rdata(stage_reg_rdata),
        .ides_valid(1'b1),
        .ides_ch0(synth_ch0),
        .ides_ch1(synth_ch1),
        .ides_ch2(synth_ch2),
        .ides_ch3(synth_ch3),
        .desc_rd_en(desc_rd_en),
        .desc_rd_data(desc_rd_data),
        .desc_rd_valid(desc_rd_valid),
        .desc_empty(desc_empty),
        .desc_full(desc_full),
        .rel_wr_en(rel_wr_en),
        .rel_ch(rel_ch),
        .rel_slot(rel_slot),
        .rel_full(rel_full),
        .raw_rd_addr(raw_rd_addr),
        .raw_rd_data(raw_rd_data),
        .osr_mode_active_dbg(osr_mode_active_dbg),
        .channel_enable_active_dbg(channel_enable_active_dbg),
        .pll_idiv_sel_active_dbg(pll_idiv_sel_active_dbg),
        .pll_fbdiv_sel_active_dbg(pll_fbdiv_sel_active_dbg),
        .pll_odiv_code_active_dbg(pll_odiv_code_active_dbg),
        .dbg_capture_active_pclk(dbg_capture_active_pclk),
        .dbg_byte_valid_to_ring(dbg_byte_valid_to_ring),
        .dbg_slot_busy_mask(dbg_slot_busy_mask),
        .dbg_raw_wr_en(dbg_raw_wr_en),
        .dbg_raw_wr_addr(dbg_raw_wr_addr),
        .dbg_raw_wr_data(dbg_raw_wr_data),
        .dbg_desc_wr_en(dbg_desc_wr_en),
        .dbg_desc_wr_data(dbg_desc_wr_data),
        .dbg_wrq_level(dbg_wrq_level),
        .dbg_desc_emit_count(dbg_desc_emit_count),
        .dbg_desc_overflow(dbg_desc_overflow),
        .dbg_release_overflow(dbg_release_overflow),
        .dbg_slot_overrun(dbg_slot_overrun)
    );

    reg        desc_latched_valid;
    reg        desc_read_pending;
    reg [63:0] desc_latched;

    wire stage_error = dbg_desc_overflow || dbg_release_overflow || dbg_slot_overrun;

    wire [35:0] ila_probe_data = {
        4'ha,
        synth_counter[0],
        stage_error,
        dbg_desc_emit_count,
        osr_mode_active_dbg,
        dbg_raw_wr_addr,
        dbg_wrq_level,
        dbg_byte_valid_to_ring,
        rel_full,
        desc_full,
        desc_empty,
        dbg_capture_active_pclk,
        desc_rd_valid,
        desc_latched_valid,
        dbg_desc_wr_en,
        dbg_raw_wr_en
    };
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

    hb_ila_sdp36 u_ila_stage_a (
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

    reg        dbg_stream_sck;
    reg        dbg_stream_cs_n;
    reg [13:0] dbg_stream_data;
    reg [3:0]  dbg_stream_phase;
    reg [9:0]  dbg_stream_frame;
    reg [9:0]  dbg_raw_wr_count;
    reg [9:0]  dbg_desc_wr_count;
    reg [4:0]  dbg_desc_latch_count;
    reg [4:0]  dbg_stage_start_count;
    wire       dbg_stream_enable =
        ila_armed || ila_triggered || ila_done ||
        dbg_capture_active_pclk || desc_latched_valid || stage_error;
    wire       dbg_counter_clear =
        bus_wr_en && (bus_addr[7:0] == 8'h20) && bus_wdata[2];

    function [13:0] dbg_stream_word;
        input [2:0] word_index;
        begin
            case (word_index)
                3'd0: dbg_stream_word = {4'h0, dbg_stream_frame};
                3'd1: dbg_stream_word = {4'h1,
                                          stage_error,
                                          desc_full,
                                          desc_empty,
                                          desc_latched_valid,
                                          desc_rd_valid,
                                          dbg_desc_wr_en,
                                          dbg_raw_wr_en,
                                          ila_armed,
                                          ila_done,
                                          ila_triggered};
                3'd2: dbg_stream_word = {4'h2,
                                          dbg_capture_active_pclk,
                                          dbg_byte_valid_to_ring,
                                          dbg_wrq_level,
                                          dbg_desc_emit_count[0]};
                3'd3: dbg_stream_word = {4'h3, dbg_raw_wr_en, dbg_raw_wr_addr};
                3'd4: dbg_stream_word = {4'h4, dbg_desc_wr_count};
                3'd5: dbg_stream_word = {4'h5, dbg_raw_wr_count};
                3'd6: dbg_stream_word = {4'h6, dbg_desc_latch_count, dbg_stage_start_count};
                default: dbg_stream_word = {4'h7, dbg_slot_busy_mask[9:0]};
            endcase
        end
    endfunction

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            dbg_stream_sck <= 1'b0;
            dbg_stream_cs_n <= 1'b1;
            dbg_stream_data <= 14'h2aaa;
            dbg_stream_phase <= 4'd0;
            dbg_stream_frame <= 10'd0;
            dbg_raw_wr_count <= 10'd0;
            dbg_desc_wr_count <= 10'd0;
            dbg_desc_latch_count <= 5'd0;
            dbg_stage_start_count <= 5'd0;
        end else begin
            if (dbg_counter_clear) begin
                dbg_stream_cs_n <= 1'b1;
                dbg_stream_data <= 14'h2aaa;
                dbg_stream_phase <= 4'd0;
                dbg_stream_frame <= 10'd0;
                dbg_raw_wr_count <= 10'd0;
                dbg_desc_wr_count <= 10'd0;
                dbg_desc_latch_count <= 5'd0;
                dbg_stage_start_count <= 5'd0;
            end else begin
                if (dbg_raw_wr_en) begin
                    dbg_raw_wr_count <= dbg_raw_wr_count + 10'd1;
                end
                if (dbg_desc_wr_en) begin
                    dbg_desc_wr_count <= dbg_desc_wr_count + 10'd1;
                end
                if (desc_rd_valid) begin
                    dbg_desc_latch_count <= dbg_desc_latch_count + 5'd1;
                end
                if (stage_reg_we && stage_reg_addr == 8'h00 && bus_wdata[0]) begin
                    dbg_stage_start_count <= dbg_stage_start_count + 5'd1;
                end
            end
            dbg_stream_sck <= ~dbg_stream_sck;
            if (!dbg_counter_clear && dbg_stream_sck) begin
                if (!dbg_stream_enable) begin
                    dbg_stream_cs_n <= 1'b1;
                    dbg_stream_data <= 14'h2aaa;
                    dbg_stream_phase <= 4'd0;
                end else if (dbg_stream_phase == 4'd0 || dbg_stream_phase == 4'd9) begin
                    dbg_stream_cs_n <= 1'b1;
                    dbg_stream_data <= 14'h2aaa;

                    if (dbg_stream_phase == 4'd9) begin
                        dbg_stream_phase <= 4'd0;
                        dbg_stream_frame <= dbg_stream_frame + 10'd1;
                    end else begin
                        dbg_stream_phase <= dbg_stream_phase + 4'd1;
                    end
                end else begin
                    dbg_stream_cs_n <= 1'b0;
                    dbg_stream_data <= dbg_stream_word(dbg_stream_phase[2:0] - 3'd1);
                    dbg_stream_phase <= dbg_stream_phase + 4'd1;
                end
            end
        end
    end

    function [7:0] desc_byte;
        input [63:0] value;
        input [2:0] index;
        begin
            case (index)
                3'd0: desc_byte = value[7:0];
                3'd1: desc_byte = value[15:8];
                3'd2: desc_byte = value[23:16];
                3'd3: desc_byte = value[31:24];
                3'd4: desc_byte = value[39:32];
                3'd5: desc_byte = value[47:40];
                3'd6: desc_byte = value[55:48];
                default: desc_byte = value[63:56];
            endcase
        end
    endfunction

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            scratch <= 8'h5a;
            write_count <= 8'd0;
            read_count <= 8'd0;
            last_addr <= 8'd0;
            last_wdata <= 8'd0;
            trig_mask_lo <= 32'd0;
            trig_value_lo <= 32'd0;
            post_depth <= 9'd8;
            ila_rd_addr <= 9'd0;
            synth_counter <= 8'd0;
            bus_wr_seen_toggle <= 1'b0;
            bus_rd_seen_toggle <= 1'b0;
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;
            desc_rd_en <= 1'b0;
            desc_read_pending <= 1'b0;
            desc_latched_valid <= 1'b0;
            desc_latched <= 64'd0;
            rel_wr_en <= 1'b0;
            rel_ch <= 2'd0;
            rel_slot <= 2'd0;
            raw_rd_addr <= 9'd0;
        end else begin
            synth_counter <= synth_counter + 8'd1;
            ila_arm_pulse <= 1'b0;
            ila_disarm_pulse <= 1'b0;
            ila_clear_done_pulse <= 1'b0;
            ila_force_trigger_pulse <= 1'b0;
            desc_rd_en <= 1'b0;
            rel_wr_en <= 1'b0;

            if (!desc_latched_valid && !desc_read_pending && !desc_empty) begin
                desc_rd_en <= 1'b1;
                desc_read_pending <= 1'b1;
            end

            if (desc_rd_valid) begin
                desc_latched <= desc_rd_data;
                desc_latched_valid <= 1'b1;
                desc_read_pending <= 1'b0;
            end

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
                    8'h61: begin
                        if (bus_wdata[1] && desc_latched_valid && !rel_full) begin
                            rel_wr_en <= 1'b1;
                            rel_ch <= desc_latched[59:58];
                            rel_slot <= desc_latched[57:56];
                            desc_latched_valid <= 1'b0;
                        end
                        if (bus_wdata[0]) begin
                            desc_latched_valid <= 1'b0;
                        end
                    end
                    8'h70: raw_rd_addr[7:0] <= bus_wdata;
                    8'h71: raw_rd_addr[8] <= bus_wdata[0];
                    default: begin
                    end
                endcase
            end
        end
    end

    always @* begin
        case (bus_addr[7:0])
            8'h00: bus_rdata = 8'ha9;
            8'h01: bus_rdata = 8'h31;
            8'h02: bus_rdata = scratch;
            8'h03: bus_rdata = write_count;
            8'h04: bus_rdata = read_count;
            8'h05: bus_rdata = last_addr;
            8'h06: bus_rdata = last_wdata;
            8'h08: bus_rdata = {7'd0, irq};
            8'h20: bus_rdata = 8'd0;
            8'h21: bus_rdata = {2'd0, ila_done, ila_triggered, ila_armed, 1'b0, 1'b0, 1'b0};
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
            8'h60: bus_rdata = {2'd0, rel_full, desc_full, desc_empty, desc_rd_valid, desc_read_pending, desc_latched_valid};
            8'h61: bus_rdata = 8'd0;
            8'h62: bus_rdata = dbg_slot_busy_mask[7:0];
            8'h63: bus_rdata = dbg_slot_busy_mask[15:8];
            8'h64: bus_rdata = {5'd0, dbg_slot_overrun, dbg_release_overflow, dbg_desc_overflow};
            8'h65: bus_rdata = dbg_wrq_level;
            8'h66: bus_rdata = {5'd0, dbg_desc_emit_count};
            8'h68: bus_rdata = desc_byte(desc_latched, 3'd0);
            8'h69: bus_rdata = desc_byte(desc_latched, 3'd1);
            8'h6a: bus_rdata = desc_byte(desc_latched, 3'd2);
            8'h6b: bus_rdata = desc_byte(desc_latched, 3'd3);
            8'h6c: bus_rdata = desc_byte(desc_latched, 3'd4);
            8'h6d: bus_rdata = desc_byte(desc_latched, 3'd5);
            8'h6e: bus_rdata = desc_byte(desc_latched, 3'd6);
            8'h6f: bus_rdata = desc_byte(desc_latched, 3'd7);
            8'h70: bus_rdata = raw_rd_addr[7:0];
            8'h71: bus_rdata = {7'd0, raw_rd_addr[8]};
            8'h72: bus_rdata = raw_rd_data[7:0];
            8'h73: bus_rdata = raw_rd_data[15:8];
            8'h74: bus_rdata = raw_rd_data[23:16];
            8'h75: bus_rdata = raw_rd_data[31:24];
            8'h76: bus_rdata = {4'd0, raw_rd_data[35:32]};
            default: begin
                if ((bus_addr[7:0] >= 8'h40) && (bus_addr[7:0] <= 8'h5f)) begin
                    bus_rdata = stage_reg_rdata;
                end else begin
                    bus_rdata = 8'd0;
                end
            end
        endcase
    end

    assign dbg_pin23 = dbg_stream_sck;
    assign dbg_pin24 = dbg_stream_cs_n;
    assign dbg_pin25 = dbg_stream_data[0];
    assign dbg_pin26 = dbg_stream_data[1];
    assign dbg_pin27 = dbg_stream_data[2];
    assign dbg_pin28 = dbg_stream_data[3];
    assign dbg_pin29 = dbg_stream_data[4];
    assign dbg_pin30 = dbg_stream_data[5];
    assign dbg_pin38 = dbg_stream_data[6];
    assign dbg_pin39 = dbg_stream_data[7];
    assign dbg_pin40 = dbg_stream_data[8];
    assign dbg_pin41 = dbg_stream_data[9];
    assign dbg_pin42 = dbg_stream_data[10];
    assign dbg_pin43 = dbg_stream_data[11];
    assign dbg_pin44 = dbg_stream_data[12];
    assign dbg_pin45 = dbg_stream_data[13];
endmodule

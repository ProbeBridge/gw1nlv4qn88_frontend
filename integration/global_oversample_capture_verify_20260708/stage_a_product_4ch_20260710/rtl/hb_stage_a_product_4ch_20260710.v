`timescale 1ns/1ps

module hb_capture_reg_bank_product_4ch_20260710 #(
    parameter integer WARMUP_CYCLES = 32,
    parameter integer STOP_CYCLES = 16
) (
    input  wire        sys_clk,
    input  wire        reset,
    input  wire        reg_we,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    input  wire [7:0]  reg_raddr,
    output reg  [7:0]  reg_rdata,

    input  wire        pll_sample_lock,
    input  wire        capture_clock_ready,
    input  wire [15:0] slot_busy_mask,
    input  wire        desc_overflow_i,
    input  wire        release_overflow_i,
    input  wire        slot_overrun_i,
    input  wire        cdc_error_i,

    output wire        sample_pll_enable,
    output wire        capture_active,
    output wire [1:0]  osr_mode_active,
    output wire [15:0] channel_enable_active,
    output wire [5:0]  pll_idsel_active,
    output wire [5:0]  pll_fbdsel_active,
    output wire [5:0]  pll_odsel_active,
    output wire [1:0]  fclk_div_path_active,
    output wire        pll_reset_req_active,
    output wire        start_pulse,
    output wire        stop_pulse,
    output wire [7:0]  status0_dbg,
    output wire [7:0]  status1_dbg
);
    localparam [1:0] ST_IDLE     = 2'd0;
    localparam [1:0] ST_STARTING = 2'd1;
    localparam [1:0] ST_ACTIVE   = 2'd2;
    localparam [1:0] ST_STOPPING = 2'd3;

    localparam [16:0] WARMUP_CYCLES_U17 = WARMUP_CYCLES;
    localparam [7:0]  STOP_CYCLES_U8 = STOP_CYCLES;

    reg [1:0] state;
    reg [16:0] warmup_count;
    reg [7:0] stop_count;
    reg warmup_done;

    reg [2:0] capture_ctrl0_shadow;
    reg [7:0] ch_en0_shadow;
    reg [7:0] ch_en1_shadow;
    reg [5:0] pll_ctrl0_shadow;
    reg [5:0] pll_ctrl1_shadow;
    reg [5:0] pll_ctrl2_shadow;
    reg [1:0] pll_ctrl3_shadow;
    reg       pll_ctrl4_shadow;

    reg [1:0]  osr_mode_active_r;
    reg [15:0] channel_enable_active_r;
    reg [5:0]  pll_idsel_active_r;
    reg [5:0]  pll_fbdsel_active_r;
    reg [5:0]  pll_odsel_active_r;
    reg [1:0]  fclk_div_path_active_r;
    reg        pll_reset_req_active_r;

    reg [7:0] status1_sticky;
    reg start_pulse_r;
    reg stop_pulse_r;
    reg [7:0] status1_next;

    wire [15:0] channel_enable_shadow = {ch_en1_shadow, ch_en0_shadow};
    wire [7:0] error_bits = {
        2'b00,
        cdc_error_i,
        slot_overrun_i,
        release_overflow_i,
        desc_overflow_i,
        2'b00
    };

    assign sample_pll_enable = (state != ST_IDLE);
    assign capture_active = (state == ST_ACTIVE);
    assign osr_mode_active = osr_mode_active_r;
    assign channel_enable_active = channel_enable_active_r;
    assign pll_idsel_active = pll_idsel_active_r;
    assign pll_fbdsel_active = pll_fbdsel_active_r;
    assign pll_odsel_active = pll_odsel_active_r;
    assign fclk_div_path_active = fclk_div_path_active_r;
    assign pll_reset_req_active = pll_reset_req_active_r;
    assign start_pulse = start_pulse_r;
    assign stop_pulse = stop_pulse_r;
    assign status1_dbg = status1_sticky;

    assign status0_dbg = {
        1'b0,
        (state == ST_STOPPING),
        warmup_done,
        capture_clock_ready,
        pll_sample_lock,
        (state == ST_ACTIVE),
        (state == ST_STARTING),
        (state == ST_IDLE)
    };

    function odsel_is_supported;
        input [5:0] odsel;
        begin
            case (odsel)
                6'h3f,
                6'h3e,
                6'h3c,
                6'h38,
                6'h30: odsel_is_supported = 1'b1;
                default: odsel_is_supported = 1'b0;
            endcase
        end
    endfunction

    function start_cfg_valid;
        input [7:0] capture_ctrl0_w;
        begin
            start_cfg_valid =
                (capture_ctrl0_w[7:3] == 5'd0) &&
                (channel_enable_shadow[15:4] == 12'd0) &&
                (channel_enable_shadow[3:0] != 4'd0) &&
                (pll_ctrl3_shadow == 2'd0) &&
                odsel_is_supported(pll_ctrl2_shadow);
        end
    endfunction

    always @(posedge sys_clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            warmup_count <= 17'd0;
            stop_count <= 8'd0;
            warmup_done <= 1'b0;
            capture_ctrl0_shadow <= 3'd0;
            ch_en0_shadow <= 8'd0;
            ch_en1_shadow <= 8'd0;
            pll_ctrl0_shadow <= 6'd0;
            pll_ctrl1_shadow <= 6'd0;
            pll_ctrl2_shadow <= 6'h3f;
            pll_ctrl3_shadow <= 2'd0;
            pll_ctrl4_shadow <= 1'b0;
            osr_mode_active_r <= 2'd0;
            channel_enable_active_r <= 16'd0;
            pll_idsel_active_r <= 6'd0;
            pll_fbdsel_active_r <= 6'd0;
            pll_odsel_active_r <= 6'h3f;
            fclk_div_path_active_r <= 2'd0;
            pll_reset_req_active_r <= 1'b0;
            status1_sticky <= 8'd0;
            start_pulse_r <= 1'b0;
            stop_pulse_r <= 1'b0;
        end else begin
            status1_next = status1_sticky | error_bits;
            start_pulse_r <= 1'b0;
            stop_pulse_r <= 1'b0;

            case (state)
                ST_IDLE: begin
                    warmup_count <= 17'd0;
                    stop_count <= 8'd0;
                    warmup_done <= 1'b0;
                end

                ST_STARTING: begin
                    if (capture_clock_ready && pll_sample_lock) begin
                        if (WARMUP_CYCLES_U17 == 17'd0 || warmup_count >= (WARMUP_CYCLES_U17 - 17'd1)) begin
                            warmup_done <= 1'b1;
                            warmup_count <= WARMUP_CYCLES_U17;
                            state <= ST_ACTIVE;
                        end else begin
                            warmup_count <= warmup_count + 17'd1;
                        end
                    end else begin
                        warmup_count <= 17'd0;
                        warmup_done <= 1'b0;
                    end
                end

                ST_ACTIVE: begin
                    warmup_done <= 1'b1;
                end

                default: begin
                    warmup_done <= 1'b0;
                    if (stop_count >= STOP_CYCLES_U8) begin
                        stop_count <= 8'd0;
                        state <= ST_IDLE;
                    end else begin
                        stop_count <= stop_count + 8'd1;
                    end
                end
            endcase

            if (reg_we) begin
                case (reg_addr)
                    8'h00: begin
                        if (state == ST_IDLE) begin
                            capture_ctrl0_shadow[2:1] <= reg_wdata[2:1];
                            capture_ctrl0_shadow[0] <= 1'b0;
                            if (reg_wdata[7:3] != 5'd0) begin
                                status1_next[1] = 1'b1;
                            end
                            if (reg_wdata[0]) begin
                                if (start_cfg_valid(reg_wdata)) begin
                                    capture_ctrl0_shadow[0] <= 1'b1;
                                    osr_mode_active_r <= reg_wdata[2:1];
                                    channel_enable_active_r <= channel_enable_shadow;
                                    pll_idsel_active_r <= pll_ctrl0_shadow;
                                    pll_fbdsel_active_r <= pll_ctrl1_shadow;
                                    pll_odsel_active_r <= pll_ctrl2_shadow;
                                    fclk_div_path_active_r <= pll_ctrl3_shadow;
                                    pll_reset_req_active_r <= pll_ctrl4_shadow;
                                    warmup_count <= 17'd0;
                                    warmup_done <= 1'b0;
                                    state <= ST_STARTING;
                                    start_pulse_r <= 1'b1;
                                end else begin
                                    status1_next[1] = 1'b1;
                                end
                            end
                        end else begin
                            if (!reg_wdata[0]) begin
                                capture_ctrl0_shadow[0] <= 1'b0;
                                if (state != ST_STOPPING) begin
                                    state <= ST_STOPPING;
                                    stop_count <= 8'd0;
                                    stop_pulse_r <= 1'b1;
                                end
                            end else if (reg_wdata[7:1] != {5'd0, capture_ctrl0_shadow[2:1]}) begin
                                status1_next[0] = 1'b1;
                            end
                        end
                    end

                    8'h01: begin
                        if (state == ST_IDLE) begin
                            ch_en0_shadow <= reg_wdata;
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h02: begin
                        if (state == ST_IDLE) begin
                            ch_en1_shadow <= reg_wdata;
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h03: begin
                        if (state == ST_IDLE) begin
                            pll_ctrl0_shadow <= reg_wdata[5:0];
                            if (reg_wdata[7:6] != 2'd0) begin
                                status1_next[1] = 1'b1;
                            end
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h04: begin
                        if (state == ST_IDLE) begin
                            pll_ctrl1_shadow <= reg_wdata[5:0];
                            if (reg_wdata[7:6] != 2'd0) begin
                                status1_next[1] = 1'b1;
                            end
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h05: begin
                        if (state == ST_IDLE) begin
                            pll_ctrl2_shadow <= reg_wdata[5:0];
                            if (reg_wdata[7:6] != 2'd0 || !odsel_is_supported(reg_wdata[5:0])) begin
                                status1_next[1] = 1'b1;
                            end
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h06: begin
                        if (state == ST_IDLE) begin
                            pll_ctrl3_shadow <= reg_wdata[1:0];
                            if (reg_wdata[7:2] != 6'd0 || reg_wdata[1:0] != 2'd0) begin
                                status1_next[1] = 1'b1;
                            end
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h07: begin
                        if (state == ST_IDLE) begin
                            pll_ctrl4_shadow <= reg_wdata[0];
                            if (reg_wdata[7:1] != 7'd0) begin
                                status1_next[1] = 1'b1;
                            end
                        end else begin
                            status1_next[0] = 1'b1;
                        end
                    end

                    8'h11: begin
                        status1_next = status1_next & ~reg_wdata;
                    end

                    default: begin
                    end
                endcase
            end

            status1_sticky <= status1_next;
        end
    end

    always @* begin
        case (reg_raddr)
            8'h00: reg_rdata = {5'd0, capture_ctrl0_shadow};
            8'h01: reg_rdata = ch_en0_shadow;
            8'h02: reg_rdata = ch_en1_shadow;
            8'h03: reg_rdata = {2'd0, pll_ctrl0_shadow};
            8'h04: reg_rdata = {2'd0, pll_ctrl1_shadow};
            8'h05: reg_rdata = {2'd0, pll_ctrl2_shadow};
            8'h06: reg_rdata = {6'd0, pll_ctrl3_shadow};
            8'h07: reg_rdata = {7'd0, pll_ctrl4_shadow};
            8'h10: reg_rdata = status0_dbg;
            8'h11: reg_rdata = status1_sticky;
            8'h12: reg_rdata = slot_busy_mask[7:0];
            8'h13: reg_rdata = slot_busy_mask[15:8];
            default: reg_rdata = 8'd0;
        endcase
    end
endmodule

module gowin_rpll_50m_dyn_id_fbd_sdiv4_base400_20260710 #(
    parameter DEVICE = "GW1N-4B"
) (
    input  wire       clkin,
    input  wire       reset,
    input  wire [5:0] idsel,
    input  wire [5:0] fbdsel,
    input  wire [5:0] odsel,
    output wire       clkout,
    output wire       clkoutd,
    output wire       lock
);
`ifdef SIM
    reg clkout_r = 1'b0;
    reg clkoutd_r = 1'b0;
    reg lock_r = 1'b0;

    assign clkout = clkout_r;
    assign clkoutd = clkoutd_r;
    assign lock = lock_r;

    always #1.25 clkout_r = ~clkout_r;
    always #5.00 clkoutd_r = ~clkoutd_r;

    always @(posedge clkin or posedge reset) begin
        if (reset) begin
            lock_r <= 1'b0;
        end else begin
            lock_r <= 1'b1;
        end
    end
`else
    wire clkoutp_o;
    wire clkoutd3_o;
    wire gw_gnd = 1'b0;
    wire gw_vcc = 1'b1;

    rPLL rpll_inst (
        .CLKOUT(clkout),
        .LOCK(lock),
        .CLKOUTP(clkoutp_o),
        .CLKOUTD(clkoutd),
        .CLKOUTD3(clkoutd3_o),
        .RESET(reset),
        .RESET_P(gw_gnd),
        .CLKIN(clkin),
        .CLKFB(gw_gnd),
        .FBDSEL(fbdsel),
        .IDSEL(idsel),
        .ODSEL(odsel),
        .PSDA({4{gw_gnd}}),
        .DUTYDA({4{gw_gnd}}),
        .FDLY({4{gw_vcc}})
    );

    defparam rpll_inst.FCLKIN = "50";
    defparam rpll_inst.DYN_IDIV_SEL = "true";
    defparam rpll_inst.IDIV_SEL = 0;
    defparam rpll_inst.DYN_FBDIV_SEL = "true";
    defparam rpll_inst.FBDIV_SEL = 7;
    defparam rpll_inst.DYN_ODIV_SEL = "true";
    defparam rpll_inst.ODIV_SEL = 2;
    defparam rpll_inst.PSDA_SEL = "0000";
    defparam rpll_inst.DYN_DA_EN = "false";
    defparam rpll_inst.DUTYDA_SEL = "1000";
    defparam rpll_inst.CLKOUT_FT_DIR = 1'b1;
    defparam rpll_inst.CLKOUTP_FT_DIR = 1'b1;
    defparam rpll_inst.CLKOUT_DLY_STEP = 0;
    defparam rpll_inst.CLKOUTP_DLY_STEP = 0;
    defparam rpll_inst.CLKFB_SEL = "internal";
    defparam rpll_inst.CLKOUT_BYPASS = "false";
    defparam rpll_inst.CLKOUTP_BYPASS = "false";
    defparam rpll_inst.CLKOUTD_BYPASS = "false";
    defparam rpll_inst.DYN_SDIV_SEL = 4;
    defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
    defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
    defparam rpll_inst.DEVICE = DEVICE;
`endif
endmodule

module hb_global_sample_clock_select_sdiv4_20260710 #(
    parameter integer RESET_HOLD_CYCLES = 1024,
    parameter integer LOCK_STABLE_CYCLES = 100000
) (
    input  wire       osc_50m,
    input  wire       sys_clk,
    input  wire       reset,
    input  wire       pll_enable,
    input  wire [5:0] pll_idsel_active,
    input  wire [5:0] pll_fbdsel_active,
    input  wire [5:0] pll_odsel_active,
    input  wire [1:0] fclk_div_path_active,
    input  wire       pll_reset_req_active,
    output wire       capture_fclk,
    output wire       capture_pclk,
    output wire       pll_lock,
    output wire       capture_clock_ready,
    output wire       pll_reset_dbg,
    output wire       lock_stable_dbg
);
    localparam [15:0] RESET_HOLD_CYCLES_U16 = RESET_HOLD_CYCLES;
    localparam [16:0] LOCK_STABLE_CYCLES_U17 = LOCK_STABLE_CYCLES;

    reg pll_enable_d;
    reg pll_reset_req_d;
    reg [5:0] applied_idsel;
    reg [5:0] applied_fbdsel;
    reg [5:0] applied_odsel;
    reg [15:0] pll_reset_count;
    reg [16:0] lock_stable_count;

    wire pll_reset_req_edge = pll_reset_req_active && !pll_reset_req_d;

    wire invalid_path = (fclk_div_path_active != 2'd0);
    wire pll_reset = reset || !pll_enable || invalid_path || (pll_reset_count != 16'd0);

    wire pll_clkout;
    wire pll_clkoutd;

    gowin_rpll_50m_dyn_id_fbd_sdiv4_base400_20260710 #(
        .DEVICE("GW1N-4B")
    ) u_sample_rpll (
        .clkin(osc_50m),
        .reset(pll_reset),
        .idsel(applied_idsel),
        .fbdsel(applied_fbdsel),
        .odsel(applied_odsel),
        .clkout(pll_clkout),
        .clkoutd(pll_clkoutd),
        .lock(pll_lock)
    );

    assign capture_fclk = pll_clkout;
    assign capture_pclk = pll_clkoutd;
    assign capture_clock_ready =
        pll_enable && !invalid_path && !pll_reset && pll_lock &&
        (lock_stable_count == LOCK_STABLE_CYCLES_U17);
    assign pll_reset_dbg = pll_reset;
    assign lock_stable_dbg = (lock_stable_count == LOCK_STABLE_CYCLES_U17);

    always @(posedge sys_clk or posedge reset) begin
        if (reset) begin
            pll_enable_d <= 1'b0;
            pll_reset_req_d <= 1'b0;
            applied_idsel <= 6'd0;
            applied_fbdsel <= 6'd0;
            applied_odsel <= 6'h3f;
            pll_reset_count <= RESET_HOLD_CYCLES_U16;
            lock_stable_count <= 17'd0;
        end else begin
            pll_enable_d <= pll_enable;
            pll_reset_req_d <= pll_reset_req_active;

            if (!pll_enable || invalid_path) begin
                pll_reset_count <= RESET_HOLD_CYCLES_U16;
                lock_stable_count <= 17'd0;
            end else if (!pll_enable_d || pll_reset_req_edge) begin
                applied_idsel <= pll_idsel_active;
                applied_fbdsel <= pll_fbdsel_active;
                applied_odsel <= pll_odsel_active;
                pll_reset_count <= RESET_HOLD_CYCLES_U16;
                lock_stable_count <= 17'd0;
            end else begin
                if (pll_reset_count != 16'd0) begin
                    pll_reset_count <= pll_reset_count - 16'd1;
                    lock_stable_count <= 17'd0;
                end else if (!pll_lock) begin
                    lock_stable_count <= 17'd0;
                end else if (lock_stable_count != LOCK_STABLE_CYCLES_U17) begin
                    lock_stable_count <= lock_stable_count + 17'd1;
                end
            end
        end
    end
endmodule

`ifdef STAGE_A_EXPERIMENTAL_FILTERS
module hb_oversample_filter_decim_pipe_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] ides_byte,
    input  wire [1:0] osr_mode,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg [7:0] pack_q;
    reg [2:0] bit_count;
    reg       last_filtered;
    reg       stage_valid;
    reg [1:0] stage_mode;
    reg [3:0] stage_bits;

    function [2:0] pop4;
        input [3:0] v;
        begin
            pop4 = v[0] + v[1] + v[2] + v[3];
        end
    endfunction

    function [3:0] pop8;
        input [7:0] v;
        begin
            pop8 = v[0] + v[1] + v[2] + v[3] +
                   v[4] + v[5] + v[6] + v[7];
        end
    endfunction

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
            ones = pop4(w);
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
            ones = pop8(w);
            if (ones >= 4'd5) begin
                win8_filter = 1'b1;
            end else if (ones <= 4'd3) begin
                win8_filter = 1'b0;
            end else begin
                win8_filter = hold_value;
            end
        end
    endfunction

    wire osr2_b0 = pair_filter(ides_byte[1:0], last_filtered);
    wire osr2_b1 = pair_filter(ides_byte[3:2], osr2_b0);
    wire osr2_b2 = pair_filter(ides_byte[5:4], osr2_b1);
    wire osr2_b3 = pair_filter(ides_byte[7:6], osr2_b2);
    wire [3:0] osr2_bits = {osr2_b3, osr2_b2, osr2_b1, osr2_b0};

    wire osr4_b0 = win4_filter(ides_byte[3:0]);
    wire osr4_b1 = win4_filter(ides_byte[7:4]);
    wire [1:0] osr4_bits = {osr4_b1, osr4_b0};
    wire osr8_bit = win8_filter(ides_byte, last_filtered);

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            pack_q <= 8'd0;
            bit_count <= 3'd0;
            last_filtered <= 1'b0;
            stage_valid <= 1'b0;
            stage_mode <= 2'd0;
            stage_bits <= 4'd0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                pack_q <= 8'd0;
                bit_count <= 3'd0;
                last_filtered <= 1'b0;
                stage_valid <= 1'b0;
                stage_mode <= 2'd0;
                stage_bits <= 4'd0;
                byte_out <= 8'd0;
            end else begin
                stage_valid <= in_valid;
                stage_mode <= osr_mode;
                if (in_valid) begin
                    case (osr_mode)
                        2'd1: begin
                            stage_bits <= osr2_bits;
                            last_filtered <= osr2_b3;
                        end
                        2'd2: begin
                            stage_bits <= {2'd0, osr4_bits};
                            last_filtered <= osr4_b1;
                        end
                        default: begin
                            stage_bits <= {3'd0, osr8_bit};
                            last_filtered <= osr8_bit;
                        end
                    endcase
                end

                if (stage_valid) begin
                    case (stage_mode)
                        2'd1: begin
                            if (bit_count == 3'd0) begin
                                pack_q[3:0] <= stage_bits;
                                bit_count <= 3'd4;
                            end else begin
                                byte_out <= {stage_bits, pack_q[3:0]};
                                byte_valid <= 1'b1;
                                bit_count <= 3'd0;
                            end
                        end

                        2'd2: begin
                            case (bit_count)
                                3'd0: begin
                                    pack_q[1:0] <= stage_bits[1:0];
                                    bit_count <= 3'd2;
                                end
                                3'd2: begin
                                    pack_q[3:2] <= stage_bits[1:0];
                                    bit_count <= 3'd4;
                                end
                                3'd4: begin
                                    pack_q[5:4] <= stage_bits[1:0];
                                    bit_count <= 3'd6;
                                end
                                default: begin
                                    byte_out <= {stage_bits[1:0], pack_q[5:0]};
                                    byte_valid <= 1'b1;
                                    bit_count <= 3'd0;
                                end
                            endcase
                        end

                        default: begin
                            if (bit_count == 3'd7) begin
                                byte_out <= {stage_bits[0], pack_q[6:0]};
                                byte_valid <= 1'b1;
                                bit_count <= 3'd0;
                            end else begin
                                pack_q[bit_count] <= stage_bits[0];
                                bit_count <= bit_count + 1'b1;
                            end
                        end
                    endcase
                end
            end
        end
    end
endmodule

module hb_oversample_filter_decim_split_20260710 (
    input  wire       pclk,
    input  wire       reset,
    input  wire       clear,
    input  wire       in_valid,
    input  wire [7:0] ides_byte,
    input  wire [1:0] osr_mode,
    output reg        byte_valid,
    output reg  [7:0] byte_out
);
    reg       last_filtered;
    reg       stage_valid2;
    reg       stage_valid4;
    reg       stage_valid8;
    reg [3:0] stage_bits2;
    reg [1:0] stage_bits4;
    reg       stage_bit8;
    reg       phase2;
    reg [1:0] phase4;
    reg [2:0] phase8;
    reg [3:0] pack2;
    reg [5:0] pack4;
    reg [6:0] pack8;

    function [2:0] pop4;
        input [3:0] v;
        begin
            pop4 = v[0] + v[1] + v[2] + v[3];
        end
    endfunction

    function [3:0] pop8;
        input [7:0] v;
        begin
            pop8 = v[0] + v[1] + v[2] + v[3] +
                   v[4] + v[5] + v[6] + v[7];
        end
    endfunction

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
            ones = pop4(w);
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
            ones = pop8(w);
            if (ones >= 4'd5) begin
                win8_filter = 1'b1;
            end else if (ones <= 4'd3) begin
                win8_filter = 1'b0;
            end else begin
                win8_filter = hold_value;
            end
        end
    endfunction

    wire osr2_b0 = pair_filter(ides_byte[1:0], last_filtered);
    wire osr2_b1 = pair_filter(ides_byte[3:2], osr2_b0);
    wire osr2_b2 = pair_filter(ides_byte[5:4], osr2_b1);
    wire osr2_b3 = pair_filter(ides_byte[7:6], osr2_b2);
    wire [3:0] osr2_bits = {osr2_b3, osr2_b2, osr2_b1, osr2_b0};

    wire osr4_b0 = win4_filter(ides_byte[3:0]);
    wire osr4_b1 = win4_filter(ides_byte[7:4]);
    wire [1:0] osr4_bits = {osr4_b1, osr4_b0};
    wire osr8_bit = win8_filter(ides_byte, last_filtered);

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            last_filtered <= 1'b0;
            stage_valid2 <= 1'b0;
            stage_valid4 <= 1'b0;
            stage_valid8 <= 1'b0;
            stage_bits2 <= 4'd0;
            stage_bits4 <= 2'd0;
            stage_bit8 <= 1'b0;
            phase2 <= 1'b0;
            phase4 <= 2'd0;
            phase8 <= 3'd0;
            pack2 <= 4'd0;
            pack4 <= 6'd0;
            pack8 <= 7'd0;
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                last_filtered <= 1'b0;
                stage_valid2 <= 1'b0;
                stage_valid4 <= 1'b0;
                stage_valid8 <= 1'b0;
                stage_bits2 <= 4'd0;
                stage_bits4 <= 2'd0;
                stage_bit8 <= 1'b0;
                phase2 <= 1'b0;
                phase4 <= 2'd0;
                phase8 <= 3'd0;
                pack2 <= 4'd0;
                pack4 <= 6'd0;
                pack8 <= 7'd0;
                byte_out <= 8'd0;
            end else begin
                stage_valid2 <= in_valid && (osr_mode == 2'd1);
                stage_valid4 <= in_valid && (osr_mode == 2'd2);
                stage_valid8 <= in_valid && (osr_mode == 2'd3);

                if (in_valid && (osr_mode == 2'd1)) begin
                    stage_bits2 <= osr2_bits;
                    last_filtered <= osr2_b3;
                end
                if (in_valid && (osr_mode == 2'd2)) begin
                    stage_bits4 <= osr4_bits;
                end
                if (in_valid && (osr_mode == 2'd3)) begin
                    stage_bit8 <= osr8_bit;
                end

                if (stage_valid2) begin
                    if (!phase2) begin
                        pack2 <= stage_bits2;
                        phase2 <= 1'b1;
                    end else begin
                        byte_out <= {stage_bits2, pack2};
                        byte_valid <= 1'b1;
                        phase2 <= 1'b0;
                    end
                end

                if (stage_valid4) begin
                    case (phase4)
                        2'd0: begin
                            pack4[1:0] <= stage_bits4;
                            phase4 <= 2'd1;
                        end
                        2'd1: begin
                            pack4[3:2] <= stage_bits4;
                            phase4 <= 2'd2;
                        end
                        2'd2: begin
                            pack4[5:4] <= stage_bits4;
                            phase4 <= 2'd3;
                        end
                        default: begin
                            byte_out <= {stage_bits4, pack4};
                            byte_valid <= 1'b1;
                            phase4 <= 2'd0;
                        end
                    endcase
                end

                if (stage_valid8) begin
                    if (phase8 == 3'd7) begin
                        byte_out <= {stage_bit8, pack8};
                        byte_valid <= 1'b1;
                        phase8 <= 3'd0;
                    end else begin
                        pack8[phase8] <= stage_bit8;
                        phase8 <= phase8 + 1'b1;
                    end
                end
            end
        end
    end
endmodule
`endif

module hb_stage_a_raw_ring_ch_pipe_20260710 #(
    parameter integer GROUP_ID = 0,
    parameter integer LOCAL_CH = 0
) (
    input  wire        pclk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_en,
    input  wire        channel_enable,
    input  wire        byte_valid,
    input  wire [7:0]  byte_in,
    input  wire        release_valid,
    input  wire [1:0]  release_slot,
    output wire [3:0]  slot_busy,
    output reg         event_valid,
    output reg  [8:0]  event_addr,
    output reg  [35:0] event_data,
    input  wire        event_ready,
    output reg         desc_valid,
    output reg  [31:0] desc_data,
    input  wire        desc_ready,
    output reg         desc_overflow,
    output reg         slot_overrun
);
    localparam MODE_RAW = 1'b0;
    localparam MODE_RLE = 1'b1;
    localparam [3:0] GROUP_ID_U4 = GROUP_ID;
    localparam [1:0] LOCAL_CH_U2 = LOCAL_CH;

    function [8:0] raw_addr;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {LOCAL_CH_U2, slot, idx};
        end
    endfunction

    function [31:0] pack_byte;
        input [31:0] old_pack;
        input [1:0] phase;
        input [7:0] b;
        begin
            case (phase)
                2'd0: pack_byte = {24'd0, b};
                2'd1: pack_byte = old_pack | {16'd0, b, 8'd0};
                2'd2: pack_byte = old_pack | {8'd0, b, 16'd0};
                default: pack_byte = old_pack | {b, 24'd0};
            endcase
        end
    endfunction

    function [31:0] make_desc;
        input [1:0] slot;
        input [7:0] seq;
        input [7:0] run_count;
        reg mode;
        reg [8:0] payload_words;
        begin
            mode = ({8'd0, run_count} << 1) < 16'd128 ? MODE_RLE : MODE_RAW;
            payload_words = mode ?
                ({1'b0, run_count[7:1]} + {8'd0, run_count[0]}) :
                9'd32;
            make_desc = {GROUP_ID_U4[1:0], LOCAL_CH_U2, slot, seq, mode, payload_words, 8'd0};
        end
    endfunction

    wire reset_i = reset || clear;
    wire accept_byte = capture_en && channel_enable && byte_valid;
    wire block_start = (count_q == 7'd0) && (phase_q == 2'd0);
    wire released_current_slot = release_valid && (release_slot == slot_q);

    reg [3:0] busy_q;
    reg [1:0] phase_q;
    reg [6:0] count_q;
    reg [4:0] word_idx_q;
    reg [1:0] slot_q;
    reg [7:0] seq_q;
    reg [31:0] pack_q;
    reg [7:0] last_q;
    reg [7:0] run_q;
    reg [31:0] pack_next;
    reg [7:0] run_next;

    assign slot_busy = busy_q;

    always @(posedge pclk or posedge reset_i) begin
        if (reset_i) begin
            busy_q <= 4'd0;
            phase_q <= 2'd0;
            count_q <= 7'd0;
            word_idx_q <= 5'd0;
            slot_q <= 2'd0;
            seq_q <= 8'd0;
            pack_q <= 32'd0;
            last_q <= 8'd0;
            run_q <= 8'd0;
            event_valid <= 1'b0;
            event_addr <= 9'd0;
            event_data <= 36'd0;
            desc_valid <= 1'b0;
            desc_data <= 32'd0;
            desc_overflow <= 1'b0;
            slot_overrun <= 1'b0;
            pack_next <= 32'd0;
            run_next <= 8'd0;
        end else begin
            if (event_ready) begin
                event_valid <= 1'b0;
            end
            if (desc_ready) begin
                desc_valid <= 1'b0;
            end
            if (release_valid) begin
                busy_q[release_slot] <= 1'b0;
            end

            if (accept_byte) begin
                if (block_start) begin
                    if (busy_q[slot_q] && !released_current_slot) begin
                        slot_overrun <= 1'b1;
                    end
                    busy_q[slot_q] <= 1'b1;
                end

                run_next = block_start ? 8'd1 : (run_q + {7'd0, (byte_in != last_q)});
                pack_next = pack_byte(pack_q, phase_q, byte_in);
                run_q <= run_next;
                pack_q <= pack_next;
                last_q <= byte_in;

                if (phase_q == 2'd3) begin
                    if (event_valid && !event_ready) begin
                        slot_overrun <= 1'b1;
                    end else begin
                        event_valid <= 1'b1;
                        event_addr <= raw_addr(slot_q, word_idx_q);
                        event_data <= {4'd0, pack_next};
                    end

                    if (count_q == 7'd127) begin
                        if (!(desc_valid && !desc_ready)) begin
                            desc_valid <= 1'b1;
                            desc_data <= make_desc(slot_q, seq_q, run_next);
                        end else begin
                            desc_overflow <= 1'b1;
                        end
                        seq_q <= seq_q + 1'b1;
                        slot_q <= slot_q + 1'b1;
                        count_q <= 7'd0;
                        word_idx_q <= 5'd0;
                        phase_q <= 2'd0;
                    end else begin
                        count_q <= count_q + 1'b1;
                        word_idx_q <= word_idx_q + 1'b1;
                        phase_q <= 2'd0;
                    end
                end else begin
                    count_q <= count_q + 1'b1;
                    phase_q <= phase_q + 1'b1;
                end
            end
        end
    end
endmodule

module hb_stage_a_raw_ring4_pipe_20260710 #(
    parameter integer GROUP_ID = 0
) (
    input  wire        pclk,
    input  wire        sys_clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_en,
    input  wire [3:0]  channel_enable,
    input  wire [3:0]  byte_valid,
    input  wire [7:0]  byte_ch0,
    input  wire [7:0]  byte_ch1,
    input  wire [7:0]  byte_ch2,
    input  wire [7:0]  byte_ch3,
    input  wire        desc_rd_en,
    output wire [31:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,
    output wire        desc_full,
    input  wire        rel_wr_en,
    input  wire [1:0]  rel_ch,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,
    input  wire [8:0]  raw_rd_addr,
    output wire [35:0] raw_rd_data,
    output wire [15:0] slot_busy_mask,
    output wire        dbg_raw_wr_en,
    output wire [8:0]  dbg_raw_wr_addr,
    output wire [35:0] dbg_raw_wr_data,
    output wire        dbg_desc_wr_en,
    output wire [31:0] dbg_desc_wr_data,
    output wire [3:0]  dbg_wrq_level,
    output wire [2:0]  dbg_desc_emit_count,
    output reg         desc_overflow,
    output reg         release_overflow,
    output reg         slot_overrun
);
    wire reset_i = reset || clear;

    wire rel_empty;
    wire [3:0] rel_data;
    wire rel_rd_valid;
    reg rel_rd_en;

    la_async_fifo_small #(
        .DATA_WIDTH(4),
        .ADDR_BITS(2)
    ) release_fifo (
        .wr_clk(sys_clk),
        .rd_clk(pclk),
        .reset(reset_i),
        .wr_en(rel_wr_en),
        .wr_data({rel_ch, rel_slot}),
        .full(rel_full),
        .rd_en(rel_rd_en),
        .rd_data(rel_data),
        .rd_valid(rel_rd_valid),
        .empty(rel_empty)
    );

    reg desc_wr_en;
    reg [31:0] desc_wr_data;

    la_async_fifo_small #(
        .DATA_WIDTH(32),
        .ADDR_BITS(3)
    ) desc_fifo (
        .wr_clk(pclk),
        .rd_clk(sys_clk),
        .reset(reset_i),
        .wr_en(desc_wr_en),
        .wr_data(desc_wr_data),
        .full(desc_full),
        .rd_en(desc_rd_en),
        .rd_data(desc_rd_data),
        .rd_valid(desc_rd_valid),
        .empty(desc_empty)
    );

    reg raw_wr_en;
    reg [8:0] raw_wr_addr;
    reg [35:0] raw_wr_data;

    la_board_sdp36_dc #(
        .READ_MODE(1'b1)
    ) raw_ring (
        .wr_clk(pclk),
        .rd_clk(sys_clk),
        .reset(reset_i),
        .wr_en(raw_wr_en),
        .wr_addr(raw_wr_addr),
        .wr_data(raw_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data)
    );

    wire rel_ch0 = rel_rd_valid && (rel_data[3:2] == 2'd0);
    wire rel_ch1 = rel_rd_valid && (rel_data[3:2] == 2'd1);
    wire rel_ch2 = rel_rd_valid && (rel_data[3:2] == 2'd2);
    wire rel_ch3 = rel_rd_valid && (rel_data[3:2] == 2'd3);

    wire [3:0] busy0;
    wire [3:0] busy1;
    wire [3:0] busy2;
    wire [3:0] busy3;
    assign slot_busy_mask = {busy3, busy2, busy1, busy0};

    wire ev0_valid;
    wire ev1_valid;
    wire ev2_valid;
    wire ev3_valid;
    wire [8:0] ev0_addr;
    wire [8:0] ev1_addr;
    wire [8:0] ev2_addr;
    wire [8:0] ev3_addr;
    wire [35:0] ev0_data;
    wire [35:0] ev1_data;
    wire [35:0] ev2_data;
    wire [35:0] ev3_data;
    wire ev0_ready = ev0_valid;
    wire ev1_ready = !ev0_valid && ev1_valid;
    wire ev2_ready = !ev0_valid && !ev1_valid && ev2_valid;
    wire ev3_ready = !ev0_valid && !ev1_valid && !ev2_valid && ev3_valid;

    wire ds0_valid;
    wire ds1_valid;
    wire ds2_valid;
    wire ds3_valid;
    wire [31:0] ds0_data;
    wire [31:0] ds1_data;
    wire [31:0] ds2_data;
    wire [31:0] ds3_data;
    wire ds0_ready = !desc_full && ds0_valid;
    wire ds1_ready = !desc_full && !ds0_valid && ds1_valid;
    wire ds2_ready = !desc_full && !ds0_valid && !ds1_valid && ds2_valid;
    wire ds3_ready = !desc_full && !ds0_valid && !ds1_valid && !ds2_valid && ds3_valid;

    wire ds0_overflow;
    wire ds1_overflow;
    wire ds2_overflow;
    wire ds3_overflow;
    wire so0;
    wire so1;
    wire so2;
    wire so3;

    hb_stage_a_raw_ring_ch_pipe_20260710 #(.GROUP_ID(GROUP_ID), .LOCAL_CH(0)) ch0 (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .capture_en(capture_en),
        .channel_enable(channel_enable[0]),
        .byte_valid(byte_valid[0]),
        .byte_in(byte_ch0),
        .release_valid(rel_ch0),
        .release_slot(rel_data[1:0]),
        .slot_busy(busy0),
        .event_valid(ev0_valid),
        .event_addr(ev0_addr),
        .event_data(ev0_data),
        .event_ready(ev0_ready),
        .desc_valid(ds0_valid),
        .desc_data(ds0_data),
        .desc_ready(ds0_ready),
        .desc_overflow(ds0_overflow),
        .slot_overrun(so0)
    );

    hb_stage_a_raw_ring_ch_pipe_20260710 #(.GROUP_ID(GROUP_ID), .LOCAL_CH(1)) ch1 (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .capture_en(capture_en),
        .channel_enable(channel_enable[1]),
        .byte_valid(byte_valid[1]),
        .byte_in(byte_ch1),
        .release_valid(rel_ch1),
        .release_slot(rel_data[1:0]),
        .slot_busy(busy1),
        .event_valid(ev1_valid),
        .event_addr(ev1_addr),
        .event_data(ev1_data),
        .event_ready(ev1_ready),
        .desc_valid(ds1_valid),
        .desc_data(ds1_data),
        .desc_ready(ds1_ready),
        .desc_overflow(ds1_overflow),
        .slot_overrun(so1)
    );

    hb_stage_a_raw_ring_ch_pipe_20260710 #(.GROUP_ID(GROUP_ID), .LOCAL_CH(2)) ch2 (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .capture_en(capture_en),
        .channel_enable(channel_enable[2]),
        .byte_valid(byte_valid[2]),
        .byte_in(byte_ch2),
        .release_valid(rel_ch2),
        .release_slot(rel_data[1:0]),
        .slot_busy(busy2),
        .event_valid(ev2_valid),
        .event_addr(ev2_addr),
        .event_data(ev2_data),
        .event_ready(ev2_ready),
        .desc_valid(ds2_valid),
        .desc_data(ds2_data),
        .desc_ready(ds2_ready),
        .desc_overflow(ds2_overflow),
        .slot_overrun(so2)
    );

    hb_stage_a_raw_ring_ch_pipe_20260710 #(.GROUP_ID(GROUP_ID), .LOCAL_CH(3)) ch3 (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .capture_en(capture_en),
        .channel_enable(channel_enable[3]),
        .byte_valid(byte_valid[3]),
        .byte_in(byte_ch3),
        .release_valid(rel_ch3),
        .release_slot(rel_data[1:0]),
        .slot_busy(busy3),
        .event_valid(ev3_valid),
        .event_addr(ev3_addr),
        .event_data(ev3_data),
        .event_ready(ev3_ready),
        .desc_valid(ds3_valid),
        .desc_data(ds3_data),
        .desc_ready(ds3_ready),
        .desc_overflow(ds3_overflow),
        .slot_overrun(so3)
    );

    assign dbg_raw_wr_en = raw_wr_en;
    assign dbg_raw_wr_addr = raw_wr_addr;
    assign dbg_raw_wr_data = raw_wr_data;
    assign dbg_desc_wr_en = desc_wr_en;
    assign dbg_desc_wr_data = desc_wr_data;
    assign dbg_wrq_level = {ev0_valid, ev1_valid, ev2_valid, ev3_valid};
    assign dbg_desc_emit_count = {2'd0, ds0_valid} + {2'd0, ds1_valid} +
                                 {2'd0, ds2_valid} + {2'd0, ds3_valid};

    always @(posedge pclk or posedge reset_i) begin
        if (reset_i) begin
            rel_rd_en <= 1'b0;
            raw_wr_en <= 1'b0;
            raw_wr_addr <= 9'd0;
            raw_wr_data <= 36'd0;
            desc_wr_en <= 1'b0;
            desc_wr_data <= 32'd0;
            desc_overflow <= 1'b0;
            release_overflow <= 1'b0;
            slot_overrun <= 1'b0;
        end else begin
            rel_rd_en <= !rel_empty;
            raw_wr_en <= 1'b0;
            desc_wr_en <= 1'b0;

            if (rel_full && rel_wr_en) begin
                release_overflow <= 1'b1;
            end

            if (ds0_overflow || ds1_overflow || ds2_overflow || ds3_overflow) begin
                desc_overflow <= 1'b1;
            end
            if ((ds0_valid || ds1_valid || ds2_valid || ds3_valid) && desc_full) begin
                desc_overflow <= 1'b1;
            end
            if (so0 || so1 || so2 || so3) begin
                slot_overrun <= 1'b1;
            end

            if (ev0_ready) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= ev0_addr;
                raw_wr_data <= ev0_data;
            end else if (ev1_ready) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= ev1_addr;
                raw_wr_data <= ev1_data;
            end else if (ev2_ready) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= ev2_addr;
                raw_wr_data <= ev2_data;
            end else if (ev3_ready) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= ev3_addr;
                raw_wr_data <= ev3_data;
            end

            if (ds0_ready) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= ds0_data;
            end else if (ds1_ready) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= ds1_data;
            end else if (ds2_ready) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= ds2_data;
            end else if (ds3_ready) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= ds3_data;
            end
        end
    end
endmodule

module hb_stage_a_raw_ring4_lean_20260710 #(
    parameter integer GROUP_ID = 0
) (
    input  wire        pclk,
    input  wire        sys_clk,
    input  wire        reset,
    input  wire        clear,
    input  wire        capture_en,
    input  wire [3:0]  channel_enable,
    input  wire [3:0]  byte_valid,
    input  wire [7:0]  byte_ch0,
    input  wire [7:0]  byte_ch1,
    input  wire [7:0]  byte_ch2,
    input  wire [7:0]  byte_ch3,
    input  wire        desc_rd_en,
    output wire [12:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,
    output wire        desc_full,
    input  wire        rel_wr_en,
    input  wire [1:0]  rel_ch,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,
    input  wire [8:0]  raw_rd_addr,
    output wire [35:0] raw_rd_data,
    output wire [15:0] slot_busy_mask,
    output wire        dbg_raw_wr_en,
    output wire [8:0]  dbg_raw_wr_addr,
    output wire [35:0] dbg_raw_wr_data,
    output wire        dbg_desc_wr_en,
    output wire [31:0] dbg_desc_wr_data,
    output wire [3:0]  dbg_wrq_level,
    output wire [2:0]  dbg_desc_emit_count,
    output reg         desc_overflow,
    output reg         release_overflow,
    output reg         slot_overrun
);
    localparam [1:0] GROUP_ID_U2 = GROUP_ID[1:0];

    function [8:0] raw_addr;
        input [1:0] ch;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {ch, slot, idx};
        end
    endfunction

    function [31:0] pack_byte;
        input [31:0] old_pack;
        input [1:0] phase;
        input [7:0] b;
        begin
            case (phase)
                2'd0: pack_byte = {24'd0, b};
                2'd1: pack_byte = old_pack | {16'd0, b, 8'd0};
                2'd2: pack_byte = old_pack | {8'd0, b, 16'd0};
                default: pack_byte = old_pack | {b, 24'd0};
            endcase
        end
    endfunction

    function [12:0] make_desc;
        input [1:0] ch;
        input [1:0] slot;
        input [7:0] run_count;
        reg mode;
        reg [5:0] payload_words;
        begin
            mode = ({8'd0, run_count} << 1) < 16'd128;
            payload_words = mode ?
                ({1'b0, run_count[5:1]} + {5'd0, run_count[0]}) :
                6'd32;
            make_desc = {GROUP_ID_U2, ch, slot, mode, payload_words};
        end
    endfunction

    function [2:0] popcount4;
        input [3:0] mask;
        begin
            popcount4 = {2'd0, mask[0]} + {2'd0, mask[1]} +
                        {2'd0, mask[2]} + {2'd0, mask[3]};
        end
    endfunction

    wire reset_i = reset || clear;

    wire rel_empty;
    wire [3:0] rel_data;
    wire rel_rd_valid;
    reg rel_rd_en;

    la_async_fifo_small #(
        .DATA_WIDTH(4),
        .ADDR_BITS(2)
    ) release_fifo (
        .wr_clk(sys_clk),
        .rd_clk(pclk),
        .reset(reset_i),
        .wr_en(rel_wr_en),
        .wr_data({rel_ch, rel_slot}),
        .full(rel_full),
        .rd_en(rel_rd_en),
        .rd_data(rel_data),
        .rd_valid(rel_rd_valid),
        .empty(rel_empty)
    );

    reg desc_wr_en;
    reg [12:0] desc_wr_data;

    la_async_fifo_small #(
        .DATA_WIDTH(13),
        .ADDR_BITS(2)
    ) desc_fifo (
        .wr_clk(pclk),
        .rd_clk(sys_clk),
        .reset(reset_i),
        .wr_en(desc_wr_en),
        .wr_data(desc_wr_data),
        .full(desc_full),
        .rd_en(desc_rd_en),
        .rd_data(desc_rd_data),
        .rd_valid(desc_rd_valid),
        .empty(desc_empty)
    );

    reg raw_wr_en;
    reg [8:0] raw_wr_addr;
    reg [35:0] raw_wr_data;

    la_board_sdp36_dc #(
        .READ_MODE(1'b1)
    ) raw_ring (
        .wr_clk(pclk),
        .rd_clk(sys_clk),
        .reset(reset_i),
        .wr_en(raw_wr_en),
        .wr_addr(raw_wr_addr),
        .wr_data(raw_wr_data),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_rd_data)
    );

    reg [1:0] phase_q;
    reg [6:0] count_q;
    reg [4:0] word_idx_q;
    reg [1:0] slot_q;
    reg [31:0] pack0_q;
    reg [31:0] pack1_q;
    reg [31:0] pack2_q;
    reg [31:0] pack3_q;
    reg [7:0] last0_q;
    reg [7:0] last1_q;
    reg [7:0] last2_q;
    reg [7:0] last3_q;
    reg [7:0] run0_q;
    reg [7:0] run1_q;
    reg [7:0] run2_q;
    reg [7:0] run3_q;
    reg [2:0] slot0_count_q;
    reg [2:0] slot1_count_q;
    reg [2:0] slot2_count_q;
    reg [2:0] slot3_count_q;

    reg [3:0] raw_pending_q;
    reg [1:0] raw_slot_q;
    reg [4:0] raw_word_idx_q;
    reg [31:0] raw_data0_q;
    reg [31:0] raw_data1_q;
    reg [31:0] raw_data2_q;
    reg [31:0] raw_data3_q;

    reg [3:0] desc_pending_q;
    reg [12:0] desc0_q;
    reg [12:0] desc1_q;
    reg [12:0] desc2_q;
    reg [12:0] desc3_q;

    wire [3:0] active_mask = {4{capture_en}} & channel_enable & byte_valid;
    wire sample_fire = |active_mask;
    wire [2:0] active_count = popcount4(active_mask);
    wire block_start = (count_q == 7'd0) && (phase_q == 2'd0);
    wire block_last_byte = (count_q == 7'd127);
    wire word_ready = (phase_q == 2'd3);

    wire [31:0] pack0_next = pack_byte(pack0_q, phase_q, byte_ch0);
    wire [31:0] pack1_next = pack_byte(pack1_q, phase_q, byte_ch1);
    wire [31:0] pack2_next = pack_byte(pack2_q, phase_q, byte_ch2);
    wire [31:0] pack3_next = pack_byte(pack3_q, phase_q, byte_ch3);
    wire [7:0] run0_next = block_start ? 8'd1 : (run0_q + {7'd0, (byte_ch0 != last0_q)});
    wire [7:0] run1_next = block_start ? 8'd1 : (run1_q + {7'd0, (byte_ch1 != last1_q)});
    wire [7:0] run2_next = block_start ? 8'd1 : (run2_q + {7'd0, (byte_ch2 != last2_q)});
    wire [7:0] run3_next = block_start ? 8'd1 : (run3_q + {7'd0, (byte_ch3 != last3_q)});

    wire [3:0] raw_pop_mask =
        raw_pending_q[0] ? 4'b0001 :
        raw_pending_q[1] ? 4'b0010 :
        raw_pending_q[2] ? 4'b0100 :
        raw_pending_q[3] ? 4'b1000 : 4'b0000;
    wire [3:0] desc_pop_mask =
        (!desc_full && desc_pending_q[0]) ? 4'b0001 :
        (!desc_full && desc_pending_q[1]) ? 4'b0010 :
        (!desc_full && desc_pending_q[2]) ? 4'b0100 :
        (!desc_full && desc_pending_q[3]) ? 4'b1000 : 4'b0000;

    wire rel_slot_current = rel_rd_valid && (rel_data[1:0] == slot_q);
    wire [2:0] current_slot_count =
        (slot_q == 2'd0) ? slot0_count_q :
        (slot_q == 2'd1) ? slot1_count_q :
        (slot_q == 2'd2) ? slot2_count_q : slot3_count_q;
    wire [2:0] current_slot_after_release =
        (rel_slot_current && (current_slot_count != 3'd0)) ?
        (current_slot_count - 3'd1) : current_slot_count;
    wire slot0_busy = (slot0_count_q != 3'd0);
    wire slot1_busy = (slot1_count_q != 3'd0);
    wire slot2_busy = (slot2_count_q != 3'd0);
    wire slot3_busy = (slot3_count_q != 3'd0);

    assign slot_busy_mask = {4{{slot3_busy, slot2_busy, slot1_busy, slot0_busy}}};
    assign dbg_raw_wr_en = raw_wr_en;
    assign dbg_raw_wr_addr = raw_wr_addr;
    assign dbg_raw_wr_data = raw_wr_data;
    assign dbg_desc_wr_en = desc_wr_en;
    assign dbg_desc_wr_data = {19'd0, desc_wr_data};
    assign dbg_wrq_level = raw_pending_q;
    assign dbg_desc_emit_count = {2'd0, desc_pending_q[0]} + {2'd0, desc_pending_q[1]} +
                                 {2'd0, desc_pending_q[2]} + {2'd0, desc_pending_q[3]};

    always @(posedge pclk or posedge reset_i) begin
        if (reset_i) begin
            rel_rd_en <= 1'b0;
            desc_wr_en <= 1'b0;
            desc_wr_data <= 13'd0;
            raw_wr_en <= 1'b0;
            raw_wr_addr <= 9'd0;
            raw_wr_data <= 36'd0;
            phase_q <= 2'd0;
            count_q <= 7'd0;
            word_idx_q <= 5'd0;
            slot_q <= 2'd0;
            pack0_q <= 32'd0;
            pack1_q <= 32'd0;
            pack2_q <= 32'd0;
            pack3_q <= 32'd0;
            last0_q <= 8'd0;
            last1_q <= 8'd0;
            last2_q <= 8'd0;
            last3_q <= 8'd0;
            run0_q <= 8'd0;
            run1_q <= 8'd0;
            run2_q <= 8'd0;
            run3_q <= 8'd0;
            slot0_count_q <= 3'd0;
            slot1_count_q <= 3'd0;
            slot2_count_q <= 3'd0;
            slot3_count_q <= 3'd0;
            raw_pending_q <= 4'd0;
            raw_slot_q <= 2'd0;
            raw_word_idx_q <= 5'd0;
            raw_data0_q <= 32'd0;
            raw_data1_q <= 32'd0;
            raw_data2_q <= 32'd0;
            raw_data3_q <= 32'd0;
            desc_pending_q <= 4'd0;
            desc0_q <= 13'd0;
            desc1_q <= 13'd0;
            desc2_q <= 13'd0;
            desc3_q <= 13'd0;
            desc_overflow <= 1'b0;
            release_overflow <= 1'b0;
            slot_overrun <= 1'b0;
        end else begin
            rel_rd_en <= !rel_empty;
            raw_wr_en <= 1'b0;
            desc_wr_en <= 1'b0;
            raw_pending_q <= raw_pending_q & ~raw_pop_mask;
            desc_pending_q <= desc_pending_q & ~desc_pop_mask;

            if (rel_full && rel_wr_en) begin
                release_overflow <= 1'b1;
            end
            if (desc_full && (desc_pending_q != 4'd0)) begin
                desc_overflow <= 1'b1;
            end

            if (rel_rd_valid) begin
                case (rel_data[1:0])
                    2'd0: if (slot0_count_q != 3'd0) slot0_count_q <= slot0_count_q - 3'd1;
                    2'd1: if (slot1_count_q != 3'd0) slot1_count_q <= slot1_count_q - 3'd1;
                    2'd2: if (slot2_count_q != 3'd0) slot2_count_q <= slot2_count_q - 3'd1;
                    default: if (slot3_count_q != 3'd0) slot3_count_q <= slot3_count_q - 3'd1;
                endcase
            end

            if (raw_pop_mask[0]) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= raw_addr(2'd0, raw_slot_q, raw_word_idx_q);
                raw_wr_data <= {4'd0, raw_data0_q};
            end else if (raw_pop_mask[1]) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= raw_addr(2'd1, raw_slot_q, raw_word_idx_q);
                raw_wr_data <= {4'd0, raw_data1_q};
            end else if (raw_pop_mask[2]) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= raw_addr(2'd2, raw_slot_q, raw_word_idx_q);
                raw_wr_data <= {4'd0, raw_data2_q};
            end else if (raw_pop_mask[3]) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= raw_addr(2'd3, raw_slot_q, raw_word_idx_q);
                raw_wr_data <= {4'd0, raw_data3_q};
            end

            if (desc_pop_mask[0]) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= desc0_q;
            end else if (desc_pop_mask[1]) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= desc1_q;
            end else if (desc_pop_mask[2]) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= desc2_q;
            end else if (desc_pop_mask[3]) begin
                desc_wr_en <= 1'b1;
                desc_wr_data <= desc3_q;
            end

            if (sample_fire) begin
                if (block_start) begin
                    if (current_slot_after_release != 3'd0) slot_overrun <= 1'b1;
                    case (slot_q)
                        2'd0: slot0_count_q <= active_count;
                        2'd1: slot1_count_q <= active_count;
                        2'd2: slot2_count_q <= active_count;
                        default: slot3_count_q <= active_count;
                    endcase
                end

                if (active_mask[0]) begin
                    pack0_q <= pack0_next;
                    last0_q <= byte_ch0;
                    run0_q <= run0_next;
                end
                if (active_mask[1]) begin
                    pack1_q <= pack1_next;
                    last1_q <= byte_ch1;
                    run1_q <= run1_next;
                end
                if (active_mask[2]) begin
                    pack2_q <= pack2_next;
                    last2_q <= byte_ch2;
                    run2_q <= run2_next;
                end
                if (active_mask[3]) begin
                    pack3_q <= pack3_next;
                    last3_q <= byte_ch3;
                    run3_q <= run3_next;
                end

                if (word_ready) begin
                    if (((raw_pending_q & ~raw_pop_mask) & active_mask) != 4'd0) begin
                        slot_overrun <= 1'b1;
                    end
                    raw_pending_q <= (raw_pending_q & ~raw_pop_mask) | active_mask;
                    raw_slot_q <= slot_q;
                    raw_word_idx_q <= word_idx_q;
                    if (active_mask[0]) begin
                        raw_data0_q <= pack0_next;
                    end
                    if (active_mask[1]) begin
                        raw_data1_q <= pack1_next;
                    end
                    if (active_mask[2]) begin
                        raw_data2_q <= pack2_next;
                    end
                    if (active_mask[3]) begin
                        raw_data3_q <= pack3_next;
                    end

                    if (block_last_byte) begin
                        if (((desc_pending_q & ~desc_pop_mask) & active_mask) != 4'd0) begin
                            desc_overflow <= 1'b1;
                        end
                        desc_pending_q <= (desc_pending_q & ~desc_pop_mask) | active_mask;
                        if (active_mask[0]) begin
                            desc0_q <= make_desc(2'd0, slot_q, run0_next);
                            run0_q <= 8'd0;
                        end
                        if (active_mask[1]) begin
                            desc1_q <= make_desc(2'd1, slot_q, run1_next);
                            run1_q <= 8'd0;
                        end
                        if (active_mask[2]) begin
                            desc2_q <= make_desc(2'd2, slot_q, run2_next);
                            run2_q <= 8'd0;
                        end
                        if (active_mask[3]) begin
                            desc3_q <= make_desc(2'd3, slot_q, run3_next);
                            run3_q <= 8'd0;
                        end
                        count_q <= 7'd0;
                        word_idx_q <= 5'd0;
                        slot_q <= slot_q + 2'd1;
                    end else begin
                        count_q <= count_q + 7'd1;
                        word_idx_q <= word_idx_q + 5'd1;
                    end
                    phase_q <= 2'd0;
                end else begin
                    count_q <= count_q + 7'd1;
                    phase_q <= phase_q + 2'd1;
                end
            end
        end
    end
endmodule

module hb_stage_a_product_4ch_core_20260710 #(
    parameter integer WARMUP_CYCLES = 32,
    parameter integer STOP_CYCLES = 16
) (
    input  wire        sys_clk,
    input  wire        capture_pclk,
    input  wire        reset,
    input  wire        reg_we,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    input  wire [7:0]  reg_raddr,
    output wire [7:0]  reg_rdata,
    input  wire        pll_sample_lock,
    input  wire        capture_clock_ready,
    input  wire        ides_valid,
    input  wire [7:0]  ides_ch0,
    input  wire [7:0]  ides_ch1,
    input  wire [7:0]  ides_ch2,
    input  wire [7:0]  ides_ch3,
    input  wire        desc_rd_en,
    output wire [31:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,
    output wire        desc_full,
    input  wire        rel_wr_en,
    input  wire [1:0]  rel_ch,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,
    input  wire [8:0]  raw_rd_addr,
    output wire [35:0] raw_rd_data,
    output wire        sample_pll_enable,
    output wire [1:0]  osr_mode_active_dbg,
    output wire [15:0] channel_enable_active_dbg,
    output wire [5:0]  pll_idsel_active_dbg,
    output wire [5:0]  pll_fbdsel_active_dbg,
    output wire [5:0]  pll_odsel_active_dbg,
    output wire [1:0]  fclk_div_path_active_dbg,
    output wire        pll_reset_req_active_dbg,
    output wire [7:0]  status0_dbg,
    output wire [7:0]  status1_dbg,
    output wire        dbg_capture_active_pclk,
    output wire [3:0]  dbg_byte_valid_to_ring,
    output wire [15:0] dbg_slot_busy_mask,
    output wire        dbg_raw_wr_en,
    output wire [8:0]  dbg_raw_wr_addr,
    output wire [35:0] dbg_raw_wr_data,
    output wire        dbg_desc_wr_en,
    output wire [31:0] dbg_desc_wr_data,
    output wire [3:0]  dbg_wrq_level,
    output wire [2:0]  dbg_desc_emit_count,
    output wire        dbg_desc_overflow,
    output wire        dbg_release_overflow,
    output wire        dbg_slot_overrun
);
    wire capture_active_sys;
    wire [1:0] osr_mode_active;
    wire [15:0] channel_enable_active;
    wire [5:0] pll_idsel_active;
    wire [5:0] pll_fbdsel_active;
    wire [5:0] pll_odsel_active;
    wire [1:0] fclk_div_path_active;
    wire pll_reset_req_active;
    wire start_pulse_unused;
    wire stop_pulse_unused;
    wire [15:0] slot_busy_mask;
    wire desc_overflow;
    wire release_overflow;
    wire slot_overrun;

    hb_capture_reg_bank_product_4ch_20260710 #(
        .WARMUP_CYCLES(WARMUP_CYCLES),
        .STOP_CYCLES(STOP_CYCLES)
    ) regs (
        .sys_clk(sys_clk),
        .reset(reset),
        .reg_we(reg_we),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_raddr(reg_raddr),
        .reg_rdata(reg_rdata),
        .pll_sample_lock(pll_sample_lock),
        .capture_clock_ready(capture_clock_ready),
        .slot_busy_mask(slot_busy_mask),
        .desc_overflow_i(desc_overflow),
        .release_overflow_i(release_overflow),
        .slot_overrun_i(slot_overrun),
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
        .start_pulse(start_pulse_unused),
        .stop_pulse(stop_pulse_unused),
        .status0_dbg(status0_dbg),
        .status1_dbg(status1_dbg)
    );

    assign osr_mode_active_dbg = osr_mode_active;
    assign channel_enable_active_dbg = channel_enable_active;
    assign pll_idsel_active_dbg = pll_idsel_active;
    assign pll_fbdsel_active_dbg = pll_fbdsel_active;
    assign pll_odsel_active_dbg = pll_odsel_active;
    assign fclk_div_path_active_dbg = fclk_div_path_active;
    assign pll_reset_req_active_dbg = pll_reset_req_active;
    assign dbg_slot_busy_mask = slot_busy_mask;
    assign dbg_desc_overflow = desc_overflow;
    assign dbg_release_overflow = release_overflow;
    assign dbg_slot_overrun = slot_overrun;

    reg capture_active_meta;
    reg capture_active_pclk;
    reg clear_meta;
    reg clear_pclk;
    always @(posedge capture_pclk or posedge reset) begin
        if (reset) begin
            capture_active_meta <= 1'b0;
            capture_active_pclk <= 1'b0;
            clear_meta <= 1'b1;
            clear_pclk <= 1'b1;
        end else begin
            capture_active_meta <= capture_active_sys && capture_clock_ready;
            capture_active_pclk <= capture_active_meta;
            clear_meta <= !(capture_active_sys && capture_clock_ready);
            clear_pclk <= clear_meta;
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
    reg ides_valid_pclk;
    reg [7:0] ides_ch0_pclk;
    reg [7:0] ides_ch1_pclk;
    reg [7:0] ides_ch2_pclk;
    reg [7:0] ides_ch3_pclk;

    always @(posedge capture_pclk or posedge reset) begin
        if (reset) begin
            ides_valid_pclk <= 1'b0;
            ides_ch0_pclk <= 8'd0;
            ides_ch1_pclk <= 8'd0;
            ides_ch2_pclk <= 8'd0;
            ides_ch3_pclk <= 8'd0;
        end else begin
            ides_valid_pclk <= ides_valid;
            ides_ch0_pclk <= ides_ch0;
            ides_ch1_pclk <= ides_ch1;
            ides_ch2_pclk <= ides_ch2;
            ides_ch3_pclk <= ides_ch3;
        end
    end

    hb_oversample_filter_decim_20260708 filter0 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid_pclk && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch0_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f0_valid),
        .byte_out(f0_byte)
    );

    hb_oversample_filter_decim_20260708 filter1 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid_pclk && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch1_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f1_valid),
        .byte_out(f1_byte)
    );

    hb_oversample_filter_decim_20260708 filter2 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid_pclk && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch2_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f2_valid),
        .byte_out(f2_byte)
    );

    hb_oversample_filter_decim_20260708 filter3 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid_pclk && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch3_pclk),
        .osr_mode(osr_mode_active),
        .byte_valid(f3_valid),
        .byte_out(f3_byte)
    );

    wire bypass_valid = ides_valid_pclk && capture_active_pclk && (osr_mode_active == 2'd0);
    wire [3:0] byte_valid_to_ring = (osr_mode_active == 2'd0) ?
                                    {4{bypass_valid}} :
                                    {f3_valid, f2_valid, f1_valid, f0_valid};
    wire [7:0] byte0_to_ring = (osr_mode_active == 2'd0) ? ides_ch0_pclk : f0_byte;
    wire [7:0] byte1_to_ring = (osr_mode_active == 2'd0) ? ides_ch1_pclk : f1_byte;
    wire [7:0] byte2_to_ring = (osr_mode_active == 2'd0) ? ides_ch2_pclk : f2_byte;
    wire [7:0] byte3_to_ring = (osr_mode_active == 2'd0) ? ides_ch3_pclk : f3_byte;
    assign dbg_capture_active_pclk = capture_active_pclk;
    assign dbg_byte_valid_to_ring = byte_valid_to_ring;

    wire [12:0] desc_rd_data_compact;
    assign desc_rd_data = {desc_rd_data_compact[12:11],
                           desc_rd_data_compact[10:9],
                           desc_rd_data_compact[8:7],
                           8'd0,
                           desc_rd_data_compact[6],
                           3'd0, desc_rd_data_compact[5:0],
                           8'd0};

    hb_stage_a_raw_ring4_lean_20260710 #(
        .GROUP_ID(0)
    ) ring4 (
        .pclk(capture_pclk),
        .sys_clk(sys_clk),
        .reset(reset),
        .clear(clear_pclk),
        .capture_en(capture_active_pclk),
        .channel_enable(channel_enable_active[3:0]),
        .byte_valid(byte_valid_to_ring),
        .byte_ch0(byte0_to_ring),
        .byte_ch1(byte1_to_ring),
        .byte_ch2(byte2_to_ring),
        .byte_ch3(byte3_to_ring),
        .desc_rd_en(desc_rd_en),
        .desc_rd_data(desc_rd_data_compact),
        .desc_rd_valid(desc_rd_valid),
        .desc_empty(desc_empty),
        .desc_full(desc_full),
        .rel_wr_en(rel_wr_en),
        .rel_ch(rel_ch),
        .rel_slot(rel_slot),
        .rel_full(rel_full),
        .raw_rd_addr(raw_rd_addr),
        .raw_rd_data(raw_rd_data),
        .slot_busy_mask(slot_busy_mask),
        .dbg_raw_wr_en(dbg_raw_wr_en),
        .dbg_raw_wr_addr(dbg_raw_wr_addr),
        .dbg_raw_wr_data(dbg_raw_wr_data),
        .dbg_desc_wr_en(dbg_desc_wr_en),
        .dbg_desc_wr_data(dbg_desc_wr_data),
        .dbg_wrq_level(dbg_wrq_level),
        .dbg_desc_emit_count(dbg_desc_emit_count),
        .desc_overflow(desc_overflow),
        .release_overflow(release_overflow),
        .slot_overrun(slot_overrun)
    );
endmodule

module hb_tlvds_ides8_1bit_20260710 (
    input  wire       din_p,
    input  wire       ref_n,
    input  wire       fclk,
    input  wire       pclk,
    input  wire       reset,
    output wire [7:0] q
);
`ifdef SIM
    reg [7:0] q_r = 8'h00;
    assign q = q_r;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            q_r <= 8'h00;
        end else begin
            q_r <= {q_r[6:0], din_p & ~ref_n};
        end
    end
`else
    wire tlvds_d;

    TLVDS_IBUF tlvds_in (
        .O(tlvds_d),
        .I(din_p),
        .IB(ref_n)
    );

    IDES8 ides8_inst (
        .Q0(q[0]),
        .Q1(q[1]),
        .Q2(q[2]),
        .Q3(q[3]),
        .Q4(q[4]),
        .Q5(q[5]),
        .Q6(q[6]),
        .Q7(q[7]),
        .D(tlvds_d),
        .CALIB(1'b0),
        .PCLK(pclk),
        .FCLK(fclk),
        .RESET(reset)
    );
`endif
endmodule

module spi_stage_a_product_4ch_lq144_20260710_top (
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

    wire desc_rd_valid_unused;
    wire desc_empty_unused;
    wire desc_full_unused;
    wire rel_full_unused;
    wire [31:0] desc_rd_data_unused;
    wire [35:0] raw_rd_data_unused;
    wire [3:0] byte_valid_to_ring;
    wire [15:0] slot_busy_mask;
    wire raw_wr_en;
    wire desc_wr_en;
    wire [8:0] raw_wr_addr_unused;
    wire [35:0] raw_wr_data_unused;
    wire [31:0] desc_wr_data_unused;
    wire [3:0] wrq_level_unused;
    wire [2:0] desc_emit_count_unused;
    wire desc_overflow;
    wire release_overflow;
    wire slot_overrun;
    wire capture_active_pclk;
    reg [8:0] raw_debug_addr;

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            raw_debug_addr <= 9'd0;
        end else begin
            raw_debug_addr <= raw_debug_addr + 9'd1;
        end
    end

    hb_stage_a_product_4ch_core_20260710 u_stage_a (
        .sys_clk(sys_clk),
        .capture_pclk(capture_pclk),
        .reset(sys_reset),
        .reg_we(bus_wr_en),
        .reg_addr(bus_addr),
        .reg_wdata(bus_wdata),
        .reg_raddr(bus_addr),
        .reg_rdata(bus_rdata),
        .pll_sample_lock(sample_pll_lock),
        .capture_clock_ready(sample_clock_ready),
        .ides_valid(1'b1),
        .ides_ch0(ides_ch0),
        .ides_ch1(ides_ch1),
        .ides_ch2(ides_ch2),
        .ides_ch3(ides_ch3),
        .desc_rd_en(1'b0),
        .desc_rd_data(desc_rd_data_unused),
        .desc_rd_valid(desc_rd_valid_unused),
        .desc_empty(desc_empty_unused),
        .desc_full(desc_full_unused),
        .rel_wr_en(1'b0),
        .rel_ch(2'd0),
        .rel_slot(2'd0),
        .rel_full(rel_full_unused),
        .raw_rd_addr(raw_debug_addr),
        .raw_rd_data(raw_rd_data_unused),
        .sample_pll_enable(sample_pll_enable),
        .osr_mode_active_dbg(osr_mode_active),
        .channel_enable_active_dbg(channel_enable_active),
        .pll_idsel_active_dbg(pll_idsel_active),
        .pll_fbdsel_active_dbg(pll_fbdsel_active),
        .pll_odsel_active_dbg(pll_odsel_active),
        .fclk_div_path_active_dbg(fclk_div_path_active),
        .pll_reset_req_active_dbg(pll_reset_req_active),
        .status0_dbg(status0),
        .status1_dbg(status1),
        .dbg_capture_active_pclk(capture_active_pclk),
        .dbg_byte_valid_to_ring(byte_valid_to_ring),
        .dbg_slot_busy_mask(slot_busy_mask),
        .dbg_raw_wr_en(raw_wr_en),
        .dbg_raw_wr_addr(raw_wr_addr_unused),
        .dbg_raw_wr_data(raw_wr_data_unused),
        .dbg_desc_wr_en(desc_wr_en),
        .dbg_desc_wr_data(desc_wr_data_unused),
        .dbg_wrq_level(wrq_level_unused),
        .dbg_desc_emit_count(desc_emit_count_unused),
        .dbg_desc_overflow(desc_overflow),
        .dbg_release_overflow(release_overflow),
        .dbg_slot_overrun(slot_overrun)
    );

    assign dbg_pin23 = capture_pclk;
    assign dbg_pin24 = capture_fclk;
    assign dbg_pin25 = sample_pll_lock;
    assign dbg_pin26 = sample_clock_ready;
    assign dbg_pin27 = capture_active_pclk;
    assign dbg_pin28 = |status1;
    assign dbg_pin29 = raw_wr_en;
    assign dbg_pin30 = desc_wr_en;
    assign dbg_pin38 = spi_miso_dbg;
    assign dbg_pin39 = irq;
    assign dbg_pin40 = dbg_sys_wr_toggle;
    assign dbg_pin41 = dbg_sys_rd_toggle;
    assign dbg_pin42 = dbg_spi_req_toggle;
    assign dbg_pin43 = status0[1];
    assign dbg_pin44 = status0[0];
    assign dbg_pin45 = sample_pll_reset ^ sample_lock_stable ^ (^raw_rd_data_unused);
endmodule

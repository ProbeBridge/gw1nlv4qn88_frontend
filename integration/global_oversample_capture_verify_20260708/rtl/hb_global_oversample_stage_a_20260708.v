`timescale 1ns/1ps

module hb_capture_reg_bank_20260708 #(
    parameter integer START_WARMUP_CYCLES = 4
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
    output reg         capture_active,
    output reg  [1:0]  osr_mode_active,
    output reg  [15:0] channel_enable_active,
    output reg  [5:0]  pll_idiv_sel_active,
    output reg  [5:0]  pll_fbdiv_sel_active,
    output reg  [3:0]  pll_odiv_code_active,
    output reg         pll_reset_req_active,
    output reg         start_pulse,
    output reg         stop_pulse
);
    localparam [1:0] ST_IDLE     = 2'd0;
    localparam [1:0] ST_STARTING = 2'd1;
    localparam [1:0] ST_ACTIVE   = 2'd2;
    localparam [1:0] ST_STOPPING = 2'd3;

    reg [1:0] state;
    reg [3:0] warmup_count;
    reg [7:0] capture_ctrl0;
    reg [7:0] ch_en0;
    reg [7:0] ch_en1;
    reg [7:0] pll_ctrl0;
    reg [7:0] pll_ctrl1;
    reg [7:0] pll_ctrl2;
    reg [7:0] pll_ctrl3;
    reg [7:0] status1;

    wire capture_enable_shadow = capture_ctrl0[0];
    wire [1:0] osr_mode_shadow = capture_ctrl0[2:1];
    wire [15:0] channel_enable_shadow = {ch_en1, ch_en0};
    wire [3:0] pll_odiv_code_shadow = pll_ctrl2[3:0];
    wire [1:0] osr_mode_start = (reg_addr == 8'h00) ? reg_wdata[2:1] : osr_mode_shadow;
    wire [4:0] ctrl_reserved_start = (reg_addr == 8'h00) ? reg_wdata[7:3] : capture_ctrl0[7:3];
    wire guarded_write =
        (reg_addr == 8'h01) || (reg_addr == 8'h02) ||
        (reg_addr == 8'h03) || (reg_addr == 8'h04) ||
        (reg_addr == 8'h05) || (reg_addr == 8'h06);
    wire ctrl_stop_write = (reg_addr == 8'h00) && capture_enable_shadow && !reg_wdata[0];
    wire ctrl_guarded_write = (reg_addr == 8'h00) && (reg_wdata[7:1] != capture_ctrl0[7:1]);
    wire invalid_start_cfg =
        (channel_enable_shadow == 16'd0) ||
        (pll_odiv_code_shadow > 4'd10) ||
        (ctrl_reserved_start != 5'd0) ||
        (pll_ctrl0[7:6] != 2'd0) ||
        (pll_ctrl1[7:6] != 2'd0) ||
        (pll_ctrl2[7:4] != 4'd0) ||
        (pll_ctrl3[7:1] != 7'd0);

    wire [7:0] status0 = {
        1'b0,
        (state == ST_STOPPING),
        (state == ST_ACTIVE),
        capture_clock_ready,
        pll_sample_lock,
        (state == ST_ACTIVE),
        (state == ST_STARTING),
        (state == ST_IDLE)
    };

    always @(posedge sys_clk or posedge reset) begin
        if (reset) begin
            state <= ST_IDLE;
            warmup_count <= 4'd0;
            capture_ctrl0 <= 8'd0;
            ch_en0 <= 8'd0;
            ch_en1 <= 8'd0;
            pll_ctrl0 <= 8'd0;
            pll_ctrl1 <= 8'd0;
            pll_ctrl2 <= 8'd0;
            pll_ctrl3 <= 8'd0;
            status1 <= 8'd0;
            capture_active <= 1'b0;
            osr_mode_active <= 2'd0;
            channel_enable_active <= 16'd0;
            pll_idiv_sel_active <= 6'd0;
            pll_fbdiv_sel_active <= 6'd0;
            pll_odiv_code_active <= 4'd0;
            pll_reset_req_active <= 1'b0;
            start_pulse <= 1'b0;
            stop_pulse <= 1'b0;
        end else begin
            start_pulse <= 1'b0;
            stop_pulse <= 1'b0;

            if (desc_overflow_i) begin
                status1[2] <= 1'b1;
            end
            if (release_overflow_i) begin
                status1[3] <= 1'b1;
            end
            if (slot_overrun_i) begin
                status1[4] <= 1'b1;
            end
            if (cdc_error_i) begin
                status1[5] <= 1'b1;
            end

            case (state)
                ST_STARTING: begin
                    if (pll_sample_lock && capture_clock_ready) begin
                        if (warmup_count == START_WARMUP_CYCLES[3:0]) begin
                            state <= ST_ACTIVE;
                            capture_active <= 1'b1;
                        end else begin
                            warmup_count <= warmup_count + 1'b1;
                        end
                    end
                end

                ST_STOPPING: begin
                    state <= ST_IDLE;
                    capture_active <= 1'b0;
                end

                default: begin
                    state <= state;
                end
            endcase

            if (reg_we) begin
                if (reg_addr == 8'h11) begin
                    status1 <= status1 & ~reg_wdata;
                end else if (capture_enable_shadow && (guarded_write || (ctrl_guarded_write && !ctrl_stop_write))) begin
                    status1[0] <= 1'b1;
                end else begin
                    case (reg_addr)
                        8'h00: begin
                            if (!capture_enable_shadow) begin
                                capture_ctrl0[7:1] <= reg_wdata[7:1];
                            end
                            if (!capture_enable_shadow && reg_wdata[0]) begin
                                capture_ctrl0[0] <= 1'b1;
                                if (invalid_start_cfg) begin
                                    capture_ctrl0[0] <= 1'b0;
                                    status1[1] <= 1'b1;
                                end else begin
                                    osr_mode_active <= osr_mode_start;
                                    channel_enable_active <= channel_enable_shadow;
                                    pll_idiv_sel_active <= pll_ctrl0[5:0];
                                    pll_fbdiv_sel_active <= pll_ctrl1[5:0];
                                    pll_odiv_code_active <= pll_ctrl2[3:0];
                                    pll_reset_req_active <= pll_ctrl3[0];
                                    warmup_count <= 4'd0;
                                    capture_active <= 1'b0;
                                    state <= ST_STARTING;
                                    start_pulse <= 1'b1;
                                end
                            end else if (capture_enable_shadow && !reg_wdata[0]) begin
                                capture_ctrl0[0] <= 1'b0;
                                capture_active <= 1'b0;
                                state <= ST_STOPPING;
                                stop_pulse <= 1'b1;
                            end else begin
                                capture_ctrl0[0] <= reg_wdata[0];
                            end
                        end

                        8'h01: ch_en0 <= reg_wdata;
                        8'h02: ch_en1 <= reg_wdata;
                        8'h03: pll_ctrl0 <= {2'd0, reg_wdata[5:0]};
                        8'h04: pll_ctrl1 <= {2'd0, reg_wdata[5:0]};
                        8'h05: pll_ctrl2 <= {4'd0, reg_wdata[3:0]};
                        8'h06: pll_ctrl3 <= {7'd0, reg_wdata[0]};
                        default: begin
                        end
                    endcase
                end
            end
        end
    end

    always @* begin
        case (reg_raddr)
            8'h00: reg_rdata = capture_ctrl0;
            8'h01: reg_rdata = ch_en0;
            8'h02: reg_rdata = ch_en1;
            8'h03: reg_rdata = pll_ctrl0;
            8'h04: reg_rdata = pll_ctrl1;
            8'h05: reg_rdata = pll_ctrl2;
            8'h06: reg_rdata = pll_ctrl3;
            8'h10: reg_rdata = status0;
            8'h11: reg_rdata = status1;
            8'h12: reg_rdata = slot_busy_mask[7:0];
            8'h13: reg_rdata = slot_busy_mask[15:8];
            default: reg_rdata = 8'd0;
        endcase
    end
endmodule

module hb_oversample_filter_decim_20260708 (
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
            byte_valid <= 1'b0;
            byte_out <= 8'd0;
        end else begin
            byte_valid <= 1'b0;
            if (clear) begin
                pack_q <= 8'd0;
                bit_count <= 3'd0;
                last_filtered <= 1'b0;
                byte_out <= 8'd0;
            end else if (in_valid) begin
                case (osr_mode)
                    2'd1: begin
                        last_filtered <= osr2_b3;
                        if (bit_count == 3'd0) begin
                            pack_q[3:0] <= osr2_bits;
                            bit_count <= 3'd4;
                        end else begin
                            byte_out <= {osr2_bits, pack_q[3:0]};
                            byte_valid <= 1'b1;
                            bit_count <= 3'd0;
                        end
                    end

                    2'd2: begin
                        last_filtered <= osr4_b1;
                        case (bit_count)
                            3'd0: begin
                                pack_q[1:0] <= osr4_bits;
                                bit_count <= 3'd2;
                            end
                            3'd2: begin
                                pack_q[3:2] <= osr4_bits;
                                bit_count <= 3'd4;
                            end
                            3'd4: begin
                                pack_q[5:4] <= osr4_bits;
                                bit_count <= 3'd6;
                            end
                            default: begin
                                byte_out <= {osr4_bits, pack_q[5:0]};
                                byte_valid <= 1'b1;
                                bit_count <= 3'd0;
                            end
                        endcase
                    end

                    default: begin
                        last_filtered <= osr8_bit;
                        if (bit_count == 3'd7) begin
                            byte_out <= {osr8_bit, pack_q[6:0]};
                            byte_valid <= 1'b1;
                            bit_count <= 3'd0;
                        end else begin
                            pack_q[bit_count] <= osr8_bit;
                            bit_count <= bit_count + 1'b1;
                        end
                    end
                endcase
            end
        end
    end
endmodule

module hb_stage_a_raw_ring4_20260708 #(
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
    output wire [63:0] desc_rd_data,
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
    output wire [63:0] dbg_desc_wr_data,
    output wire [3:0]  dbg_wrq_level,
    output wire [2:0]  dbg_desc_emit_count,
    output reg         desc_overflow,
    output reg         release_overflow,
    output reg         slot_overrun
);
    localparam integer WRQ_DEPTH = 8;
    localparam MODE_RAW = 1'b0;
    localparam MODE_RLE = 1'b1;
    localparam [3:0] GROUP_ID_U4 = GROUP_ID;

    function [8:0] raw_addr;
        input [1:0] local_ch;
        input [1:0] slot;
        input [4:0] idx;
        begin
            raw_addr = {local_ch, slot, idx};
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

    function [63:0] make_desc;
        input [1:0] local_ch;
        input [1:0] slot;
        input [7:0] seq;
        input [7:0] run_count;
        input [7:0] first_b;
        input [7:0] last_b;
        reg mode;
        begin
            mode = ({8'd0, run_count} << 1) < 16'd128 ? MODE_RLE : MODE_RAW;
            make_desc = {GROUP_ID_U4, local_ch, slot, seq, mode,
                         run_count, first_b, last_b, 23'd0};
        end
    endfunction

    wire reset_i = reset || clear;
    wire rel_empty;
    wire [3:0] rel_data;
    wire rel_rd_valid;
    reg rel_rd_en;

    la_async_fifo_small #(
        .DATA_WIDTH(4),
        .ADDR_BITS(3)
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
    reg [63:0] desc_wr_data;

    la_async_fifo_small #(
        .DATA_WIDTH(64),
        .ADDR_BITS(5)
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

    reg [3:0] busy0;
    reg [3:0] busy1;
    reg [3:0] busy2;
    reg [3:0] busy3;
    assign slot_busy_mask = {busy3, busy2, busy1, busy0};
    assign dbg_raw_wr_en = raw_wr_en;
    assign dbg_raw_wr_addr = raw_wr_addr;
    assign dbg_raw_wr_data = raw_wr_data;
    assign dbg_desc_wr_en = desc_wr_en;
    assign dbg_desc_wr_data = desc_wr_data;

    reg [1:0] phase0;
    reg [1:0] phase1;
    reg [1:0] phase2;
    reg [1:0] phase3;
    reg [6:0] count0;
    reg [6:0] count1;
    reg [6:0] count2;
    reg [6:0] count3;
    reg [4:0] word_idx0;
    reg [4:0] word_idx1;
    reg [4:0] word_idx2;
    reg [4:0] word_idx3;
    reg [1:0] slot0;
    reg [1:0] slot1;
    reg [1:0] slot2;
    reg [1:0] slot3;
    reg [7:0] seq0;
    reg [7:0] seq1;
    reg [7:0] seq2;
    reg [7:0] seq3;
    reg [31:0] pack0;
    reg [31:0] pack1;
    reg [31:0] pack2;
    reg [31:0] pack3;
    reg [7:0] first0;
    reg [7:0] first1;
    reg [7:0] first2;
    reg [7:0] first3;
    reg [7:0] last0;
    reg [7:0] last1;
    reg [7:0] last2;
    reg [7:0] last3;
    reg [7:0] run0;
    reg [7:0] run1;
    reg [7:0] run2;
    reg [7:0] run3;

    reg [8:0]  wrq_addr [0:WRQ_DEPTH-1];
    reg [35:0] wrq_data [0:WRQ_DEPTH-1];
    reg [2:0]  wrq_rd_ptr;
    reg [2:0]  wrq_wr_ptr;
    reg [3:0]  wrq_level;

    reg [63:0] desc_pending0;
    reg [63:0] desc_pending1;
    reg [63:0] desc_pending2;
    reg [63:0] desc_pending3;
    reg [2:0]  desc_emit_count;
    reg [1:0]  desc_emit_index;
    assign dbg_wrq_level = wrq_level;
    assign dbg_desc_emit_count = desc_emit_count;

    integer enq_count;
    integer desc_new_count;
    reg [31:0] pack_next0;
    reg [31:0] pack_next1;
    reg [31:0] pack_next2;
    reg [31:0] pack_next3;
    reg [7:0] run_next0;
    reg [7:0] run_next1;
    reg [7:0] run_next2;
    reg [7:0] run_next3;
    wire deq_word = wrq_level != 4'd0;

    always @(posedge pclk or posedge reset_i) begin
        if (reset_i) begin
            busy0 <= 4'd0;
            busy1 <= 4'd0;
            busy2 <= 4'd0;
            busy3 <= 4'd0;
            phase0 <= 2'd0;
            phase1 <= 2'd0;
            phase2 <= 2'd0;
            phase3 <= 2'd0;
            count0 <= 7'd0;
            count1 <= 7'd0;
            count2 <= 7'd0;
            count3 <= 7'd0;
            word_idx0 <= 5'd0;
            word_idx1 <= 5'd0;
            word_idx2 <= 5'd0;
            word_idx3 <= 5'd0;
            slot0 <= 2'd0;
            slot1 <= 2'd0;
            slot2 <= 2'd0;
            slot3 <= 2'd0;
            seq0 <= 8'd0;
            seq1 <= 8'd0;
            seq2 <= 8'd0;
            seq3 <= 8'd0;
            pack0 <= 32'd0;
            pack1 <= 32'd0;
            pack2 <= 32'd0;
            pack3 <= 32'd0;
            first0 <= 8'd0;
            first1 <= 8'd0;
            first2 <= 8'd0;
            first3 <= 8'd0;
            last0 <= 8'd0;
            last1 <= 8'd0;
            last2 <= 8'd0;
            last3 <= 8'd0;
            run0 <= 8'd0;
            run1 <= 8'd0;
            run2 <= 8'd0;
            run3 <= 8'd0;
            wrq_rd_ptr <= 3'd0;
            wrq_wr_ptr <= 3'd0;
            wrq_level <= 4'd0;
            raw_wr_en <= 1'b0;
            raw_wr_addr <= 9'd0;
            raw_wr_data <= 36'd0;
            desc_wr_en <= 1'b0;
            desc_wr_data <= 64'd0;
            desc_pending0 <= 64'd0;
            desc_pending1 <= 64'd0;
            desc_pending2 <= 64'd0;
            desc_pending3 <= 64'd0;
            desc_emit_count <= 3'd0;
            desc_emit_index <= 2'd0;
            rel_rd_en <= 1'b0;
            desc_overflow <= 1'b0;
            release_overflow <= 1'b0;
            slot_overrun <= 1'b0;
        end else begin
            raw_wr_en <= 1'b0;
            desc_wr_en <= 1'b0;
            rel_rd_en <= !rel_empty;
            enq_count = 0;
            desc_new_count = 0;

            if (rel_full && rel_wr_en) begin
                release_overflow <= 1'b1;
            end

            if (rel_rd_valid) begin
                case (rel_data[3:2])
                    2'd0: busy0[rel_data[1:0]] <= 1'b0;
                    2'd1: busy1[rel_data[1:0]] <= 1'b0;
                    2'd2: busy2[rel_data[1:0]] <= 1'b0;
                    default: busy3[rel_data[1:0]] <= 1'b0;
                endcase
            end

            if (desc_emit_count != 3'd0 && !desc_full) begin
                desc_wr_en <= 1'b1;
                case (desc_emit_index)
                    2'd0: desc_wr_data <= desc_pending0;
                    2'd1: desc_wr_data <= desc_pending1;
                    2'd2: desc_wr_data <= desc_pending2;
                    default: desc_wr_data <= desc_pending3;
                endcase
                desc_emit_index <= desc_emit_index + 1'b1;
                desc_emit_count <= desc_emit_count - 1'b1;
            end else if (desc_emit_count != 3'd0 && desc_full) begin
                desc_overflow <= 1'b1;
            end

            if (deq_word) begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= wrq_addr[wrq_rd_ptr];
                raw_wr_data <= wrq_data[wrq_rd_ptr];
                wrq_rd_ptr <= wrq_rd_ptr + 1'b1;
            end

            if (capture_en) begin
                if (byte_valid[0] && channel_enable[0]) begin
                    if (count0 == 7'd0 && phase0 == 2'd0) begin
                        if (busy0[slot0]) begin
                            slot_overrun <= 1'b1;
                        end
                        busy0[slot0] <= 1'b1;
                        first0 <= byte_ch0;
                        run0 <= 8'd1;
                    end else if (byte_ch0 != last0) begin
                        run0 <= run0 + 1'b1;
                    end
                    run_next0 = (count0 == 7'd0 && phase0 == 2'd0) ? 8'd1 :
                                run0 + {7'd0, (byte_ch0 != last0)};
                    pack_next0 = pack_byte(pack0, phase0, byte_ch0);
                    pack0 <= pack_next0;
                    last0 <= byte_ch0;
                    if (phase0 == 2'd3) begin
                        wrq_addr[wrq_wr_ptr + enq_count[2:0]] <= raw_addr(2'd0, slot0, word_idx0);
                        wrq_data[wrq_wr_ptr + enq_count[2:0]] <= {4'd0, pack_next0};
                        enq_count = enq_count + 1;
                        if (count0 == 7'd127) begin
                            if (desc_emit_count != 3'd0) begin
                                desc_overflow <= 1'b1;
                            end else begin
                                case (desc_new_count)
                                    0: desc_pending0 <= make_desc(2'd0, slot0, seq0, run_next0, first0, byte_ch0);
                                    1: desc_pending1 <= make_desc(2'd0, slot0, seq0, run_next0, first0, byte_ch0);
                                    2: desc_pending2 <= make_desc(2'd0, slot0, seq0, run_next0, first0, byte_ch0);
                                    3: desc_pending3 <= make_desc(2'd0, slot0, seq0, run_next0, first0, byte_ch0);
                                    default: desc_overflow <= 1'b1;
                                endcase
                            end
                            desc_new_count = desc_new_count + 1;
                            seq0 <= seq0 + 1'b1;
                            slot0 <= slot0 + 1'b1;
                            count0 <= 7'd0;
                            word_idx0 <= 5'd0;
                            phase0 <= 2'd0;
                        end else begin
                            count0 <= count0 + 1'b1;
                            word_idx0 <= word_idx0 + 1'b1;
                            phase0 <= 2'd0;
                        end
                    end else begin
                        count0 <= count0 + 1'b1;
                        phase0 <= phase0 + 1'b1;
                    end
                end

                if (byte_valid[1] && channel_enable[1]) begin
                    if (count1 == 7'd0 && phase1 == 2'd0) begin
                        if (busy1[slot1]) begin
                            slot_overrun <= 1'b1;
                        end
                        busy1[slot1] <= 1'b1;
                        first1 <= byte_ch1;
                        run1 <= 8'd1;
                    end else if (byte_ch1 != last1) begin
                        run1 <= run1 + 1'b1;
                    end
                    run_next1 = (count1 == 7'd0 && phase1 == 2'd0) ? 8'd1 :
                                run1 + {7'd0, (byte_ch1 != last1)};
                    pack_next1 = pack_byte(pack1, phase1, byte_ch1);
                    pack1 <= pack_next1;
                    last1 <= byte_ch1;
                    if (phase1 == 2'd3) begin
                        wrq_addr[wrq_wr_ptr + enq_count[2:0]] <= raw_addr(2'd1, slot1, word_idx1);
                        wrq_data[wrq_wr_ptr + enq_count[2:0]] <= {4'd0, pack_next1};
                        enq_count = enq_count + 1;
                        if (count1 == 7'd127) begin
                            if (desc_emit_count != 3'd0) begin
                                desc_overflow <= 1'b1;
                            end else begin
                                case (desc_new_count)
                                    0: desc_pending0 <= make_desc(2'd1, slot1, seq1, run_next1, first1, byte_ch1);
                                    1: desc_pending1 <= make_desc(2'd1, slot1, seq1, run_next1, first1, byte_ch1);
                                    2: desc_pending2 <= make_desc(2'd1, slot1, seq1, run_next1, first1, byte_ch1);
                                    3: desc_pending3 <= make_desc(2'd1, slot1, seq1, run_next1, first1, byte_ch1);
                                    default: desc_overflow <= 1'b1;
                                endcase
                            end
                            desc_new_count = desc_new_count + 1;
                            seq1 <= seq1 + 1'b1;
                            slot1 <= slot1 + 1'b1;
                            count1 <= 7'd0;
                            word_idx1 <= 5'd0;
                            phase1 <= 2'd0;
                        end else begin
                            count1 <= count1 + 1'b1;
                            word_idx1 <= word_idx1 + 1'b1;
                            phase1 <= 2'd0;
                        end
                    end else begin
                        count1 <= count1 + 1'b1;
                        phase1 <= phase1 + 1'b1;
                    end
                end

                if (byte_valid[2] && channel_enable[2]) begin
                    if (count2 == 7'd0 && phase2 == 2'd0) begin
                        if (busy2[slot2]) begin
                            slot_overrun <= 1'b1;
                        end
                        busy2[slot2] <= 1'b1;
                        first2 <= byte_ch2;
                        run2 <= 8'd1;
                    end else if (byte_ch2 != last2) begin
                        run2 <= run2 + 1'b1;
                    end
                    run_next2 = (count2 == 7'd0 && phase2 == 2'd0) ? 8'd1 :
                                run2 + {7'd0, (byte_ch2 != last2)};
                    pack_next2 = pack_byte(pack2, phase2, byte_ch2);
                    pack2 <= pack_next2;
                    last2 <= byte_ch2;
                    if (phase2 == 2'd3) begin
                        wrq_addr[wrq_wr_ptr + enq_count[2:0]] <= raw_addr(2'd2, slot2, word_idx2);
                        wrq_data[wrq_wr_ptr + enq_count[2:0]] <= {4'd0, pack_next2};
                        enq_count = enq_count + 1;
                        if (count2 == 7'd127) begin
                            if (desc_emit_count != 3'd0) begin
                                desc_overflow <= 1'b1;
                            end else begin
                                case (desc_new_count)
                                    0: desc_pending0 <= make_desc(2'd2, slot2, seq2, run_next2, first2, byte_ch2);
                                    1: desc_pending1 <= make_desc(2'd2, slot2, seq2, run_next2, first2, byte_ch2);
                                    2: desc_pending2 <= make_desc(2'd2, slot2, seq2, run_next2, first2, byte_ch2);
                                    3: desc_pending3 <= make_desc(2'd2, slot2, seq2, run_next2, first2, byte_ch2);
                                    default: desc_overflow <= 1'b1;
                                endcase
                            end
                            desc_new_count = desc_new_count + 1;
                            seq2 <= seq2 + 1'b1;
                            slot2 <= slot2 + 1'b1;
                            count2 <= 7'd0;
                            word_idx2 <= 5'd0;
                            phase2 <= 2'd0;
                        end else begin
                            count2 <= count2 + 1'b1;
                            word_idx2 <= word_idx2 + 1'b1;
                            phase2 <= 2'd0;
                        end
                    end else begin
                        count2 <= count2 + 1'b1;
                        phase2 <= phase2 + 1'b1;
                    end
                end

                if (byte_valid[3] && channel_enable[3]) begin
                    if (count3 == 7'd0 && phase3 == 2'd0) begin
                        if (busy3[slot3]) begin
                            slot_overrun <= 1'b1;
                        end
                        busy3[slot3] <= 1'b1;
                        first3 <= byte_ch3;
                        run3 <= 8'd1;
                    end else if (byte_ch3 != last3) begin
                        run3 <= run3 + 1'b1;
                    end
                    run_next3 = (count3 == 7'd0 && phase3 == 2'd0) ? 8'd1 :
                                run3 + {7'd0, (byte_ch3 != last3)};
                    pack_next3 = pack_byte(pack3, phase3, byte_ch3);
                    pack3 <= pack_next3;
                    last3 <= byte_ch3;
                    if (phase3 == 2'd3) begin
                        wrq_addr[wrq_wr_ptr + enq_count[2:0]] <= raw_addr(2'd3, slot3, word_idx3);
                        wrq_data[wrq_wr_ptr + enq_count[2:0]] <= {4'd0, pack_next3};
                        enq_count = enq_count + 1;
                        if (count3 == 7'd127) begin
                            if (desc_emit_count != 3'd0) begin
                                desc_overflow <= 1'b1;
                            end else begin
                                case (desc_new_count)
                                    0: desc_pending0 <= make_desc(2'd3, slot3, seq3, run_next3, first3, byte_ch3);
                                    1: desc_pending1 <= make_desc(2'd3, slot3, seq3, run_next3, first3, byte_ch3);
                                    2: desc_pending2 <= make_desc(2'd3, slot3, seq3, run_next3, first3, byte_ch3);
                                    3: desc_pending3 <= make_desc(2'd3, slot3, seq3, run_next3, first3, byte_ch3);
                                    default: desc_overflow <= 1'b1;
                                endcase
                            end
                            desc_new_count = desc_new_count + 1;
                            seq3 <= seq3 + 1'b1;
                            slot3 <= slot3 + 1'b1;
                            count3 <= 7'd0;
                            word_idx3 <= 5'd0;
                            phase3 <= 2'd0;
                        end else begin
                            count3 <= count3 + 1'b1;
                            word_idx3 <= word_idx3 + 1'b1;
                            phase3 <= 2'd0;
                        end
                    end else begin
                        count3 <= count3 + 1'b1;
                        phase3 <= phase3 + 1'b1;
                    end
                end
            end

            if (desc_new_count != 0 && desc_emit_count == 3'd0) begin
                desc_emit_index <= 2'd0;
                desc_emit_count <= desc_new_count[2:0];
            end else if (desc_new_count != 0) begin
                desc_overflow <= 1'b1;
            end

            if (enq_count != 0 && wrq_level > (4'd8 - enq_count[3:0])) begin
                slot_overrun <= 1'b1;
            end else if (enq_count != 0) begin
                wrq_wr_ptr <= wrq_wr_ptr + enq_count[2:0];
            end

            case ({(enq_count != 0), deq_word})
                2'b10: wrq_level <= wrq_level + enq_count[3:0];
                2'b11: wrq_level <= wrq_level + enq_count[3:0] - 1'b1;
                2'b01: wrq_level <= wrq_level - 1'b1;
                default: wrq_level <= wrq_level;
            endcase
        end
    end
endmodule

module hb_global_oversample_stage_a_20260708 (
    input  wire        sys_clk,
    input  wire        capture_pclk,
    input  wire        reset,
    input  wire        reg_we,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    input  wire [7:0]  reg_raddr,
    output wire [7:0]  reg_rdata,
    input  wire        ides_valid,
    input  wire [7:0]  ides_ch0,
    input  wire [7:0]  ides_ch1,
    input  wire [7:0]  ides_ch2,
    input  wire [7:0]  ides_ch3,
    input  wire        desc_rd_en,
    output wire [63:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,
    output wire        desc_full,
    input  wire        rel_wr_en,
    input  wire [1:0]  rel_ch,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,
    input  wire [8:0]  raw_rd_addr,
    output wire [35:0] raw_rd_data,
    output wire [1:0]  osr_mode_active_dbg,
    output wire [15:0] channel_enable_active_dbg,
    output wire [5:0]  pll_idiv_sel_active_dbg,
    output wire [5:0]  pll_fbdiv_sel_active_dbg,
    output wire [3:0]  pll_odiv_code_active_dbg,
    output wire        dbg_capture_active_pclk,
    output wire [3:0]  dbg_byte_valid_to_ring,
    output wire [15:0] dbg_slot_busy_mask,
    output wire        dbg_raw_wr_en,
    output wire [8:0]  dbg_raw_wr_addr,
    output wire [35:0] dbg_raw_wr_data,
    output wire        dbg_desc_wr_en,
    output wire [63:0] dbg_desc_wr_data,
    output wire [3:0]  dbg_wrq_level,
    output wire [2:0]  dbg_desc_emit_count,
    output wire        dbg_desc_overflow,
    output wire        dbg_release_overflow,
    output wire        dbg_slot_overrun
);
    wire capture_active_sys;
    wire [1:0] osr_mode_active;
    wire [15:0] channel_enable_active;
    wire [5:0] pll_idiv_sel_active;
    wire [5:0] pll_fbdiv_sel_active;
    wire [3:0] pll_odiv_code_active;
    wire pll_reset_req_active;
    wire start_pulse;
    wire stop_pulse;
    wire [15:0] slot_busy_mask;
    wire desc_overflow;
    wire release_overflow;
    wire slot_overrun;

    hb_capture_reg_bank_20260708 regs (
        .sys_clk(sys_clk),
        .reset(reset),
        .reg_we(reg_we),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_raddr(reg_raddr),
        .reg_rdata(reg_rdata),
        .pll_sample_lock(1'b1),
        .capture_clock_ready(1'b1),
        .slot_busy_mask(slot_busy_mask),
        .desc_overflow_i(desc_overflow),
        .release_overflow_i(release_overflow),
        .slot_overrun_i(slot_overrun),
        .cdc_error_i(1'b0),
        .capture_active(capture_active_sys),
        .osr_mode_active(osr_mode_active),
        .channel_enable_active(channel_enable_active),
        .pll_idiv_sel_active(pll_idiv_sel_active),
        .pll_fbdiv_sel_active(pll_fbdiv_sel_active),
        .pll_odiv_code_active(pll_odiv_code_active),
        .pll_reset_req_active(pll_reset_req_active),
        .start_pulse(start_pulse),
        .stop_pulse(stop_pulse)
    );

    assign osr_mode_active_dbg = osr_mode_active;
    assign channel_enable_active_dbg = channel_enable_active;
    assign pll_idiv_sel_active_dbg = pll_idiv_sel_active;
    assign pll_fbdiv_sel_active_dbg = pll_fbdiv_sel_active;
    assign pll_odiv_code_active_dbg = pll_odiv_code_active;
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
            capture_active_meta <= capture_active_sys;
            capture_active_pclk <= capture_active_meta;
            clear_meta <= !capture_active_sys;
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

    hb_oversample_filter_decim_20260708 filter0 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch0),
        .osr_mode(osr_mode_active),
        .byte_valid(f0_valid),
        .byte_out(f0_byte)
    );

    hb_oversample_filter_decim_20260708 filter1 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch1),
        .osr_mode(osr_mode_active),
        .byte_valid(f1_valid),
        .byte_out(f1_byte)
    );

    hb_oversample_filter_decim_20260708 filter2 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch2),
        .osr_mode(osr_mode_active),
        .byte_valid(f2_valid),
        .byte_out(f2_byte)
    );

    hb_oversample_filter_decim_20260708 filter3 (
        .pclk(capture_pclk),
        .reset(reset),
        .clear(clear_pclk || (osr_mode_active == 2'd0)),
        .in_valid(ides_valid && capture_active_pclk && (osr_mode_active != 2'd0)),
        .ides_byte(ides_ch3),
        .osr_mode(osr_mode_active),
        .byte_valid(f3_valid),
        .byte_out(f3_byte)
    );

    wire bypass_valid = ides_valid && capture_active_pclk && (osr_mode_active == 2'd0);
    wire [3:0] byte_valid_to_ring = (osr_mode_active == 2'd0) ?
                                    {4{bypass_valid}} :
                                    {f3_valid, f2_valid, f1_valid, f0_valid};
    wire [7:0] byte0_to_ring = (osr_mode_active == 2'd0) ? ides_ch0 : f0_byte;
    wire [7:0] byte1_to_ring = (osr_mode_active == 2'd0) ? ides_ch1 : f1_byte;
    wire [7:0] byte2_to_ring = (osr_mode_active == 2'd0) ? ides_ch2 : f2_byte;
    wire [7:0] byte3_to_ring = (osr_mode_active == 2'd0) ? ides_ch3 : f3_byte;
    assign dbg_capture_active_pclk = capture_active_pclk;
    assign dbg_byte_valid_to_ring = byte_valid_to_ring;

    hb_stage_a_raw_ring4_20260708 #(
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

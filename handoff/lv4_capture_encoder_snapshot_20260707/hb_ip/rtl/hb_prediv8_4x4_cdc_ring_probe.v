`timescale 1ns/1ps

/*
 * Four 4-channel prediv8 frontend groups with independent dual-clock block
 * rings and explicit commit/release CDC.
 *
 * Per group:
 *   wr pclk -> 4x IDES8 -> majority-8 -> 512x36 SDPB block ring
 *           -> async commit FIFO -> encoder clock
 *   encoder clock -> async release FIFO -> wr pclk
 *
 * This is a CDC/resource probe. The encoder side only reads and digests block
 * data; it does not implement the final RLE/RAW stage buffer.
 */

module hb_prediv8_cdc_ring_group #(
    parameter [1:0] GROUP_ID = 2'd0
) (
    input  wire        ides_fclk,
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        reset,
    input  wire [3:0]  la_din_p,
    input  wire [3:0]  la_ref_n,

    input  wire [8:0]  rd_addr,
    output wire [35:0] rd_data,

    input  wire        desc_rd_en,
    output wire [23:0] desc_rd_data,
    output wire        desc_rd_valid,
    output wire        desc_empty,

    input  wire        rel_wr_en,
    input  wire [1:0]  rel_slot,
    output wire        rel_full,

    output reg  [15:0] wr_block_count,
    output reg  [15:0] wr_overflow_count
);
    localparam [4:0] BLOCK_WORDS_M1 = 5'd31;

    wire [31:0] ides_bytes;
    wire [3:0]  byte_valid;
    wire [7:0]  byte_ch0;
    wire [7:0]  byte_ch1;
    wire [7:0]  byte_ch2;
    wire [7:0]  byte_ch3;
    wire        word_valid = (byte_valid == 4'hf);
    wire [31:0] word_data = {byte_ch3, byte_ch2, byte_ch1, byte_ch0};

    reg [3:0] warmup_count;
    reg       warmup_done;

`ifdef SIM
    reg [31:0] sim_lfsr;
    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            sim_lfsr <= {8'h35, 6'd0, GROUP_ID, 16'h5a00};
        end else begin
            sim_lfsr <= {sim_lfsr[30:0],
                         sim_lfsr[31] ^ sim_lfsr[21] ^
                         sim_lfsr[9] ^ sim_lfsr[0]};
        end
    end

    assign ides_bytes[7:0]   = sim_lfsr[7:0] ^ {6'd0, GROUP_ID};
    assign ides_bytes[15:8]  = sim_lfsr[15:8] ^ 8'h3c;
    assign ides_bytes[23:16] = sim_lfsr[23:16] ^ {4'h5, GROUP_ID, 2'b01};
    assign ides_bytes[31:24] = sim_lfsr[31:24] ^ 8'ha5;
`else
    genvar ides_ch;
    generate
        for (ides_ch = 0; ides_ch < 4; ides_ch = ides_ch + 1) begin : gen_ides_lane
            Gowin_DDR ides8_1bit (
                .din(la_din_p[ides_ch +: 1]),
                .fclk(ides_fclk),
                .pclk(wr_clk),
                .reset(reset),
                .calib(1'b0),
                .q(ides_bytes[ides_ch*8 +: 8])
            );
        end
    endgenerate
`endif

    hb_group4_prediv8_majority_filter filter4 (
        .clk(wr_clk),
        .reset(reset),
        .clear(~warmup_done),
        .in_valid(warmup_done),
        .in_ch0(ides_bytes[7:0]),
        .in_ch1(ides_bytes[15:8]),
        .in_ch2(ides_bytes[23:16]),
        .in_ch3(ides_bytes[31:24]),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3)
    );

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            warmup_count <= 4'd0;
            warmup_done <= 1'b0;
        end else if (!warmup_done) begin
            warmup_count <= warmup_count + 4'd1;
            if (warmup_count == 4'd15) begin
                warmup_done <= 1'b1;
            end
        end
    end

    reg        ram_wr_en;
    reg [8:0]  ram_wr_addr;
    reg [35:0] ram_wr_data;
    reg        word_valid_q;
    reg [31:0] word_data_q;
    reg [3:0]  ref_sample_q;
    reg        wr_sched_valid;
    reg [8:0]  wr_sched_addr;
    reg [35:0] wr_sched_data;

    la_board_sdp36_dc #(
        .READ_MODE(1'b1)
    ) block_ring (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

    reg        pending_desc_valid;
    reg [23:0] pending_desc;
    wire       desc_full;
    wire       desc_wr_fire = pending_desc_valid && !desc_full;

    la_async_fifo_small #(
        .DATA_WIDTH(24),
        .ADDR_BITS(3)
    ) commit_fifo (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .wr_en(desc_wr_fire),
        .wr_data(pending_desc),
        .full(desc_full),
        .rd_en(desc_rd_en),
        .rd_data(desc_rd_data),
        .rd_valid(desc_rd_valid),
        .empty(desc_empty)
    );

    wire       rel_empty;
    wire       rel_rd_valid;
    wire [1:0] rel_rd_data;
    wire       rel_rd_en = !rel_empty;

    la_async_fifo_small #(
        .DATA_WIDTH(2),
        .ADDR_BITS(2)
    ) release_fifo (
        .wr_clk(rd_clk),
        .rd_clk(wr_clk),
        .reset(reset),
        .wr_en(rel_wr_en),
        .wr_data(rel_slot),
        .full(rel_full),
        .rd_en(rel_rd_en),
        .rd_data(rel_rd_data),
        .rd_valid(rel_rd_valid),
        .empty(rel_empty)
    );

    reg [3:0] free_slots;
    reg [3:0] free_slots_v;
    reg       block_active;
    reg [1:0] cur_slot;
    reg [4:0] word_idx;
    reg [7:0] seq;
    reg [1:0] alloc_slot;
    reg       have_free;
    reg       can_start;

    function automatic [1:0] first_free_slot;
        input [3:0] slots;
        begin
            if (slots[0]) begin
                first_free_slot = 2'd0;
            end else if (slots[1]) begin
                first_free_slot = 2'd1;
            end else if (slots[2]) begin
                first_free_slot = 2'd2;
            end else begin
                first_free_slot = 2'd3;
            end
        end
    endfunction

    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 36'd0;
            word_valid_q <= 1'b0;
            word_data_q <= 32'd0;
            ref_sample_q <= 4'd0;
            wr_sched_valid <= 1'b0;
            wr_sched_addr <= 9'd0;
            wr_sched_data <= 36'd0;
            pending_desc_valid <= 1'b0;
            pending_desc <= 24'd0;
            free_slots <= 4'hf;
            block_active <= 1'b0;
            cur_slot <= 2'd0;
            word_idx <= 5'd0;
            seq <= 8'd0;
            wr_block_count <= 16'd0;
            wr_overflow_count <= 16'd0;
        end else begin
            word_valid_q <= word_valid;
            word_data_q <= word_data;
            ref_sample_q <= la_ref_n;
            ram_wr_en <= wr_sched_valid;
            ram_wr_addr <= wr_sched_addr;
            ram_wr_data <= wr_sched_data;
            wr_sched_valid <= 1'b0;
            free_slots_v = free_slots;

            if (rel_rd_valid) begin
                free_slots_v[rel_rd_data] = 1'b1;
            end

            if (desc_wr_fire) begin
                pending_desc_valid <= 1'b0;
            end

            can_start = (!pending_desc_valid) || desc_wr_fire;

            if (word_valid_q) begin
                if (block_active) begin
                    wr_sched_valid <= 1'b1;
                    wr_sched_addr <= {2'b00, cur_slot, word_idx};
                    wr_sched_data <= {GROUP_ID ^ ref_sample_q[3:2],
                                      cur_slot ^ ref_sample_q[1:0],
                                      word_data_q};

                    if (word_idx == BLOCK_WORDS_M1) begin
                        block_active <= 1'b0;
                        word_idx <= 5'd0;
                        pending_desc_valid <= 1'b1;
                        pending_desc <= {GROUP_ID, seq, cur_slot, BLOCK_WORDS_M1, 7'd0};
                        seq <= seq + 8'd1;
                        wr_block_count <= wr_block_count + 16'd1;
                    end else begin
                        word_idx <= word_idx + 5'd1;
                    end
                end else if (can_start) begin
                    have_free = |free_slots;
                    alloc_slot = first_free_slot(free_slots);
                    if (have_free) begin
                        free_slots_v[alloc_slot] = 1'b0;
                        block_active <= 1'b1;
                        cur_slot <= alloc_slot;
                        word_idx <= 5'd1;
                        wr_sched_valid <= 1'b1;
                        wr_sched_addr <= {2'b00, alloc_slot, 5'd0};
                        wr_sched_data <= {GROUP_ID ^ ref_sample_q[3:2],
                                          alloc_slot ^ ref_sample_q[1:0],
                                          word_data_q};
                    end else begin
                        wr_overflow_count <= wr_overflow_count + 16'd1;
                    end
                end else begin
                    wr_overflow_count <= wr_overflow_count + 16'd1;
                end
            end

            free_slots <= free_slots_v;
        end
    end
endmodule

module hb_prediv8_4x4_cdc_ring_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    input  wire [15:0] la_ref_n,
    output wire [7:0]  status
);
    wire ides_fclk;
    wire enc_clk;
    wire pll_clkoutd_unused;
    wire ides_pclk0;
    wire ides_pclk1;
    wire ides_pclk2;
    wire ides_pclk3;
    wire pll_lock;
    wire reset;

    assign reset = ~reset_n | ~pll_lock;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(ides_fclk),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local enc_clkdiv (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(enc_clk)
    );

    gowin_clkdiv4_local pclk_clkdiv0 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk0)
    );

    gowin_clkdiv4_local pclk_clkdiv1 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk1)
    );

    gowin_clkdiv4_local pclk_clkdiv2 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk2)
    );

    gowin_clkdiv4_local pclk_clkdiv3 (
        .hclkin(ides_fclk),
        .reset(reset),
        .clkout(ides_pclk3)
    );

    reg [8:0] rd_addr0;
    reg [8:0] rd_addr1;
    reg [8:0] rd_addr2;
    reg [8:0] rd_addr3;
    wire [35:0] rd_data0;
    wire [35:0] rd_data1;
    wire [35:0] rd_data2;
    wire [35:0] rd_data3;

    reg [3:0] desc_rd_en;
    wire [23:0] desc_data0;
    wire [23:0] desc_data1;
    wire [23:0] desc_data2;
    wire [23:0] desc_data3;
    wire desc_valid0;
    wire desc_valid1;
    wire desc_valid2;
    wire desc_valid3;
    wire desc_empty0;
    wire desc_empty1;
    wire desc_empty2;
    wire desc_empty3;

    reg [3:0] rel_wr_en;
    reg [1:0] rel_slot0;
    reg [1:0] rel_slot1;
    reg [1:0] rel_slot2;
    reg [1:0] rel_slot3;
    wire rel_full0;
    wire rel_full1;
    wire rel_full2;
    wire rel_full3;

    wire [15:0] wr_blocks0;
    wire [15:0] wr_blocks1;
    wire [15:0] wr_blocks2;
    wire [15:0] wr_blocks3;
    wire [15:0] wr_overflow0;
    wire [15:0] wr_overflow1;
    wire [15:0] wr_overflow2;
    wire [15:0] wr_overflow3;

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd0)) group0 (
        .ides_fclk(ides_fclk),
        .wr_clk(ides_pclk0),
        .rd_clk(enc_clk),
        .reset(reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(la_ref_n[3:0]),
        .rd_addr(rd_addr0),
        .rd_data(rd_data0),
        .desc_rd_en(desc_rd_en[0]),
        .desc_rd_data(desc_data0),
        .desc_rd_valid(desc_valid0),
        .desc_empty(desc_empty0),
        .rel_wr_en(rel_wr_en[0]),
        .rel_slot(rel_slot0),
        .rel_full(rel_full0),
        .wr_block_count(wr_blocks0),
        .wr_overflow_count(wr_overflow0)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd1)) group1 (
        .ides_fclk(ides_fclk),
        .wr_clk(ides_pclk1),
        .rd_clk(enc_clk),
        .reset(reset),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(la_ref_n[7:4]),
        .rd_addr(rd_addr1),
        .rd_data(rd_data1),
        .desc_rd_en(desc_rd_en[1]),
        .desc_rd_data(desc_data1),
        .desc_rd_valid(desc_valid1),
        .desc_empty(desc_empty1),
        .rel_wr_en(rel_wr_en[1]),
        .rel_slot(rel_slot1),
        .rel_full(rel_full1),
        .wr_block_count(wr_blocks1),
        .wr_overflow_count(wr_overflow1)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd2)) group2 (
        .ides_fclk(ides_fclk),
        .wr_clk(ides_pclk2),
        .rd_clk(enc_clk),
        .reset(reset),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(la_ref_n[11:8]),
        .rd_addr(rd_addr2),
        .rd_data(rd_data2),
        .desc_rd_en(desc_rd_en[2]),
        .desc_rd_data(desc_data2),
        .desc_rd_valid(desc_valid2),
        .desc_empty(desc_empty2),
        .rel_wr_en(rel_wr_en[2]),
        .rel_slot(rel_slot2),
        .rel_full(rel_full2),
        .wr_block_count(wr_blocks2),
        .wr_overflow_count(wr_overflow2)
    );

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd3)) group3 (
        .ides_fclk(ides_fclk),
        .wr_clk(ides_pclk3),
        .rd_clk(enc_clk),
        .reset(reset),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(la_ref_n[15:12]),
        .rd_addr(rd_addr3),
        .rd_data(rd_data3),
        .desc_rd_en(desc_rd_en[3]),
        .desc_rd_data(desc_data3),
        .desc_rd_valid(desc_valid3),
        .desc_empty(desc_empty3),
        .rel_wr_en(rel_wr_en[3]),
        .rel_slot(rel_slot3),
        .rel_full(rel_full3),
        .wr_block_count(wr_blocks3),
        .wr_overflow_count(wr_overflow3)
    );

    localparam [2:0] S_IDLE      = 3'd0;
    localparam [2:0] S_WAIT_DESC = 3'd1;
    localparam [2:0] S_READ      = 3'd2;
    localparam [2:0] S_RELEASE   = 3'd3;

    reg [2:0] state;
    reg [1:0] rr_group;
    reg [1:0] cur_group;
    reg [1:0] cur_slot;
    reg [4:0] issue_count;
    reg       issue_active;
    reg [1:0] read_pipe_valid;
    reg [31:0] digest;
    reg [15:0] completed_blocks;
    reg [7:0] status_r;
    reg [3:0] group_ready_q;
    reg [3:0] rel_not_full_q;

    reg [23:0] desc_data_sel;
    reg        desc_valid_sel;
    reg        rr_ready_sel;
    reg        cur_rel_not_full_sel;
    reg [35:0] rd_data_sel;
    reg        issue_fire;
    reg [8:0]  issue_addr;

    always @* begin
        case (rr_group)
            2'd0: rr_ready_sel = group_ready_q[0];
            2'd1: rr_ready_sel = group_ready_q[1];
            2'd2: rr_ready_sel = group_ready_q[2];
            default: rr_ready_sel = group_ready_q[3];
        endcase
    end

    always @* begin
        case (cur_group)
            2'd0: begin
                desc_data_sel = desc_data0;
                desc_valid_sel = desc_valid0;
                rd_data_sel = rd_data0;
                cur_rel_not_full_sel = rel_not_full_q[0];
            end
            2'd1: begin
                desc_data_sel = desc_data1;
                desc_valid_sel = desc_valid1;
                rd_data_sel = rd_data1;
                cur_rel_not_full_sel = rel_not_full_q[1];
            end
            2'd2: begin
                desc_data_sel = desc_data2;
                desc_valid_sel = desc_valid2;
                rd_data_sel = rd_data2;
                cur_rel_not_full_sel = rel_not_full_q[2];
            end
            default: begin
                desc_data_sel = desc_data3;
                desc_valid_sel = desc_valid3;
                rd_data_sel = rd_data3;
                cur_rel_not_full_sel = rel_not_full_q[3];
            end
        endcase
    end

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            rd_addr0 <= 9'd0;
            rd_addr1 <= 9'd0;
            rd_addr2 <= 9'd0;
            rd_addr3 <= 9'd0;
            desc_rd_en <= 4'd0;
            rel_wr_en <= 4'd0;
            rel_slot0 <= 2'd0;
            rel_slot1 <= 2'd0;
            rel_slot2 <= 2'd0;
            rel_slot3 <= 2'd0;
            state <= S_IDLE;
            rr_group <= 2'd0;
            cur_group <= 2'd0;
            cur_slot <= 2'd0;
            issue_count <= 5'd0;
            issue_active <= 1'b0;
            read_pipe_valid <= 2'd0;
            digest <= 32'd0;
            completed_blocks <= 16'd0;
            status_r <= 8'd0;
            group_ready_q <= 4'd0;
            rel_not_full_q <= 4'd0;
        end else begin
            desc_rd_en <= 4'd0;
            rel_wr_en <= 4'd0;
            group_ready_q <= {(!desc_empty3 && !rel_full3),
                              (!desc_empty2 && !rel_full2),
                              (!desc_empty1 && !rel_full1),
                              (!desc_empty0 && !rel_full0)};
            rel_not_full_q <= {~rel_full3, ~rel_full2, ~rel_full1, ~rel_full0};
            issue_fire = 1'b0;
            issue_addr = {2'b00, cur_slot, issue_count};

            case (state)
                S_IDLE: begin
                    read_pipe_valid <= 2'b00;
                    if (rr_ready_sel) begin
                        desc_rd_en[rr_group] <= 1'b1;
                        cur_group <= rr_group;
                        state <= S_WAIT_DESC;
                    end else begin
                        rr_group <= rr_group + 2'd1;
                    end
                end

                S_WAIT_DESC: begin
                    if (desc_valid_sel) begin
                        cur_slot <= desc_data_sel[13:12];
                        issue_count <= 5'd0;
                        issue_active <= 1'b1;
                        read_pipe_valid <= 2'b00;
                        state <= S_READ;
                    end
                end

                S_READ: begin
                    if (issue_active) begin
                        issue_fire = 1'b1;
                        issue_addr = {2'b00, cur_slot, issue_count};
                        case (cur_group)
                            2'd0: rd_addr0 <= issue_addr;
                            2'd1: rd_addr1 <= issue_addr;
                            2'd2: rd_addr2 <= issue_addr;
                            default: rd_addr3 <= issue_addr;
                        endcase
                        issue_count <= issue_count + 5'd1;
                        if (issue_count == 5'd31) begin
                            issue_active <= 1'b0;
                        end
                    end

                    if (read_pipe_valid[1]) begin
                        digest <= {digest[26:0], digest[31:27]} ^
                                  rd_data_sel[31:0] ^
                                  {24'd0, rd_data_sel[35:32], cur_group};
                    end

                    read_pipe_valid <= {read_pipe_valid[0], issue_fire};
                    if (!issue_active && (read_pipe_valid == 2'b00)) begin
                        state <= S_RELEASE;
                    end
                end

                S_RELEASE: begin
                    if (cur_rel_not_full_sel) begin
                        case (cur_group)
                            2'd0: begin
                                rel_wr_en[0] <= 1'b1;
                                rel_slot0 <= cur_slot;
                            end
                            2'd1: begin
                                rel_wr_en[1] <= 1'b1;
                                rel_slot1 <= cur_slot;
                            end
                            2'd2: begin
                                rel_wr_en[2] <= 1'b1;
                                rel_slot2 <= cur_slot;
                            end
                            default: begin
                                rel_wr_en[3] <= 1'b1;
                                rel_slot3 <= cur_slot;
                            end
                        endcase
                        completed_blocks <= completed_blocks + 16'd1;
                        rr_group <= cur_group + 2'd1;
                        state <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase

            status_r <= digest[7:0] ^ digest[15:8] ^ digest[23:16] ^
                        digest[31:24] ^ completed_blocks[7:0] ^
                        {4'd0, state, pll_lock};
        end
    end

    assign status = status_r;
endmodule

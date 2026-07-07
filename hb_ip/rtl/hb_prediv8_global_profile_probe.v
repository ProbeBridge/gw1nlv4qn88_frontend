`timescale 1ns/1ps

/*
 * Single global capture-profile probe for the fixed prediv8 frontend.
 *
 * All 16 input channels share one capture FCLK/PCLK pair. The raw-ring
 * read/release side can remain on an independent fast clock, so low capture
 * profiles do not pull the encoder/output/control clocks down.
 */

module hb_prediv8_global_profile_core (
    input  wire        ides_fclk,
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        reset,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status,
    output wire [15:0] wr_blocks0,
    output wire [15:0] wr_blocks1,
    output wire [15:0] wr_blocks2,
    output wire [15:0] wr_blocks3,
    output wire [15:0] completed_blocks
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

    wire [15:0] wr_overflow0;
    wire [15:0] wr_overflow1;
    wire [15:0] wr_overflow2;
    wire [15:0] wr_overflow3;

    hb_prediv8_cdc_ring_group #(.GROUP_ID(2'd0)) group0 (
        .ides_fclk(ides_fclk),
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .la_din_p(la_din_p[3:0]),
        .la_ref_n(4'h0),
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
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .la_din_p(la_din_p[7:4]),
        .la_ref_n(4'h0),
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
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .la_din_p(la_din_p[11:8]),
        .la_ref_n(4'h0),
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
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .reset(reset),
        .la_din_p(la_din_p[15:12]),
        .la_ref_n(4'h0),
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
    reg [7:0] data_digest;
    reg [15:0] completed_blocks_q;
    reg [7:0] status_r;
    reg [3:0] group_ready_q;
    reg [3:0] cur_group_oh;
    reg [1:0] next_group_after_cur;
    reg       activity_seen;

    reg [23:0] desc_data_sel;
    reg        desc_valid_sel;
    reg        rr_ready_sel;
    reg [35:0] rd_data_sel;
    reg        issue_fire;
    reg [8:0]  issue_addr;
    wire       release_ready = 1'b1;

    assign completed_blocks = completed_blocks_q;
    assign status = status_r;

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
            end
            2'd1: begin
                desc_data_sel = desc_data1;
                desc_valid_sel = desc_valid1;
                rd_data_sel = rd_data1;
            end
            2'd2: begin
                desc_data_sel = desc_data2;
                desc_valid_sel = desc_valid2;
                rd_data_sel = rd_data2;
            end
            default: begin
                desc_data_sel = desc_data3;
                desc_valid_sel = desc_valid3;
                rd_data_sel = rd_data3;
            end
        endcase
    end

    always @(posedge rd_clk or posedge reset) begin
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
            data_digest <= 8'h6b;
            completed_blocks_q <= 16'd0;
            status_r <= 8'd0;
            group_ready_q <= 4'd0;
            cur_group_oh <= 4'b0001;
            next_group_after_cur <= 2'd1;
            activity_seen <= 1'b0;
        end else begin
            desc_rd_en <= 4'd0;
            rel_wr_en <= 4'd0;
            group_ready_q <= {!desc_empty3, !desc_empty2,
                              !desc_empty1, !desc_empty0};
            issue_fire = 1'b0;
            issue_addr = {2'b00, cur_slot, issue_count};

            case (state)
                S_IDLE: begin
                    read_pipe_valid <= 2'b00;
                    if (rr_ready_sel) begin
                        desc_rd_en[rr_group] <= 1'b1;
                        cur_group <= rr_group;
                        cur_group_oh <= (4'b0001 << rr_group);
                        next_group_after_cur <= rr_group + 2'd1;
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
                        data_digest <= {data_digest[6:0], data_digest[7]} ^
                                       rd_data_sel[7:0] ^
                                       {6'd0, cur_group};
                    end

                    read_pipe_valid <= {read_pipe_valid[0], issue_fire};
                    if (!issue_active && (read_pipe_valid == 2'b00)) begin
                        state <= S_RELEASE;
                    end
                end

                S_RELEASE: begin
                    if (release_ready) begin
                        rel_wr_en <= cur_group_oh;
                        rel_slot0 <= cur_slot;
                        rel_slot1 <= cur_slot;
                        rel_slot2 <= cur_slot;
                        rel_slot3 <= cur_slot;
                        completed_blocks_q <= completed_blocks_q + 16'd1;
                        activity_seen <= 1'b1;
                        rr_group <= next_group_after_cur;
                        state <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase

            status_r <= {4'ha, 1'b0, activity_seen,
                         data_digest[1:0]};
        end
    end
endmodule

module hb_prediv8_global_fast_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire fclk_root;
    wire pclk_global;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    wire [15:0] wr_blocks0_unused;
    wire [15:0] wr_blocks1_unused;
    wire [15:0] wr_blocks2_unused;
    wire [15:0] wr_blocks3_unused;
    wire [15:0] completed_blocks_unused;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(fclk_root),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_global_div4 (
        .hclkin(fclk_root),
        .reset(reset),
        .clkout(pclk_global)
    );

    hb_prediv8_global_profile_core core (
        .ides_fclk(fclk_root),
        .wr_clk(pclk_global),
        .rd_clk(pclk_global),
        .reset(reset),
        .la_din_p(la_din_p),
        .status(status),
        .wr_blocks0(wr_blocks0_unused),
        .wr_blocks1(wr_blocks1_unused),
        .wr_blocks2(wr_blocks2_unused),
        .wr_blocks3(wr_blocks3_unused),
        .completed_blocks(completed_blocks_unused)
    );
endmodule

module hb_prediv8_global_r800_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire fclk_root;
    wire pclk_global;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    wire [15:0] wr_blocks0_unused;
    wire [15:0] wr_blocks1_unused;
    wire [15:0] wr_blocks2_unused;
    wire [15:0] wr_blocks3_unused;
    wire [15:0] completed_blocks_unused;

    gowin_rpll_50m_to_400m pll_50m_to_400m (
        .clkin(osc_50m),
        .clkout(fclk_root),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local pclk_global_div4 (
        .hclkin(fclk_root),
        .reset(reset),
        .clkout(pclk_global)
    );

    hb_prediv8_global_profile_core core (
        .ides_fclk(fclk_root),
        .wr_clk(pclk_global),
        .rd_clk(pclk_global),
        .reset(reset),
        .la_din_p(la_din_p),
        .status(status),
        .wr_blocks0(wr_blocks0_unused),
        .wr_blocks1(wr_blocks1_unused),
        .wr_blocks2(wr_blocks2_unused),
        .wr_blocks3(wr_blocks3_unused),
        .completed_blocks(completed_blocks_unused)
    );
endmodule

module hb_prediv8_global_slow_pr_top (
    input  wire        osc_50m,
    input  wire        reset_n,
    input  wire [15:0] la_din_p,
    output wire [7:0]  status
);
    wire fclk_root;
    wire rd_clk_fast;
    wire cap_fclk;
    wire cap_pclk;
    wire pll_clkoutd_unused;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    wire [15:0] wr_blocks0_unused;
    wire [15:0] wr_blocks1_unused;
    wire [15:0] wr_blocks2_unused;
    wire [15:0] wr_blocks3_unused;
    wire [15:0] completed_blocks_unused;

    gowin_rpll_50m_to_500m pll_50m_to_500m (
        .clkin(osc_50m),
        .clkout(fclk_root),
        .clkoutd(pll_clkoutd_unused),
        .lock(pll_lock)
    );

    gowin_clkdiv4_local rd_clk_fast_div4 (
        .hclkin(fclk_root),
        .reset(reset),
        .clkout(rd_clk_fast)
    );

    gowin_clkdiv4_local cap_fclk_div4 (
        .hclkin(fclk_root),
        .reset(reset),
        .clkout(cap_fclk)
    );

    gowin_clkdiv4_local cap_pclk_div4 (
        .hclkin(cap_fclk),
        .reset(reset),
        .clkout(cap_pclk)
    );

    hb_prediv8_global_profile_core core (
        .ides_fclk(cap_fclk),
        .wr_clk(cap_pclk),
        .rd_clk(rd_clk_fast),
        .reset(reset),
        .la_din_p(la_din_p),
        .status(status),
        .wr_blocks0(wr_blocks0_unused),
        .wr_blocks1(wr_blocks1_unused),
        .wr_blocks2(wr_blocks2_unused),
        .wr_blocks3(wr_blocks3_unused),
        .completed_blocks(completed_blocks_unused)
    );
endmodule

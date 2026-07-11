`timescale 1ns / 1ps

module pb_capture_reg_bank_16ch_20260711 #(
    parameter [7:0] VERSION_VALUE = 8'ha8,
    parameter [7:0] BUILD_ID_VALUE = 8'h36,
    parameter [7:0] PLL_SDIV_VALUE = 8'd4,
    parameter [7:0] PLL_IDSEL_RESET = 8'h3b,
    parameter [7:0] PLL_FBDSEL_RESET = 8'h3e,
    parameter [7:0] PLL_ODSEL_RESET = 8'h30,
    parameter [7:0] PLL_PROFILE_RESET = 8'h11
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        reg_wr_en,
    input  wire        reg_rd_en,
    input  wire [7:0]  reg_addr,
    input  wire [7:0]  reg_wdata,
    output reg  [7:0]  reg_rdata,

    input  wire        pll_lock,
    input  wire        pll_busy,
    input  wire        all_group_overflow,
    input  wire        force_stop,
    input  wire [63:0] group_count,
    input  wire [63:0] group_ptr,
    input  wire [63:0] group_block_count,
    input  wire [31:0] group_status,
    input  wire [31:0] group_drop_count,
    input  wire [31:0] group_overflow_count,
    input  wire [127:0] group_last_word,
    input  wire [127:0] group_raw_word,
    input  wire [31:0] group_desc_level,
    input  wire [31:0] group_desc_overflow_count,

    output reg         capture_active,
    output wire [1:0]  osr_mode_shadow,
    output wire [15:0] channel_enable,
    output wire [7:0]  pll_idsel_shadow,
    output wire [7:0]  pll_fbdsel_shadow,
    output wire [7:0]  pll_odsel_shadow,
    output wire [7:0]  pll_profile_tag,
    output wire        fclk_div_path,
    output wire [15:0] stage_read_addr,
    output wire [1:0]  group_select,
    output reg         pll_reconfig_req_toggle,
    output wire        invalid_start_cfg,
    output wire [7:0]  invalid_cfg,

    output reg         dbg_start_accepted_toggle,
    output reg         dbg_invalid_start_toggle,
    output reg         dbg_guarded_write_blocked_toggle
);
    localparam [7:0] REG_VERSION       = 8'h00;
    localparam [7:0] REG_BUILD_ID      = 8'h01;
    localparam [7:0] REG_SCRATCH       = 8'h02;
    localparam [7:0] REG_STATUS0       = 8'h03;
    localparam [7:0] REG_CAPTURE_CTRL0 = 8'h04;
    localparam [7:0] REG_CH_EN0        = 8'h05;
    localparam [7:0] REG_CH_EN1        = 8'h06;
    localparam [7:0] REG_PLL_IDSEL     = 8'h10;
    localparam [7:0] REG_PLL_FBDSEL    = 8'h11;
    localparam [7:0] REG_PLL_ODSEL     = 8'h12;
    localparam [7:0] REG_PLL_CTRL      = 8'h13;
    localparam [7:0] REG_PLL_PROFILE   = 8'h14;
    localparam [7:0] REG_PLL_SDIV      = 8'h15;
    localparam [7:0] REG_COUNT0_L      = 8'h20;
    localparam [7:0] REG_COUNT0_H      = 8'h21;
    localparam [7:0] REG_LAST_BYTE0    = 8'h22;
    localparam [7:0] REG_INVALID_CFG   = 8'h23;
    localparam [7:0] REG_STAGE_PTR_L   = 8'h24;
    localparam [7:0] REG_STAGE_PTR_H   = 8'h25;
    localparam [7:0] REG_BLOCK_CNT_L   = 8'h26;
    localparam [7:0] REG_BLOCK_CNT_H   = 8'h27;
    localparam [7:0] REG_STAGE_STATUS  = 8'h28;
    localparam [7:0] REG_DROP_COUNT    = 8'h29;
    localparam [7:0] REG_OVERFLOW_CNT  = 8'h2a;
    localparam [7:0] REG_RAW_WORD0_B0  = 8'h2b;
    localparam [7:0] REG_RAW_WORD0_B1  = 8'h2c;
    localparam [7:0] REG_RAW_WORD0_B2  = 8'h2d;
    localparam [7:0] REG_RAW_WORD0_B3  = 8'h2e;
    localparam [7:0] REG_DESC_LEVEL    = 8'h2f;
    localparam [7:0] REG_DESC_OVF_CNT  = 8'h30;
    localparam [7:0] REG_STAGE_RD_L    = 8'h31;
    localparam [7:0] REG_STAGE_RD_H    = 8'h32;
    localparam [7:0] REG_GROUP_SEL     = 8'h33;

    localparam [1:0] OSR1_BYPASS       = 2'd0;
    localparam [1:0] OSR8_FILTER       = 2'd3;

    reg [7:0] scratch;
    reg [1:0] ctrl_osr_mode;
    reg [7:0] ch_en0;
    reg [7:0] ch_en1;
    reg [7:0] pll_idsel;
    reg [7:0] pll_fbdsel;
    reg [7:0] pll_odsel;
    reg [7:0] pll_ctrl;
    reg [7:0] pll_profile;
    reg [15:0] stage_read_addr_q;
    reg [1:0] group_select_q;
    reg [15:0] start_count;
    reg [7:0] invalid_cfg_q;
    reg invalid_start_cfg_q;

    wire ctrl_reserved_nonzero = |reg_wdata[7:3];
    wire [15:0] channel_enable_w = {ch_en1, ch_en0};
    wire pll_shadow_legal = (pll_idsel != 8'h00) &&
                            (pll_fbdsel != 8'h00) &&
                            (pll_odsel != 8'h00) &&
                            pll_lock &&
                            !pll_busy;
    wire reg_wdata_mode_valid = (reg_wdata[2:1] == OSR1_BYPASS) ||
                                (reg_wdata[2:1] == OSR8_FILTER);
    wire [7:0] start_reason =
        ((channel_enable_w == 16'h0000) ? 8'h01 : 8'h00) |
        ((!reg_wdata_mode_valid)          ? 8'h02 : 8'h00) |
        ((!pll_shadow_legal)              ? 8'h04 : 8'h00) |
        ((pll_ctrl[1])                    ? 8'h08 : 8'h00) |
        ((ctrl_reserved_nonzero)          ? 8'h10 : 8'h00);

    wire [15:0] selected_count =
        (group_select_q == 2'd0) ? group_count[15:0] :
        (group_select_q == 2'd1) ? group_count[31:16] :
        (group_select_q == 2'd2) ? group_count[47:32] :
                                   group_count[63:48];
    wire [15:0] selected_ptr =
        (group_select_q == 2'd0) ? group_ptr[15:0] :
        (group_select_q == 2'd1) ? group_ptr[31:16] :
        (group_select_q == 2'd2) ? group_ptr[47:32] :
                                   group_ptr[63:48];
    wire [15:0] selected_block_count =
        (group_select_q == 2'd0) ? group_block_count[15:0] :
        (group_select_q == 2'd1) ? group_block_count[31:16] :
        (group_select_q == 2'd2) ? group_block_count[47:32] :
                                   group_block_count[63:48];
    wire [7:0] selected_status =
        (group_select_q == 2'd0) ? group_status[7:0] :
        (group_select_q == 2'd1) ? group_status[15:8] :
        (group_select_q == 2'd2) ? group_status[23:16] :
                                   group_status[31:24];
    wire [7:0] selected_drop_count =
        (group_select_q == 2'd0) ? group_drop_count[7:0] :
        (group_select_q == 2'd1) ? group_drop_count[15:8] :
        (group_select_q == 2'd2) ? group_drop_count[23:16] :
                                   group_drop_count[31:24];
    wire [7:0] selected_overflow_count =
        (group_select_q == 2'd0) ? group_overflow_count[7:0] :
        (group_select_q == 2'd1) ? group_overflow_count[15:8] :
        (group_select_q == 2'd2) ? group_overflow_count[23:16] :
                                   group_overflow_count[31:24];
    wire [31:0] selected_last_word =
        (group_select_q == 2'd0) ? group_last_word[31:0] :
        (group_select_q == 2'd1) ? group_last_word[63:32] :
        (group_select_q == 2'd2) ? group_last_word[95:64] :
                                   group_last_word[127:96];
    wire [31:0] selected_raw_word =
        (group_select_q == 2'd0) ? group_raw_word[31:0] :
        (group_select_q == 2'd1) ? group_raw_word[63:32] :
        (group_select_q == 2'd2) ? group_raw_word[95:64] :
                                   group_raw_word[127:96];
    wire [7:0] selected_desc_level =
        (group_select_q == 2'd0) ? group_desc_level[7:0] :
        (group_select_q == 2'd1) ? group_desc_level[15:8] :
        (group_select_q == 2'd2) ? group_desc_level[23:16] :
                                   group_desc_level[31:24];
    wire [7:0] selected_desc_ovf =
        (group_select_q == 2'd0) ? group_desc_overflow_count[7:0] :
        (group_select_q == 2'd1) ? group_desc_overflow_count[15:8] :
        (group_select_q == 2'd2) ? group_desc_overflow_count[23:16] :
                                   group_desc_overflow_count[31:24];

    assign osr_mode_shadow = ctrl_osr_mode;
    assign channel_enable = channel_enable_w;
    assign pll_idsel_shadow = pll_idsel;
    assign pll_fbdsel_shadow = pll_fbdsel;
    assign pll_odsel_shadow = pll_odsel;
    assign pll_profile_tag = pll_profile;
    assign fclk_div_path = pll_ctrl[1];
    assign stage_read_addr = stage_read_addr_q;
    assign group_select = group_select_q;
    assign invalid_start_cfg = invalid_start_cfg_q;
    assign invalid_cfg = invalid_cfg_q;

    function is_guarded_addr;
        input [7:0] addr;
        begin
            is_guarded_addr =
                (addr == REG_CH_EN0) ||
                (addr == REG_CH_EN1) ||
                (addr == REG_PLL_IDSEL) ||
                (addr == REG_PLL_FBDSEL) ||
                (addr == REG_PLL_ODSEL) ||
                (addr == REG_PLL_CTRL) ||
                (addr == REG_PLL_PROFILE);
        end
    endfunction

    always @* begin
        case (reg_addr)
            REG_VERSION:       reg_rdata = VERSION_VALUE;
            REG_BUILD_ID:      reg_rdata = BUILD_ID_VALUE;
            REG_SCRATCH:       reg_rdata = scratch;
            REG_STATUS0:       reg_rdata = {3'b000, all_group_overflow, invalid_start_cfg_q, pll_busy, capture_active, pll_lock};
            REG_CAPTURE_CTRL0: reg_rdata = {5'b00000, ctrl_osr_mode, capture_active};
            REG_CH_EN0:        reg_rdata = ch_en0;
            REG_CH_EN1:        reg_rdata = ch_en1;
            REG_PLL_IDSEL:     reg_rdata = pll_idsel;
            REG_PLL_FBDSEL:    reg_rdata = pll_fbdsel;
            REG_PLL_ODSEL:     reg_rdata = pll_odsel;
            REG_PLL_CTRL:      reg_rdata = pll_ctrl;
            REG_PLL_PROFILE:   reg_rdata = pll_profile;
            REG_PLL_SDIV:      reg_rdata = PLL_SDIV_VALUE;
            REG_COUNT0_L:      reg_rdata = selected_count[7:0];
            REG_COUNT0_H:      reg_rdata = selected_count[15:8];
            REG_LAST_BYTE0:    reg_rdata = selected_last_word[7:0];
            REG_INVALID_CFG:   reg_rdata = invalid_cfg_q;
            REG_STAGE_PTR_L:   reg_rdata = selected_ptr[7:0];
            REG_STAGE_PTR_H:   reg_rdata = selected_ptr[15:8];
            REG_BLOCK_CNT_L:   reg_rdata = selected_block_count[7:0];
            REG_BLOCK_CNT_H:   reg_rdata = selected_block_count[15:8];
            REG_STAGE_STATUS:  reg_rdata = selected_status;
            REG_DROP_COUNT:    reg_rdata = selected_drop_count;
            REG_OVERFLOW_CNT:  reg_rdata = selected_overflow_count;
            REG_RAW_WORD0_B0:  reg_rdata = selected_raw_word[7:0];
            REG_RAW_WORD0_B1:  reg_rdata = selected_raw_word[15:8];
            REG_RAW_WORD0_B2:  reg_rdata = selected_raw_word[23:16];
            REG_RAW_WORD0_B3:  reg_rdata = selected_raw_word[31:24];
            REG_DESC_LEVEL:    reg_rdata = selected_desc_level;
            REG_DESC_OVF_CNT:  reg_rdata = selected_desc_ovf;
            REG_STAGE_RD_L:    reg_rdata = stage_read_addr_q[7:0];
            REG_STAGE_RD_H:    reg_rdata = stage_read_addr_q[15:8];
            REG_GROUP_SEL:     reg_rdata = {6'b000000, group_select_q};
            default:           reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scratch <= 8'h00;
            ctrl_osr_mode <= OSR1_BYPASS;
            ch_en0 <= 8'hff;
            ch_en1 <= 8'hff;
            pll_idsel <= PLL_IDSEL_RESET;
            pll_fbdsel <= PLL_FBDSEL_RESET;
            pll_odsel <= PLL_ODSEL_RESET;
            pll_ctrl <= 8'h00;
            pll_profile <= PLL_PROFILE_RESET;
            stage_read_addr_q <= 16'h0000;
            group_select_q <= 2'd0;
            start_count <= 16'h0000;
            capture_active <= 1'b0;
            invalid_cfg_q <= 8'h00;
            invalid_start_cfg_q <= 1'b0;
            pll_reconfig_req_toggle <= 1'b0;
            dbg_start_accepted_toggle <= 1'b0;
            dbg_invalid_start_toggle <= 1'b0;
            dbg_guarded_write_blocked_toggle <= 1'b0;
        end else begin
            if (force_stop) begin
                capture_active <= 1'b0;
            end

            if (reg_wr_en) begin
                case (reg_addr)
                REG_SCRATCH: begin
                    scratch <= reg_wdata;
                end

                REG_CAPTURE_CTRL0: begin
                    if (reg_wdata[0] == 1'b0) begin
                        capture_active <= 1'b0;
                        if (!capture_active) begin
                            ctrl_osr_mode <= reg_wdata[2:1];
                        end
                    end else if (!capture_active && !force_stop) begin
                        ctrl_osr_mode <= reg_wdata[2:1];
                        if (start_reason == 8'h00) begin
                            capture_active <= 1'b1;
                            invalid_start_cfg_q <= 1'b0;
                            start_count <= start_count + 16'd1;
                            dbg_start_accepted_toggle <= ~dbg_start_accepted_toggle;
                        end else begin
                            capture_active <= 1'b0;
                            invalid_start_cfg_q <= 1'b1;
                            invalid_cfg_q <= invalid_cfg_q | start_reason;
                            dbg_invalid_start_toggle <= ~dbg_invalid_start_toggle;
                        end
                    end else begin
                        invalid_cfg_q[5] <= 1'b1;
                        dbg_guarded_write_blocked_toggle <= ~dbg_guarded_write_blocked_toggle;
                    end
                end

                REG_CH_EN0,
                REG_CH_EN1,
                REG_PLL_IDSEL,
                REG_PLL_FBDSEL,
                REG_PLL_ODSEL,
                REG_PLL_CTRL,
                REG_PLL_PROFILE: begin
                    if (capture_active && !force_stop && is_guarded_addr(reg_addr)) begin
                        invalid_cfg_q[5] <= 1'b1;
                        dbg_guarded_write_blocked_toggle <= ~dbg_guarded_write_blocked_toggle;
                    end else begin
                        case (reg_addr)
                            REG_CH_EN0:     ch_en0 <= reg_wdata;
                            REG_CH_EN1:     ch_en1 <= reg_wdata;
                            REG_PLL_IDSEL: begin
                                pll_idsel <= reg_wdata;
                                pll_reconfig_req_toggle <= ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_FBDSEL: begin
                                pll_fbdsel <= reg_wdata;
                                pll_reconfig_req_toggle <= ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_ODSEL: begin
                                pll_odsel <= reg_wdata;
                                pll_reconfig_req_toggle <= ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_CTRL: begin
                                pll_ctrl <= {reg_wdata[7:1], 1'b0};
                                if (reg_wdata[0]) begin
                                    pll_reconfig_req_toggle <= ~pll_reconfig_req_toggle;
                                end
                            end
                            REG_PLL_PROFILE: begin
                                pll_profile <= reg_wdata;
                            end
                            default: begin
                            end
                        endcase
                    end
                end

                REG_INVALID_CFG: begin
                    invalid_cfg_q <= invalid_cfg_q & ~reg_wdata;
                    if (((invalid_cfg_q & ~reg_wdata) & 8'h1f) == 8'h00) begin
                        invalid_start_cfg_q <= 1'b0;
                    end
                end

                REG_STAGE_RD_L: begin
                    stage_read_addr_q[7:0] <= reg_wdata;
                end

                REG_STAGE_RD_H: begin
                    stage_read_addr_q[15:8] <= reg_wdata;
                end

                REG_GROUP_SEL: begin
                    group_select_q <= reg_wdata[1:0];
                end

                default: begin
                end
                endcase
            end
        end
    end

    wire unused_reg_rd_en = reg_rd_en;
endmodule

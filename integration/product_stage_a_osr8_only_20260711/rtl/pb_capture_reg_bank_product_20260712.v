`timescale 1ns / 1ps

module pb_capture_reg_bank_product_20260712 #(
    parameter [7:0] VERSION_VALUE = 8'ha8,
    parameter [7:0] BUILD_ID_VALUE = 8'h3b,
    parameter [7:0] PLL_SDIV_VALUE = 8'd20,
    parameter [7:0] PLL_IDSEL_RESET = 8'h3b,
    parameter [7:0] PLL_FBDSEL_RESET = 8'h3e,
    parameter [7:0] PLL_ODSEL_RESET = 8'h30,
    parameter [7:0] PLL_PROFILE_RESET = 8'h11,
    parameter [15:0] VALID_TRIGGER_MASK = 16'hffff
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
    input  wire        force_stop,
    input  wire        trigger_armed,
    input  wire        trigger_fired,
    input  wire        trigger_complete,
    input  wire [15:0] trigger_block_id,
    input  wire [9:0]  trigger_sample_offset,

    output reg         capture_active,
    output wire [1:0]  mode_shadow,
    output wire [15:0] channel_enable,
    output wire        input_source_synthetic,
    output wire [7:0]  pll_idsel_shadow,
    output wire [7:0]  pll_fbdsel_shadow,
    output wire [7:0]  pll_odsel_shadow,
    output wire [7:0]  pll_profile_tag,
    output wire        fclk_div_path,
    output wire        trigger_enable,
    output wire [1:0]  trigger_mode,
    output wire [15:0] trigger_mask,
    output wire [15:0] trigger_value,
    output wire [1:0]  trigger_pre_blocks,
    output wire [1:0]  trigger_post_blocks,
    output reg         pll_reconfig_req_toggle,
    output wire        invalid_start_cfg,
    output wire [7:0]  invalid_cfg
);
    localparam [7:0] REG_VERSION       = 8'h00;
    localparam [7:0] REG_BUILD_ID      = 8'h01;
    localparam [7:0] REG_SCRATCH       = 8'h02;
    localparam [7:0] REG_STATUS0       = 8'h03;
    localparam [7:0] REG_CAPTURE_CTRL0 = 8'h04;
    localparam [7:0] REG_CH_EN0        = 8'h05;
    localparam [7:0] REG_CH_EN1        = 8'h06;
    localparam [7:0] REG_INPUT_CTRL    = 8'h07;
    localparam [7:0] REG_PLL_IDSEL     = 8'h10;
    localparam [7:0] REG_PLL_FBDSEL    = 8'h11;
    localparam [7:0] REG_PLL_ODSEL     = 8'h12;
    localparam [7:0] REG_PLL_CTRL      = 8'h13;
    localparam [7:0] REG_PLL_PROFILE   = 8'h14;
    localparam [7:0] REG_PLL_SDIV      = 8'h15;
    localparam [7:0] REG_TRIGGER_CTRL  = 8'h18;
    localparam [7:0] REG_TRIGGER_MASK0 = 8'h19;
    localparam [7:0] REG_TRIGGER_MASK1 = 8'h1a;
    localparam [7:0] REG_TRIGGER_VAL0  = 8'h1b;
    localparam [7:0] REG_TRIGGER_VAL1  = 8'h1c;
    localparam [7:0] REG_TRIGGER_STATUS = 8'h1d;
    localparam [7:0] REG_TRIGGER_BLOCK0 = 8'h1e;
    localparam [7:0] REG_TRIGGER_BLOCK1 = 8'h1f;
    localparam [7:0] REG_TRIGGER_OFFSET0 = 8'h20;
    localparam [7:0] REG_TRIGGER_OFFSET1 = 8'h21;
    localparam [7:0] REG_INVALID_CFG   = 8'h23;

    reg [7:0] scratch;
    reg [1:0] ctrl_mode;
    reg [7:0] ch_en0;
    reg [7:0] ch_en1;
    reg input_source_synthetic_q;
    reg [7:0] pll_idsel;
    reg [7:0] pll_fbdsel;
    reg [7:0] pll_odsel;
    reg fclk_div_path_q;
    reg [7:0] pll_profile;
    reg [7:0] trigger_ctrl_q;
    reg [15:0] trigger_mask_q;
    reg [15:0] trigger_value_q;
    reg invalid_start_cfg_q;
    reg [7:0] invalid_cfg_q;

    wire [15:0] channel_enable_w = {ch_en1, ch_en0};
    wire capture_stop = force_stop || trigger_complete;
    wire pll_shadow_legal = (pll_idsel != 8'h00) &&
                            (pll_fbdsel != 8'h00) &&
                            (pll_odsel != 8'h00) &&
                            pll_lock && !pll_busy;
    wire trigger_config_legal = !trigger_ctrl_q[7] &&
        (trigger_ctrl_q[2:1] != 2'b11) &&
        (trigger_ctrl_q[4:3] != 2'b11) &&
        ((trigger_mask_q & VALID_TRIGGER_MASK) != 16'h0000) &&
        ((trigger_mask_q & ~VALID_TRIGGER_MASK) == 16'h0000);
    wire [7:0] start_reason =
        ((channel_enable_w == 16'h0000) ? 8'h01 : 8'h00) |
        ((reg_wdata[2:1] != 2'b00)       ? 8'h02 : 8'h00) |
        ((!pll_shadow_legal)             ? 8'h04 : 8'h00) |
        ((trigger_ctrl_q[0] && !trigger_config_legal) ? 8'h08 : 8'h00) |
        ((|reg_wdata[7:3])               ? 8'h10 : 8'h00);

    assign mode_shadow = ctrl_mode;
    assign channel_enable = channel_enable_w;
    assign input_source_synthetic = input_source_synthetic_q;
    assign pll_idsel_shadow = pll_idsel;
    assign pll_fbdsel_shadow = pll_fbdsel;
    assign pll_odsel_shadow = pll_odsel;
    assign pll_profile_tag = pll_profile;
    assign fclk_div_path = fclk_div_path_q;
    assign trigger_enable = trigger_ctrl_q[0];
    assign trigger_mode = trigger_ctrl_q[2:1];
    assign trigger_pre_blocks = trigger_ctrl_q[4:3];
    assign trigger_post_blocks = trigger_ctrl_q[6:5];
    assign trigger_mask = trigger_mask_q;
    assign trigger_value = trigger_value_q;
    assign invalid_start_cfg = invalid_start_cfg_q;
    assign invalid_cfg = invalid_cfg_q;

    function is_guarded_addr;
        input [7:0] addr;
        begin
            is_guarded_addr =
                (addr == REG_CH_EN0) ||
                (addr == REG_CH_EN1) ||
                (addr == REG_INPUT_CTRL) ||
                (addr == REG_PLL_IDSEL) ||
                (addr == REG_PLL_FBDSEL) ||
                (addr == REG_PLL_ODSEL) ||
                (addr == REG_PLL_CTRL) ||
                (addr == REG_PLL_PROFILE) ||
                (addr == REG_TRIGGER_CTRL) ||
                (addr == REG_TRIGGER_MASK0) ||
                (addr == REG_TRIGGER_MASK1) ||
                (addr == REG_TRIGGER_VAL0) ||
                (addr == REG_TRIGGER_VAL1);
        end
    endfunction

    reg [7:0] page0_rdata;
    reg [7:0] page1_rdata;
    reg [7:0] page2_rdata;

    always @* begin
        case (reg_addr[3:0])
            4'h0: page0_rdata = VERSION_VALUE;
            4'h1: page0_rdata = BUILD_ID_VALUE;
            4'h2: page0_rdata = scratch;
            4'h3: page0_rdata = {3'b000, force_stop,
                                  invalid_start_cfg_q, pll_busy,
                                  capture_active, pll_lock};
            4'h4: page0_rdata = {5'b00000, ctrl_mode, capture_active};
            4'h5: page0_rdata = ch_en0;
            4'h6: page0_rdata = ch_en1;
            4'h7: page0_rdata = {7'b0000000, input_source_synthetic_q};
            default: page0_rdata = 8'he5;
        endcase
    end

    always @* begin
        case (reg_addr[3:0])
            4'h0: page1_rdata = pll_idsel;
            4'h1: page1_rdata = pll_fbdsel;
            4'h2: page1_rdata = pll_odsel;
            4'h3: page1_rdata = {6'b000000, fclk_div_path_q, 1'b0};
            4'h4: page1_rdata = pll_profile;
            4'h5: page1_rdata = PLL_SDIV_VALUE;
            4'h8: page1_rdata = trigger_ctrl_q;
            4'h9: page1_rdata = trigger_mask_q[7:0];
            4'ha: page1_rdata = trigger_mask_q[15:8];
            4'hb: page1_rdata = trigger_value_q[7:0];
            4'hc: page1_rdata = trigger_value_q[15:8];
            4'hd: page1_rdata = {5'b00000, trigger_complete,
                                  trigger_fired, trigger_armed};
            4'he: page1_rdata = trigger_block_id[7:0];
            4'hf: page1_rdata = trigger_block_id[15:8];
            default: page1_rdata = 8'he5;
        endcase
    end

    always @* begin
        case (reg_addr[3:0])
            4'h0: page2_rdata = trigger_sample_offset[7:0];
            4'h1: page2_rdata = {6'b000000, trigger_sample_offset[9:8]};
            4'h3: page2_rdata = invalid_cfg_q;
            default: page2_rdata = 8'he5;
        endcase
    end

    always @* begin
        case (reg_addr[7:4])
            4'h0: reg_rdata = page0_rdata;
            4'h1: reg_rdata = page1_rdata;
            4'h2: reg_rdata = page2_rdata;
            default: reg_rdata = 8'he5;
        endcase
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            scratch <= 8'h00;
            ctrl_mode <= 2'b00;
            ch_en0 <= 8'hff;
            ch_en1 <= 8'hff;
            input_source_synthetic_q <= 1'b1;
            pll_idsel <= PLL_IDSEL_RESET;
            pll_fbdsel <= PLL_FBDSEL_RESET;
            pll_odsel <= PLL_ODSEL_RESET;
            fclk_div_path_q <= 1'b0;
            pll_profile <= PLL_PROFILE_RESET;
            trigger_ctrl_q <= 8'h00;
            trigger_mask_q <= 16'h0001;
            trigger_value_q <= 16'h0000;
            capture_active <= 1'b0;
            pll_reconfig_req_toggle <= 1'b0;
            invalid_start_cfg_q <= 1'b0;
            invalid_cfg_q <= 8'h00;
        end else begin
            if (capture_stop) begin
                capture_active <= 1'b0;
            end

            if (reg_wr_en) begin
                if (reg_addr == REG_SCRATCH) begin
                    scratch <= reg_wdata;
                end else if (reg_addr == REG_CAPTURE_CTRL0) begin
                    if (!reg_wdata[0]) begin
                        capture_active <= 1'b0;
                        if (!capture_active) begin
                            ctrl_mode <= reg_wdata[2:1];
                        end
                    end else if (!capture_active && !capture_stop) begin
                        ctrl_mode <= reg_wdata[2:1];
                        if (start_reason == 8'h00) begin
                            capture_active <= 1'b1;
                            invalid_start_cfg_q <= 1'b0;
                        end else begin
                            capture_active <= 1'b0;
                            invalid_start_cfg_q <= 1'b1;
                            invalid_cfg_q <= invalid_cfg_q | start_reason;
                        end
                    end else begin
                        invalid_cfg_q[5] <= 1'b1;
                    end
                end else if (is_guarded_addr(reg_addr)) begin
                    if (capture_active && !capture_stop) begin
                        invalid_cfg_q[5] <= 1'b1;
                    end else begin
                        case (reg_addr)
                            REG_CH_EN0:     ch_en0 <= reg_wdata;
                            REG_CH_EN1:     ch_en1 <= reg_wdata;
                            REG_INPUT_CTRL: input_source_synthetic_q <=
                                            reg_wdata[0];
                            REG_PLL_IDSEL: begin
                                pll_idsel <= reg_wdata;
                                pll_reconfig_req_toggle <=
                                    ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_FBDSEL: begin
                                pll_fbdsel <= reg_wdata;
                                pll_reconfig_req_toggle <=
                                    ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_ODSEL: begin
                                pll_odsel <= reg_wdata;
                                pll_reconfig_req_toggle <=
                                    ~pll_reconfig_req_toggle;
                            end
                            REG_PLL_CTRL: begin
                                fclk_div_path_q <= reg_wdata[1];
                                if (reg_wdata[0]) begin
                                    pll_reconfig_req_toggle <=
                                        ~pll_reconfig_req_toggle;
                                end
                            end
                            REG_PLL_PROFILE: pll_profile <= reg_wdata;
                            REG_TRIGGER_CTRL: trigger_ctrl_q <= reg_wdata;
                            REG_TRIGGER_MASK0: trigger_mask_q[7:0] <= reg_wdata;
                            REG_TRIGGER_MASK1: trigger_mask_q[15:8] <= reg_wdata;
                            REG_TRIGGER_VAL0: trigger_value_q[7:0] <= reg_wdata;
                            REG_TRIGGER_VAL1: trigger_value_q[15:8] <= reg_wdata;
                            default: begin end
                        endcase
                    end
                end else if (reg_addr == REG_INVALID_CFG) begin
                    invalid_cfg_q <= invalid_cfg_q & ~reg_wdata;
                    if (((invalid_cfg_q & ~reg_wdata) & 8'h1f) == 8'h00) begin
                        invalid_start_cfg_q <= 1'b0;
                    end
                end
            end
        end
    end

    wire unused_reg_rd_en = reg_rd_en;
endmodule

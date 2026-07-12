`timescale 1ns / 1ps

module pb_capture_reg_bank_product_20260712 #(
    parameter [7:0] VERSION_VALUE = 8'ha8,
    parameter [7:0] BUILD_ID_VALUE = 8'h3b,
    parameter [7:0] PLL_SDIV_VALUE = 8'd20,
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
    input  wire        force_stop,

    output reg         capture_active,
    output wire [1:0]  mode_shadow,
    output wire [15:0] channel_enable,
    output wire        input_source_synthetic,
    output wire [7:0]  pll_idsel_shadow,
    output wire [7:0]  pll_fbdsel_shadow,
    output wire [7:0]  pll_odsel_shadow,
    output wire [7:0]  pll_profile_tag,
    output wire        fclk_div_path,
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
    reg invalid_start_cfg_q;
    reg [7:0] invalid_cfg_q;

    wire [15:0] channel_enable_w = {ch_en1, ch_en0};
    wire pll_shadow_legal = (pll_idsel != 8'h00) &&
                            (pll_fbdsel != 8'h00) &&
                            (pll_odsel != 8'h00) &&
                            pll_lock && !pll_busy;
    wire [7:0] start_reason =
        ((channel_enable_w == 16'h0000) ? 8'h01 : 8'h00) |
        ((reg_wdata[2:1] != 2'b00)       ? 8'h02 : 8'h00) |
        ((!pll_shadow_legal)             ? 8'h04 : 8'h00) |
        ((|reg_wdata[7:3])               ? 8'h10 : 8'h00);

    assign mode_shadow = ctrl_mode;
    assign channel_enable = channel_enable_w;
    assign input_source_synthetic = input_source_synthetic_q;
    assign pll_idsel_shadow = pll_idsel;
    assign pll_fbdsel_shadow = pll_fbdsel;
    assign pll_odsel_shadow = pll_odsel;
    assign pll_profile_tag = pll_profile;
    assign fclk_div_path = fclk_div_path_q;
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
                (addr == REG_PLL_PROFILE);
        end
    endfunction

    always @* begin
        case (reg_addr)
            REG_VERSION:       reg_rdata = VERSION_VALUE;
            REG_BUILD_ID:      reg_rdata = BUILD_ID_VALUE;
            REG_SCRATCH:       reg_rdata = scratch;
            REG_STATUS0:       reg_rdata = {3'b000, force_stop,
                                             invalid_start_cfg_q, pll_busy,
                                             capture_active, pll_lock};
            REG_CAPTURE_CTRL0: reg_rdata = {5'b00000, ctrl_mode,
                                             capture_active};
            REG_CH_EN0:        reg_rdata = ch_en0;
            REG_CH_EN1:        reg_rdata = ch_en1;
            REG_INPUT_CTRL:    reg_rdata = {7'b0000000,
                                             input_source_synthetic_q};
            REG_PLL_IDSEL:     reg_rdata = pll_idsel;
            REG_PLL_FBDSEL:    reg_rdata = pll_fbdsel;
            REG_PLL_ODSEL:     reg_rdata = pll_odsel;
            REG_PLL_CTRL:      reg_rdata = {6'b000000, fclk_div_path_q, 1'b0};
            REG_PLL_PROFILE:   reg_rdata = pll_profile;
            REG_PLL_SDIV:      reg_rdata = PLL_SDIV_VALUE;
            REG_INVALID_CFG:   reg_rdata = invalid_cfg_q;
            default:           reg_rdata = 8'he5;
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
            capture_active <= 1'b0;
            pll_reconfig_req_toggle <= 1'b0;
            invalid_start_cfg_q <= 1'b0;
            invalid_cfg_q <= 8'h00;
        end else begin
            if (force_stop) begin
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
                    end else if (!capture_active && !force_stop) begin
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
                    if (capture_active && !force_stop) begin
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

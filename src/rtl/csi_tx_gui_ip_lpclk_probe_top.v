`timescale 1ns/1ps

module csi_tx_gui_ip_lpclk_probe_top (
    input  wire       reset_n,
    input  wire       byteclk,
    input  wire       clk_bit,
    input  wire       clk_bit_90,
    output wire       HS_CLK_P,
    output wire       HS_CLK_N,
    output wire       HS_DATA0_P,
    output wire       HS_DATA0_N,
    output wire       HS_DATA1_P,
    output wire       HS_DATA1_N,
    inout  wire [1:0] LP_CLK,
    inout  wire [1:0] LP_DATA0,
    inout  wire [1:0] LP_DATA1,
    output wire       frame_active,
    output wire       probe
);
    localparam [15:0] PAYLOAD_BYTES = 16'd64;
    localparam [15:0] PAYLOAD_BEATS = PAYLOAD_BYTES >> 1;

    localparam [2:0] ST_RESET_WAIT = 3'd0;
    localparam [2:0] ST_FS         = 3'd1;
    localparam [2:0] ST_GAP0       = 3'd2;
    localparam [2:0] ST_PAYLOAD    = 3'd3;
    localparam [2:0] ST_GAP1       = 3'd4;
    localparam [2:0] ST_FE         = 3'd5;
    localparam [2:0] ST_IDLE       = 3'd6;

    reg [2:0]  state;
    reg [7:0]  warmup;
    reg [7:0]  idle_gap;
    reg [15:0] beat_count;
    reg [15:0] payload_word;
    reg        fv_start;
    reg        fv_end;
    reg        data_en;
    reg [15:0] data_word;

    always @(posedge byteclk or negedge reset_n) begin
        if (!reset_n) begin
            state        <= ST_RESET_WAIT;
            warmup       <= 8'd0;
            idle_gap     <= 8'd0;
            beat_count   <= 16'd0;
            payload_word <= 16'd0;
            fv_start     <= 1'b0;
            fv_end       <= 1'b0;
            data_en      <= 1'b0;
            data_word    <= 16'd0;
        end else begin
            fv_start <= 1'b0;
            fv_end   <= 1'b0;
            data_en  <= 1'b0;

            case (state)
                ST_RESET_WAIT: begin
                    warmup <= warmup + 8'd1;
                    if (&warmup) begin
                        state <= ST_FS;
                    end
                end

                ST_FS: begin
                    fv_start <= 1'b1;
                    state    <= ST_GAP0;
                end

                ST_GAP0: begin
                    beat_count <= 16'd0;
                    state      <= ST_PAYLOAD;
                end

                ST_PAYLOAD: begin
                    data_en      <= 1'b1;
                    data_word    <= payload_word;
                    payload_word <= payload_word + 16'h0101;
                    beat_count   <= beat_count + 16'd1;
                    if (beat_count == (PAYLOAD_BEATS - 16'd1)) begin
                        state <= ST_GAP1;
                    end
                end

                ST_GAP1: begin
                    state <= ST_FE;
                end

                ST_FE: begin
                    fv_end   <= 1'b1;
                    idle_gap <= 8'd0;
                    state    <= ST_IDLE;
                end

                ST_IDLE: begin
                    idle_gap <= idle_gap + 8'd1;
                    if (&idle_gap) begin
                        state <= ST_FS;
                    end
                end

                default: begin
                    state <= ST_RESET_WAIT;
                end
            endcase
        end
    end

    wire [1:0] csi_lp_clk;
    wire       csi_hs_clk_en;
    wire [7:0] csi_hs_clk;
    wire [1:0] csi_lp_data0;
    wire       csi_hs_data_en;
    wire [7:0] csi_hs_data0;
    wire [7:0] csi_hs_data1;

    MIPI_DSI_CSI2_TX_Top u_csi2_tx (
        .I_RSTN(reset_n),
        .I_BYTE_CLK(byteclk),
        .I_FV_START(fv_start),
        .I_FV_END(fv_end),
        .I_WC(PAYLOAD_BYTES),
        .I_VC(2'b00),
        .I_DT(6'h30),
        .I_DATA_EN(data_en),
        .I_DATA(data_word),
        .O_LP_CLK(csi_lp_clk),
        .O_HS_CLK_EN(csi_hs_clk_en),
        .O_HS_CLK(csi_hs_clk),
        .O_LP_DATA0(csi_lp_data0),
        .O_HS_DATA_EN(csi_hs_data_en),
        .O_HS_DATA0(csi_hs_data0),
        .O_HS_DATA1(csi_hs_data1)
    );

    wire [1:0] lp_clk_in;
    wire [1:0] lp_data0_in;
    wire [1:0] lp_data1_in;
    wire       hs_ready;

    MIPI_TX_Advance_Top2 u_mipi_tx (
        .reset_n(reset_n),
        .HS_CLK_P(HS_CLK_P),
        .HS_CLK_N(HS_CLK_N),
        .clk_data(csi_hs_clk),
        .clk_bit(clk_bit),
        .clk_bit_90(clk_bit_90),
        .sclk(byteclk),
        .clk_lock(1'b1),
        .hs_ready(hs_ready),
        .HS_DATA1_P(HS_DATA1_P),
        .HS_DATA1_N(HS_DATA1_N),
        .data_in1(csi_hs_data1),
        .HS_DATA0_P(HS_DATA0_P),
        .HS_DATA0_N(HS_DATA0_N),
        .data_in0(csi_hs_data0),
        .LP_CLK(LP_CLK),
        .lp_clk_out(csi_lp_clk),
        .lp_clk_in(lp_clk_in),
        .lp_clk_dir(1'b1),
        .LP_DATA1(LP_DATA1),
        .lp_data1_out(2'b11),
        .lp_data1_in(lp_data1_in),
        .lp_data1_dir(1'b1),
        .LP_DATA0(LP_DATA0),
        .lp_data0_out(csi_lp_data0),
        .lp_data0_in(lp_data0_in),
        .lp_data0_dir(1'b1),
        .hs_clk_en(csi_hs_clk_en),
        .hs_data_en(csi_hs_data_en)
    );

    assign frame_active = (state == ST_PAYLOAD) || csi_hs_data_en;
    assign probe        = hs_ready ^ csi_hs_clk_en ^ csi_hs_data_en ^
                          csi_hs_data0[0] ^ csi_hs_data1[0] ^
                          lp_clk_in[0] ^ lp_data0_in[0] ^ lp_data1_in[0];
endmodule

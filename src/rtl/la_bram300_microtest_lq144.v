`timescale 1ns/1ps

module la_bram300_microtest_lq144 (
    input  wire       osc_50m,
    input  wire       reset_n,
    output wire [7:0] status
);
    wire ram_clk;
    wire pll_lock;
    wire reset = ~reset_n | ~pll_lock;

    reg [8:0]  wr_addr;
    reg [8:0]  rd_addr;
    reg [63:0] rd_hold;
    wire       lfsr_feedback = wr_addr[8] ^ wr_addr[4];

    wire [63:0] rd_data;
    wire [63:0] wr_data = {
        7'd0, wr_addr,
        7'd1, wr_addr,
        7'd2, wr_addr,
        7'd3, wr_addr
    };

    gowin_rpll_50m_to_300m pll_ram (
        .clkin(osc_50m),
        .clkout(ram_clk),
        .lock(pll_lock)
    );

    la_board_raw_bank64_dc #(
        .READ_MODE(1'b1)
    ) raw_bank (
        .wr_clk(ram_clk),
        .rd_clk(ram_clk),
        .reset(reset),
        .wr_en(1'b1),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

    always @(posedge ram_clk or posedge reset) begin
        if (reset) begin
            wr_addr <= 9'h001;
            rd_addr <= 9'h101;
            rd_hold <= 64'd0;
        end else begin
            wr_addr <= {wr_addr[7:0], lfsr_feedback};
            rd_addr <= wr_addr ^ 9'h100;
            rd_hold <= rd_data;
        end
    end

    assign status = {
        pll_lock,
        wr_addr[8],
        rd_hold[45],
        rd_hold[36],
        rd_hold[27],
        rd_hold[18],
        rd_hold[9],
        rd_hold[0]
    };
endmodule

`timescale 1ns / 1ps

module tb_mipi_rx_advance_structural_smoke_20260722;
    localparam [7:0] SOT_BYTE = 8'hb8;

    reg reset_n;
    reg hs_clk_p;
    wire hs_clk_n = ~hs_clk_p;
    reg hs_data0_p;
    wire hs_data0_n = ~hs_data0_p;
    reg hs_data1_p;
    wire hs_data1_n = ~hs_data1_p;
    tri [1:0] lp_clk;
    tri [1:0] lp_data0;
    tri [1:0] lp_data1;
    wire byte_clk;
    wire [7:0] data0;
    wire [7:0] data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data0_out;
    wire [1:0] lp_data1_out;
    wire [3:0] ready;

    integer serial_bit;
    integer byte_edges;
    integer aligned_b8_words;
    integer errors;

    assign lp_clk = 2'b11;
    assign lp_data0 = 2'b11;
    assign lp_data1 = 2'b11;

    MIPI_RX_Advance_TLVDS_2Lane_Top dut (
        .reset_n(reset_n),
        .HS_CLK_P(hs_clk_p), .HS_CLK_N(hs_clk_n),
        .clk_byte_out(byte_clk),
        .HS_DATA1_P(hs_data1_p), .HS_DATA1_N(hs_data1_n),
        .data_out1(data1),
        .HS_DATA0_P(hs_data0_p), .HS_DATA0_N(hs_data0_n),
        .data_out0(data0),
        .LP_CLK(lp_clk), .lp_clk_out(lp_clk_out),
        .lp_clk_in(2'b00), .lp_clk_dir(1'b0),
        .LP_DATA1(lp_data1), .lp_data1_out(lp_data1_out),
        .lp_data1_in(2'b00), .lp_data1_dir(1'b0),
        .LP_DATA0(lp_data0), .lp_data0_out(lp_data0_out),
        .lp_data0_in(2'b00), .lp_data0_dir(1'b0),
        .clk_hs_en(1'b1), .data_hs_en(1'b1),
        .clk_term_en(1'b1), .data_term_en(1'b1),
        .ready(ready)
    );

    initial hs_clk_p = 1'b0;
    always #5 hs_clk_p = ~hs_clk_p;

    // Repeated SoT sync bytes, transmitted LSB first at one bit per edge.
    always @(posedge hs_clk_p or negedge hs_clk_p) begin
        if (!reset_n) begin
            serial_bit <= 0;
            hs_data0_p <= 1'b0;
            hs_data1_p <= 1'b0;
        end else begin
            serial_bit <= (serial_bit + 1) & 7;
            hs_data0_p <= SOT_BYTE[(serial_bit + 1) & 7];
            hs_data1_p <= SOT_BYTE[(serial_bit + 1) & 7];
        end
    end

    always @(posedge byte_clk) begin
        if (reset_n) begin
            byte_edges = byte_edges + 1;
            if ((data0 === 8'hb8) && (data1 === 8'hb8)) begin
                aligned_b8_words = aligned_b8_words + 1;
            end
        end
    end

    initial begin
        reset_n = 1'b0;
        hs_data0_p = 1'b0;
        hs_data1_p = 1'b0;
        serial_bit = 0;
        byte_edges = 0;
        aligned_b8_words = 0;
        errors = 0;

        repeat (12) @(posedge hs_clk_p);
        #1 reset_n = 1'b1;
        repeat (800) @(posedge hs_clk_p);

        if (ready !== 4'b0000) begin
            $display("FAIL vendor ready tie-off got=%b", ready);
            errors = errors + 1;
        end
        if (byte_edges < 100) begin
            $display("FAIL recovered byte clock edges=%0d", byte_edges);
            errors = errors + 1;
        end
        if (aligned_b8_words < 32) begin
            $display("FAIL aligned B8 words=%0d data0=%02x data1=%02x",
                     aligned_b8_words, data0, data1);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_mipi_rx_advance_structural_smoke_20260722 edges=%0d b8=%0d",
                     byte_edges, aligned_b8_words);
        end else begin
            $display("FAIL tb_mipi_rx_advance_structural_smoke_20260722 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

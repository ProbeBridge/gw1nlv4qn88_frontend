`timescale 1ns / 1ps

module tb_mipi_rx_advance_mipiio_1to16_order_20260730;
    localparam integer SYNC_BYTES = 32;

    reg reset_n;
    reg hs_clk_drive;
    wire hs_clk_p = hs_clk_drive;
    wire hs_clk_n = ~hs_clk_p;
    reg hs_data0_drive;
    wire hs_data0_p = hs_data0_drive;
    wire hs_data0_n = ~hs_data0_p;
    reg hs_data1_drive;
    wire hs_data1_p = hs_data1_drive;
    wire hs_data1_n = ~hs_data1_p;
    wire word_clk;
    wire [15:0] data0;
    wire [15:0] data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data0_out;
    wire [1:0] lp_data1_out;
    wire [3:0] ready;

    integer serial_bit;
    integer serial_byte;
    integer word_edges;
    integer printed_words;
    integer errors;
    reg [7:0] tx_byte0;
    reg [7:0] tx_byte1;

    function [7:0] lane0_byte;
        input integer index;
        begin
            if (index < SYNC_BYTES) lane0_byte = 8'hb8;
            else lane0_byte = 8'h10 + (index - SYNC_BYTES);
        end
    endfunction

    function [7:0] lane1_byte;
        input integer index;
        begin
            if (index < SYNC_BYTES) lane1_byte = 8'hb8;
            else lane1_byte = 8'ha0 + (index - SYNC_BYTES);
        end
    endfunction

    MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top dut (
        .reset_n(reset_n),
        .MIPI_CLK_P(hs_clk_p),
        .MIPI_CLK_N(hs_clk_n),
        .lp_clk_out(lp_clk_out),
        .lp_clk_in(2'b00),
        .lp_clk_dir(1'b0),
        .clk_byte_out(word_clk),
        .MIPI_LANE1_P(hs_data1_p),
        .MIPI_LANE1_N(hs_data1_n),
        .data_out1(data1),
        .lp_data1_out(lp_data1_out),
        .lp_data1_in(2'b00),
        .lp_data1_dir(1'b0),
        .MIPI_LANE0_P(hs_data0_p),
        .MIPI_LANE0_N(hs_data0_n),
        .data_out0(data0),
        .lp_data0_out(lp_data0_out),
        .lp_data0_in(2'b00),
        .lp_data0_dir(1'b0),
        .clk_hs_en(1'b1),
        .data_hs_en(1'b1),
        .clk_term_en(1'b1),
        .data_term_en(1'b1),
        .ready(ready)
    );

    initial hs_clk_drive = 1'b0;
    always #5 hs_clk_drive = ~hs_clk_drive;

    // D-PHY bytes are sent least-significant bit first, one bit per edge.
    always @(posedge hs_clk_p or negedge hs_clk_p) begin
        if (!reset_n) begin
            serial_bit <= 0;
            serial_byte <= 0;
            hs_data0_drive <= 1'b0;
            hs_data1_drive <= 1'b0;
        end else begin
            tx_byte0 = lane0_byte(serial_byte);
            tx_byte1 = lane1_byte(serial_byte);
            hs_data0_drive <= tx_byte0[serial_bit];
            hs_data1_drive <= tx_byte1[serial_bit];
            if (serial_bit == 7) begin
                serial_bit <= 0;
                serial_byte <= serial_byte + 1;
            end else begin
                serial_bit <= serial_bit + 1;
            end
        end
    end

    always @(posedge word_clk) begin
        if (reset_n) begin
            word_edges = word_edges + 1;
            if (((data0[7:0] != 8'hb8) ||
                 (data0[15:8] != 8'hb8)) &&
                (printed_words < 16)) begin
                $display("ORDER word=%0d serial_byte=%0d data0=%04x data1=%04x",
                         word_edges, serial_byte, data0, data1);
                printed_words = printed_words + 1;
            end
        end
    end

    initial begin
        reset_n = 1'b0;
        hs_data0_drive = 1'b0;
        hs_data1_drive = 1'b0;
        serial_bit = 0;
        serial_byte = 0;
        word_edges = 0;
        printed_words = 0;
        errors = 0;

        repeat (12) @(posedge hs_clk_p);
        #1 reset_n = 1'b1;
        repeat (1600) @(posedge hs_clk_p);

        if (ready !== 4'b0000) begin
            $display("FAIL vendor ready tie-off got=%b", ready);
            errors = errors + 1;
        end
        if (word_edges < 100) begin
            $display("FAIL recovered 1:16 clock edges=%0d", word_edges);
            errors = errors + 1;
        end
        if (printed_words < 8) begin
            $display("FAIL insufficient ordered words=%0d", printed_words);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_mipi_rx_advance_mipiio_1to16_order_20260730");
        end else begin
            $display("FAIL tb_mipi_rx_advance_mipiio_1to16_order_20260730 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

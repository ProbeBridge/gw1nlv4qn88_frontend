`timescale 1ns / 1ps

module tb_pb_csi2_custom_tx_shell_phy_bundle_f7_fixed_gap0;
    localparam integer PAYLOAD_BYTES = 1920;
    localparam integer PAYLOAD_WORDS = PAYLOAD_BYTES / 2;
    localparam integer LINES = 546;
    localparam integer PACKETS = LINES + 2;
    localparam integer HS_ZERO = 32;
    localparam integer HS_TRAIL = 16;
    localparam integer SHORT_ACTIVE = HS_ZERO + 1 + 2 + HS_TRAIL;
    localparam integer LONG_ACTIVE = HS_ZERO + 1 + 2 + PAYLOAD_WORDS + 1 + HS_TRAIL;

    reg osc_50m = 1'b0;
    reg byteclk = 1'b0;
    reg clk_bit_raw = 1'b0;
    reg clk_bit_90_raw = 1'b0;
    reg pll_lock = 1'b1;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    wire spi_miso;
    wire irq;
    wire csi_lp_clk_n, csi_lp_clk_p;
    wire csi_lp_d0_n, csi_lp_d0_p;
    wire csi_lp_d1_n, csi_lp_d1_p;
    wire csi_hs_clk_n, csi_hs_clk_p;
    wire csi_hs_d0_n, csi_hs_d0_p;
    wire csi_hs_d1_n, csi_hs_d1_p;
    wire dbg_pin23, dbg_pin24, dbg_pin25, dbg_pin26;
    wire dbg_pin27, dbg_pin28, dbg_pin29, dbg_pin30;

    always #10 osc_50m = ~osc_50m;
    always #4 byteclk = ~byteclk;
    always #1 clk_bit_raw = ~clk_bit_raw;
    always #1 clk_bit_90_raw = ~clk_bit_90_raw;

    pb_csi2_custom_tx_shell #(
        .BUILD_ID(8'hf7),
        .LANE_RATE_MBPS(16'd1000),
        .BYTECLK_KHZ(24'd125000),
        .BYTECLK_MHZ(8'd125),
        .LPX_CYCLES(8),
        .HS_PREP_CYCLES(8),
        .HS_ZERO_CYCLES(HS_ZERO),
        .CLK_PREP_CYCLES(8),
        .CLK_ZERO_CYCLES(24),
        .HS_TRAIL_CYCLES(HS_TRAIL),
        .HS_EXIT_CYCLES(16)
    ) dut (
        .osc_50m(osc_50m),
        .clk_bit_raw(clk_bit_raw),
        .clk_bit_90_raw(clk_bit_90_raw),
        .byteclk(byteclk),
        .pll_lock(pll_lock),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .irq(irq),
        .csi_lp_clk_n(csi_lp_clk_n),
        .csi_lp_clk_p(csi_lp_clk_p),
        .csi_lp_d0_n(csi_lp_d0_n),
        .csi_lp_d0_p(csi_lp_d0_p),
        .csi_lp_d1_n(csi_lp_d1_n),
        .csi_lp_d1_p(csi_lp_d1_p),
        .csi_hs_clk_n(csi_hs_clk_n),
        .csi_hs_clk_p(csi_hs_clk_p),
        .csi_hs_d0_n(csi_hs_d0_n),
        .csi_hs_d0_p(csi_hs_d0_p),
        .csi_hs_d1_n(csi_hs_d1_n),
        .csi_hs_d1_p(csi_hs_d1_p),
        .dbg_pin23(dbg_pin23),
        .dbg_pin24(dbg_pin24),
        .dbg_pin25(dbg_pin25),
        .dbg_pin26(dbg_pin26),
        .dbg_pin27(dbg_pin27),
        .dbg_pin28(dbg_pin28),
        .dbg_pin29(dbg_pin29),
        .dbg_pin30(dbg_pin30)
    );

    function [7:0] csi2_ecc24;
        input [23:0] d;
        reg [7:0] e;
        begin
            e[0] = d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^ d[7] ^ d[10] ^ d[11] ^ d[13] ^ d[16] ^ d[20] ^ d[21] ^ d[22] ^ d[23];
            e[1] = d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[6] ^ d[8] ^ d[10] ^ d[12] ^ d[14] ^ d[17] ^ d[20] ^ d[21] ^ d[22] ^ d[23];
            e[2] = d[0] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^ d[9] ^ d[11] ^ d[12] ^ d[15] ^ d[18] ^ d[20] ^ d[21] ^ d[22];
            e[3] = d[1] ^ d[2] ^ d[3] ^ d[7] ^ d[8] ^ d[9] ^ d[13] ^ d[14] ^ d[15] ^ d[19] ^ d[20] ^ d[21] ^ d[23];
            e[4] = d[4] ^ d[5] ^ d[6] ^ d[7] ^ d[8] ^ d[9] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[20] ^ d[22] ^ d[23];
            e[5] = d[10] ^ d[11] ^ d[12] ^ d[13] ^ d[14] ^ d[15] ^ d[16] ^ d[17] ^ d[18] ^ d[19] ^ d[21] ^ d[22] ^ d[23];
            e[7:6] = 2'b00;
            csi2_ecc24 = e;
        end
    endfunction

    function [15:0] crc16_byte;
        input [15:0] crc_in;
        input [7:0] data;
        integer i;
        reg [15:0] c;
        begin
            c = crc_in;
            for (i = 0; i < 8; i = i + 1) begin
                if (c[0] ^ data[i]) begin
                    c = (c >> 1) ^ 16'h8408;
                end else begin
                    c = c >> 1;
                end
            end
            crc16_byte = c;
        end
    endfunction

    integer burst_index = 0;
    integer active_pos = 0;
    integer proto_pos;
    integer payload_pos;
    integer expected_active;
    reg prev_hs_data_en = 1'b0;
    reg [15:0] expected_crc = 16'hffff;
    reg [7:0] expected_trail0 = 8'h00;
    reg [7:0] expected_trail1 = 8'h00;

    task fail;
        input [8*160-1:0] message;
        begin
            $display("FAIL: %0s at %0t burst=%0d active=%0d state=%0d",
                     message, $time, burst_index, active_pos, dut.core_state);
            $fatal(1);
        end
    endtask

    always @(posedge byteclk) begin
        if (dut.byte_reset_n) begin
            if (dut.phy_hs_clk_en && dut.phy_lp_clk_out !== 2'b00) begin
                fail("registered clock HS enable and LP command were misaligned");
            end
            if (dut.phy_hs_data_en) begin
                if (!dut.phy_hs_clk_en) begin
                    fail("registered data HS enable preceded clock HS enable");
                end
                if (dut.phy_lp_data_out !== 2'b00 ||
                    dut.phy_lp_clk_out !== 2'b00) begin
                    fail("registered HS enables and LP00 commands were misaligned");
                end
                if (dut.phy_clk_data !== 8'h55) begin
                    fail("default forwarded clock byte was not board-proven 0x55");
                end
            end
            if (burst_index > 0 && burst_index < PACKETS &&
                (!dut.phy_hs_clk_en || dut.phy_clk_data !== 8'h55)) begin
                fail("registered forwarded clock dropped between packets");
            end

            if (dut.phy_hs_data_en && !prev_hs_data_en) begin
                active_pos = 0;
                expected_crc = 16'hffff;
            end

            if (dut.phy_hs_data_en) begin
                if (active_pos < HS_ZERO) begin
                    if (dut.phy_data0 !== 8'h00 || dut.phy_data1 !== 8'h00) begin
                        fail("registered data HS-zero bytes were not 0x00");
                    end
                end else if (active_pos == HS_ZERO) begin
                    if (dut.phy_data0 !== 8'hb8 || dut.phy_data1 !== 8'hb8) begin
                        fail("registered paired SoT bytes were not 0xb8");
                    end
                end else begin
                    proto_pos = active_pos - HS_ZERO - 1;
                    if (burst_index == 0 || burst_index == (PACKETS - 1)) begin
                        if (proto_pos == 0) begin
                            if (dut.phy_data0 !== ((burst_index == 0) ? 8'h00 : 8'h01) ||
                                dut.phy_data1 !== 8'h01) begin
                                fail("registered FS/FE first header word mismatch");
                            end
                        end else if (proto_pos == 1) begin
                            if (dut.phy_data0 !== 8'h00 ||
                                dut.phy_data1 !== csi2_ecc24({8'h00, 8'h01,
                                    (burst_index == 0) ? 8'h00 : 8'h01})) begin
                                fail("registered FS/FE second header word or ECC mismatch");
                            end
                            expected_trail0 = dut.phy_data0[7] ? 8'h00 : 8'hff;
                            expected_trail1 = dut.phy_data1[7] ? 8'h00 : 8'hff;
                        end else if (dut.phy_data0 !== expected_trail0 ||
                                     dut.phy_data1 !== expected_trail1) begin
                            fail("registered short-packet trail mismatch");
                        end
                    end else begin
                        if (proto_pos == 0) begin
                            if (dut.phy_data0 !== 8'h2a || dut.phy_data1 !== 8'h80) begin
                                fail("registered RAW8 DT/WC-low word mismatch");
                            end
                        end else if (proto_pos == 1) begin
                            if (dut.phy_data0 !== 8'h07 ||
                                dut.phy_data1 !== csi2_ecc24({8'h07, 8'h80, 8'h2a})) begin
                                fail("registered RAW8 WC-high/ECC word mismatch");
                            end
                        end else if (proto_pos < (2 + PAYLOAD_WORDS)) begin
                            payload_pos = proto_pos - 2;
                            if (dut.phy_data0 !== ((payload_pos * 2) & 8'hff) ||
                                dut.phy_data1 !== (((payload_pos * 2) + 1) & 8'hff)) begin
                                fail("registered RAW8 payload word mismatch");
                            end
                            expected_crc = crc16_byte(expected_crc, dut.phy_data0);
                            expected_crc = crc16_byte(expected_crc, dut.phy_data1);
                        end else if (proto_pos == (2 + PAYLOAD_WORDS)) begin
                            if (dut.phy_data0 !== expected_crc[7:0] ||
                                dut.phy_data1 !== expected_crc[15:8]) begin
                                fail("registered RAW8 CRC word mismatch");
                            end
                            expected_trail0 = dut.phy_data0[7] ? 8'h00 : 8'hff;
                            expected_trail1 = dut.phy_data1[7] ? 8'h00 : 8'hff;
                        end else if (dut.phy_data0 !== expected_trail0 ||
                                     dut.phy_data1 !== expected_trail1) begin
                            fail("registered long-packet trail mismatch");
                        end
                    end
                end
                active_pos = active_pos + 1;
            end

            if (!dut.phy_hs_data_en && prev_hs_data_en) begin
                expected_active = (burst_index == 0 || burst_index == (PACKETS - 1)) ?
                                  SHORT_ACTIVE : LONG_ACTIVE;
                if (active_pos != expected_active) begin
                    fail("registered PHY burst active-cycle count mismatch");
                end
                burst_index = burst_index + 1;
            end
            prev_hs_data_en = dut.phy_hs_data_en;
        end
    end

    initial begin
        wait (dut.sys_reset == 1'b0);
        #1;

        // F4c ignores packet-gap writes and advertises the fixed zero value at
        // both the legacy and extended register addresses.
        force dut.sys_addr = 8'h28;
        force dut.sys_wdata = 8'ha5;
        force dut.sys_wr_en = 1'b1;
        @(posedge osc_50m);
        #1;
        release dut.sys_wr_en;
        release dut.sys_wdata;

        force dut.sys_addr = 8'h18;
        #1;
        if (dut.sys_rdata !== 8'd0) fail("F4c legacy packet-gap register was not fixed at zero");
        force dut.sys_addr = 8'h28;
        #1;
        if (dut.sys_rdata !== 8'd0) fail("F4c packet-gap register did not ignore the write");
        release dut.sys_addr;

        force dut.sys_addr = 8'h01;
        #1;
        if (dut.sys_rdata !== 8'hf7) fail("F7 build ID metadata mismatch");
        force dut.sys_addr = 8'h20;
        #1;
        if (dut.sys_rdata !== 8'he8) fail("F4c lane-rate low metadata mismatch");
        force dut.sys_addr = 8'h21;
        #1;
        if (dut.sys_rdata !== 8'h03) fail("F4c lane-rate high metadata mismatch");
        force dut.sys_addr = 8'h22;
        #1;
        if (dut.sys_rdata !== 8'h48) fail("F4c byte-clock low metadata mismatch");
        force dut.sys_addr = 8'h23;
        #1;
        if (dut.sys_rdata !== 8'he8) fail("F4c byte-clock middle metadata mismatch");
        force dut.sys_addr = 8'h29;
        #1;
        if (dut.sys_rdata !== 8'h01) fail("F4c byte-clock high metadata mismatch");
        force dut.sys_addr = 8'h12;
        #1;
        if (dut.sys_rdata !== 8'd125) fail("F4c legacy byte-clock metadata mismatch");
        release dut.sys_addr;

        dut.ctrl = 8'h03;
        wait (burst_index == PACKETS);
        wait (dut.phy_hs_clk_en == 1'b0);
        repeat (8) @(posedge byteclk);
        if (dut.hs_burst_count != PACKETS) fail("telemetry burst count mismatch");
        if (dut.hs_sot_b8_count != PACKETS) fail("telemetry SoT count mismatch");
        if (dut.payload_underflow) fail("shell payload source underflowed");
        $display("PASS: F7 one-hot fixed-zero-packet-gap shell PHY bundle, 548 packet bytes, HS/LP alignment, telemetry, gap ABI");
        $finish;
    end

    initial begin
        #30000000;
        fail("shell PHY bundle simulation timeout");
    end
endmodule

`timescale 1ns/1ps

module tb_hb_rpll2_2dcs_split_clock_probe;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] la_din_p = 16'h5342;
    reg [15:0] la_ref_n = 16'h2c59;
    wire [7:0] status;
    wire [7:0] margin_status;
    wire [7:0] frontend_status;
    wire [1:0] bank33_anchor_dyn;
    wire [1:0] bank33_anchor_margin;
    wire [1:0] bank33_anchor_frontend;

    always #10 osc_50m = ~osc_50m;

    always @(posedge osc_50m) begin
        la_din_p <= {la_din_p[14:0],
                     la_din_p[15] ^ la_din_p[12] ^
                     la_din_p[3] ^ la_din_p[0]};
        la_ref_n <= {la_ref_n[0],
                     la_ref_n[15:1]} ^ 16'h0101;
    end

    hb_rpll2_2dcs_split_clock_probe_top #(
        .CFG_SWITCH_COUNT(20'd63),
        .CFG_RELEASE_COUNT(20'd79)
    ) dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .bank33_anchor(bank33_anchor_dyn),
        .status(status)
    );

    hb_rpll2_2dcs_split_margin_probe_top margin_dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .bank33_anchor(bank33_anchor_margin),
        .status(margin_status)
    );

    hb_rpll2_2dcs_frontend_ring_probe_top frontend_dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .bank33_anchor(bank33_anchor_frontend),
        .status(frontend_status)
    );

    integer status_changes;
    integer margin_status_changes;
    integer frontend_status_changes;
    reg [7:0] last_status;
    reg [7:0] last_margin_status;
    reg [7:0] last_frontend_status;

    initial begin
        status_changes = 0;
        margin_status_changes = 0;
        frontend_status_changes = 0;
        last_status = 8'h00;
        last_margin_status = 8'h00;
        last_frontend_status = 8'h00;

        repeat (8) @(posedge osc_50m);
        reset_n = 1'b1;

        repeat (1000) begin
            @(posedge osc_50m);
            if (status !== last_status) begin
                status_changes = status_changes + 1;
                last_status = status;
            end
            if (margin_status !== last_margin_status) begin
                margin_status_changes = margin_status_changes + 1;
                last_margin_status = margin_status;
            end
            if (frontend_status !== last_frontend_status) begin
                frontend_status_changes = frontend_status_changes + 1;
                last_frontend_status = frontend_status;
            end
        end

        if (status[2] !== 1'b1) begin
            $display("FAIL clocks did not lock status=%02x", status);
            $finish(1);
        end

        if (margin_status[2] !== 1'b1) begin
            $display("FAIL margin clocks did not lock status=%02x", margin_status);
            $finish(1);
        end

        if (frontend_status[2] !== 1'b1) begin
            $display("FAIL frontend clocks did not lock status=%02x", frontend_status);
            $finish(1);
        end

        if (^frontend_status === 1'bx) begin
            $display("FAIL frontend status unknown status=%02x", frontend_status);
            $finish(1);
        end

        if (status_changes < 4) begin
            $display("FAIL insufficient status activity changes=%0d status=%02x",
                     status_changes, status);
            $finish(1);
        end

        if (margin_status_changes < 4) begin
            $display("FAIL insufficient margin status activity changes=%0d status=%02x",
                     margin_status_changes, margin_status);
            $finish(1);
        end

        if (frontend_status_changes < 4) begin
            $display("FAIL insufficient frontend status activity changes=%0d status=%02x",
                     frontend_status_changes, frontend_status);
            $display("debug frontend locks=%b blocks=%0d/%0d/%0d/%0d digests=%08x/%08x/%08x/%08x rd_enable=%b/%b/%b/%b raw_tap=%b/%b/%b/%b",
                     frontend_status[2:0],
                     frontend_dut.group0.block_count,
                     frontend_dut.group1.block_count,
                     frontend_dut.group2.block_count,
                     frontend_dut.group3.block_count,
                     frontend_dut.group0.digest,
                     frontend_dut.group1.digest,
                     frontend_dut.group2.digest,
                     frontend_dut.group3.digest,
                     frontend_dut.group0.rd_enable,
                     frontend_dut.group1.rd_enable,
                     frontend_dut.group2.rd_enable,
                     frontend_dut.group3.rd_enable,
                     frontend_dut.group0.raw_tap,
                     frontend_dut.group1.raw_tap,
                     frontend_dut.group2.raw_tap,
                     frontend_dut.group3.raw_tap);
            $finish(1);
        end

        if (frontend_dut.group0.block_count < 16'd1 ||
            frontend_dut.group1.block_count < 16'd1 ||
            frontend_dut.group2.block_count < 16'd1 ||
            frontend_dut.group3.block_count < 16'd1) begin
            $display("FAIL frontend block counts too low: %0d/%0d/%0d/%0d",
                     frontend_dut.group0.block_count,
                     frontend_dut.group1.block_count,
                     frontend_dut.group2.block_count,
                     frontend_dut.group3.block_count);
            $finish(1);
        end

        $display("PASS tb_hb_rpll2_2dcs_split_clock_probe changes=%0d status=%02x margin_changes=%0d margin_status=%02x frontend_changes=%0d frontend_status=%02x frontend_blocks=%0d/%0d/%0d/%0d anchors=%b/%b/%b",
                 status_changes, status, margin_status_changes, margin_status,
                 frontend_status_changes, frontend_status,
                 frontend_dut.group0.block_count,
                 frontend_dut.group1.block_count,
                 frontend_dut.group2.block_count,
                 frontend_dut.group3.block_count,
                 bank33_anchor_dyn, bank33_anchor_margin, bank33_anchor_frontend);
        $finish;
    end
endmodule

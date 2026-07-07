`timescale 1ns/1ps

module tb_hb_rpll2_2dcs_split_clock_probe;
    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] la_din_p = 16'h5342;
    reg [15:0] la_ref_n = 16'h2c59;
    wire [7:0] status;
    wire [7:0] margin_status;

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
        .status(status)
    );

    hb_rpll2_2dcs_split_margin_probe_top margin_dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .status(margin_status)
    );

    integer status_changes;
    integer margin_status_changes;
    reg [7:0] last_status;
    reg [7:0] last_margin_status;

    initial begin
        status_changes = 0;
        margin_status_changes = 0;
        last_status = 8'h00;
        last_margin_status = 8'h00;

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
        end

        if (status[2] !== 1'b1) begin
            $display("FAIL clocks did not lock status=%02x", status);
            $finish(1);
        end

        if (margin_status[2] !== 1'b1) begin
            $display("FAIL margin clocks did not lock status=%02x", margin_status);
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

        $display("PASS tb_hb_rpll2_2dcs_split_clock_probe changes=%0d status=%02x margin_changes=%0d margin_status=%02x",
                 status_changes, status, margin_status_changes, margin_status);
        $finish;
    end
endmodule

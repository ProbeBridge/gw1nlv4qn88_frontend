`timescale 1ns/1ps

module tb_hb_r800_r640_rate_frontend;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg clear = 1'b0;
    reg cfg_we = 1'b0;
    reg [16:0] cfg_filter_n = 17'd1;
    reg in_valid = 1'b0;
    reg [7:0] in_byte = 8'd0;
    wire byte_valid;
    wire [7:0] byte_out;
    wire [16:0] active_filter_n;
    wire [3:0] group_byte_valid;
    wire [7:0] group_byte_ch0;
    wire [7:0] group_byte_ch1;
    wire [7:0] group_byte_ch2;
    wire [7:0] group_byte_ch3;
    wire [16:0] group_active_filter_n;

    reg osc_50m = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] la_din_p = 16'h5a3c;
    reg [15:0] la_ref_n = 16'h0101;
    wire [1:0] bank33_anchor;
    wire [7:0] status;

    integer write_count;
    integer group_write_count;
    reg [7:0] last_byte;
    reg [7:0] group_last_byte;
    integer cycle;
    reg saw_r800_first;
    reg saw_r800_last;
    reg saw_r640_first;
    reg saw_r640_last;

    always #5 clk = ~clk;
    always #10 osc_50m = ~osc_50m;

    always @(posedge osc_50m) begin
        la_din_p <= {la_din_p[14:0],
                     la_din_p[15] ^ la_din_p[13] ^
                     la_din_p[4] ^ la_din_p[0]};
        la_ref_n <= {la_ref_n[0], la_ref_n[15:1]} ^ 16'h00c3;
    end

    hb_rate_filter_lane #(.FILTER_N_INIT(1)) lane (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .cfg_we(cfg_we),
        .cfg_filter_n(cfg_filter_n),
        .in_valid(in_valid),
        .in_byte(in_byte),
        .byte_valid(byte_valid),
        .byte_out(byte_out),
        .active_filter_n(active_filter_n)
    );

    hb_rate_filter_group4 #(.FILTER_N_INIT(1)) group_filter (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .cfg_we(cfg_we),
        .cfg_filter_n(cfg_filter_n),
        .in_valid(in_valid),
        .in_ch0(in_byte),
        .in_ch1(in_byte),
        .in_ch2(in_byte),
        .in_ch3(in_byte),
        .byte_valid(group_byte_valid),
        .byte_ch0(group_byte_ch0),
        .byte_ch1(group_byte_ch1),
        .byte_ch2(group_byte_ch2),
        .byte_ch3(group_byte_ch3),
        .active_filter_n(group_active_filter_n)
    );

    hb_rpll2_r800_r640_rate_frontend_pr_top #(
        .CFG_PERIOD(12'd3)
    ) dut (
        .osc_50m(osc_50m),
        .reset_n(reset_n),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .bank33_anchor(bank33_anchor),
        .status(status)
    );

    always @(posedge clk) begin
        if (reset || clear || cfg_we) begin
            write_count <= 0;
            group_write_count <= 0;
            last_byte <= 8'd0;
            group_last_byte <= 8'd0;
        end else if (byte_valid) begin
            write_count <= write_count + 1;
            last_byte <= byte_out;
        end
        if (!(reset || clear || cfg_we) && group_byte_valid[0]) begin
            group_write_count <= group_write_count + 1;
            group_last_byte <= group_byte_ch0;
        end
    end

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $finish(1);
        end
    endtask

    task cfg;
        input [16:0] n;
        begin
            cfg_filter_n = n;
            cfg_we = 1'b1;
            @(posedge clk);
            #1;
            cfg_we = 1'b0;
            if (active_filter_n !== n) begin
                $display("active_filter_n=%0d expected=%0d", active_filter_n, n);
                fail("filter config did not load");
            end
            if (group_active_filter_n !== n) begin
                $display("group_active_filter_n=%0d expected=%0d", group_active_filter_n, n);
                fail("group filter config did not load");
            end
        end
    endtask

    task send_byte;
        input [7:0] b;
        begin
            in_byte = b;
            in_valid = 1'b1;
            @(posedge clk);
            #1;
            in_valid = 1'b0;
        end
    endtask

    task expect_last;
        input integer count;
        input [7:0] expected;
        integer wait_i;
        begin
            for (wait_i = 0;
                 (wait_i < 64) && ((write_count < count) || (group_write_count < count));
                 wait_i = wait_i + 1) begin
                @(posedge clk);
                #1;
            end
            if (write_count != count) begin
                $display("write_count=%0d expected=%0d", write_count, count);
                fail("unexpected output count");
            end
            if (last_byte !== expected) begin
                $display("last_byte=%02x expected=%02x", last_byte, expected);
                fail("unexpected output byte");
            end
            if (group_write_count != count) begin
                $display("group_write_count=%0d expected=%0d", group_write_count, count);
                fail("unexpected group output count");
            end
            if (group_last_byte !== expected) begin
                $display("group_last_byte=%02x expected=%02x", group_last_byte, expected);
                fail("unexpected group output byte");
            end
        end
    endtask

    initial begin
        write_count = 0;
        group_write_count = 0;
        last_byte = 8'd0;
        group_last_byte = 8'd0;
        saw_r800_first = 1'b0;
        saw_r800_last = 1'b0;
        saw_r640_first = 1'b0;
        saw_r640_last = 1'b0;

        repeat (4) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        cfg(17'd1);
        send_byte(8'ha5);
        expect_last(1, 8'ha5);

        cfg(17'd2);
        send_byte(8'hf0);
        send_byte(8'hff);
        expect_last(1, 8'hfc);

        cfg(17'd8);
        repeat (8) send_byte(8'hff);
        expect_last(1, 8'hff);

        cfg(17'd16);
        repeat (16) send_byte(8'hff);
        expect_last(1, 8'hff);

        cfg(17'd80000);
        if (active_filter_n !== 17'd80000) begin
            fail("max R800 filter_N did not load");
        end

        cfg(17'd1); cfg(17'd2); cfg(17'd4); cfg(17'd8);
        cfg(17'd16); cfg(17'd32); cfg(17'd40); cfg(17'd64);
        cfg(17'd80); cfg(17'd128); cfg(17'd160); cfg(17'd200);
        cfg(17'd256); cfg(17'd320); cfg(17'd400); cfg(17'd512);
        cfg(17'd640); cfg(17'd800); cfg(17'd1000); cfg(17'd1024);
        cfg(17'd1280); cfg(17'd1600); cfg(17'd2000); cfg(17'd2048);
        cfg(17'd2560); cfg(17'd3200); cfg(17'd4000); cfg(17'd4096);
        cfg(17'd5000); cfg(17'd5120); cfg(17'd6400); cfg(17'd8000);
        cfg(17'd8192); cfg(17'd10000); cfg(17'd10240); cfg(17'd12800);
        cfg(17'd16000); cfg(17'd20000); cfg(17'd20480); cfg(17'd25000);
        cfg(17'd25600); cfg(17'd32000); cfg(17'd40000); cfg(17'd40960);
        cfg(17'd50000); cfg(17'd51200); cfg(17'd64000); cfg(17'd80000);

        repeat (8) @(posedge osc_50m);
        reset_n = 1'b1;

        for (cycle = 0; cycle < 1600; cycle = cycle + 1) begin
            @(posedge osc_50m);
            if (dut.active_n0 == 17'd1) begin
                saw_r800_first = 1'b1;
            end
            if (dut.active_n0 == 17'd80000) begin
                saw_r800_last = 1'b1;
            end
            if (dut.active_n1 == 17'd1) begin
                saw_r640_first = 1'b1;
            end
            if (dut.active_n1 == 17'd64000) begin
                saw_r640_last = 1'b1;
            end
        end

        if (status[2] !== 1'b1) begin
            fail("R800/R640 clocks did not lock");
        end
        if (!saw_r800_first || !saw_r800_last ||
            !saw_r640_first || !saw_r640_last) begin
            $display("saw r800 first/last=%b/%b r640 first/last=%b/%b active=%0d/%0d status=%02x idx=%0d/%0d cfg=%0d/%0d we=%b/%b warm=%b/%b",
                     saw_r800_first, saw_r800_last,
                     saw_r640_first, saw_r640_last,
                     dut.active_n0, dut.active_n1, status,
                     dut.rate_idx_4ch, dut.rate_idx_12ch,
                     dut.cfg_filter_n_4ch, dut.cfg_filter_n_12ch,
                     dut.cfg_we_4ch, dut.cfg_we_12ch,
                     dut.group0.warmup_done, dut.group1.warmup_done);
            fail("rate profile list did not cycle endpoints");
        end

        $display("PASS tb_hb_r800_r640_rate_frontend status=%02x active=%0d/%0d anchors=%b",
                 status, dut.active_n0, dut.active_n1, bank33_anchor);
        $finish;
    end

    initial begin
        repeat (200000) @(posedge clk);
        fail("timeout");
    end
endmodule

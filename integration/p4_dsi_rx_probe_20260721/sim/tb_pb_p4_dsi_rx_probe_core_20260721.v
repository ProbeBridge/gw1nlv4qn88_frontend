`timescale 1ns / 1ps

module tb_pb_p4_dsi_rx_probe_core_20260721;
    reg sys_clk = 1'b0;
    reg byte_clk = 1'b0;
    always #10 sys_clk = ~sys_clk;
    always #50 byte_clk = ~byte_clk;

    reg sys_reset = 1'b1;
    reg reset_n = 1'b0;

    reg [1:0] ctrl_lp_clk = 2'b11;
    reg [1:0] ctrl_lp_data0 = 2'b11;
    reg ctrl_arm = 1'b0;
    reg ctrl_clear = 1'b0;
    reg ctrl_force = 1'b0;
    reg ctrl_release = 1'b0;
    wire clk_hs_en;
    wire clk_term_en;
    wire data_hs_en_ctrl;
    wire data_term_en;
    wire release_hold;
    wire [1:0] ctrl_lp_clk_sample;
    wire [1:0] ctrl_lp_data0_sample;
    wire [15:0] hs_entry_count;

    pb_dsi_rx_lp_hs_ctrl_20260721 u_ctrl (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .lp_clk_async(ctrl_lp_clk),
        .lp_data0_async(ctrl_lp_data0),
        .arm_pulse(ctrl_arm),
        .clear_pulse(ctrl_clear),
        .force_pulse(ctrl_force),
        .release_pulse(ctrl_release),
        .clk_hs_en(clk_hs_en),
        .clk_term_en(clk_term_en),
        .data_hs_en(data_hs_en_ctrl),
        .data_term_en(data_term_en),
        .release_hold(release_hold),
        .lp_clk_sample(ctrl_lp_clk_sample),
        .lp_data0_sample(ctrl_lp_data0_sample),
        .hs_entry_count(hs_entry_count)
    );

    reg monitor_hs = 1'b0;
    reg [7:0] data0 = 8'd0;
    reg [7:0] data1 = 8'd0;
    reg [1:0] mon_lp_clk = 2'b00;
    reg [1:0] mon_lp_data0 = 2'b00;
    reg [1:0] mon_lp_data1 = 2'b00;
    reg [3:0] mon_ready = 4'b0011;
    wire trace_wr_en;
    wire [8:0] trace_wr_addr;
    wire [31:0] trace_wr_data;
    wire capture_active;
    wire capture_done;
    wire [9:0] capture_count_gray;
    wire [23:0] byte_count_gray;
    wire [15:0] b8_lane0_gray;
    wire [15:0] b8_lane1_gray;
    wire [7:0] last_data0;
    wire [7:0] last_data1;
    wire [1:0] last_lp_clk;
    wire [1:0] last_lp_data0;
    wire [1:0] last_lp_data1;
    wire [3:0] last_ready;
    wire snapshot_toggle;
    wire [31:0] snapshot_hash;
    wire [31:0] snapshot_last_word;

    reg sys_wr_en = 1'b0;
    reg sys_rd_en = 1'b0;
    reg [7:0] sys_addr = 8'd0;
    reg [7:0] sys_wdata = 8'd0;
    wire [7:0] sys_rdata;
    reg burst_start = 1'b0;
    reg burst_take = 1'b0;
    reg burst_abort = 1'b0;
    reg [6:0] burst_length = 7'd0;
    wire [7:0] burst_data;
    wire burst_valid;
    wire arm_toggle;
    wire clear_toggle;
    wire force_toggle;
    wire release_toggle;
    wire [8:0] trace_rd_addr;
    wire [31:0] trace_rd_data;

    pb_dsi_rx_monitor_20260721 u_monitor (
        .byte_clk(byte_clk),
        .reset_n(reset_n),
        .data_hs_en(monitor_hs),
        .data0(data0),
        .data1(data1),
        .lp_clk(mon_lp_clk),
        .lp_data0(mon_lp_data0),
        .lp_data1(mon_lp_data1),
        .ready(mon_ready),
        .arm_toggle_async(arm_toggle),
        .clear_toggle_async(clear_toggle),
        .force_toggle_async(force_toggle),
        .trace_wr_en(trace_wr_en),
        .trace_wr_addr(trace_wr_addr),
        .trace_wr_data(trace_wr_data),
        .capture_active(capture_active),
        .capture_done(capture_done),
        .capture_count_gray(capture_count_gray),
        .byte_count_gray(byte_count_gray),
        .b8_lane0_count_gray(b8_lane0_gray),
        .b8_lane1_count_gray(b8_lane1_gray),
        .last_data0(last_data0),
        .last_data1(last_data1),
        .last_lp_clk(last_lp_clk),
        .last_lp_data0(last_lp_data0),
        .last_lp_data1(last_lp_data1),
        .last_ready(last_ready),
        .snapshot_toggle(snapshot_toggle),
        .snapshot_hash(snapshot_hash),
        .snapshot_last_word(snapshot_last_word)
    );

    pb_dsi_rx_trace_ram_20260721 u_ram (
        .wr_clk(byte_clk),
        .rd_clk(sys_clk),
        .reset(sys_reset),
        .wr_en(trace_wr_en),
        .wr_addr(trace_wr_addr),
        .wr_data(trace_wr_data),
        .rd_addr(trace_rd_addr),
        .rd_data(trace_rd_data)
    );

    function [9:0] gray10_to_bin;
        input [9:0] gray;
        integer i;
        begin
            gray10_to_bin[9] = gray[9];
            for (i = 8; i >= 0; i = i - 1) begin
                gray10_to_bin[i] = gray10_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    function [15:0] gray16_to_bin;
        input [15:0] gray;
        integer i;
        begin
            gray16_to_bin[15] = gray[15];
            for (i = 14; i >= 0; i = i - 1) begin
                gray16_to_bin[i] = gray16_to_bin[i + 1] ^ gray[i];
            end
        end
    endfunction

    pb_dsi_rx_reg_bank_20260721 u_regs (
        .clk(sys_clk),
        .reset(sys_reset),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .burst_start(burst_start),
        .burst_take(burst_take),
        .burst_abort(burst_abort),
        .burst_length(burst_length),
        .burst_data(burst_data),
        .burst_valid(burst_valid),
        .arm_toggle(arm_toggle),
        .clear_toggle(clear_toggle),
        .force_toggle(force_toggle),
        .release_toggle(release_toggle),
        .byteclk_seen(1'b1),
        .byte_count(24'h123456),
        .byte_rate_delta(24'h002800),
        .hs_entry_count(hs_entry_count),
        .b8_lane0_count(gray16_to_bin(b8_lane0_gray)),
        .b8_lane1_count(gray16_to_bin(b8_lane1_gray)),
        .capture_count(gray10_to_bin(capture_count_gray)),
        .hs_active(monitor_hs),
        .capture_active(capture_active),
        .capture_done(capture_done),
        .release_hold(release_hold),
        .data_term_en(data_term_en),
        .clk_term_en(clk_term_en),
        .ready(last_ready),
        .lp_clk(last_lp_clk),
        .lp_data0(last_lp_data0),
        .lp_data1(last_lp_data1),
        .last_data0(last_data0),
        .last_data1(last_data1),
        .snapshot_hash(snapshot_hash),
        .snapshot_last_word(snapshot_last_word),
        .trace_rd_addr(trace_rd_addr),
        .trace_rd_data(trace_rd_data)
    );

    integer errors = 0;
    integer write_count = 0;
    integer expected_addr = 0;
    integer source_index = 0;
    integer response_cycles;
    reg [31:0] first_trace_word;
    reg [31:0] second_trace_word;

    task check;
        input condition;
        input [8*96-1:0] message;
        begin
            if (!condition) begin
                $display("FAIL %0s at %0t", message, $time);
                errors = errors + 1;
            end
        end
    endtask

    task pulse_arm;
        begin
            @(negedge sys_clk);
            ctrl_arm = 1'b1;
            @(negedge sys_clk);
            ctrl_arm = 1'b0;
        end
    endtask

    task pulse_force;
        begin
            @(negedge sys_clk);
            ctrl_force = 1'b1;
            @(negedge sys_clk);
            ctrl_force = 1'b0;
        end
    endtask

    task pulse_clear;
        begin
            @(negedge sys_clk);
            ctrl_clear = 1'b1;
            @(negedge sys_clk);
            ctrl_clear = 1'b0;
        end
    endtask

    task pulse_release;
        begin
            @(negedge sys_clk);
            ctrl_release = 1'b1;
            @(negedge sys_clk);
            ctrl_release = 1'b0;
        end
    endtask

    task bus_write;
        input [7:0] address;
        input [7:0] value;
        begin
            @(negedge sys_clk);
            sys_addr = address;
            sys_wdata = value;
            sys_wr_en = 1'b1;
            @(negedge sys_clk);
            sys_wr_en = 1'b0;
        end
    endtask

    always @(negedge byte_clk) begin
        if (monitor_hs) begin
            source_index = source_index + 1;
            if ((source_index & 6'h3f) == 6'h05) begin
                data0 = 8'hb8;
            end else begin
                data0 = source_index[7:0];
            end
            if ((source_index & 7'h7f) == 7'h09) begin
                data1 = 8'hb8;
            end else begin
                data1 = ~source_index[7:0];
            end
        end
    end

    always @(posedge byte_clk) begin
        if (trace_wr_en) begin
            if (trace_wr_addr !== expected_addr[8:0]) begin
                $display("FAIL trace address expected=%0d got=%0d at %0t",
                         expected_addr, trace_wr_addr, $time);
                errors = errors + 1;
            end
            expected_addr = expected_addr + 1;
            write_count = write_count + 1;
        end
    end

    initial begin
        repeat (4) @(posedge sys_clk);
        sys_reset = 1'b0;
        reset_n = 1'b1;
        repeat (5) @(posedge sys_clk);

        check(release_hold === 1'b1,
              "POR must enter release hold");
        check(clk_term_en === 1'b0,
              "clock termination must be off during POR hold");
        check(data_term_en === 1'b0,
              "data termination must be off during POR hold");
        sys_addr = 8'h28;
        #1;
        check(sys_rdata == 8'h04,
              "POR release status must be 0x04");

        @(negedge sys_clk);
        ctrl_lp_clk = 2'b01;
        ctrl_lp_data0 = 2'b01;
        repeat (4) @(posedge sys_clk);
        @(negedge sys_clk);
        ctrl_lp_clk = 2'b00;
        ctrl_lp_data0 = 2'b00;
        repeat (4) @(posedge sys_clk);
        #1;
        check(!clk_term_en && !data_term_en,
              "POR hold must block automatic LP entry");
        check(hs_entry_count == 16'd0,
              "POR hold must block HS entry counter updates");

        ctrl_lp_clk = 2'b11;
        ctrl_lp_data0 = 2'b11;
        pulse_arm();
        #1;
        check(!release_hold && !clk_term_en && !data_term_en,
              "arm must leave POR hold in LP input mode");
        repeat (4) @(posedge sys_clk);
        @(negedge sys_clk);
        ctrl_lp_clk = 2'b01;
        repeat (4) @(posedge sys_clk);
        @(negedge sys_clk);
        ctrl_lp_clk = 2'b00;
        response_cycles = 0;
        while (!clk_term_en && (response_cycles < 4)) begin
            @(posedge sys_clk);
            #1;
            response_cycles = response_cycles + 1;
        end
        check(clk_term_en === 1'b1,
              "clock LP entry did not enable termination");
        check(response_cycles <= 3,
              "clock termination response exceeded synchronized budget");
        check(data_term_en === 1'b0,
              "clock entry must not enable data termination");

        @(negedge sys_clk);
        ctrl_lp_data0 = 2'b01;
        repeat (4) @(posedge sys_clk);
        @(negedge sys_clk);
        ctrl_lp_data0 = 2'b00;
        response_cycles = 0;
        while (!data_hs_en_ctrl && (response_cycles < 4)) begin
            @(posedge sys_clk);
            #1;
            response_cycles = response_cycles + 1;
        end
        check(data_hs_en_ctrl === 1'b1,
              "data LP entry did not enable HS receive");
        check(data_term_en === 1'b1,
              "data term and data_hs_en must assert together");
        check(response_cycles <= 3,
              "data HS enable response exceeded synchronized budget");
        @(posedge sys_clk);
        #1;
        check(hs_entry_count == 16'd1,
              "HS entry counter must increment once");

        ctrl_lp_clk = 2'b11;
        ctrl_lp_data0 = 2'b11;
        repeat (5) @(posedge sys_clk);
        check(clk_term_en && data_term_en,
              "probe must hold termination until explicit re-arm");

        pulse_release();
        #1;
        check(release_hold && !clk_term_en && !data_term_en,
              "release must force and hold both terminations off");
        ctrl_lp_clk = 2'b01;
        ctrl_lp_data0 = 2'b01;
        repeat (4) @(posedge sys_clk);
        ctrl_lp_clk = 2'b00;
        ctrl_lp_data0 = 2'b00;
        repeat (4) @(posedge sys_clk);
        #1;
        check(release_hold && !clk_term_en && !data_term_en,
              "release hold must block repeated automatic LP entry");
        check(hs_entry_count == 16'd1,
              "release hold must block HS entry counter updates");

        pulse_arm();
        #1;
        check(!release_hold && !clk_term_en && !data_term_en,
              "arm must clear release hold and release termination");
        pulse_force();
        #1;
        check(!release_hold && clk_term_en && data_term_en,
              "force command must clear hold and enable both HS paths");
        pulse_release();
        #1;
        check(release_hold && !clk_term_en && !data_term_en,
              "release after force must disable both HS paths");
        pulse_clear();
        #1;
        check(!release_hold && !clk_term_en && !data_term_en,
              "clear must clear release hold and return to LP input mode");

        @(negedge byte_clk);
        monitor_hs = 1'b1;
        while (!capture_done) begin
            @(posedge byte_clk);
            if (source_index > 600) begin
                $display("FAIL capture timeout");
                errors = errors + 1;
                $finish;
            end
        end
        #1;
        check(write_count == 512, "trace must contain exactly 512 writes");
        check(expected_addr == 512, "trace addresses must cover 0 through 511");
        check(gray10_to_bin(capture_count_gray) == 10'd512,
              "capture count must freeze at 512");
        check(snapshot_toggle === 1'b1,
              "capture completion must toggle snapshot event");
        check(snapshot_hash != 32'd0,
              "capture hash must be nonzero");
        check(gray16_to_bin(b8_lane0_gray) >= 16'd7,
              "lane0 B8 counter missed injected markers");
        check(gray16_to_bin(b8_lane1_gray) >= 16'd3,
              "lane1 B8 counter missed injected markers");

        bus_write(8'h20, 8'h00);
        bus_write(8'h21, 8'h00);
        repeat (3) @(posedge sys_clk);
        first_trace_word = trace_rd_data;
        check(first_trace_word != 32'd0,
              "trace RAM address zero was not written");
        check(sys_rdata !== 8'hxx, "register read mux contains unknown data");

        sys_addr = 8'h00;
        #1;
        check(sys_rdata == 8'hd5, "probe ID register mismatch");
        sys_addr = 8'h01;
        #1;
        check(sys_rdata == 8'h22, "probe version register mismatch");
        bus_write(8'h02, 8'h10);
        #1;
        check(release_toggle === 1'b1,
              "control bit4 must toggle the release request");
        pulse_release();
        #1;
        sys_addr = 8'h28;
        #1;
        check(sys_rdata == 8'h04,
              "release status must report hold with termination off");
        pulse_arm();
        #1;
        check(sys_rdata == 8'h00,
              "arm must clear the release status register");
        sys_addr = 8'h08;
        #1;
        check(sys_rdata == 8'h56, "byte count little-endian mapping mismatch");

        burst_length = 7'd8;
        @(negedge sys_clk);
        burst_start = 1'b1;
        @(negedge sys_clk);
        burst_start = 1'b0;
        repeat (4) @(posedge sys_clk);
        check(burst_valid === 1'b1,
              "trace burst did not become valid after RAM priming");
        check(burst_data == first_trace_word[7:0],
              "burst byte0 mismatch");

        repeat (4) begin
            @(negedge sys_clk);
            burst_take = 1'b1;
            @(negedge sys_clk);
            burst_take = 1'b0;
            repeat (2) @(posedge sys_clk);
        end
        repeat (2) @(posedge sys_clk);
        second_trace_word = trace_rd_data;
        check(trace_rd_addr == 9'd1,
              "four burst bytes must advance one trace word");
        check(second_trace_word != first_trace_word,
              "consecutive trace words unexpectedly match");

        if (errors == 0) begin
            $display("PASS tb_pb_p4_dsi_rx_probe_core_20260721");
        end else begin
            $display("FAIL tb_pb_p4_dsi_rx_probe_core_20260721 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

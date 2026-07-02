`timescale 1ns/1ps

module tb_la_codec_candidate_selector;
    localparam integer CANDIDATES = 4;
    localparam integer COST_WIDTH = 16;
    localparam integer META_WIDTH = 32;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg in_valid = 1'b0;
    reg [CANDIDATES-1:0] cand_valid = {CANDIDATES{1'b0}};
    reg [CANDIDATES-1:0] cand_realtime_ok = {CANDIDATES{1'b0}};
    reg [CANDIDATES*COST_WIDTH-1:0] cand_cost_flat = {(CANDIDATES*COST_WIDTH){1'b0}};
    reg [CANDIDATES*META_WIDTH-1:0] cand_meta_flat = {(CANDIDATES*META_WIDTH){1'b0}};

    wire decision_valid;
    wire select_valid;
    wire [1:0] select_id;
    wire [CANDIDATES-1:0] select_onehot;
    wire [COST_WIDTH-1:0] select_cost;
    wire [META_WIDTH-1:0] select_meta;
    wire overflow_required;
    integer timeout;

    la_codec_candidate_selector #(
        .CANDIDATES(CANDIDATES),
        .COST_WIDTH(COST_WIDTH),
        .META_WIDTH(META_WIDTH)
    ) dut (
        .clk(clk),
        .reset(reset),
        .in_valid(in_valid),
        .cand_valid(cand_valid),
        .cand_realtime_ok(cand_realtime_ok),
        .cand_cost_flat(cand_cost_flat),
        .cand_meta_flat(cand_meta_flat),
        .decision_valid(decision_valid),
        .select_valid(select_valid),
        .select_id(select_id),
        .select_onehot(select_onehot),
        .select_cost(select_cost),
        .select_meta(select_meta),
        .overflow_required(overflow_required)
    );

    always #4 clk = ~clk;

    task clear_candidates;
        begin
            cand_valid = {CANDIDATES{1'b0}};
            cand_realtime_ok = {CANDIDATES{1'b0}};
            cand_cost_flat = {(CANDIDATES*COST_WIDTH){1'b0}};
            cand_meta_flat = {(CANDIDATES*META_WIDTH){1'b0}};
        end
    endtask

    task set_candidate;
        input integer idx;
        input integer valid;
        input integer realtime_ok;
        input [COST_WIDTH-1:0] cost;
        input [META_WIDTH-1:0] meta;
        begin
            cand_valid[idx] = valid != 0;
            cand_realtime_ok[idx] = realtime_ok != 0;
            cand_cost_flat[idx*COST_WIDTH +: COST_WIDTH] = cost;
            cand_meta_flat[idx*META_WIDTH +: META_WIDTH] = meta;
        end
    endtask

    task apply_case;
        input [255:0] name;
        input integer expect_decision;
        input integer expect_select;
        input integer expect_overflow;
        input [1:0] expect_id;
        input [CANDIDATES-1:0] expect_onehot;
        input [COST_WIDTH-1:0] expect_cost;
        input [META_WIDTH-1:0] expect_meta;
        begin
            @(negedge clk);
            in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0;

            timeout = 0;
            while (!decision_valid && (timeout < 8)) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (timeout >= 8) begin
                $display("FAIL %0s timeout", name);
                $finish(1);
            end

            #1;
            if ((decision_valid !== (expect_decision != 0)) ||
                (select_valid !== (expect_select != 0)) ||
                (overflow_required !== (expect_overflow != 0))) begin
                $display("FAIL %0s valid select overflow got=%0d/%0d/%0d expected=%0d/%0d/%0d",
                    name, decision_valid, select_valid, overflow_required,
                    expect_decision, expect_select, expect_overflow);
                $finish(1);
            end

            if (expect_select &&
                ((select_id !== expect_id) ||
                 (select_onehot !== expect_onehot) ||
                 (select_cost !== expect_cost) ||
                 (select_meta !== expect_meta))) begin
                $display("FAIL %0s select id=%0d onehot=0x%0x cost=%0d meta=0x%08x expected id=%0d onehot=0x%0x cost=%0d meta=0x%08x",
                    name, select_id, select_onehot, select_cost, select_meta,
                    expect_id, expect_onehot, expect_cost, expect_meta);
                $finish(1);
            end

            clear_candidates();
            @(posedge clk);
            #1;
            if (decision_valid || select_valid || overflow_required) begin
                $display("FAIL %0s idle did not clear decision=%0d select=%0d overflow=%0d",
                    name, decision_valid, select_valid, overflow_required);
                $finish(1);
            end

            $display("PASS %0s", name);
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/codec_candidate_selector/tb_la_codec_candidate_selector.vcd");
        $dumpvars(0, tb_la_codec_candidate_selector);
`endif

        clear_candidates();
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        clear_candidates();
        apply_case("no_valid_requires_overflow", 1, 0, 1, 2'd0, 4'b0000, 16'd0, 32'd0);

        clear_candidates();
        set_candidate(2, 1, 1, 16'd12, 32'hc0020001);
        apply_case("single_candidate", 1, 1, 0, 2'd2, 4'b0100, 16'd12, 32'hc0020001);

        clear_candidates();
        set_candidate(0, 1, 1, 16'd40, 32'hc0000000);
        set_candidate(1, 1, 1, 16'd9, 32'hc0010000);
        set_candidate(2, 1, 1, 16'd11, 32'hc0020000);
        apply_case("cheapest_candidate", 1, 1, 0, 2'd1, 4'b0010, 16'd9, 32'hc0010000);

        clear_candidates();
        set_candidate(0, 1, 0, 16'd1, 32'hbad00000);
        set_candidate(3, 1, 1, 16'd5, 32'hc0030000);
        apply_case("ignore_not_realtime", 1, 1, 0, 2'd3, 4'b1000, 16'd5, 32'hc0030000);

        clear_candidates();
        set_candidate(0, 1, 1, 16'd8, 32'hc0000008);
        set_candidate(2, 1, 1, 16'd8, 32'hc0020008);
        apply_case("tie_breaks_low_id", 1, 1, 0, 2'd0, 4'b0001, 16'd8, 32'hc0000008);

        clear_candidates();
        set_candidate(0, 1, 0, 16'd1, 32'hbad00000);
        set_candidate(1, 1, 0, 16'd2, 32'hbad00001);
        apply_case("valid_but_not_realtime_overflows", 1, 0, 1, 2'd0, 4'b0000, 16'd0, 32'd0);

        $display("PASS tb_la_codec_candidate_selector");
        $finish;
    end
endmodule

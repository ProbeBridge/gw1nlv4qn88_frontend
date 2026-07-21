`timescale 1ns / 1ps

module tb_pb_iodelay_dynamic_ctrl_2lane_20260721;
    reg clk;
    reg reset;
    reg apply_allowed;
    reg request_toggle;
    reg [6:0] target0;
    reg [6:0] target1;
    wire busy;
    wire ack_toggle;
    wire reject_toggle;
    wire [6:0] applied0;
    wire [6:0] applied1;
    wire [1:0] sdtap;
    wire [1:0] setn;
    wire [1:0] value;

    integer errors;
    integer falls0;
    integer falls1;
    reg saw_static_reload;

    pb_iodelay_dynamic_ctrl_2lane_20260721 dut (
        .clk(clk),
        .reset(reset),
        .apply_allowed(apply_allowed),
        .request_toggle(request_toggle),
        .target0(target0),
        .target1(target1),
        .busy(busy),
        .ack_toggle(ack_toggle),
        .reject_toggle(reject_toggle),
        .applied0(applied0),
        .applied1(applied1),
        .sdtap(sdtap),
        .setn(setn),
        .value(value)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;

    always @(negedge value[0]) begin
        if (sdtap[0]) falls0 = falls0 + 1;
    end

    always @(negedge value[1]) begin
        if (sdtap[1]) falls1 = falls1 + 1;
    end

    always @(posedge clk) begin
        if (busy && (sdtap == 2'b00)) begin
            saw_static_reload = 1'b1;
        end
        if (setn !== 2'b00) begin
            $display("FAIL SETN must select increment, got %b", setn);
            errors = errors + 1;
        end
    end

    task check_equal7;
        input [127:0] name;
        input [6:0] got;
        input [6:0] expected;
        begin
            if (got !== expected) begin
                $display("FAIL %0s got=%0d expected=%0d", name, got,
                         expected);
                errors = errors + 1;
            end
        end
    endtask

    task apply_and_check;
        input [6:0] requested0;
        input [6:0] requested1;
        integer before0;
        integer before1;
        integer guard;
        reg expected_ack;
        begin
            before0 = falls0;
            before1 = falls1;
            saw_static_reload = 1'b0;
            @(negedge clk);
            target0 = requested0;
            target1 = requested1;
            expected_ack = ~request_toggle;
            request_toggle = expected_ack;

            guard = 0;
            while (!busy && (guard < 20)) begin
                @(posedge clk);
                #1;
                guard = guard + 1;
            end
            if (!busy) begin
                $display("FAIL request was not accepted");
                errors = errors + 1;
            end

            guard = 0;
            while (busy && (guard < 1000)) begin
                @(posedge clk);
                #1;
                guard = guard + 1;
            end
            if (busy) begin
                $display("FAIL request timed out targets=%0d/%0d",
                         requested0, requested1);
                errors = errors + 1;
            end
            if (ack_toggle !== expected_ack) begin
                $display("FAIL ack got=%b expected=%b", ack_toggle,
                         expected_ack);
                errors = errors + 1;
            end
            if (!saw_static_reload) begin
                $display("FAIL request omitted static tap-zero reload");
                errors = errors + 1;
            end
            check_equal7("applied0", applied0, requested0);
            check_equal7("applied1", applied1, requested1);
            if ((falls0 - before0) != requested0) begin
                $display("FAIL lane0 falling pulses got=%0d expected=%0d",
                         falls0 - before0, requested0);
                errors = errors + 1;
            end
            if ((falls1 - before1) != requested1) begin
                $display("FAIL lane1 falling pulses got=%0d expected=%0d",
                         falls1 - before1, requested1);
                errors = errors + 1;
            end
            if ((sdtap !== 2'b11) || (value !== 2'b11)) begin
                $display("FAIL controls not idle sdtap=%b value=%b",
                         sdtap, value);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        falls0 = 0;
        falls1 = 0;
        saw_static_reload = 1'b0;
        reset = 1'b1;
        apply_allowed = 1'b0;
        request_toggle = 1'b0;
        target0 = 7'd0;
        target1 = 7'd0;

        repeat (3) @(posedge clk);
        #1;
        if ((sdtap !== 2'b00) || (applied0 !== 7'd0) ||
            (applied1 !== 7'd0)) begin
            $display("FAIL reset outputs");
            errors = errors + 1;
        end
        reset = 1'b0;
        apply_allowed = 1'b1;

        apply_and_check(7'd3, 7'd5);
        apply_and_check(7'd0, 7'd127);
        apply_and_check(7'd127, 7'd1);

        begin : reject_test
            reg old_ack;
            reg old_reject;
            old_ack = ack_toggle;
            old_reject = reject_toggle;
            apply_allowed = 1'b0;
            @(negedge clk);
            target0 = 7'd7;
            target1 = 7'd9;
            request_toggle = ~request_toggle;
            repeat (5) begin
                @(posedge clk);
                #1;
            end
            if (busy || (ack_toggle !== old_ack) ||
                (reject_toggle === old_reject)) begin
                $display("FAIL unsafe request was not rejected cleanly");
                errors = errors + 1;
            end
            check_equal7("rejected applied0", applied0, 7'd127);
            check_equal7("rejected applied1", applied1, 7'd1);
        end

        if (errors == 0) begin
            $display("PASS tb_pb_iodelay_dynamic_ctrl_2lane_20260721");
        end else begin
            $display("FAIL tb_pb_iodelay_dynamic_ctrl_2lane_20260721 errors=%0d",
                     errors);
        end
        $finish;
    end
endmodule

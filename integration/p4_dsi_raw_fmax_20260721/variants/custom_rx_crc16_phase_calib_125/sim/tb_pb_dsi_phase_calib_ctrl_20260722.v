`timescale 1ns / 1ps

module tb_pb_dsi_phase_calib_ctrl_20260722;
    reg calib_clk = 1'b0;
    reg byte_clk = 1'b0;
    reg byte_clk_run = 1'b0;
    reg reset_n = 1'b0;
    reg [1:0] phase_target = 2'd0;
    wire calib_ides;
    wire phase_ready;
    wire phase_busy;
    wire calib_active;
    wire aligner_hold;
    wire [1:0] phase_applied;

    integer errors = 0;
    integer guard;
    integer calib_rises;
    integer calib_high_cycles;
    integer phase_index;

    always #10 calib_clk = ~calib_clk;

    always #5 begin
        if (byte_clk_run)
            byte_clk = ~byte_clk;
        else
            byte_clk = 1'b0;
    end

    always @(posedge calib_ides)
        calib_rises = calib_rises + 1;

    always @(posedge calib_clk) begin
        #1;
        if (calib_ides)
            calib_high_cycles = calib_high_cycles + 1;
        if (!phase_ready && !aligner_hold) begin
            $display("FAIL aligner released before phase ready at %0t", $time);
            errors = errors + 1;
        end
        if (phase_ready && phase_busy) begin
            $display("FAIL ready and busy asserted together at %0t", $time);
            errors = errors + 1;
        end
    end

    pb_dsi_phase_calib_ctrl_20260722 u_dut (
        .calib_clk(calib_clk),
        .byte_clk(byte_clk),
        .reset_n(reset_n),
        .phase_target_async(phase_target),
        .calib_ides(calib_ides),
        .phase_ready(phase_ready),
        .phase_busy(phase_busy),
        .calib_active(calib_active),
        .aligner_hold(aligner_hold),
        .phase_applied(phase_applied)
    );

    task run_phase;
        input [1:0] requested_phase;
        begin
            byte_clk_run = 1'b0;
            reset_n = 1'b0;
            phase_target = requested_phase;
            calib_rises = 0;
            calib_high_cycles = 0;
            #20;
            if (phase_ready || phase_busy || calib_ides ||
                phase_applied != 2'd0 || !aligner_hold) begin
                $display("FAIL phase %0d reset state", requested_phase);
                errors = errors + 1;
            end

            reset_n = 1'b1;
            #40;
            if (phase_ready || !phase_busy) begin
                $display("FAIL phase %0d advanced without byte clock",
                         requested_phase);
                errors = errors + 1;
            end

            byte_clk_run = 1'b1;
            guard = 0;
            while (!phase_ready && guard < 200) begin
                @(posedge calib_clk);
                #1 guard = guard + 1;
            end
            if (!phase_ready || phase_applied != requested_phase ||
                calib_rises != requested_phase ||
                calib_high_cycles != (requested_phase * 16)) begin
                $display("FAIL phase %0d ready=%b applied=%0d rises=%0d high=%0d",
                         requested_phase, phase_ready, phase_applied,
                         calib_rises, calib_high_cycles);
                errors = errors + 1;
            end
            if (phase_busy || calib_active || aligner_hold || calib_ides) begin
                $display("FAIL phase %0d final status", requested_phase);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        for (phase_index = 0; phase_index < 4; phase_index = phase_index + 1)
            run_phase(phase_index[1:0]);

        // Abort during a pulse, then prove that the next session starts from
        // phase zero and replays exactly the newly requested phase.
        byte_clk_run = 1'b0;
        reset_n = 1'b0;
        phase_target = 2'd3;
        #20 reset_n = 1'b1;
        byte_clk_run = 1'b1;
        wait (calib_ides);
        #1 reset_n = 1'b0;
        #1;
        if (calib_ides || phase_ready || phase_applied != 2'd0 ||
            !aligner_hold) begin
            $display("FAIL abort did not restore reset state");
            errors = errors + 1;
        end
        run_phase(2'd1);

        if (errors == 0)
            $display("PASS tb_pb_dsi_phase_calib_ctrl_20260722");
        else
            $display("FAIL tb_pb_dsi_phase_calib_ctrl_20260722 errors=%0d",
                     errors);
        $finish;
    end
endmodule

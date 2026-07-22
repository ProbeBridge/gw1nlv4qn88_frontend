`timescale 1ns / 1ps

module tb_pb_mipi_rx_phase_restart_20260722;
    localparam [7:0] SYNC_BYTE = 8'hb8;

    GSR GSR (.GSRI(1'b1));

    reg ctrl_clk = 1'b0;
    reg reset = 1'b1;
    reg release_hold = 1'b1;
    reg apply_allowed = 1'b1;
    reg request_toggle = 1'b0;
    reg [6:0] target0 = 7'd3;
    reg [6:0] target1 = 7'd5;
    reg [6:0] target_clock = 7'd7;
    wire busy;
    wire ack_toggle;
    wire reject_toggle;
    wire [6:0] applied0;
    wire [6:0] applied1;
    wire [6:0] applied_clock;
    wire [2:0] delay_sdtap;
    wire [2:0] delay_setn;
    wire [2:0] delay_value;

    reg hs_clock_run = 1'b0;
    reg hs_clk_p = 1'b0;
    wire hs_clk_n = ~hs_clk_p;
    reg hs_data0_p = 1'b0;
    reg hs_data1_p = 1'b0;
    wire hs_data0_n = ~hs_data0_p;
    wire hs_data1_n = ~hs_data1_p;
    reg data_hs_en = 1'b0;
    reg [1:0] phase_target = 2'd0;
    wire receiver_reset_n = !reset && !busy && !release_hold;
    wire byte_clk;
    wire [7:0] data0;
    wire [7:0] data1;
    wire [2:0] delay_flag;
    wire [3:0] ready;
    wire [1:0] phase_applied;
    wire phase_ready;
    wire phase_busy;
    wire phase_calib_active;
    wire phase_aligner_hold;
    tri [1:0] lp_clk;
    tri [1:0] lp_data0;
    tri [1:0] lp_data1;

    integer errors = 0;
    integer serial_bit = 0;
    integer session_index;
    integer guard;
    integer locked_words;
    integer byte_edges;
    integer calib_rises_session;
    realtime last_byte_edge = -1.0;

    always #10 ctrl_clk = ~ctrl_clk;
    always #1 begin
        if (hs_clock_run)
            hs_clk_p = ~hs_clk_p;
        else
            hs_clk_p = 1'b0;
    end

    // Repeated sync bytes let each restart begin at a different raw bit phase.
    always @(posedge hs_clk_p or negedge hs_clk_p) begin
        if (hs_clock_run) begin
            serial_bit <= (serial_bit + 1) & 7;
            hs_data0_p <= SYNC_BYTE[(serial_bit + 1) & 7];
            hs_data1_p <= SYNC_BYTE[(serial_bit + 1) & 7];
        end
    end

    pb_iodelay_dynamic_ctrl_3ch_20260722 u_delay_ctrl (
        .clk(ctrl_clk), .reset(reset), .apply_allowed(apply_allowed),
        .request_toggle(request_toggle), .target0(target0),
        .target1(target1), .target_clock(target_clock), .busy(busy),
        .ack_toggle(ack_toggle), .reject_toggle(reject_toggle),
        .applied0(applied0), .applied1(applied1),
        .applied_clock(applied_clock), .sdtap(delay_sdtap),
        .setn(delay_setn), .value(delay_value)
    );

    always @(posedge u_rx.calib_ides)
        calib_rises_session = calib_rises_session + 1;

    pb_mipi_rx_tlvds_2lane_phase_calib_20260722 u_rx (
        .reset_n(receiver_reset_n),
        .calib_clk(ctrl_clk),
        .delay_sdtap(delay_sdtap), .delay_setn(delay_setn),
        .delay_value(delay_value), .delay_flag(delay_flag),
        .phase_target(phase_target), .phase_applied(phase_applied),
        .phase_ready(phase_ready), .phase_busy(phase_busy),
        .phase_calib_active(phase_calib_active),
        .phase_aligner_hold(phase_aligner_hold),
        .HS_CLK_P(hs_clk_p), .HS_CLK_N(hs_clk_n),
        .clk_byte_out(byte_clk),
        .HS_DATA1_P(hs_data1_p), .HS_DATA1_N(hs_data1_n),
        .data_out1(data1),
        .HS_DATA0_P(hs_data0_p), .HS_DATA0_N(hs_data0_n),
        .data_out0(data0),
        .LP_CLK(lp_clk), .lp_clk_out(),
        .lp_clk_in(2'b00), .lp_clk_dir(1'b0),
        .LP_DATA1(lp_data1), .lp_data1_out(),
        .lp_data1_in(2'b00), .lp_data1_dir(1'b0),
        .LP_DATA0(lp_data0), .lp_data0_out(),
        .lp_data0_in(2'b00), .lp_data0_dir(1'b0),
        .clk_hs_en(!release_hold), .data_hs_en(data_hs_en),
        .clk_term_en(!release_hold), .data_term_en(data_hs_en),
        .ready(ready)
    );

    always @(posedge byte_clk) begin
        last_byte_edge = $realtime;
        byte_edges = byte_edges + 1;
        // Gowin's CLKDIV model can emit a delta-cycle posedge at time zero
        // before the asynchronous reset blocks have settled.
        if ($time > 0 && !receiver_reset_n &&
            u_rx.align_enable !== 1'b0) begin
            $display("FAIL align enable high during chain reset at %0t", $time);
            errors = errors + 1;
        end
        if (u_rx.align_enable && !data_hs_en) begin
            $display("FAIL align enable high without data HS at %0t", $time);
            errors = errors + 1;
        end
        if (u_rx.align_enable && !phase_ready) begin
            $display("FAIL align enable high before phase ready at %0t", $time);
            errors = errors + 1;
        end
    end

    always @(posedge ctrl_clk) begin
        if (u_rx.u_byte_clock_divider.CALIB !== 1'b0 ||
            u_rx.u_hs_data0_ides8.CALIB !== u_rx.calib_ides ||
            u_rx.u_hs_data1_ides8.CALIB !== u_rx.calib_ides) begin
            $display("FAIL IDES-only CALIB topology at %0t", $time);
            errors = errors + 1;
        end
        if (!receiver_reset_n &&
            u_rx.hs_clock_gate_disable !== 1'b1) begin
            $display("FAIL clock gate open during chain reset at %0t", $time);
            errors = errors + 1;
        end
        if ((delay_sdtap != 3'b111 || delay_value != 3'b111) &&
            receiver_reset_n) begin
            $display("FAIL delay programming without chain reset at %0t", $time);
            errors = errors + 1;
        end
    end

    task apply_once;
        reg expected_ack;
        begin
            expected_ack = ~request_toggle;
            @(negedge ctrl_clk);
            request_toggle = expected_ack;
            guard = 0;
            while (!busy && guard < 20) begin
                @(posedge ctrl_clk);
                #1 guard = guard + 1;
            end
            while (busy && guard < 1000) begin
                if (receiver_reset_n !== 1'b0) begin
                    $display("FAIL receiver released during apply");
                    errors = errors + 1;
                end
                @(posedge ctrl_clk);
                #1 guard = guard + 1;
            end
            if (busy || ack_toggle !== expected_ack ||
                applied0 !== target0 || applied1 !== target1 ||
                applied_clock !== target_clock) begin
                $display("FAIL apply result ack=%b taps=%0d/%0d/%0d",
                         ack_toggle, applied0, applied1, applied_clock);
                errors = errors + 1;
            end
            if (receiver_reset_n !== 1'b0) begin
                $display("FAIL release hold did not retain reset after apply");
                errors = errors + 1;
            end
        end
    endtask

    task run_session;
        input integer stop_phase;
        begin
            data_hs_en = 1'b0;
            calib_rises_session = 0;
            serial_bit = stop_phase & 7;
            hs_data0_p = SYNC_BYTE[serial_bit];
            hs_data1_p = SYNC_BYTE[serial_bit];

            @(negedge ctrl_clk);
            release_hold = 1'b0;
            #1;
            if (receiver_reset_n !== 1'b1 ||
                u_rx.hs_clock_gate_disable !== 1'b0) begin
                $display("FAIL session %0d did not release cleanly", stop_phase);
                errors = errors + 1;
            end

            hs_clock_run = 1'b1;
            repeat (20) @(posedge hs_clk_p);
            #(0.11 * (stop_phase + 1));
            data_hs_en = 1'b1;
            #0.01;
            if (u_rx.align_enable !== 1'b0 ||
                phase_aligner_hold !== 1'b1) begin
                $display("FAIL session %0d aligner released during phase replay",
                         stop_phase);
                errors = errors + 1;
            end

            guard = 0;
            while (!phase_ready && guard < 1000) begin
                @(posedge byte_clk);
                #1 guard = guard + 1;
            end
            if (!phase_ready || phase_busy || phase_calib_active ||
                phase_aligner_hold || phase_applied !== phase_target ||
                calib_rises_session != phase_target) begin
                $display("FAIL session %0d phase target=%0d applied=%0d rises=%0d ready=%b",
                         stop_phase, phase_target, phase_applied,
                         calib_rises_session, phase_ready);
                errors = errors + 1;
            end
            if (u_rx.align_enable !== 1'b1) begin
                $display("FAIL session %0d aligner did not release", stop_phase);
                errors = errors + 1;
            end

            guard = 0;
            while (!ready[0] && guard < 100) begin
                @(posedge byte_clk);
                #1 guard = guard + 1;
            end
            if (!ready[0]) begin
                $display("FAIL session %0d never locked", stop_phase);
                errors = errors + 1;
            end

            locked_words = 0;
            repeat (12) begin
                @(posedge byte_clk);
                #1;
                if (ready[0]) begin
                    locked_words = locked_words + 1;
                    if (data0 !== SYNC_BYTE || data1 !== SYNC_BYTE) begin
                        $display("FAIL session %0d aligned=%02x/%02x",
                                 stop_phase, data0, data1);
                        errors = errors + 1;
                    end
                end
            end
            if (locked_words < 8) begin
                $display("FAIL session %0d too few locked words=%0d",
                         stop_phase, locked_words);
                errors = errors + 1;
            end

            #(0.09 * (stop_phase + 1));
            release_hold = 1'b1;
            #0.01;
            if (receiver_reset_n !== 1'b0 ||
                u_rx.hs_clock_gate_disable !== 1'b1) begin
                $display("FAIL session %0d stop did not assert reset/gate",
                         stop_phase);
                errors = errors + 1;
            end
            data_hs_en = 1'b0;
            #0.01;
            if (u_rx.align_enable !== 1'b0 || ready[0] !== 1'b0 ||
                phase_ready !== 1'b0 || phase_applied !== 2'd0 ||
                phase_aligner_hold !== 1'b1) begin
                $display("FAIL session %0d aligner did not clear", stop_phase);
                errors = errors + 1;
            end

            // Keep the forwarded clock alive long enough for DHCEN's
            // negative-edge enable pipeline, then stop at a varied phase.
            repeat (8 + stop_phase) @(negedge hs_clk_p);
            hs_clock_run = 1'b0;
            repeat (3) @(posedge ctrl_clk);
            if (applied0 !== target0 || applied1 !== target1 ||
                applied_clock !== target_clock) begin
                $display("FAIL taps changed across session %0d", stop_phase);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        byte_edges = 0;
        repeat (3) @(posedge ctrl_clk);
        #1 reset = 1'b0;
        apply_once();

        for (session_index = 0; session_index < 16;
             session_index = session_index + 1) begin
            phase_target = session_index[1:0];
            repeat (2) @(posedge ctrl_clk);
            run_session(session_index & 7);
        end

        if (byte_edges < 100) begin
            $display("FAIL insufficient byte edges=%0d", byte_edges);
            errors = errors + 1;
        end
        if (reject_toggle !== 1'b0) begin
            $display("FAIL unexpected delay reject toggle");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_pb_mipi_rx_phase_restart_20260722 sessions=16");
        else
            $display("FAIL tb_pb_mipi_rx_phase_restart_20260722 errors=%0d",
                     errors);
        $finish;
    end
endmodule

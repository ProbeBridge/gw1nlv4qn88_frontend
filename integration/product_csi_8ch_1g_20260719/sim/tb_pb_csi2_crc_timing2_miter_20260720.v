`timescale 1ns / 1ps

module tb_pb_csi2_crc_timing2_miter_20260720;
    localparam integer PAYLOAD_BYTES = 128;
    localparam integer LINES_PER_FRAME = 3;
    localparam integer RANDOM_CASES = 10000;

    reg byteclk = 1'b0;
    always #4 byteclk = ~byteclk;

    reg reset_n = 1'b0;
    reg start = 1'b0;
    reg [15:0] payload_word = 16'd0;
    reg payload_valid = 1'b0;
    integer source_mode = 0;
    integer source_sequence = 0;

    wire ref_payload_ready;
    wire ref_payload_line_start;
    wire ref_payload_underflow;
    wire ref_busy;
    wire ref_frame_done;
    wire [15:0] ref_frame_number;
    wire [9:0] ref_line_number;
    wire [4:0] ref_state_dbg;
    wire ref_hs_clk_en;
    wire ref_hs_data_en;
    wire [7:0] ref_hs_clk_data;
    wire [7:0] ref_hs_data0;
    wire [7:0] ref_hs_data1;
    wire [1:0] ref_lp_clk_out;
    wire [1:0] ref_lp_data_out;

    wire new_payload_ready;
    wire new_payload_line_start;
    wire new_payload_underflow;
    wire new_busy;
    wire new_frame_done;
    wire [15:0] new_frame_number;
    wire [9:0] new_line_number;
    wire [4:0] new_state_dbg;
    wire new_hs_clk_en;
    wire new_hs_data_en;
    wire [7:0] new_hs_clk_data;
    wire [7:0] new_hs_data0;
    wire [7:0] new_hs_data1;
    wire [1:0] new_lp_clk_out;
    wire [1:0] new_lp_data_out;

    pb_csi2_custom_packet_dphy_2lane #(
        .PAYLOAD_BYTES(PAYLOAD_BYTES),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(2),
        .HS_PREP_CYCLES(2),
        .HS_ZERO_CYCLES(3),
        .CLK_PREP_CYCLES(2),
        .CLK_ZERO_CYCLES(3),
        .HS_TRAIL_CYCLES(3),
        .HS_EXIT_CYCLES(3)
    ) u_ref (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(ref_payload_ready),
        .payload_line_start(ref_payload_line_start),
        .payload_underflow(ref_payload_underflow),
        .busy(ref_busy),
        .frame_done(ref_frame_done),
        .frame_number(ref_frame_number),
        .line_number(ref_line_number),
        .state_dbg(ref_state_dbg),
        .hs_clk_en(ref_hs_clk_en),
        .hs_data_en(ref_hs_data_en),
        .hs_clk_data(ref_hs_clk_data),
        .hs_data0(ref_hs_data0),
        .hs_data1(ref_hs_data1),
        .lp_clk_out(ref_lp_clk_out),
        .lp_data_out(ref_lp_data_out)
    );

    pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
        .PAYLOAD_BYTES(PAYLOAD_BYTES),
        .LINES_PER_FRAME(LINES_PER_FRAME),
        .LPX_CYCLES(2),
        .HS_PREP_CYCLES(2),
        .HS_ZERO_CYCLES(3),
        .CLK_PREP_CYCLES(2),
        .CLK_ZERO_CYCLES(3),
        .HS_TRAIL_CYCLES(3),
        .HS_EXIT_CYCLES(3)
    ) u_new (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start),
        .packet_gap_cycles(8'd0),
        .payload_word(payload_word),
        .payload_valid(payload_valid),
        .payload_ready(new_payload_ready),
        .payload_line_start(new_payload_line_start),
        .payload_underflow(new_payload_underflow),
        .busy(new_busy),
        .frame_done(new_frame_done),
        .frame_number(new_frame_number),
        .line_number(new_line_number),
        .state_dbg(new_state_dbg),
        .hs_clk_en(new_hs_clk_en),
        .hs_data_en(new_hs_data_en),
        .hs_clk_data(new_hs_clk_data),
        .hs_data0(new_hs_data0),
        .hs_data1(new_hs_data1),
        .lp_clk_out(new_lp_clk_out),
        .lp_data_out(new_lp_data_out)
    );

    // A separate candidate instance exposes the actual optimized matrix for
    // direct linear-basis and random-vector checking.
    pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720 #(
        .PAYLOAD_BYTES(2),
        .LINES_PER_FRAME(1),
        .LPX_CYCLES(2),
        .HS_PREP_CYCLES(2),
        .HS_ZERO_CYCLES(3),
        .CLK_PREP_CYCLES(2),
        .CLK_ZERO_CYCLES(3),
        .HS_TRAIL_CYCLES(3),
        .HS_EXIT_CYCLES(3)
    ) u_matrix_probe (
        .byteclk(byteclk),
        .reset_n(1'b0),
        .start(1'b0),
        .packet_gap_cycles(8'd0),
        .payload_word(16'd0),
        .payload_valid(1'b0),
        .payload_ready(),
        .payload_line_start(),
        .payload_underflow(),
        .busy(),
        .frame_done(),
        .frame_number(),
        .line_number(),
        .state_dbg(),
        .hs_clk_en(),
        .hs_data_en(),
        .hs_clk_data(),
        .hs_data0(),
        .hs_data1(),
        .lp_clk_out(),
        .lp_data_out()
    );

    function [15:0] crc16_word_ref;
        input [15:0] crc_in;
        input [15:0] word;
        reg [15:0] value;
        integer bit_index;
        begin
            value = crc_in;
            for (bit_index = 0; bit_index < 16; bit_index = bit_index + 1) begin
                if (value[0] ^ word[bit_index])
                    value = (value >> 1) ^ 16'h8408;
                else
                    value = value >> 1;
            end
            crc16_word_ref = value;
        end
    endfunction

    reg [15:0] matrix_crc;
    reg [15:0] matrix_word;
    reg [31:0] basis_vector;
    integer matrix_index;
    integer matrix_checks = 0;
    task check_matrix_vector;
        begin
            #1;
            if (u_matrix_probe.crc_next !==
                crc16_word_ref(matrix_crc, matrix_word)) begin
                $display("FAIL CRC matrix crc=%h word=%h got=%h expected=%h",
                         matrix_crc, matrix_word, u_matrix_probe.crc_next,
                         crc16_word_ref(matrix_crc, matrix_word));
                $fatal(1);
            end
            matrix_checks = matrix_checks + 1;
        end
    endtask

    task run_matrix_tests;
        begin
            force u_matrix_probe.crc = matrix_crc;
            force u_matrix_probe.payload_q = matrix_word;

            matrix_crc = 16'd0;
            matrix_word = 16'd0;
            check_matrix_vector();
            for (matrix_index = 0; matrix_index < 32;
                 matrix_index = matrix_index + 1) begin
                basis_vector = 32'd1 << matrix_index;
                matrix_crc = basis_vector[31:16];
                matrix_word = basis_vector[15:0];
                check_matrix_vector();
            end
            for (matrix_index = 0; matrix_index < RANDOM_CASES;
                 matrix_index = matrix_index + 1) begin
                matrix_crc = $urandom;
                matrix_word = $urandom;
                check_matrix_vector();
            end

            release u_matrix_probe.crc;
            release u_matrix_probe.payload_q;
            $display("TRACE CRC matrix checks=%0d basis=33 random=%0d",
                     matrix_checks, RANDOM_CASES);
        end
    endtask

    integer compared_cycles = 0;
    integer crc_cycles = 0;
    integer completed_frames = 0;
    integer payload_low_wraps = 0;
    always @(posedge byteclk) begin
        #1;
        if ({ref_payload_ready, ref_payload_line_start,
             ref_payload_underflow, ref_busy, ref_frame_done,
             ref_frame_number, ref_line_number, ref_state_dbg,
             ref_hs_clk_en, ref_hs_data_en, ref_hs_clk_data,
             ref_hs_data0, ref_hs_data1, ref_lp_clk_out,
             ref_lp_data_out} !==
            {new_payload_ready, new_payload_line_start,
             new_payload_underflow, new_busy, new_frame_done,
             new_frame_number, new_line_number, new_state_dbg,
             new_hs_clk_en, new_hs_data_en, new_hs_clk_data,
             new_hs_data0, new_hs_data1, new_lp_clk_out,
             new_lp_data_out}) begin
            $display("FAIL module output mismatch cycle=%0d ref_state=%h new_state=%h",
                     compared_cycles, u_ref.state, u_new.state);
            $display("  ref data=%h/%h crc=%h ready=%b valid=%b",
                     ref_hs_data1, ref_hs_data0, u_ref.crc,
                     ref_payload_ready, payload_valid);
            $display("  new data=%h/%h crc=%h ready=%b valid=%b",
                     new_hs_data1, new_hs_data0, u_new.crc,
                     new_payload_ready, payload_valid);
            $fatal(1);
        end
        if (u_ref.state !== u_new.state ||
            u_ref.packet_kind !== u_new.packet_kind ||
            u_ref.payload_index !== u_new.payload_index ||
            u_ref.payload_q !== u_new.payload_q ||
            u_ref.crc !== u_new.crc) begin
            $display("FAIL internal miter mismatch cycle=%0d", compared_cycles);
            $display("  state=%h/%h kind=%h/%h index=%h/%h payload=%h/%h crc=%h/%h",
                     u_ref.state, u_new.state,
                     u_ref.packet_kind, u_new.packet_kind,
                     u_ref.payload_index, u_new.payload_index,
                     u_ref.payload_q, u_new.payload_q,
                     u_ref.crc, u_new.crc);
            $fatal(1);
        end
        compared_cycles = compared_cycles + 1;
        if (u_ref.state[11])
            crc_cycles = crc_cycles + 1;
        if (u_ref.state[10] && (&u_ref.payload_index[4:0]))
            payload_low_wraps = payload_low_wraps + 1;
        if (ref_frame_done)
            completed_frames = completed_frames + 1;
    end

    // This source intentionally permits bubbles in random mode. The miter
    // checks that zero substitution and sticky underflow behavior remain exact.
    reg next_valid;
    always @(negedge byteclk) begin
        if (!reset_n) begin
            payload_valid <= 1'b0;
            payload_word <= 16'd0;
            source_sequence <= 0;
        end else if (payload_valid && !ref_payload_ready) begin
            payload_valid <= payload_valid;
            payload_word <= payload_word;
        end else begin
            if (source_mode == 0)
                next_valid = 1'b1;
            else
                next_valid = (($urandom % 4) != 0);
            payload_valid <= next_valid;
            if (next_valid) begin
                if (source_mode == 0)
                    payload_word <= 16'h4100 + source_sequence;
                else
                    payload_word <= $urandom;
                source_sequence <= source_sequence + 1;
            end
        end
    end

    task reset_pair;
        begin
            @(negedge byteclk);
            reset_n = 1'b0;
            start = 1'b0;
            repeat (4) @(posedge byteclk);
            @(negedge byteclk);
            reset_n = 1'b1;
            repeat (2) @(posedge byteclk);
        end
    endtask

    task pulse_start;
        begin
            while (ref_busy)
                @(posedge byteclk);
            @(negedge byteclk);
            start = 1'b1;
            @(negedge byteclk);
            start = 1'b0;
        end
    endtask

    task wait_for_next_frame;
        input integer old_count;
        integer timeout;
        begin
            timeout = 0;
            while (completed_frames == old_count && timeout < 3000) begin
                @(posedge byteclk);
                timeout = timeout + 1;
            end
            if (completed_frames == old_count) begin
                $display("FAIL frame timeout old_count=%0d", old_count);
                $fatal(1);
            end
        end
    endtask

    integer frame_snapshot;
    initial begin
        run_matrix_tests();

        source_mode = 0;
        reset_pair();
        frame_snapshot = completed_frames;
        pulse_start();
        wait_for_next_frame(frame_snapshot);

        source_mode = 1;
        frame_snapshot = completed_frames;
        pulse_start();
        wait_for_next_frame(frame_snapshot);

        // Abort a third frame in its RAW payload, then prove the synchronous
        // HEADER1 seed makes the following frame identical to the reference.
        pulse_start();
        while (!u_ref.state[10])
            @(posedge byteclk);
        repeat (5) @(posedge byteclk);
        reset_pair();

        source_mode = 0;
        frame_snapshot = completed_frames;
        pulse_start();
        wait_for_next_frame(frame_snapshot);
        repeat (8) @(posedge byteclk);

        if (matrix_checks != RANDOM_CASES + 33) begin
            $display("FAIL matrix check count=%0d expected=%0d",
                     matrix_checks, RANDOM_CASES + 33);
            $fatal(1);
        end
        if (completed_frames != 3 || crc_cycles != 9) begin
            $display("FAIL coverage frames=%0d crc_cycles=%0d expected=3/9",
                     completed_frames, crc_cycles);
            $fatal(1);
        end
        if (payload_low_wraps != 18) begin
            $display("FAIL payload low-wrap coverage=%0d expected=18",
                     payload_low_wraps);
            $fatal(1);
        end
        $display("PASS tb_pb_csi2_crc_timing2_miter_20260720 matrix=%0d cycles=%0d frames=%0d crc_cycles=%0d low_wraps=%0d",
                 matrix_checks, compared_cycles, completed_frames, crc_cycles,
                 payload_low_wraps);
        $finish;
    end
endmodule

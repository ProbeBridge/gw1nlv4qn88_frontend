`timescale 1ns/1ps

module tb_hb_osr8_only_probe_20260710;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg reset;
    reg clear;
    reg [1:0] osr_mode;
    reg [7:0] ides_byte;
    wire byte_valid;
    wire [7:0] byte_out;

    hb_osr_filter_pipe_20260710 #(
        .MODE_PROFILE(4)
    ) dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .osr_mode(osr_mode),
        .ides_byte(ides_byte),
        .byte_valid(byte_valid),
        .byte_out(byte_out)
    );

    reg [7:0] ref_pack;
    reg [2:0] ref_bit_count;
    reg       ref_last;
    reg [1:0] ref_mode_q;
    reg       ref_class_valid;
    reg       ref_gt4;
    reg       ref_lt4;
    reg       ref_valid;
    reg [7:0] ref_byte;
    reg       exp_valid_q;
    reg [7:0] exp_byte_q;
    integer errors;
    integer i;

    function pair_filter;
        input [1:0] p;
        input hold_value;
        begin
            if (p == 2'b00) begin
                pair_filter = 1'b0;
            end else if (p == 2'b11) begin
                pair_filter = 1'b1;
            end else begin
                pair_filter = hold_value;
            end
        end
    endfunction

    function win4_filter;
        input [3:0] w;
        reg [2:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3];
            if (ones > 3'd2) begin
                win4_filter = 1'b1;
            end else if (ones < 3'd2) begin
                win4_filter = 1'b0;
            end else begin
                win4_filter = w[3];
            end
        end
    endfunction

    function win8_gt4;
        input [7:0] w;
        reg [3:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3] +
                   w[4] + w[5] + w[6] + w[7];
            win8_gt4 = (ones >= 4'd5);
        end
    endfunction

    function win8_lt4;
        input [7:0] w;
        reg [3:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3] +
                   w[4] + w[5] + w[6] + w[7];
            win8_lt4 = (ones <= 4'd3);
        end
    endfunction

    task model_clear;
        begin
            ref_pack = 8'd0;
            ref_bit_count = 3'd0;
            ref_last = 1'b0;
            ref_mode_q = osr_mode;
            ref_class_valid = 1'b0;
            ref_gt4 = 1'b0;
            ref_lt4 = 1'b1;
            ref_valid = 1'b0;
            ref_byte = 8'd0;
            exp_valid_q = 1'b0;
            exp_byte_q = 8'd0;
        end
    endtask

    task model_step;
        input [7:0] b;
        input clr;
        reg mode_change;
        reg osr2_b0;
        reg osr2_b1;
        reg osr2_b2;
        reg osr2_b3;
        reg [3:0] osr2_bits;
        reg [1:0] osr4_bits;
        reg osr8_bit;
        begin
            ref_valid = 1'b0;
            mode_change = (ref_mode_q != osr_mode);

            if (clr || mode_change) begin
                model_clear();
            end else begin
                case (ref_mode_q)
                    2'd0: begin
                        ref_byte = b;
                        ref_valid = 1'b1;
                    end

                    2'd1: begin
                        osr2_b0 = pair_filter(b[1:0], ref_last);
                        osr2_b1 = pair_filter(b[3:2], osr2_b0);
                        osr2_b2 = pair_filter(b[5:4], osr2_b1);
                        osr2_b3 = pair_filter(b[7:6], osr2_b2);
                        osr2_bits = {osr2_b3, osr2_b2, osr2_b1, osr2_b0};
                        ref_last = osr2_b3;
                        if (ref_bit_count == 3'd0) begin
                            ref_pack[3:0] = osr2_bits;
                            ref_bit_count = 3'd4;
                        end else begin
                            ref_byte = {osr2_bits, ref_pack[3:0]};
                            ref_valid = 1'b1;
                            ref_bit_count = 3'd0;
                        end
                    end

                    2'd2: begin
                        osr4_bits = {win4_filter(b[7:4]), win4_filter(b[3:0])};
                        ref_last = osr4_bits[1];
                        case (ref_bit_count)
                            3'd0: begin
                                ref_pack[1:0] = osr4_bits;
                                ref_bit_count = 3'd2;
                            end
                            3'd2: begin
                                ref_pack[3:2] = osr4_bits;
                                ref_bit_count = 3'd4;
                            end
                            3'd4: begin
                                ref_pack[5:4] = osr4_bits;
                                ref_bit_count = 3'd6;
                            end
                            default: begin
                                ref_byte = {osr4_bits, ref_pack[5:0]};
                                ref_valid = 1'b1;
                                ref_bit_count = 3'd0;
                            end
                        endcase
                    end

                    default: begin
                        if (ref_class_valid) begin
                            osr8_bit = ref_gt4 ? 1'b1 : (ref_lt4 ? 1'b0 : ref_last);
                            ref_last = osr8_bit;
                            case (ref_bit_count)
                                3'd0: begin ref_pack[0] = osr8_bit; ref_bit_count = 3'd1; end
                                3'd1: begin ref_pack[1] = osr8_bit; ref_bit_count = 3'd2; end
                                3'd2: begin ref_pack[2] = osr8_bit; ref_bit_count = 3'd3; end
                                3'd3: begin ref_pack[3] = osr8_bit; ref_bit_count = 3'd4; end
                                3'd4: begin ref_pack[4] = osr8_bit; ref_bit_count = 3'd5; end
                                3'd5: begin ref_pack[5] = osr8_bit; ref_bit_count = 3'd6; end
                                3'd6: begin ref_pack[6] = osr8_bit; ref_bit_count = 3'd7; end
                                default: begin
                                    ref_byte = {osr8_bit, ref_pack[6:0]};
                                    ref_valid = 1'b1;
                                    ref_bit_count = 3'd0;
                                end
                            endcase
                        end
                        ref_gt4 = win8_gt4(b);
                        ref_lt4 = win8_lt4(b);
                        ref_class_valid = 1'b1;
                    end
                endcase
            end
        end
    endtask

    task send_byte;
        input [7:0] b;
        input [127:0] label;
        begin
            @(negedge clk);
            clear = 1'b0;
            ides_byte = b;
            model_step(b, 1'b0);
            @(posedge clk);
            #1;
            if (byte_valid !== exp_valid_q) begin
                $display("FAIL: %0s mode=%0d valid actual=%0d expected=%0d",
                         label, osr_mode, byte_valid, exp_valid_q);
                errors = errors + 1;
            end
            if (exp_valid_q && byte_out !== exp_byte_q) begin
                $display("FAIL: %0s mode=%0d byte actual=0x%02x expected=0x%02x",
                         label, osr_mode, byte_out, exp_byte_q);
                errors = errors + 1;
            end
            exp_valid_q = ref_valid;
            exp_byte_q = ref_byte;
        end
    endtask

    task select_mode;
        input [1:0] mode;
        begin
            @(negedge clk);
            osr_mode = mode;
            clear = 1'b1;
            ides_byte = 8'd0;
            model_clear();
            @(posedge clk);
            #1;
            if (byte_valid !== 1'b0) begin
                $display("FAIL: clear mode=%0d valid actual=%0d expected=0", mode, byte_valid);
                errors = errors + 1;
            end
        end
    endtask

    task run_mode_sequence;
        input [1:0] mode;
        integer j;
        reg [127:0] label;
        begin
            select_mode(mode);
            case (mode)
                2'd0: label = "OSR1";
                2'd1: label = "OSR2";
                2'd2: label = "OSR4";
                default: label = "OSR8";
            endcase

            for (j = 0; j < 160; j = j + 1) begin
                send_byte((j[7:0] * 8'h35) ^ 8'hc7 ^ {mode, mode, mode, mode}, label);
            end
        end
    endtask

    initial begin
        errors = 0;
        reset = 1'b1;
        clear = 1'b1;
        osr_mode = 2'd0;
        ides_byte = 8'd0;
        model_clear();

        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        run_mode_sequence(2'd0);
        run_mode_sequence(2'd1);
        run_mode_sequence(2'd2);

        select_mode(2'd3);
        send_byte(8'h1f, "OSR8 tie seq");
        send_byte(8'h07, "OSR8 tie seq");
        send_byte(8'h87, "OSR8 tie seq");
        send_byte(8'h0f, "OSR8 tie seq");
        send_byte(8'h01, "OSR8 tie seq");
        send_byte(8'hf8, "OSR8 tie seq");
        send_byte(8'h33, "OSR8 tie seq");
        send_byte(8'haa, "OSR8 tie seq");
        send_byte(8'h00, "OSR8 tie seq");

        for (i = 0; i < 160; i = i + 1) begin
            send_byte((i[7:0] * 8'h5d) ^ 8'h91, "OSR8 random");
        end

        if (errors == 0) begin
            $display("PASS: OSR1/2/4/8 probe simulation");
        end else begin
            $display("FAIL: OSR1/2/4/8 probe errors=%0d", errors);
        end
        $finish;
    end
endmodule

`timescale 1ns/1ps

module tb_hb_osr8_only_probe_20260710;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg reset;
    reg clear;
    reg [7:0] ides_byte;
    wire byte_valid;
    wire [7:0] byte_out;

    hb_osr8_majority_filter_pipe_20260710 dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .ides_byte(ides_byte),
        .byte_valid(byte_valid),
        .byte_out(byte_out)
    );

    reg ref_last;
    reg ref_stage_valid;
    reg ref_stage_bit;
    reg [6:0] ref_pack;
    reg [2:0] ref_phase;
    reg ref_valid;
    reg [7:0] ref_byte;
    integer errors;
    integer i;

    function ref_filter;
        input [7:0] w;
        input hold_value;
        reg [3:0] ones;
        begin
            ones = w[0] + w[1] + w[2] + w[3] +
                   w[4] + w[5] + w[6] + w[7];
            if (ones >= 4'd5) begin
                ref_filter = 1'b1;
            end else if (ones <= 4'd3) begin
                ref_filter = 1'b0;
            end else begin
                ref_filter = hold_value;
            end
        end
    endfunction

    task model_reset;
        begin
            ref_last = 1'b0;
            ref_stage_valid = 1'b0;
            ref_stage_bit = 1'b0;
            ref_pack = 7'd0;
            ref_phase = 3'd0;
            ref_valid = 1'b0;
            ref_byte = 8'd0;
        end
    endtask

    task model_step;
        input [7:0] b;
        input clr;
        reg bit_next;
        begin
            ref_valid = 1'b0;
            if (clr) begin
                model_reset();
            end else begin
                bit_next = ref_filter(b, ref_last);
                if (ref_stage_valid) begin
                    case (ref_phase)
                        3'd0: begin ref_pack[0] = ref_stage_bit; ref_phase = 3'd1; end
                        3'd1: begin ref_pack[1] = ref_stage_bit; ref_phase = 3'd2; end
                        3'd2: begin ref_pack[2] = ref_stage_bit; ref_phase = 3'd3; end
                        3'd3: begin ref_pack[3] = ref_stage_bit; ref_phase = 3'd4; end
                        3'd4: begin ref_pack[4] = ref_stage_bit; ref_phase = 3'd5; end
                        3'd5: begin ref_pack[5] = ref_stage_bit; ref_phase = 3'd6; end
                        3'd6: begin ref_pack[6] = ref_stage_bit; ref_phase = 3'd7; end
                        default: begin
                            ref_byte = {ref_stage_bit, ref_pack};
                            ref_valid = 1'b1;
                            ref_phase = 3'd0;
                        end
                    endcase
                end
                ref_stage_valid = 1'b1;
                ref_stage_bit = bit_next;
                ref_last = bit_next;
            end
        end
    endtask

    task send_byte;
        input [7:0] b;
        begin
            @(negedge clk);
            clear = 1'b0;
            ides_byte = b;
            model_step(b, 1'b0);
            @(posedge clk);
            #1;
            if (byte_valid !== ref_valid) begin
                $display("FAIL: valid actual=%0d expected=%0d", byte_valid, ref_valid);
                errors = errors + 1;
            end
            if (ref_valid && byte_out !== ref_byte) begin
                $display("FAIL: byte actual=0x%02x expected=0x%02x", byte_out, ref_byte);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        reset = 1'b1;
        clear = 1'b1;
        ides_byte = 8'd0;
        model_reset();

        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (2) @(posedge clk);

        send_byte(8'h1f);
        send_byte(8'h07);
        send_byte(8'h87);
        send_byte(8'h0f);
        send_byte(8'h01);
        send_byte(8'hf8);
        send_byte(8'h33);
        send_byte(8'haa);
        send_byte(8'h00);
        if (!byte_valid || byte_out !== 8'he1) begin
            $display("FAIL: OSR8 tie-hold sequence actual valid=%0d byte=0x%02x expected=0xe1",
                     byte_valid, byte_out);
            errors = errors + 1;
        end

        for (i = 0; i < 128; i = i + 1) begin
            send_byte((i[7:0] * 8'h35) ^ 8'hc7);
        end

        if (errors == 0) begin
            $display("PASS: OSR8-only probe simulation");
        end else begin
            $display("FAIL: OSR8-only probe errors=%0d", errors);
        end
        $finish;
    end
endmodule

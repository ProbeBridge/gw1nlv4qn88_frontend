`timescale 1ns/1ps

module tb_hb_filter_stopcfg_equiv_20260710;
    reg pclk = 1'b0;
    always #5 pclk = ~pclk;

    reg reset;
    reg clear;
    reg in_valid;
    reg [7:0] ides_byte;
    reg [1:0] osr_mode;

    wire old_valid;
    wire [7:0] old_byte;
    wire new_valid;
    wire [7:0] new_byte;
    wire osr8_valid;
    wire [7:0] osr8_byte;

    hb_oversample_filter_decim_20260708 old_dut (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .in_valid(in_valid),
        .ides_byte(ides_byte),
        .osr_mode(osr_mode),
        .byte_valid(old_valid),
        .byte_out(old_byte)
    );

    hb_oversample_filter_decim_stopcfg_20260710 new_dut (
        .pclk(pclk),
        .reset(reset),
        .clear(clear),
        .in_valid(in_valid),
        .ides_byte(ides_byte),
        .osr_mode(osr_mode),
        .byte_valid(new_valid),
        .byte_out(new_byte)
    );

    hb_oversample_filter_decim_osr8_20260710 osr8_dut (
        .pclk(pclk),
        .reset(reset),
        .clear(clear || (osr_mode != 2'd3)),
        .in_valid(in_valid && (osr_mode == 2'd3)),
        .ides_byte(ides_byte),
        .byte_valid(osr8_valid),
        .byte_out(osr8_byte)
    );

    integer errors;
    integer i;
    integer mode_i;
    reg [7:0] data_vec;
    reg osr8_exp_valid;
    reg [7:0] osr8_exp_byte;
    reg compare_osr8;

    task check_equal;
        input [8*80-1:0] name;
        begin
            #1;
            if (old_valid !== new_valid) begin
                $display("FAIL: %0s valid old=%0d new=%0d", name, old_valid, new_valid);
                errors = errors + 1;
            end
            if (old_valid && (old_byte !== new_byte)) begin
                $display("FAIL: %0s byte old=0x%02x new=0x%02x", name, old_byte, new_byte);
                errors = errors + 1;
            end
            if (compare_osr8 && (osr_mode == 2'd3) && !clear) begin
                if (osr8_exp_valid !== osr8_valid) begin
                    $display("FAIL: %0s osr8 valid expected=%0d osr8=%0d",
                             name, osr8_exp_valid, osr8_valid);
                    errors = errors + 1;
                end
                if (osr8_exp_valid && (osr8_exp_byte !== osr8_byte)) begin
                    $display("FAIL: %0s osr8 byte expected=0x%02x osr8=0x%02x",
                             name, osr8_exp_byte, osr8_byte);
                    errors = errors + 1;
                end
                osr8_exp_valid = old_valid;
                osr8_exp_byte = old_byte;
            end else begin
                osr8_exp_valid = 1'b0;
                osr8_exp_byte = 8'd0;
            end
        end
    endtask

    task reset_mode;
        input [1:0] mode;
        begin
            @(negedge pclk);
            osr_mode = mode;
            clear = 1'b1;
            in_valid = 1'b0;
            ides_byte = 8'd0;
            repeat (3) begin
                @(posedge pclk);
                check_equal("clear");
            end
            @(negedge pclk);
            clear = 1'b0;
        end
    endtask

    task send_byte;
        input [7:0] b;
        input [8*80-1:0] name;
        begin
            @(negedge pclk);
            ides_byte = b;
            in_valid = 1'b1;
            @(posedge pclk);
            check_equal(name);
        end
    endtask

    task send_byte_immediate;
        input [7:0] b;
        input [8*80-1:0] name;
        begin
            ides_byte = b;
            in_valid = 1'b1;
            @(posedge pclk);
            check_equal(name);
        end
    endtask

    task idle_cycle;
        begin
            @(negedge pclk);
            in_valid = 1'b0;
            ides_byte = 8'd0;
            @(posedge pclk);
            check_equal("idle");
        end
    endtask

    task test_mode_equiv;
        input [1:0] mode;
        begin
            compare_osr8 = 1'b0;
            reset_mode(mode);
            for (i = 0; i < 96; i = i + 1) begin
                data_vec = (i[7:0] * 8'h2d) ^ (8'ha5 + {3'd0, mode, 3'd0});
                send_byte(data_vec, "stream");
                if ((i[3:0] == 4'h7) || (i[4:0] == 5'h13)) begin
                    idle_cycle();
                end
            end
            idle_cycle();
            idle_cycle();
        end
    endtask

    task test_osr8_only_continuous_equiv;
        begin
            reset_mode(2'd3);
            compare_osr8 = 1'b1;
            for (i = 0; i < 96; i = i + 1) begin
                data_vec = (i[7:0] * 8'h39) ^ 8'hc3;
                if (i == 0) begin
                    send_byte_immediate(data_vec, "osr8 continuous");
                end else begin
                    send_byte(data_vec, "osr8 continuous");
                end
            end
            idle_cycle();
            compare_osr8 = 1'b0;
        end
    endtask

    task test_osr8_tie_hold;
        begin
            compare_osr8 = 1'b0;
            reset_mode(2'd3);
            send_byte_immediate(8'h1f, "osr8 tie seq");
            send_byte(8'h07, "osr8 tie seq");
            send_byte(8'h87, "osr8 tie seq");
            send_byte(8'h0f, "osr8 tie seq");
            send_byte(8'h01, "osr8 tie seq");
            send_byte(8'hf8, "osr8 tie seq");
            send_byte(8'h33, "osr8 tie seq");
            send_byte(8'haa, "osr8 tie seq");
            #1;
            if (!new_valid || new_byte !== 8'he1) begin
                $display("FAIL: OSR8 tie-hold expected 0xe1 got valid=%0d byte=0x%02x",
                         new_valid, new_byte);
                errors = errors + 1;
            end
            idle_cycle();
            if (!osr8_valid || osr8_byte !== 8'he1) begin
                $display("FAIL: OSR8-only tie-hold expected 0xe1 got valid=%0d byte=0x%02x",
                         osr8_valid, osr8_byte);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        reset = 1'b1;
        clear = 1'b1;
        in_valid = 1'b0;
        ides_byte = 8'd0;
        osr_mode = 2'd0;
        osr8_exp_valid = 1'b0;
        osr8_exp_byte = 8'd0;
        compare_osr8 = 1'b0;

        repeat (5) @(posedge pclk);
        reset = 1'b0;
        repeat (2) @(posedge pclk);

        for (mode_i = 1; mode_i <= 3; mode_i = mode_i + 1) begin
            test_mode_equiv(mode_i[1:0]);
        end
        test_osr8_only_continuous_equiv();
        test_osr8_tie_hold();

        if (errors == 0) begin
            $display("PASS: stopcfg filter equivalent to old filter");
        end else begin
            $display("FAIL: stopcfg filter errors=%0d", errors);
        end
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_osr8_lane4_20260711;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg enable = 1'b0;
    reg [1:0] osr_mode = 2'd0;
    reg [3:0] channel_enable = 4'hf;
    reg sample_valid = 1'b0;
    reg [7:0] sample_ch0 = 8'h00;
    reg [7:0] sample_ch1 = 8'h00;
    reg [7:0] sample_ch2 = 8'h00;
    reg [7:0] sample_ch3 = 8'h00;

    wire [3:0] byte_valid;
    wire [7:0] byte_ch0;
    wire [7:0] byte_ch1;
    wire [7:0] byte_ch2;
    wire [7:0] byte_ch3;
    wire [15:0] valid_count0;
    wire [7:0] last_byte0;
    wire valid_toggle0;
    wire mode_active;

    always #5 clk = ~clk;

    pb_osr8_lane4_20260711 dut (
        .clk(clk),
        .reset(reset),
        .enable(enable),
        .osr_mode(osr_mode),
        .channel_enable(channel_enable),
        .sample_valid(sample_valid),
        .sample_ch0(sample_ch0),
        .sample_ch1(sample_ch1),
        .sample_ch2(sample_ch2),
        .sample_ch3(sample_ch3),
        .byte_valid(byte_valid),
        .byte_ch0(byte_ch0),
        .byte_ch1(byte_ch1),
        .byte_ch2(byte_ch2),
        .byte_ch3(byte_ch3),
        .valid_count0(valid_count0),
        .last_byte0(last_byte0),
        .valid_toggle0(valid_toggle0),
        .mode_active(mode_active)
    );

    task drive_sample;
        input [7:0] ch0;
        input [7:0] ch1;
        input [7:0] ch2;
        input [7:0] ch3;
        begin
            sample_ch0 = ch0;
            sample_ch1 = ch1;
            sample_ch2 = ch2;
            sample_ch3 = ch3;
            sample_valid = 1'b1;
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset = 1'b0;
        @(posedge clk);

        enable = 1'b1;
        osr_mode = 2'd0;
        drive_sample(8'h12, 8'h23, 8'h34, 8'h45);
        if (byte_valid !== 4'hf || byte_ch0 !== 8'h12 || valid_count0 !== 16'd1 || last_byte0 !== 8'h12) begin
            $fatal(1, "FAIL bypass first byte valid=0x%01x ch0=0x%02x count=%0d last=0x%02x",
                   byte_valid, byte_ch0, valid_count0, last_byte0);
        end
        drive_sample(8'h34, 8'h45, 8'h56, 8'h67);
        if (byte_valid !== 4'hf || byte_ch0 !== 8'h34 || valid_count0 !== 16'd2 || last_byte0 !== 8'h34) begin
            $fatal(1, "FAIL bypass second byte");
        end

        enable = 1'b0;
        sample_valid = 1'b0;
        @(posedge clk);
        #1;
        if (valid_count0 !== 16'd0 || last_byte0 !== 8'h00) begin
            $fatal(1, "FAIL lane reset while disabled");
        end

        enable = 1'b1;
        osr_mode = 2'd3;
        drive_sample(8'h00, 8'h1f, 8'h1f, 8'h0f);
        if (byte_valid !== 4'h0) begin
            $fatal(1, "FAIL OSR8 valid too early at sample 0");
        end
        drive_sample(8'hff, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'h00, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'hff, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'h00, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'hff, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'h00, 8'h0f, 8'h1f, 8'h07);
        drive_sample(8'hff, 8'h0f, 8'h1f, 8'h07);
        if (byte_valid !== 4'hf || byte_ch0 !== 8'h55 || byte_ch1 !== 8'hff ||
            byte_ch2 !== 8'hff || byte_ch3 !== 8'h00 ||
            valid_count0 !== 16'd1 || last_byte0 !== 8'h55) begin
            $fatal(1, "FAIL OSR8 pack valid=0x%01x ch0=0x%02x ch1=0x%02x ch2=0x%02x ch3=0x%02x count=%0d last=0x%02x",
                   byte_valid, byte_ch0, byte_ch1, byte_ch2, byte_ch3, valid_count0, last_byte0);
        end

        osr_mode = 2'd1;
        drive_sample(8'hff, 8'hff, 8'hff, 8'hff);
        if (byte_valid !== 4'h0 || mode_active !== 1'b0) begin
            $fatal(1, "FAIL reserved mode produced data");
        end

        $display("PASS tb_pb_osr8_lane4_20260711");
        $finish;
    end
endmodule

`timescale 1ns / 1ps

module tb_pb_tlvds_ides8_4ch_20260720;
    reg sample_fclk = 1'b0;
    reg reset = 1'b1;
    reg [3:0] la_din_p = 4'd0;
    reg [3:0] la_ref_n = 4'd0;
    wire [31:0] channel_major;

    pb_tlvds_ides8_4ch_dcs_reset_candidate_20260720 u_dut (
        .sample_fclk(sample_fclk),
        .sample_pclk(1'b0),
        .reset(reset),
        .calib(1'b0),
        .la_din_p(la_din_p),
        .la_ref_n(la_ref_n),
        .channel_major(channel_major)
    );

    task drive_sample;
        input [3:0] value;
        begin
            la_din_p = value;
            #1 sample_fclk = ~sample_fclk;
            #1;
        end
    endtask

    initial begin
        #1 reset = 1'b0;
        drive_sample(4'b0001);
        drive_sample(4'b0010);
        drive_sample(4'b0100);
        drive_sample(4'b1000);
        drive_sample(4'b1111);
        drive_sample(4'b0000);
        drive_sample(4'b1010);
        drive_sample(4'b0101);

        if (channel_major != 32'h58945291)
            $fatal(1, "FAIL 4ch transpose got=%h expected=58945291",
                   channel_major);

        reset = 1'b1;
        #1;
        if (channel_major != 32'd0)
            $fatal(1, "FAIL reset output=%h", channel_major);

        $display("PASS tb_pb_tlvds_ides8_4ch_20260720");
        $finish;
    end
endmodule

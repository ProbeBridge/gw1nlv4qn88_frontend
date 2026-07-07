`timescale 1ns/1ps

module tb_csi2_la_packetizer;
    reg byteclk = 1'b0;
    reg reset_n = 1'b0;
    reg start = 1'b0;
    reg [15:0] payload_index = 16'd0;

    wire [15:0] payload_word = {payload_index[7:0], payload_index[7:0]};
    wire payload_ready;
    wire busy;
    wire frame_done;
    wire hs_clk_en;
    wire hs_data_en;
    wire [7:0] hs_clk;
    wire [7:0] hs_data0;
    wire [7:0] hs_data1;
    wire [1:0] lp_clk_out;
    wire [1:0] lp_data0_out;
    wire [1:0] lp_data1_out;
    wire [3:0] state_dbg;

    integer fd;
    integer valid_count = 0;
    integer cycle_count = 0;

    always #5 byteclk = ~byteclk;

    csi2_la_packetizer #(
        .PAYLOAD_BYTES(64),
        .VC(2'b00),
        .DATA_TYPE(6'h30)
    ) dut (
        .byteclk(byteclk),
        .reset_n(reset_n),
        .start(start),
        .payload_word(payload_word),
        .payload_valid(1'b1),
        .payload_ready(payload_ready),
        .busy(busy),
        .frame_done(frame_done),
        .hs_clk_en(hs_clk_en),
        .hs_data_en(hs_data_en),
        .hs_clk(hs_clk),
        .hs_data0(hs_data0),
        .hs_data1(hs_data1),
        .lp_clk_out(lp_clk_out),
        .lp_data0_out(lp_data0_out),
        .lp_data1_out(lp_data1_out),
        .state_dbg(state_dbg)
    );

    always @(posedge byteclk) begin
        cycle_count <= cycle_count + 1;
        if (payload_ready) begin
            payload_index <= payload_index + 16'd1;
        end

        if (hs_data_en) begin
            $fwrite(fd, "%0d,%04x,%02x,%02x,%0d\n",
                    cycle_count, {hs_data1, hs_data0}, hs_data0, hs_data1, state_dbg);
            valid_count <= valid_count + 1;
        end
    end

    initial begin
        $dumpfile("reports/sim/tb_csi2_la_packetizer.vcd");
        $dumpvars(0, tb_csi2_la_packetizer);

        fd = $fopen("reports/sim/csi2_la_packetizer_words.csv", "w");
        $fwrite(fd, "cycle,word_hex,lane0_hex,lane1_hex,state\n");

        repeat (8) @(posedge byteclk);
        reset_n = 1'b1;
        repeat (4) @(posedge byteclk);
        @(negedge byteclk);
        start = 1'b1;
        @(negedge byteclk);
        start = 1'b0;

        wait (frame_done);
        repeat (8) @(posedge byteclk);

        $fclose(fd);
        if (valid_count != 39) begin
            $display("FAIL expected 39 HS data cycles, got %0d", valid_count);
            $finish;
        end

        $display("PASS tb_csi2_la_packetizer");
        $finish;
    end
endmodule

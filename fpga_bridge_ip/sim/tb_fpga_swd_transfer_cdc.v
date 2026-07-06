`timescale 1ns/1ps

module tb_fpga_swd_transfer_cdc;
    reg ctrl_clk = 1'b0;
    reg swd_clk = 1'b0;
    reg reset = 1'b1;

    reg ctrl_start = 1'b0;
    reg [3:0] ctrl_request = 4'd0;
    reg [31:0] ctrl_write_data = 32'd0;
    reg [2:0] ctrl_turnaround = 3'd2;
    reg [7:0] ctrl_idle_cycles = 8'd2;
    reg ctrl_data_phase = 1'b1;
    wire ctrl_busy;
    wire ctrl_done;
    wire [2:0] ctrl_ack;
    wire [3:0] ctrl_response;
    wire [31:0] ctrl_read_data;
    wire ctrl_parity_error;
    wire ctrl_protocol_error;

    wire swd_start;
    wire [3:0] swd_request;
    wire [31:0] swd_write_data;
    wire [2:0] swd_turnaround;
    wire [7:0] swd_idle_cycles;
    wire swd_data_phase;
    reg swd_busy = 1'b0;
    reg swd_done = 1'b0;
    reg [2:0] swd_ack = 3'd0;
    reg [3:0] swd_response = 4'd0;
    reg [31:0] swd_read_data = 32'd0;
    reg swd_parity_error = 1'b0;
    reg swd_protocol_error = 1'b0;

    integer transfer_count = 0;

    always #12.5 ctrl_clk = ~ctrl_clk;
    always #6.25 swd_clk = ~swd_clk;

    fpga_swd_transfer_cdc dut (
        .ctrl_clk(ctrl_clk),
        .ctrl_reset(reset),
        .ctrl_start(ctrl_start),
        .ctrl_request(ctrl_request),
        .ctrl_write_data(ctrl_write_data),
        .ctrl_turnaround(ctrl_turnaround),
        .ctrl_idle_cycles(ctrl_idle_cycles),
        .ctrl_data_phase(ctrl_data_phase),
        .ctrl_busy(ctrl_busy),
        .ctrl_done(ctrl_done),
        .ctrl_ack(ctrl_ack),
        .ctrl_response(ctrl_response),
        .ctrl_read_data(ctrl_read_data),
        .ctrl_parity_error(ctrl_parity_error),
        .ctrl_protocol_error(ctrl_protocol_error),
        .swd_clk(swd_clk),
        .swd_reset(reset),
        .swd_start(swd_start),
        .swd_request(swd_request),
        .swd_write_data(swd_write_data),
        .swd_turnaround(swd_turnaround),
        .swd_idle_cycles(swd_idle_cycles),
        .swd_data_phase(swd_data_phase),
        .swd_busy(swd_busy),
        .swd_done(swd_done),
        .swd_ack(swd_ack),
        .swd_response(swd_response),
        .swd_read_data(swd_read_data),
        .swd_parity_error(swd_parity_error),
        .swd_protocol_error(swd_protocol_error)
    );

    task fail;
        input [127:0] message;
        begin
            $display("FAIL %0s at %0t", message, $time);
            $finish;
        end
    endtask

    task issue_ctrl_transfer;
        input [3:0] request_value;
        input [31:0] write_value;
        begin
            @(posedge ctrl_clk);
            if (ctrl_busy) begin
                fail("ctrl_busy before start");
            end
            ctrl_request <= request_value;
            ctrl_write_data <= write_value;
            ctrl_start <= 1'b1;
            @(posedge ctrl_clk);
            ctrl_start <= 1'b0;
            wait (ctrl_done);
            @(posedge ctrl_clk);
            if (ctrl_ack != 3'b001) begin
                fail("ack mismatch");
            end
            if (ctrl_response != 4'h1) begin
                fail("response mismatch");
            end
            if (ctrl_read_data != 32'h12345678) begin
                fail("read_data mismatch");
            end
            if (ctrl_parity_error || ctrl_protocol_error) begin
                fail("unexpected error flag");
            end
        end
    endtask

    always @(posedge swd_clk) begin
        swd_done <= 1'b0;
        if (reset) begin
            swd_busy <= 1'b0;
            transfer_count <= 0;
        end else if (swd_start) begin
            transfer_count <= transfer_count + 1;
            swd_busy <= 1'b1;
            if (transfer_count == 0) begin
                if (swd_request != 4'hb) begin
                    fail("first request mismatch");
                end
                if (swd_write_data != 32'hcafebabe) begin
                    fail("first write_data mismatch");
                end
            end else begin
                if (swd_request != 4'h3) begin
                    fail("second request mismatch");
                end
                if (swd_write_data != 32'h0badf00d) begin
                    fail("second write_data mismatch");
                end
            end
        end else if (swd_busy) begin
            swd_ack <= 3'b001;
            swd_response <= 4'h1;
            swd_read_data <= 32'h12345678;
            swd_parity_error <= 1'b0;
            swd_protocol_error <= 1'b0;
            swd_done <= 1'b1;
            swd_busy <= 1'b0;
        end
    end

    initial begin
        #100;
        reset = 1'b0;
        repeat (4) @(posedge ctrl_clk);

        issue_ctrl_transfer(4'hb, 32'hcafebabe);
        issue_ctrl_transfer(4'h3, 32'h0badf00d);

        if (transfer_count != 2) begin
            fail("transfer_count mismatch");
        end

        $display("PASS tb_fpga_swd_transfer_cdc");
        $finish;
    end
endmodule

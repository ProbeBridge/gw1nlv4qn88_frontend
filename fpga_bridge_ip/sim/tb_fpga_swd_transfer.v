`timescale 1ns/1ps

module tb_fpga_swd_transfer;
    localparam [3:0] DAP_OK    = 4'h1;
    localparam [3:0] DAP_WAIT  = 4'h2;
    localparam [3:0] DAP_ERROR = 4'h8;

    reg clk;
    reg reset;
    reg start;
    reg [3:0] request;
    reg [31:0] write_data;
    reg [2:0] turnaround;
    reg [7:0] idle_cycles;
    reg data_phase;
    reg [15:0] half_period;
    reg swdio_in;

    wire swclk;
    wire swdio_out;
    wire swdio_oe;
    wire busy;
    wire done;
    wire [2:0] ack;
    wire [3:0] response;
    wire [31:0] read_data;
    wire parity_error;
    wire protocol_error;

    reg target_bits [0:255];
    reg host_bits [0:255];
    integer target_len;
    integer target_index;
    integer host_count;
    integer i;

    fpga_swd_transfer dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .request(request),
        .write_data(write_data),
        .turnaround(turnaround),
        .idle_cycles(idle_cycles),
        .data_phase(data_phase),
        .half_period(half_period),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .busy(busy),
        .done(done),
        .ack(ack),
        .response(response),
        .read_data(read_data),
        .parity_error(parity_error),
        .protocol_error(protocol_error)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(negedge swclk) begin
        #1;
        if (swdio_oe) begin
            host_bits[host_count] = swdio_out;
            host_count = host_count + 1;
        end else begin
            if (target_index < target_len) begin
                swdio_in = target_bits[target_index];
            end else begin
                swdio_in = 1'b0;
            end
            target_index = target_index + 1;
        end
    end

    function parity32;
        input [31:0] value;
        integer j;
        begin
            parity32 = 1'b0;
            for (j = 0; j < 32; j = j + 1) begin
                parity32 = parity32 ^ value[j];
            end
        end
    endfunction

    function request_bit;
        input [3:0] req;
        input integer index;
        reg parity;
        begin
            parity = req[0] ^ req[1] ^ req[2] ^ req[3];
            case (index)
                0: request_bit = 1'b1;
                1: request_bit = req[0];
                2: request_bit = req[1];
                3: request_bit = req[2];
                4: request_bit = req[3];
                5: request_bit = parity;
                6: request_bit = 1'b0;
                default: request_bit = 1'b1;
            endcase
        end
    endfunction

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $fatal(1);
        end
    endtask

    task clear_bit_logs;
        begin
            target_len = 0;
            target_index = 0;
            host_count = 0;
            swdio_in = 1'b0;
            for (i = 0; i < 256; i = i + 1) begin
                target_bits[i] = 1'b0;
                host_bits[i] = 1'b0;
            end
        end
    endtask

    task push_target_bit;
        input bit_value;
        begin
            target_bits[target_len] = bit_value;
            target_len = target_len + 1;
        end
    endtask

    task push_target_ack;
        input [2:0] ack_bits;
        begin
            push_target_bit(1'b0);       // Turnaround cycle.
            push_target_bit(ack_bits[0]);
            push_target_bit(ack_bits[1]);
            push_target_bit(ack_bits[2]);
        end
    endtask

    task push_target_read_data;
        input [31:0] value;
        input parity_bit;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                push_target_bit(value[i]);
            end
            push_target_bit(parity_bit);
        end
    endtask

    task check_request_bits;
        input [3:0] req;
        begin
            for (i = 0; i < 8; i = i + 1) begin
                if (host_bits[i] !== request_bit(req, i)) begin
                    $display("request bit %0d got=%0d expected=%0d", i, host_bits[i], request_bit(req, i));
                    fail("request packet mismatch");
                end
            end
        end
    endtask

    task run_transfer;
        input [3:0] req;
        input [31:0] wdata;
        input [7:0] idle;
        input data_phase_value;
        begin
            request = req;
            write_data = wdata;
            idle_cycles = idle;
            data_phase = data_phase_value;
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;
            while (!done) begin
                @(posedge clk);
            end
            @(posedge clk);
        end
    endtask

    task test_write_ok;
        reg [31:0] data_value;
        begin
            clear_bit_logs();
            data_value = 32'ha5a55a5a;
            push_target_ack(3'b001);
            push_target_bit(1'b0);       // Host turnaround before WDATA.
            run_transfer(4'b0000, data_value, 8'd1, 1'b0);

            if (response !== DAP_OK || ack !== 3'b001 || parity_error || protocol_error) begin
                fail("write OK response mismatch");
            end
            check_request_bits(4'b0000);
            for (i = 0; i < 32; i = i + 1) begin
                if (host_bits[8 + i] !== data_value[i]) begin
                    fail("write data bit mismatch");
                end
            end
            if (host_bits[40] !== parity32(data_value)) begin
                fail("write parity mismatch");
            end
            if (host_bits[41] !== 1'b0) begin
                fail("write idle cycle mismatch");
            end
        end
    endtask

    task test_read_ok;
        reg [31:0] data_value;
        begin
            clear_bit_logs();
            data_value = 32'h2ba01477;
            push_target_ack(3'b001);
            push_target_read_data(data_value, parity32(data_value));
            push_target_bit(1'b0);       // Host turnaround after read data.
            run_transfer(4'b0010, 32'd0, 8'd1, 1'b0);

            if (response !== DAP_OK || ack !== 3'b001 || parity_error || protocol_error) begin
                fail("read OK response mismatch");
            end
            if (read_data !== data_value) begin
                $display("read_data=%08x expected=%08x", read_data, data_value);
                fail("read data mismatch");
            end
            check_request_bits(4'b0010);
            if (host_bits[8] !== 1'b0) begin
                fail("read idle cycle mismatch");
            end
        end
    endtask

    task test_read_parity_error;
        reg [31:0] data_value;
        begin
            clear_bit_logs();
            data_value = 32'h12345678;
            push_target_ack(3'b001);
            push_target_read_data(data_value, ~parity32(data_value));
            push_target_bit(1'b0);
            run_transfer(4'b0010, 32'd0, 8'd0, 1'b0);

            if (response !== DAP_ERROR || !parity_error || protocol_error) begin
                fail("read parity error not reported");
            end
            if (read_data !== data_value) begin
                fail("read parity-error data mismatch");
            end
        end
    endtask

    task test_wait_data_phase_read;
        begin
            clear_bit_logs();
            push_target_ack(3'b010);
            for (i = 0; i < 33; i = i + 1) begin
                push_target_bit(1'b0);
            end
            push_target_bit(1'b0);
            run_transfer(4'b0010, 32'd0, 8'd0, 1'b1);

            if (response !== DAP_WAIT || ack !== 3'b010 || parity_error || protocol_error) begin
                fail("WAIT response mismatch");
            end
            if (target_index < 38) begin
                fail("WAIT data_phase dummy clocks missing");
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_swd_transfer.vcd");
        $dumpvars(0, tb_fpga_swd_transfer);
`endif

        reset = 1'b1;
        start = 1'b0;
        request = 4'd0;
        write_data = 32'd0;
        turnaround = 3'd1;
        idle_cycles = 8'd0;
        data_phase = 1'b0;
        half_period = 16'd1;
        clear_bit_logs();

        repeat (8) @(posedge clk);
        reset = 1'b0;
        repeat (4) @(posedge clk);

        test_write_ok();
        test_read_ok();
        test_read_parity_error();
        test_wait_data_phase_read();

        $display("PASS tb_fpga_swd_transfer");
        $finish;
    end
endmodule

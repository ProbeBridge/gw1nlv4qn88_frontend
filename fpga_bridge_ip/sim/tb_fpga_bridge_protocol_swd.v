`timescale 1ns/1ps

module tb_fpga_bridge_protocol_swd;
    localparam integer FIFO_ADDR_BITS = 11;

    reg clk = 1'b0;
    reg reset = 1'b1;

    wire rx_rd_en;
    reg [7:0] rx_rd_data = 8'd0;
    reg rx_rd_valid = 1'b0;
    wire rx_empty;
    wire [FIFO_ADDR_BITS:0] rx_level;

    wire tx_wr_en;
    wire [7:0] tx_wr_data;
    reg tx_full = 1'b0;
    wire [FIFO_ADDR_BITS:0] tx_space = 12'd2048;

    wire swd_start;
    wire [3:0] swd_request;
    wire [31:0] swd_write_data;
    wire [2:0] swd_turnaround;
    wire [7:0] swd_idle_cycles;
    wire swd_data_phase;
    wire phy_swclk_en;
    wire phy_swdio_drive;
    wire phy_swdio_oe;
    wire [1:0] phy_sample_sel;
    wire phy_calib;
    wire swd_busy;
    wire swd_done;
    wire [2:0] swd_ack;
    wire [3:0] swd_response;
    wire [31:0] swd_read_data;
    wire swd_parity_error;
    wire swd_protocol_error;
    wire [7:0] state_debug;
    wire [7:0] error_flags;

    reg swdio_sample = 1'b0;

    reg [7:0] rx_queue [0:511];
    reg [7:0] tx_queue [0:511];
    reg target_bits [0:255];
    reg host_bits [0:255];
    integer rx_wr;
    integer rx_rd;
    integer tx_count;
    integer target_len;
    integer target_index;
    integer host_count;
    integer i;

    assign rx_empty = (rx_rd >= rx_wr);
    assign rx_level = rx_wr - rx_rd;

    always #6.25 clk = ~clk;

    fpga_bridge_protocol_swd #(
        .FIFO_ADDR_BITS(FIFO_ADDR_BITS),
        .BUILD_ID(32'h20260706)
    ) dut (
        .clk(clk),
        .reset(reset),
        .rx_rd_en(rx_rd_en),
        .rx_rd_data(rx_rd_data),
        .rx_rd_valid(rx_rd_valid),
        .rx_empty(rx_empty),
        .rx_level(rx_level),
        .tx_wr_en(tx_wr_en),
        .tx_wr_data(tx_wr_data),
        .tx_full(tx_full),
        .tx_space(tx_space),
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
        .swd_protocol_error(swd_protocol_error),
        .state_debug(state_debug),
        .error_flags(error_flags)
    );

    fpga_swd_transfer_phy4x swd_transfer (
        .pclk(clk),
        .reset(reset),
        .start(swd_start),
        .request(swd_request),
        .write_data(swd_write_data),
        .turnaround(swd_turnaround),
        .idle_cycles(swd_idle_cycles),
        .data_phase(swd_data_phase),
        .swdio_sample(swdio_sample),
        .phy_swclk_en(phy_swclk_en),
        .phy_swdio_drive(phy_swdio_drive),
        .phy_swdio_oe(phy_swdio_oe),
        .phy_sample_sel(phy_sample_sel),
        .phy_calib(phy_calib),
        .busy(swd_busy),
        .done(swd_done),
        .ack(swd_ack),
        .response(swd_response),
        .read_data(swd_read_data),
        .parity_error(swd_parity_error),
        .protocol_error(swd_protocol_error)
    );

    always @(posedge clk) begin
        rx_rd_valid <= 1'b0;
        if (rx_rd_en && (rx_rd < rx_wr)) begin
            rx_rd_data <= rx_queue[rx_rd];
            rx_rd <= rx_rd + 1;
            rx_rd_valid <= 1'b1;
        end

        if (tx_wr_en) begin
            tx_queue[tx_count] <= tx_wr_data;
            tx_count <= tx_count + 1;
        end
    end

    always @(negedge clk) begin
        #0.1;
        if (phy_swclk_en) begin
            if (phy_swdio_oe) begin
                host_bits[host_count] = phy_swdio_drive;
                host_count = host_count + 1;
            end else begin
                if (target_index < target_len) begin
                    swdio_sample = target_bits[target_index];
                end else begin
                    swdio_sample = 1'b0;
                end
                target_index = target_index + 1;
            end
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

    task fail;
        input [1023:0] msg;
        begin
            $display("FAIL %0s", msg);
            $fatal(1);
        end
    endtask

    task clear_io_queues;
        begin
            rx_wr = 0;
            rx_rd = 0;
            tx_count = 0;
            rx_rd_data = 8'd0;
            rx_rd_valid = 1'b0;
            for (i = 0; i < 512; i = i + 1) begin
                rx_queue[i] = 8'd0;
                tx_queue[i] = 8'd0;
            end
        end
    endtask

    task clear_target;
        begin
            target_len = 0;
            target_index = 0;
            host_count = 0;
            swdio_sample = 1'b0;
            for (i = 0; i < 256; i = i + 1) begin
                target_bits[i] = 1'b0;
                host_bits[i] = 1'b0;
            end
        end
    endtask

    task push_rx;
        input [7:0] value;
        begin
            rx_queue[rx_wr] = value;
            rx_wr = rx_wr + 1;
        end
    endtask

    task push_header;
        input [7:0] proto;
        input [7:0] msg;
        input [15:0] seq;
        input [15:0] payload_len;
        begin
            push_rx(8'h46);
            push_rx(8'h42);
            push_rx(8'h01);
            push_rx(8'h10);
            push_rx(proto);
            push_rx(msg);
            push_rx(8'h00);
            push_rx(8'h00);
            push_rx(seq[7:0]);
            push_rx(seq[15:8]);
            push_rx(payload_len[7:0]);
            push_rx(payload_len[15:8]);
            push_rx(8'h00);
            push_rx(8'h00);
            push_rx(8'h00);
            push_rx(8'h00);
        end
    endtask

    task push_target_bit;
        input bit_value;
        begin
            target_bits[target_len] = bit_value;
            target_len = target_len + 1;
        end
    endtask

    task push_target_ack_ok;
        begin
            push_target_bit(1'b0);
            push_target_bit(1'b0);
            push_target_bit(1'b1);
            push_target_bit(1'b0);
            push_target_bit(1'b0);
        end
    endtask

    task push_target_read_data;
        input [31:0] value;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                push_target_bit(value[i]);
            end
            push_target_bit(parity32(value));
            push_target_bit(1'b0);
            push_target_bit(1'b0);
        end
    endtask

    task wait_tx_count;
        input integer expected;
        integer waits;
        begin
            waits = 0;
            while ((tx_count < expected) && (waits < 20000)) begin
                waits = waits + 1;
                @(posedge clk);
            end
            if (tx_count < expected) begin
                $display("tx_count=%0d expected=%0d state=%02x errors=%02x", tx_count, expected, state_debug, error_flags);
                fail("TX response timeout");
            end
            repeat (2) @(posedge clk);
        end
    endtask

    task check_response_header;
        input [7:0] proto;
        input [7:0] msg;
        input [15:0] seq;
        input [7:0] status;
        input [15:0] payload_len;
        begin
            if (tx_queue[0] !== 8'h46 || tx_queue[1] !== 8'h42 ||
                tx_queue[2] !== 8'h01 || tx_queue[3] !== 8'h10) begin
                fail("bad response header magic");
            end
            if (tx_queue[4] !== proto || tx_queue[5] !== msg || tx_queue[7] !== status) begin
                fail("bad response proto/msg/status");
            end
            if ({tx_queue[9], tx_queue[8]} !== seq) begin
                fail("bad response sequence");
            end
            if ({tx_queue[11], tx_queue[10]} !== payload_len) begin
                fail("bad response payload length");
            end
        end
    endtask

    task run_ctrl_hello;
        begin
            clear_io_queues();
            push_header(8'h00, 8'h01, 16'h1001, 16'd0);
            wait_tx_count(40);
            check_response_header(8'h00, 8'h01, 16'h1001, 8'h00, 16'd24);
            if (tx_queue[16] !== 8'h01 || tx_queue[17] !== 8'h01 ||
                tx_queue[18] !== 8'h00 || tx_queue[19] !== 8'h04 ||
                tx_queue[28] !== 8'h05) begin
                fail("HELLO payload mismatch");
            end
        end
    endtask

    task run_swd_read;
        reg [31:0] data_value;
        begin
            clear_io_queues();
            clear_target();
            data_value = 32'h2ba01477;
            push_target_ack_ok();
            push_target_read_data(data_value);

            push_header(8'h02, 8'h01, 16'h2233, 16'd5);
            push_rx(8'h10);
            push_rx(8'h00);
            push_rx(8'd1);
            push_rx(8'd0);
            push_rx(8'h02);

            wait_tx_count(25);
            check_response_header(8'h02, 8'h01, 16'h2233, 8'h00, 16'd9);
            if (tx_queue[16] !== 8'h10 || tx_queue[17] !== 8'h00 ||
                {tx_queue[19], tx_queue[18]} !== 16'd5 || tx_queue[20] !== 8'h01) begin
                fail("SWD read response record header mismatch");
            end
            if ({tx_queue[24], tx_queue[23], tx_queue[22], tx_queue[21]} !== data_value) begin
                fail("SWD read data mismatch");
            end
        end
    endtask

    task run_swd_write;
        reg [31:0] data_value;
        begin
            clear_io_queues();
            clear_target();
            data_value = 32'ha5a55a5a;
            push_target_ack_ok();

            push_header(8'h02, 8'h01, 16'h3344, 16'd9);
            push_rx(8'h10);
            push_rx(8'h00);
            push_rx(8'd5);
            push_rx(8'd0);
            push_rx(8'h00);
            push_rx(data_value[7:0]);
            push_rx(data_value[15:8]);
            push_rx(data_value[23:16]);
            push_rx(data_value[31:24]);

            wait_tx_count(21);
            check_response_header(8'h02, 8'h01, 16'h3344, 8'h00, 16'd5);
            if (tx_queue[16] !== 8'h10 || tx_queue[17] !== 8'h00 ||
                {tx_queue[19], tx_queue[18]} !== 16'd1 || tx_queue[20] !== 8'h01) begin
                fail("SWD write response mismatch");
            end
            for (i = 0; i < 32; i = i + 1) begin
                if (host_bits[8 + i] !== data_value[i]) begin
                    fail("SWD write host data mismatch");
                end
            end
        end
    endtask

    initial begin
`ifndef NO_VCD
        $dumpfile("fpga_bridge_ip/reports/sim/tb_fpga_bridge_protocol_swd.vcd");
        $dumpvars(0, tb_fpga_bridge_protocol_swd);
`endif
        clear_io_queues();
        clear_target();
        repeat (8) @(posedge clk);
        reset = 1'b0;
        repeat (4) @(posedge clk);

        run_ctrl_hello();
        run_swd_read();
        run_swd_write();

        $display("PASS tb_fpga_bridge_protocol_swd");
        $finish;
    end
endmodule

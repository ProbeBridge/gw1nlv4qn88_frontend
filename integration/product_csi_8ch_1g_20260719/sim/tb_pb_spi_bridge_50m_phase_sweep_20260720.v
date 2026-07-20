`timescale 1ps / 1ps

module tb_pb_spi_bridge_50m_phase_sweep_20260720;
    localparam integer PHASE_COUNT = 200;
    reg sys_clk = 1'b0;
    reg sys_reset = 1'b1;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;

    wire spi_miso;
    wire spi_miso_dbg;
    wire irq;
    wire sys_wr_en;
    wire sys_rd_en;
    wire [7:0] sys_addr;
    wire [7:0] sys_wdata;
    reg [7:0] sys_rdata;
    wire sys_burst_start;
    wire sys_burst_take;
    wire sys_burst_abort;
    wire [6:0] sys_burst_length;
    reg [7:0] sys_burst_data = 8'h30;
    reg sys_burst_valid = 1'b1;
    wire dbg_spi_req_toggle;
    wire dbg_sys_wr_toggle;
    wire dbg_sys_rd_toggle;

    reg [7:0] scratch = 8'h00;
    integer wr_count = 0;
    integer rd_count = 0;
    integer burst_take_count = 0;
    integer burst_abort_count = 0;
    time spi_half_period;
    integer phase_index;
    integer rate_index;
    integer sample_mode;
    integer result_index;
    integer case_write_ok;
    integer case_read_ok;
    integer case_burst_ok;
    integer write_pass [0:5];
    integer read_pass [0:5];
    integer burst_pass [0:5];
    integer all_pass [0:5];
    reg [7:0] rx_value;
    reg [7:0] expected_value;

    // The product bridge now runs directly from the external 50 MHz clock.
    always #10000 sys_clk = ~sys_clk;

    pb_spi_reg_bridge_20260711 dut (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(spi_miso_dbg),
        .irq(irq),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wdata(sys_wdata),
        .sys_rdata(sys_rdata),
        .sys_burst_start(sys_burst_start),
        .sys_burst_take(sys_burst_take),
        .sys_burst_abort(sys_burst_abort),
        .sys_burst_length(sys_burst_length),
        .sys_burst_data(sys_burst_data),
        .sys_burst_valid(sys_burst_valid),
        .dbg_spi_req_toggle(dbg_spi_req_toggle),
        .dbg_sys_wr_toggle(dbg_sys_wr_toggle),
        .dbg_sys_rd_toggle(dbg_sys_rd_toggle)
    );

    always @* begin
        case (sys_addr)
            8'h00: sys_rdata = 8'hc5;
            8'h01: sys_rdata = 8'h4c;
            8'h02: sys_rdata = scratch;
            default: sys_rdata = 8'he5;
        endcase
    end

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            scratch <= 8'h00;
            wr_count <= 0;
            rd_count <= 0;
            burst_take_count <= 0;
            burst_abort_count <= 0;
            sys_burst_data <= 8'h30;
        end else begin
            if (sys_wr_en) begin
                wr_count <= wr_count + 1;
                if (sys_addr == 8'h02)
                    scratch <= sys_wdata;
            end
            if (sys_rd_en)
                rd_count <= rd_count + 1;
            if (sys_burst_start) begin
                sys_burst_data <= 8'h30;
                burst_take_count <= 0;
            end else if (sys_burst_take) begin
                sys_burst_data <= sys_burst_data + 8'd1;
                burst_take_count <= burst_take_count + 1;
            end
            if (sys_burst_abort)
                burst_abort_count <= burst_abort_count + 1;
        end
    end

    task reset_case;
        begin
            spi_cs_n = 1'b1;
            spi_sck = 1'b0;
            spi_mosi = 1'b0;
            sys_reset = 1'b1;
            repeat (4) @(posedge sys_clk);
            sys_reset = 1'b0;
            repeat (4) @(posedge sys_clk);
        end
    endtask

    task align_case_phase;
        input integer index;
        begin
            @(posedge sys_clk);
            // Cover one complete 20 ns sys_clk period. The extra 0.1 ns
            // avoids a zero-delay race with the testbench clock process.
            #(50 + index * 100);
        end
    endtask

    task spi_byte;
        input [7:0] tx;
        output [7:0] rx;
        integer bit_index;
        begin
            rx = 8'h00;
            for (bit_index = 7; bit_index >= 0; bit_index = bit_index - 1) begin
                // Mode 0 master changes MOSI at the start of the low phase.
                spi_mosi = tx[bit_index];
                #(spi_half_period);
                spi_sck = 1'b1;
                if (sample_mode == 0) begin
                    #1;
                    rx = {rx[6:0], spi_miso};
                    #(spi_half_period - 1);
                end else begin
                    // The current ESP32-P4 IDF 6.2 device leaves sample_point
                    // at PHASE_0, the default half-cycle-delayed MISO sample.
                    #(spi_half_period - 1);
                    rx = {rx[6:0], spi_miso};
                    #1;
                end
                spi_sck = 1'b0;
            end
        end
    endtask

    task transaction_begin;
        begin
            spi_mosi = 1'b0;
            spi_cs_n = 1'b0;
        end
    endtask

    task transaction_end;
        begin
            // Give CS one low half-cycle after the terminal falling edge.
            #(spi_half_period);
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #(2 * spi_half_period);
        end
    endtask

    task spi_write8;
        input [7:0] value;
        reg [7:0] unused_rx;
        begin
            transaction_begin();
            spi_byte(8'h02, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h02, unused_rx);
            spi_byte(value, unused_rx);
            transaction_end();
        end
    endtask

    task spi_read8;
        input [7:0] addr;
        output [7:0] value;
        reg [7:0] unused_rx;
        begin
            transaction_begin();
            spi_byte(8'h03, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(addr, unused_rx);
            spi_byte(8'h00, value);
            transaction_end();
        end
    endtask

    task spi_burst4;
        output integer data_ok;
        reg [7:0] value;
        reg [7:0] unused_rx;
        integer byte_index;
        begin
            data_ok = 1;
            transaction_begin();
            spi_byte(8'h0b, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h00, unused_rx);
            spi_byte(8'h04, unused_rx);
            for (byte_index = 0; byte_index < 4; byte_index = byte_index + 1) begin
                spi_byte(8'h00, value);
                if (value !== (8'h30 + byte_index))
                    data_ok = 0;
            end
            transaction_end();
            repeat (3) @(posedge sys_clk);
            if ((sys_burst_length !== 7'd4) ||
                (burst_take_count != 4) || (burst_abort_count != 0))
                data_ok = 0;
        end
    endtask

    task select_rate;
        input integer index;
        begin
            case (index)
                0: spi_half_period = 50000; // 10 MHz
                1: spi_half_period = 41667; // approximately 12 MHz
                default: spi_half_period = 33333; // approximately 15 MHz
            endcase
        end
    endtask

    initial begin
        for (sample_mode = 0; sample_mode < 2;
             sample_mode = sample_mode + 1) begin
          for (rate_index = 0; rate_index < 3;
               rate_index = rate_index + 1) begin
            result_index = sample_mode * 3 + rate_index;
            write_pass[result_index] = 0;
            read_pass[result_index] = 0;
            burst_pass[result_index] = 0;
            all_pass[result_index] = 0;
            select_rate(rate_index);

            for (phase_index = 0; phase_index < PHASE_COUNT;
                 phase_index = phase_index + 1) begin
                reset_case();
                align_case_phase(phase_index);
                expected_value = 8'h96 ^ phase_index[7:0];
                spi_write8(expected_value);
                repeat (3) @(posedge sys_clk);
                case_write_ok = (scratch === expected_value) &&
                                (wr_count == 1);
                if (case_write_ok)
                    write_pass[result_index] = write_pass[result_index] + 1;

                reset_case();
                align_case_phase(phase_index);
                spi_read8(8'h00, rx_value);
                repeat (3) @(posedge sys_clk);
                case_read_ok = (rx_value === 8'hc5) &&
                               (rd_count == 1);
                if (case_read_ok)
                    read_pass[result_index] = read_pass[result_index] + 1;

                reset_case();
                align_case_phase(phase_index);
                spi_burst4(case_burst_ok);
                if (case_burst_ok)
                    burst_pass[result_index] = burst_pass[result_index] + 1;

                if (case_write_ok && case_read_ok && case_burst_ok)
                    all_pass[result_index] = all_pass[result_index] + 1;
                else
                    $display("CHAR sample_mode=%0d rate_index=%0d phase_ps=%0d write=%0d read=%0d burst=%0d read_value=%02x",
                             sample_mode, rate_index,
                             50 + phase_index * 100, case_write_ok,
                             case_read_ok, case_burst_ok, rx_value);
            end
          end
        end

        $display("SPI_PHASE_RESULT sample=leading rate_mhz=10 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[0], read_pass[0], burst_pass[0], all_pass[0]);
        $display("SPI_PHASE_RESULT sample=leading rate_mhz=12 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[1], read_pass[1], burst_pass[1], all_pass[1]);
        $display("SPI_PHASE_RESULT sample=leading rate_mhz=15 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[2], read_pass[2], burst_pass[2], all_pass[2]);
        $display("SPI_PHASE_RESULT sample=p4_delayed rate_mhz=10 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[3], read_pass[3], burst_pass[3], all_pass[3]);
        $display("SPI_PHASE_RESULT sample=p4_delayed rate_mhz=12 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[4], read_pass[4], burst_pass[4], all_pass[4]);
        $display("SPI_PHASE_RESULT sample=p4_delayed rate_mhz=15 phases=200 write=%0d read=%0d burst=%0d all=%0d",
                 write_pass[5], read_pass[5], burst_pass[5], all_pass[5]);

        if (write_pass[0] != PHASE_COUNT ||
            write_pass[1] != PHASE_COUNT ||
            write_pass[2] != PHASE_COUNT ||
            write_pass[3] != PHASE_COUNT ||
            write_pass[4] != PHASE_COUNT ||
            write_pass[5] != PHASE_COUNT)
            $fatal(1, "FAIL SPI input parser lost a write");
        if (all_pass[4] != PHASE_COUNT)
            $fatal(1, "FAIL P4 delayed-sample 12 MHz matrix did not pass");
        if (all_pass[5] != PHASE_COUNT)
            $display("SPI_PHASE_HAZARD sample=p4_delayed rate_mhz=15 register-read path is not qualified");
        if (all_pass[2] != PHASE_COUNT)
            $display("SPI_PHASE_HAZARD sample=leading rate_mhz=15 MISO path is not qualified");

        $display("PASS tb_pb_spi_bridge_50m_phase_sweep_20260720");
        $finish;
    end
endmodule

`timescale 1ns/1ps

module tb_la_row128_channel_stage64;
    reg clk = 1'b0;
    reg reset = 1'b1;
    wire row_ready;
    reg row_valid = 1'b0;
    reg [5:0] row_chunk = 6'd0;
    reg [2:0] row_pair = 3'd0;
    reg [127:0] row_data = 128'd0;
    reg [15:0] active_mask = 16'hffff;
    reg emit_ready = 1'b0;
    wire emit_valid;
    wire [5:0] emit_chunk;
    wire [3:0] emit_ch;
    wire [63:0] emit_data;

    reg [5:0] exp_chunk [0:255];
    reg [3:0] exp_ch [0:255];
    reg [63:0] exp_data [0:255];
    integer exp_count;
    integer got_count;
    integer errors;
    integer cycle_count;
    integer i;

    always #4 clk = ~clk;

    la_row128_channel_stage64 dut (
        .clk(clk),
        .reset(reset),
        .row_ready(row_ready),
        .row_valid(row_valid),
        .row_chunk(row_chunk),
        .row_pair(row_pair),
        .row_data(row_data),
        .active_mask(active_mask),
        .emit_ready(emit_ready),
        .emit_valid(emit_valid),
        .emit_chunk(emit_chunk),
        .emit_ch(emit_ch),
        .emit_data(emit_data)
    );

    function [63:0] word_value;
        input [5:0] chunk;
        input [3:0] ch;
        integer b;
        begin
            word_value = 64'd0;
            for (b = 0; b < 8; b = b + 1) begin
                word_value[b * 8 +: 8] = {chunk[0], b[2:0], ch[3:0]};
            end
        end
    endfunction

    task push_expected;
        input [5:0] chunk;
        input [3:0] ch;
        begin
            exp_chunk[exp_count] = chunk;
            exp_ch[exp_count] = ch;
            exp_data[exp_count] = word_value(chunk, ch);
            exp_count = exp_count + 1;
        end
    endtask

    task send_row;
        input [5:0] chunk;
        input [2:0] pair;
        input [15:0] mask;
        reg [3:0] even_ch;
        reg [3:0] odd_ch;
        begin
            even_ch = {pair, 1'b0};
            odd_ch = {pair, 1'b1};
            if (mask[even_ch]) begin
                push_expected(chunk, even_ch);
            end
            if (mask[odd_ch]) begin
                push_expected(chunk, odd_ch);
            end

            while (!row_ready) begin
                @(posedge clk);
            end
            @(negedge clk);
            active_mask = mask;
            row_chunk = chunk;
            row_pair = pair;
            row_data = {word_value(chunk, odd_ch), word_value(chunk, even_ch)};
            row_valid = 1'b1;
            @(negedge clk);
            row_valid = 1'b0;
        end
    endtask

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            emit_ready <= 1'b0;
            cycle_count <= 0;
        end else begin
            cycle_count <= cycle_count + 1;
            emit_ready <= (cycle_count[2:0] != 3'd3);
        end
    end

    always @(posedge clk) begin
        if (!reset && emit_valid && emit_ready) begin
            if (got_count >= exp_count) begin
                $display("FAIL unexpected emit chunk=%0d ch=%0d data=%016x",
                         emit_chunk, emit_ch, emit_data);
                errors = errors + 1;
            end else begin
                if ((emit_chunk !== exp_chunk[got_count]) ||
                    (emit_ch !== exp_ch[got_count]) ||
                    (emit_data !== exp_data[got_count])) begin
                    $display("FAIL emit[%0d] got chunk=%0d ch=%0d data=%016x expected chunk=%0d ch=%0d data=%016x",
                             got_count, emit_chunk, emit_ch, emit_data,
                             exp_chunk[got_count], exp_ch[got_count],
                             exp_data[got_count]);
                    errors = errors + 1;
                end
            end
            got_count = got_count + 1;
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/row128_channel_stage64/tb_la_row128_channel_stage64.vcd");
        $dumpvars(0, tb_la_row128_channel_stage64);
`endif
        exp_count = 0;
        got_count = 0;
        errors = 0;

        repeat (8) @(posedge clk);
        reset = 1'b0;

        for (i = 0; i < 8; i = i + 1) begin
            send_row(6'd0, i[2:0], 16'hffff);
        end
        for (i = 0; i < 8; i = i + 1) begin
            send_row(6'd1, i[2:0], 16'h5555);
        end
        for (i = 0; i < 8; i = i + 1) begin
            send_row(6'd2, i[2:0], 16'haaaa);
        end
        for (i = 0; i < 8; i = i + 1) begin
            send_row(6'd3, i[2:0], 16'h00f0);
        end

        repeat (80) @(posedge clk);

        if (got_count != exp_count) begin
            $display("FAIL got_count=%0d exp_count=%0d", got_count, exp_count);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS tb_la_row128_channel_stage64 emitted=%0d", got_count);
        end else begin
            $display("FAIL tb_la_row128_channel_stage64 errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule

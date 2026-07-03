`timescale 1ns/1ps

module tb_sm128_to_cm128_tile8;
    localparam integer TOTAL_TILES_TO_CHECK = 12;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg ce = 1'b0;
    reg [127:0] sm_data = 128'd0;

    wire cm_valid;
    wire [2:0] cm_row;
    wire [127:0] cm_data;
    wire tile_start;

    integer drive_index;
    integer ce_count;
    integer out_tile;
    integer out_row;
    integer checked_rows;

    always #4 clk = ~clk;

    sm128_to_cm128_tile8 dut (
        .clk(clk),
        .reset(reset),
        .ce(ce),
        .sm_data(sm_data),
        .cm_valid(cm_valid),
        .cm_row(cm_row),
        .cm_data(cm_data),
        .tile_start(tile_start)
    );

    function sample_bit;
        input [7:0] tile;
        input [2:0] beat;
        input [2:0] sample_idx;
        input [3:0] ch;
        begin
            sample_bit =
                tile[0] ^ tile[3] ^
                beat[0] ^ (beat[1] & ch[0]) ^ (beat[2] & ch[2]) ^
                sample_idx[0] ^ (sample_idx[1] & ch[2]) ^
                ch[1] ^ ch[3] ^ (tile[1] & sample_idx[2]);
        end
    endfunction

    function [127:0] make_sm_frame;
        input [7:0] tile;
        input [2:0] beat;
        integer sample_idx;
        integer ch;
        begin
            make_sm_frame = 128'd0;
            for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    make_sm_frame[sample_idx * 16 + ch] =
                        sample_bit(tile, beat, sample_idx[2:0], ch[3:0]);
                end
            end
        end
    endfunction

    function [127:0] make_sm_frame_by_index;
        input integer frame_index;
        begin
            make_sm_frame_by_index = make_sm_frame(
                frame_index / 8,
                frame_index % 8
            );
        end
    endfunction

    function [7:0] expected_channel_byte;
        input [7:0] tile;
        input [2:0] beat;
        input [3:0] ch;
        integer sample_idx;
        begin
            expected_channel_byte = 8'd0;
            for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin
                expected_channel_byte[sample_idx] =
                    sample_bit(tile, beat, sample_idx[2:0], ch);
            end
        end
    endfunction

    function [63:0] expected_channel64;
        input [7:0] tile;
        input [3:0] ch;
        integer beat;
        begin
            expected_channel64 = 64'd0;
            for (beat = 0; beat < 8; beat = beat + 1) begin
                expected_channel64[beat * 8 +: 8] =
                    expected_channel_byte(tile, beat[2:0], ch);
            end
        end
    endfunction

    function [127:0] expected_cm_row;
        input [7:0] tile;
        input [2:0] row;
        reg [3:0] even_ch;
        reg [3:0] odd_ch;
        begin
            even_ch = {row, 1'b0};
            odd_ch = {row, 1'b1};
            expected_cm_row = {
                expected_channel64(tile, odd_ch),
                expected_channel64(tile, even_ch)
            };
        end
    endfunction

    initial begin
`ifndef NO_VCD
        $dumpfile("experiments/la_modular_pipeline/reports/sim/tb_sm128_to_cm128_tile8.vcd");
        $dumpvars(0, tb_sm128_to_cm128_tile8);
`endif

        drive_index = 0;
        repeat (4) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;
        ce = 1'b1;
        drive_index = 0;
        sm_data = make_sm_frame_by_index(0);

        forever begin
            @(negedge clk);
            if (!reset && ce) begin
                drive_index = drive_index + 1;
                sm_data = make_sm_frame_by_index(drive_index);
            end
        end
    end

    always @(posedge clk) begin
        #1;
        if (reset) begin
            ce_count <= 0;
            out_tile <= 0;
            out_row <= 0;
            checked_rows <= 0;
        end else if (ce) begin
            if ((ce_count < 8) && cm_valid) begin
                $display("FAIL early cm_valid ce_count=%0d row=%0d data=%032x",
                    ce_count, cm_row, cm_data);
                $finish(1);
            end

            if (ce_count >= 8) begin
                if (!cm_valid) begin
                    $display("FAIL missing cm_valid ce_count=%0d out_tile=%0d out_row=%0d",
                        ce_count, out_tile, out_row);
                    $finish(1);
                end

                if (cm_row !== out_row[2:0]) begin
                    $display("FAIL cm_row got=%0d expected=%0d ce_count=%0d",
                        cm_row, out_row, ce_count);
                    $finish(1);
                end

                if (tile_start !== (out_row == 0)) begin
                    $display("FAIL tile_start got=%0d expected=%0d tile=%0d row=%0d",
                        tile_start, (out_row == 0), out_tile, out_row);
                    $finish(1);
                end

                if (cm_data !== expected_cm_row(out_tile[7:0], out_row[2:0])) begin
                    $display("FAIL cm_data tile=%0d row=%0d expected=%032x got=%032x",
                        out_tile, out_row, expected_cm_row(out_tile[7:0], out_row[2:0]), cm_data);
                    $finish(1);
                end

                checked_rows <= checked_rows + 1;
                if (out_row == 7) begin
                    out_row <= 0;
                    out_tile <= out_tile + 1;
                    if ((out_tile + 1) == TOTAL_TILES_TO_CHECK) begin
                        $display("PASS tb_sm128_to_cm128_tile8 tiles=%0d rows=%0d",
                            TOTAL_TILES_TO_CHECK, checked_rows + 1);
                        $finish;
                    end
                end else begin
                    out_row <= out_row + 1;
                end
            end

            ce_count <= ce_count + 1;
        end
    end
endmodule

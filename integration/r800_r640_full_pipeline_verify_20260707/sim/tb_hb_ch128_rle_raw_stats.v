`timescale 1ns/1ps

module tb_hb_ch128_rle_raw_stats;
    localparam integer BLOCK_TILES = 16;
    localparam integer BLOCK_BYTES = BLOCK_TILES * 8;
    localparam integer BLOCKS = 4;
    localparam integer TOTAL_FRAMES = BLOCKS * BLOCK_BYTES;
    localparam integer FLUSH_FRAMES = 16;

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg ce = 1'b0;
    reg [127:0] sm_data = 128'd0;

    wire cm_valid;
    wire [2:0] cm_row;
    wire [127:0] cm_data;
    wire cm_tile_start;

    wire stat_valid;
    wire [15:0] stat_mode_map;
    wire stat_sync_error;

    integer drive_index;
    integer maps_seen;

    always #4 clk = ~clk;

    sm128_to_cm128_tile8 converter (
        .clk(clk),
        .reset(reset),
        .ce(ce),
        .sm_data(sm_data),
        .cm_valid(cm_valid),
        .cm_row(cm_row),
        .cm_data(cm_data),
        .tile_start(cm_tile_start)
    );

    hb_ch128_rle_raw_stats #(
        .BLOCK_TILES(BLOCK_TILES),
        .ENABLE_SYNC_CHECK(1'b1)
    ) stats (
        .clk(clk),
        .reset(reset),
        .in_valid(cm_valid),
        .in_tile_start(cm_tile_start),
        .in_row(cm_row),
        .in_data(cm_data),
        .stat_valid(stat_valid),
        .stat_mode_map(stat_mode_map),
        .stat_sync_error(stat_sync_error)
    );

    function [7:0] channel_byte;
        input integer block_idx;
        input integer byte_idx;
        input integer ch;
        begin
            case (block_idx)
                0: begin
                    channel_byte = ch[7:0];
                end
                1: begin
                    channel_byte = byte_idx[7:0] + (ch[7:0] * 8'd17);
                end
                2: begin
                    if (ch[0] == 1'b0) begin
                        channel_byte = 8'h80 + ch[7:0];
                    end else begin
                        channel_byte = byte_idx[7:0] ^ (ch[7:0] * 8'h1d);
                    end
                end
                3: begin
                    if (ch == 0) begin
                        channel_byte = (byte_idx >= 126) ? 8'd62 : (byte_idx[7:0] >> 1);
                    end else if (ch == 1) begin
                        channel_byte = byte_idx[7:0] >> 1;
                    end else begin
                        channel_byte = 8'h40 + ch[7:0];
                    end
                end
                default: begin
                    channel_byte = 8'd0;
                end
            endcase
        end
    endfunction

    function [127:0] make_sm_frame;
        input integer frame_index;
        integer block_idx;
        integer byte_idx;
        integer sample_idx;
        integer ch;
        reg [7:0] ch_byte;
        begin
            block_idx = frame_index / BLOCK_BYTES;
            byte_idx = frame_index % BLOCK_BYTES;
            make_sm_frame = 128'd0;
            for (sample_idx = 0; sample_idx < 8; sample_idx = sample_idx + 1) begin
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    ch_byte = channel_byte(block_idx, byte_idx, ch);
                    make_sm_frame[sample_idx * 16 + ch] = ch_byte[sample_idx];
                end
            end
        end
    endfunction

    function [15:0] expected_map;
        input integer block_idx;
        begin
            case (block_idx)
                0: expected_map = 16'hffff;
                1: expected_map = 16'h0000;
                2: expected_map = 16'h5555;
                3: expected_map = 16'hfffd;
                default: expected_map = 16'h0000;
            endcase
        end
    endfunction

    initial begin
`ifndef NO_VCD
        $dumpfile("hb_ip/reports/sim/tb_hb_ch128_rle_raw_stats.vcd");
        $dumpvars(0, tb_hb_ch128_rle_raw_stats);
`endif

        drive_index = 0;
        maps_seen = 0;
        repeat (4) @(posedge clk);
        @(negedge clk);
        reset = 1'b0;
        ce = 1'b1;
        sm_data = make_sm_frame(0);

        while (drive_index < (TOTAL_FRAMES + FLUSH_FRAMES - 1)) begin
            @(negedge clk);
            drive_index = drive_index + 1;
            sm_data = make_sm_frame(drive_index);
        end

        repeat (64) @(posedge clk);
        $display("FAIL timeout maps_seen=%0d sync_error=%0d", maps_seen, stat_sync_error);
        $finish(1);
    end

    always @(posedge clk) begin
        #1;
        if (reset) begin
            maps_seen <= 0;
        end else begin
            if (stat_sync_error) begin
                $display("FAIL stat_sync_error asserted at maps_seen=%0d", maps_seen);
                $finish(1);
            end

            if (stat_valid) begin
                if (stat_mode_map !== expected_map(maps_seen)) begin
                    $display("FAIL map block=%0d expected=%04x got=%04x",
                        maps_seen, expected_map(maps_seen), stat_mode_map);
                    $finish(1);
                end

                maps_seen <= maps_seen + 1;
                if ((maps_seen + 1) == BLOCKS) begin
                    $display("PASS tb_hb_ch128_rle_raw_stats blocks=%0d last_map=%04x",
                        BLOCKS, stat_mode_map);
                    $finish;
                end
            end
        end
    end
endmodule

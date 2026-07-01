`timescale 1ns/1ps

`ifndef TB_PRESSURE_BLOCKS
`define TB_PRESSURE_BLOCKS 32
`endif

`ifndef TB_PRESSURE_RAW_CH
`define TB_PRESSURE_RAW_CH 0
`endif

`ifndef TB_PRESSURE_FORCE_RAW
`define TB_PRESSURE_FORCE_RAW 0
`endif

`ifndef TB_PRESSURE_MAX_CAP_CYCLES
`define TB_PRESSURE_MAX_CAP_CYCLES 200000
`endif

module tb_la_encoder_pressure16;
    localparam integer REQUEST_BLOCKS = `TB_PRESSURE_BLOCKS;
    localparam integer RAW_CHANNELS = `TB_PRESSURE_RAW_CH;
    localparam integer FORCE_RAW = `TB_PRESSURE_FORCE_RAW;
    localparam integer MAX_CAP_CYCLES = `TB_PRESSURE_MAX_CAP_CYCLES;

    reg cap_clk = 1'b0;
    reg enc_clk = 1'b0;
    reg out_clk = 1'b0;
    reg reset = 1'b1;
    reg enable = 1'b0;
    reg force_raw = FORCE_RAW != 0;
    reg [127:0] channel_major = 128'd0;

    wire out_valid;
    wire [15:0] out_data;
    wire overflow;
    wire [15:0] block_seq;
    wire capture_active;
    wire encoder_busy;
    wire [9:0] out_fifo_level;

    integer ch;
    integer cap_cycles = 0;
    integer enc_cycles = 0;
    integer out_cycles = 0;
    integer out_words = 0;
    integer header_words = 0;
    integer quiet_out_cycles = 0;
    integer max_used_slots = 0;
    integer min_free_slots = 8;
    integer first_overflow_cycle = -1;
    integer first_overflow_block = -1;

    la_raw_rle_mix_encoder16 #(
        .BLOCK_FRAMES(64),
        .RLE_MARGIN_WORDS(4),
        .FORCE_RAW_ONLY(0),
        .DESC_SYNC(0)
    ) dut (
        .cap_clk(cap_clk),
        .enc_clk(enc_clk),
        .out_clk(out_clk),
        .reset(reset),
        .enable(enable),
        .force_raw(force_raw),
        .channel_major(channel_major),
        .test_mode(1'b0),
        .out_valid(out_valid),
        .out_data(out_data),
        .overflow(overflow),
        .block_seq(block_seq),
        .capture_active(capture_active),
        .encoder_busy(encoder_busy),
        .out_fifo_level(out_fifo_level)
    );

    wire [4:0] used_slots = 5'd8 - {1'b0, dut.free_count};

    always #4 cap_clk = ~cap_clk;
    always #8 enc_clk = ~enc_clk;
    always #4 out_clk = ~out_clk;

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            cap_cycles <= 0;
            channel_major <= 128'd0;
            enable <= 1'b0;
            max_used_slots <= 0;
            min_free_slots <= 8;
            first_overflow_cycle <= -1;
            first_overflow_block <= -1;
        end else begin
            cap_cycles <= cap_cycles + 1;
            enable <= (block_seq < REQUEST_BLOCKS[15:0]) && !overflow;

            for (ch = 0; ch < 16; ch = ch + 1) begin
                if ((FORCE_RAW != 0) || (ch < RAW_CHANNELS)) begin
                    channel_major[ch * 8 +: 8] <= cap_cycles[7:0] + ch[7:0] * 8'h11;
                end else begin
                    channel_major[ch * 8 +: 8] <= 8'h00;
                end
            end

            if (used_slots > max_used_slots) begin
                max_used_slots <= used_slots;
            end
            if (dut.free_count < min_free_slots) begin
                min_free_slots <= dut.free_count;
            end
            if (overflow && first_overflow_cycle < 0) begin
                first_overflow_cycle <= cap_cycles;
                first_overflow_block <= block_seq;
            end
        end
    end

    always @(posedge enc_clk or posedge reset) begin
        if (reset) begin
            enc_cycles <= 0;
        end else begin
            enc_cycles <= enc_cycles + 1;
        end
    end

    always @(posedge out_clk or posedge reset) begin
        if (reset) begin
            out_cycles <= 0;
            out_words <= 0;
            header_words <= 0;
            quiet_out_cycles <= 0;
        end else begin
            out_cycles <= out_cycles + 1;
            if (out_valid) begin
                out_words <= out_words + 1;
                quiet_out_cycles <= 0;
                if (out_data == 16'haa55) begin
                    header_words <= header_words + 1;
                end
            end else begin
                quiet_out_cycles <= quiet_out_cycles + 1;
            end
        end
    end

    initial begin
`ifndef NO_VCD
        $dumpfile("reports/sim/encoder_pressure16/tb_la_encoder_pressure16.vcd");
        $dumpvars(0, tb_la_encoder_pressure16);
`endif

        repeat (8) @(posedge cap_clk);
        reset = 1'b0;

        while (cap_cycles < MAX_CAP_CYCLES) begin
            @(posedge cap_clk);
            if (((block_seq >= REQUEST_BLOCKS[15:0]) || overflow) &&
                !capture_active && !encoder_busy && (quiet_out_cycles > 64)) begin
                $display("RESULT pressure raw_ch=%0d force_raw=%0d request_blocks=%0d captured_blocks=%0d overflow=%0d first_overflow_cycle=%0d first_overflow_block=%0d max_used_slots=%0d min_free_slots=%0d out_words=%0d header_words=%0d cap_cycles=%0d enc_cycles=%0d out_cycles=%0d",
                    RAW_CHANNELS,
                    FORCE_RAW,
                    REQUEST_BLOCKS,
                    block_seq,
                    overflow,
                    first_overflow_cycle,
                    first_overflow_block,
                    max_used_slots,
                    min_free_slots,
                    out_words,
                    header_words,
                    cap_cycles,
                    enc_cycles,
                    out_cycles);
                $finish;
            end
        end

        $display("FAIL pressure timeout raw_ch=%0d force_raw=%0d request_blocks=%0d captured_blocks=%0d overflow=%0d max_used_slots=%0d out_words=%0d enc_state=%0d free_count=%0d",
            RAW_CHANNELS,
            FORCE_RAW,
            REQUEST_BLOCKS,
            block_seq,
            overflow,
            max_used_slots,
            out_words,
            dut.enc_state,
            dut.free_count);
        $finish(1);
    end
endmodule

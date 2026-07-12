`timescale 1ns / 1ps

// Shared-control sixteen-channel channel-major raw ring.
//
// Physical bank N stores global channels N*4..N*4+3. Every memory word is
// four consecutive bytes from one channel and every address is exactly
// {slot[1:0], channel_in_group[1:0], word_index[4:0]}.
module pb_cm_ring_stats_16ch_shared_20260712 (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable,
    input  wire         slot_available,
    input  wire         next_block_permit,
    input  wire [15:0]  channel_enable,
    input  wire         channel_any_enabled,
    input  wire         source_valid,
    input  wire [127:0] channel_major,
    input  wire [15:0]  byte_changed,

    output reg          input_block_done,
    output reg          block_commit,
    output reg  [1:0]   capture_slot,
    output reg          capacity_stop,
    output reg          error,

    input  wire [3:0]   fast_rd_en,
    input  wire [8:0]   fast_rd_addr,
    output wire [143:0] fast_rd_data,
    output reg  [3:0]   fast_rd_valid
);
    // Four independent 512x36 SDP memories. The physical bank number is the
    // upper two bits of global channel index; local channel is in the address.
    reg [35:0] mem_bank0 [0:511];
    reg [35:0] mem_bank1 [0:511];
    reg [35:0] mem_bank2 [0:511];
    reg [35:0] mem_bank3 [0:511];

    // State and producer ownership must observe clear on the same capture
    // edge. The run counters use four delayed local copies below so this
    // control does not become a 96-register high-fanout timing path.
    wire ring_clear = cap_clear;
    (* syn_keep = "true" *) reg run_clear_b0_q;
    (* syn_keep = "true" *) reg run_clear_b1_q;
    (* syn_keep = "true" *) reg run_clear_b2_q;
    (* syn_keep = "true" *) reg run_clear_b3_q;
    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            run_clear_b0_q <= 1'b1;
            run_clear_b1_q <= 1'b1;
            run_clear_b2_q <= 1'b1;
            run_clear_b3_q <= 1'b1;
        end else begin
            run_clear_b0_q <= cap_clear;
            run_clear_b1_q <= cap_clear;
            run_clear_b2_q <= cap_clear;
            run_clear_b3_q <= cap_clear;
        end
    end

    reg         block_active;
    reg [4:0]   word_index;
    reg         word30_phase;
    reg         word31_phase;
    reg [3:0]   pack_phase_oh;
    // Rotating 384-bit stage buffer. Before input phase 3 it is three
    // 128-bit byte planes (byte0/byte1/byte2 for all channels). Phase 3
    // repacks it as three 128-bit pending-word planes (local ch1/ch2/ch3).
    // Each following input phase overwrites the plane just read by the RAM
    // write port, so pack and pending storage share the same 384 flip-flops.
    reg [383:0] stage_buffer;
    reg [23:0]  run_m1_sat_b0;
    reg [23:0]  run_m1_sat_b1;
    reg [23:0]  run_m1_sat_b2;
    reg [23:0]  run_m1_sat_b3;
    wire [95:0] run_m1_sat = {
        run_m1_sat_b3, run_m1_sat_b2, run_m1_sat_b1, run_m1_sat_b0};

    reg         pending_valid;
    reg [1:0]   pending_phase;
    reg [1:0]   pending_slot;
    reg [4:0]   pending_word_idx;
    reg         pending_word31;

    // Metadata for the twelve delayed local channels. This is kept separate
    // from the 32-bit pending data so the data queue remains exactly 3x32 per
    // physical bank while a following block may already update run state.
    reg [47:0] pending_meta;
    // Word 30 stores the low four bits of run_m1 after bytes 0..123. Word 31
    // sideband is {reserved, final_raw_sat, final_run_m1[5:4]}. The encoder
    // reconstructs final low bits from base_low plus changes in bytes124..127.

    wire can_start_block = capture_enable && channel_any_enabled &&
                           slot_available &&
                           !capacity_stop && !ring_clear && !reset;
    // capture_enable/channel_enable/slot ownership only decide whether phase 0
    // may start. Once a block is active, source_valid is the beat-aligned
    // qualifier; keeping the start cone out of the steady-state write path is
    // important for the 100 MHz BSRAM interface.
    wire start_sample = source_valid && can_start_block;
    wire continue_sample = source_valid && block_active &&
                           !ring_clear && !reset;
    wire accept_sample = start_sample || continue_sample;
    wire [4:0] current_word_idx = word_index;
    wire direct_write = continue_sample && pack_phase_oh[3];
    wire last_sample = direct_write && (&word_index);
    wire stats_last_sample = direct_write && word31_phase;
    wire [8:0] direct_addr = {capture_slot, 2'd0, current_word_idx};
    wire [8:0] pending_addr = {pending_slot, pending_phase,
                               pending_word_idx};

    function [5:0] sat_run_next;
        input [5:0] old_run_m1;
        input       changed;
        begin
            if (changed && (old_run_m1 != 6'h3f))
                sat_run_next = old_run_m1 + 6'd1;
            else
                sat_run_next = old_run_m1;
        end
    endfunction

    wire [95:0] run_advance;
    genvar run_ch;
    generate
        for (run_ch = 0; run_ch < 16; run_ch = run_ch + 1) begin : gen_run
            wire [5:0] previous_run =
                run_m1_sat[run_ch * 6 +: 6];
            assign run_advance[run_ch * 6 +: 6] =
                sat_run_next(previous_run, byte_changed[run_ch]);
        end
    endgenerate

    function [3:0] stats_sideband;
        input       is_word30;
        input       is_word31;
        input [5:0] final_run_m1;
        begin
            if (is_word30)
                stats_sideband = final_run_m1[3:0];
            else if (is_word31)
                stats_sideband = {1'b0,
                                  (final_run_m1 == 6'h3f),
                                  final_run_m1[5:4]};
            else
                stats_sideband = 4'd0;
        end
    endfunction

    wire [31:0] complete_ch0 = {channel_major[7:0],
        stage_buffer[263:256], stage_buffer[135:128],
        stage_buffer[7:0]};
    wire [31:0] complete_ch1 = {channel_major[15:8],
        stage_buffer[271:264], stage_buffer[143:136],
        stage_buffer[15:8]};
    wire [31:0] complete_ch2 = {channel_major[23:16],
        stage_buffer[279:272], stage_buffer[151:144],
        stage_buffer[23:16]};
    wire [31:0] complete_ch3 = {channel_major[31:24],
        stage_buffer[287:280], stage_buffer[159:152],
        stage_buffer[31:24]};
    wire [31:0] complete_ch4 = {channel_major[39:32],
        stage_buffer[295:288], stage_buffer[167:160],
        stage_buffer[39:32]};
    wire [31:0] complete_ch5 = {channel_major[47:40],
        stage_buffer[303:296], stage_buffer[175:168],
        stage_buffer[47:40]};
    wire [31:0] complete_ch6 = {channel_major[55:48],
        stage_buffer[311:304], stage_buffer[183:176],
        stage_buffer[55:48]};
    wire [31:0] complete_ch7 = {channel_major[63:56],
        stage_buffer[319:312], stage_buffer[191:184],
        stage_buffer[63:56]};
    wire [31:0] complete_ch8 = {channel_major[71:64],
        stage_buffer[327:320], stage_buffer[199:192],
        stage_buffer[71:64]};
    wire [31:0] complete_ch9 = {channel_major[79:72],
        stage_buffer[335:328], stage_buffer[207:200],
        stage_buffer[79:72]};
    wire [31:0] complete_ch10 = {channel_major[87:80],
        stage_buffer[343:336], stage_buffer[215:208],
        stage_buffer[87:80]};
    wire [31:0] complete_ch11 = {channel_major[95:88],
        stage_buffer[351:344], stage_buffer[223:216],
        stage_buffer[95:88]};
    wire [31:0] complete_ch12 = {channel_major[103:96],
        stage_buffer[359:352], stage_buffer[231:224],
        stage_buffer[103:96]};
    wire [31:0] complete_ch13 = {channel_major[111:104],
        stage_buffer[367:360], stage_buffer[239:232],
        stage_buffer[111:104]};
    wire [31:0] complete_ch14 = {channel_major[119:112],
        stage_buffer[375:368], stage_buffer[247:240],
        stage_buffer[119:112]};
    wire [31:0] complete_ch15 = {channel_major[127:120],
        stage_buffer[383:376], stage_buffer[255:248],
        stage_buffer[127:120]};

    // Pending layout is three 128-bit planes. Within each plane, each bank
    // owns one 32-bit completed channel word.
    wire [31:0] pending_data_b0 =
        (pending_phase == 2'd1) ? stage_buffer[31:0] :
        (pending_phase == 2'd2) ? stage_buffer[159:128] :
                                  stage_buffer[287:256];
    wire [31:0] pending_data_b1 =
        (pending_phase == 2'd1) ? stage_buffer[63:32] :
        (pending_phase == 2'd2) ? stage_buffer[191:160] :
                                  stage_buffer[319:288];
    wire [31:0] pending_data_b2 =
        (pending_phase == 2'd1) ? stage_buffer[95:64] :
        (pending_phase == 2'd2) ? stage_buffer[223:192] :
                                  stage_buffer[351:320];
    wire [31:0] pending_data_b3 =
        (pending_phase == 2'd1) ? stage_buffer[127:96] :
        (pending_phase == 2'd2) ? stage_buffer[255:224] :
                                  stage_buffer[383:352];

    wire [3:0] pending_meta_b0 =
        (pending_phase == 2'd1) ? pending_meta[3:0] :
        (pending_phase == 2'd2) ? pending_meta[7:4] :
                                  pending_meta[11:8];
    wire [3:0] pending_meta_b1 =
        (pending_phase == 2'd1) ? pending_meta[15:12] :
        (pending_phase == 2'd2) ? pending_meta[19:16] :
                                  pending_meta[23:20];
    wire [3:0] pending_meta_b2 =
        (pending_phase == 2'd1) ? pending_meta[27:24] :
        (pending_phase == 2'd2) ? pending_meta[31:28] :
                                  pending_meta[35:32];
    wire [3:0] pending_meta_b3 =
        (pending_phase == 2'd1) ? pending_meta[39:36] :
        (pending_phase == 2'd2) ? pending_meta[43:40] :
                                  pending_meta[47:44];

    wire [3:0] direct_sideband_b0 = stats_sideband(
        word30_phase, word31_phase, run_advance[5:0]);
    wire [3:0] direct_sideband_b1 = stats_sideband(
        word30_phase, word31_phase, run_advance[29:24]);
    wire [3:0] direct_sideband_b2 = stats_sideband(
        word30_phase, word31_phase, run_advance[53:48]);
    wire [3:0] direct_sideband_b3 = stats_sideband(
        word30_phase, word31_phase, run_advance[77:72]);
    wire [3:0] delayed_sideband_b0 = pending_meta_b0;
    wire [3:0] delayed_sideband_b1 = pending_meta_b1;
    wire [3:0] delayed_sideband_b2 = pending_meta_b2;
    wire [3:0] delayed_sideband_b3 = pending_meta_b3;
    wire write_collision = direct_write && pending_valid;
    wire ring_write_enable = pending_valid || direct_write;
    wire [8:0] ring_write_addr = pending_valid ? pending_addr : direct_addr;
    wire [35:0] ring_write_data_b0 = pending_valid ?
        {delayed_sideband_b0, pending_data_b0} :
        {direct_sideband_b0, complete_ch0};
    wire [35:0] ring_write_data_b1 = pending_valid ?
        {delayed_sideband_b1, pending_data_b1} :
        {direct_sideband_b1, complete_ch4};
    wire [35:0] ring_write_data_b2 = pending_valid ?
        {delayed_sideband_b2, pending_data_b2} :
        {direct_sideband_b2, complete_ch8};
    wire [35:0] ring_write_data_b3 = pending_valid ?
        {delayed_sideband_b3, pending_data_b3} :
        {direct_sideband_b3, complete_ch12};

    // One registered RAM command per bank. The extra stage keeps byte/run
    // comparison and the rotating packer out of the physical BSRAM DI path
    // while preserving one write command per capture clock.
    reg         ram_write_valid_q;
    reg [8:0]   ram_write_addr_q;
    reg [35:0]  ram_write_data_b0_q;
    reg [35:0]  ram_write_data_b1_q;
    reg [35:0]  ram_write_data_b2_q;
    reg [35:0]  ram_write_data_b3_q;
    reg         ram_write_commit_q;

    // One write port per physical bank. A phase-3 input writes local channel
    // zero directly. The next three clocks drain local channels one through
    // three from the rotating stage buffer.
    always @(posedge cap_clk) begin
        if (!reset && !ring_clear && ram_write_valid_q)
            mem_bank0[ram_write_addr_q] <= ram_write_data_b0_q;
    end

    always @(posedge cap_clk) begin
        if (!reset && !ring_clear && ram_write_valid_q)
            mem_bank1[ram_write_addr_q] <= ram_write_data_b1_q;
    end

    always @(posedge cap_clk) begin
        if (!reset && !ring_clear && ram_write_valid_q)
            mem_bank2[ram_write_addr_q] <= ram_write_data_b2_q;
    end

    always @(posedge cap_clk) begin
        if (!reset && !ring_clear && ram_write_valid_q)
            mem_bank3[ram_write_addr_q] <= ram_write_data_b3_q;
    end

    // The rotating data store has one shallow phase mux only. Capture/slot
    // permission updates the block state below, but never enters these 384 D
    // inputs; while idle, phase is zero and an unaccepted plane0 write is
    // harmless because the eventual first valid beat overwrites it.
    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            stage_buffer[127:0] <= 128'd0;
        end else if (source_valid) begin
            if (pack_phase_oh[0]) begin
                stage_buffer[127:0] <= channel_major;
            end else if (pack_phase_oh[3]) begin
                stage_buffer[31:0] <= complete_ch1;
                stage_buffer[63:32] <= complete_ch5;
                stage_buffer[95:64] <= complete_ch9;
                stage_buffer[127:96] <= complete_ch13;
            end
        end
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            stage_buffer[255:128] <= 128'd0;
        end else if (source_valid) begin
            if (pack_phase_oh[1]) begin
                stage_buffer[255:128] <= channel_major;
            end else if (pack_phase_oh[3]) begin
                stage_buffer[159:128] <= complete_ch2;
                stage_buffer[191:160] <= complete_ch6;
                stage_buffer[223:192] <= complete_ch10;
                stage_buffer[255:224] <= complete_ch14;
            end
        end
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            stage_buffer[383:256] <= 128'd0;
        end else if (source_valid) begin
            if (pack_phase_oh[2]) begin
                stage_buffer[383:256] <= channel_major;
            end else if (pack_phase_oh[3]) begin
                stage_buffer[287:256] <= complete_ch3;
                stage_buffer[319:288] <= complete_ch7;
                stage_buffer[351:320] <= complete_ch11;
                stage_buffer[383:352] <= complete_ch15;
            end
        end
    end

    // Clear at the block's final sample after its combinational run_advance
    // has fed both word-31 sidebands. The following block therefore starts
    // from zero without putting first_sample/block_active on 96 counter D
    // inputs. All non-final accepted samples use continue_sample as CE.
    always @(posedge cap_clk or posedge reset) begin
        if (reset)
            run_m1_sat_b0 <= 24'd0;
        else if (run_clear_b0_q || stats_last_sample)
            run_m1_sat_b0 <= 24'd0;
        else if (continue_sample)
            run_m1_sat_b0 <= run_advance[23:0];
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset)
            run_m1_sat_b1 <= 24'd0;
        else if (run_clear_b1_q || stats_last_sample)
            run_m1_sat_b1 <= 24'd0;
        else if (continue_sample)
            run_m1_sat_b1 <= run_advance[47:24];
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset)
            run_m1_sat_b2 <= 24'd0;
        else if (run_clear_b2_q || stats_last_sample)
            run_m1_sat_b2 <= 24'd0;
        else if (continue_sample)
            run_m1_sat_b2 <= run_advance[71:48];
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset)
            run_m1_sat_b3 <= 24'd0;
        else if (run_clear_b3_q || stats_last_sample)
            run_m1_sat_b3 <= 24'd0;
        else if (continue_sample)
            run_m1_sat_b3 <= run_advance[95:72];
    end

    always @(posedge cap_clk or posedge reset) begin
        if (reset) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            pending_valid <= 1'b0;
            pending_phase <= 2'd1;
            pending_slot <= 2'd0;
            pending_word_idx <= 5'd0;
            pending_word31 <= 1'b0;
            pending_meta <= 48'd0;
            ram_write_valid_q <= 1'b0;
            ram_write_addr_q <= 9'd0;
            ram_write_data_b0_q <= 36'd0;
            ram_write_data_b1_q <= 36'd0;
            ram_write_data_b2_q <= 36'd0;
            ram_write_data_b3_q <= 36'd0;
            ram_write_commit_q <= 1'b0;
            input_block_done <= 1'b0;
            block_commit <= 1'b0;
            capture_slot <= 2'd0;
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else if (ring_clear) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            pending_valid <= 1'b0;
            pending_phase <= 2'd1;
            pending_slot <= 2'd0;
            pending_word_idx <= 5'd0;
            pending_word31 <= 1'b0;
            ram_write_valid_q <= 1'b0;
            ram_write_commit_q <= 1'b0;
            input_block_done <= 1'b0;
            block_commit <= 1'b0;
            capture_slot <= 2'd0;
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else begin
            input_block_done <= 1'b0;
            block_commit <= ram_write_commit_q;
            ram_write_valid_q <= ring_write_enable;
            ram_write_commit_q <= ring_write_enable && pending_valid &&
                (pending_phase == 2'd3) &&
                pending_word31 && !write_collision;
            ram_write_addr_q <= ring_write_addr;
            ram_write_data_b0_q <= ring_write_data_b0;
            ram_write_data_b1_q <= ring_write_data_b1;
            ram_write_data_b2_q <= ring_write_data_b2;
            ram_write_data_b3_q <= ring_write_data_b3;

            if (pending_valid) begin
                if (pending_phase == 2'd3) begin
                    pending_valid <= 1'b0;
                    pending_phase <= 2'd1;
                end else begin
                    pending_phase <= pending_phase + 2'd1;
                end
            end

            if (accept_sample) begin
                pack_phase_oh <= {pack_phase_oh[2:0], pack_phase_oh[3]};
                if (pack_phase_oh[3]) begin
                    word_index <= word_index + 5'd1;
                    word30_phase <= (word_index == 5'd29);
                    word31_phase <= (word_index == 5'd30);
                end

                if (!block_active)
                    block_active <= 1'b1;

                if (direct_write) begin
                    if (pending_valid) begin
                        error <= 1'b1;
                        capacity_stop <= 1'b1;
`ifdef SIM
                        $display("ERROR shared CM ring: direct/pending write collision");
                        $stop;
`endif
                    end else begin
                        pending_valid <= 1'b1;
                        pending_phase <= 2'd1;
                        pending_slot <= capture_slot;
                        pending_word_idx <= current_word_idx;
                        pending_word31 <= word31_phase;

                        pending_meta <= {
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[95:90]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[89:84]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[83:78]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[71:66]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[65:60]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[59:54]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[47:42]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[41:36]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[35:30]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[23:18]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[17:12]),
                            stats_sideband(word30_phase, word31_phase,
                                run_advance[11:6])
                        };
                    end
                end

                if (last_sample) begin
                    input_block_done <= 1'b1;
                    block_active <= 1'b0;
                    capture_slot <= capture_slot + 2'd1;
                    if (!next_block_permit)
                        capacity_stop <= 1'b1;
                end
            end

            if (capture_enable && channel_any_enabled && !block_active &&
                !slot_available)
                capacity_stop <= 1'b1;
        end
    end

    // Independent synchronous read port for each physical bank. The shared
    // address already contains local channel and word index.
    reg [35:0] rd_data0;
    reg [35:0] rd_data1;
    reg [35:0] rd_data2;
    reg [35:0] rd_data3;

    always @(posedge fast_clk) begin
        if (fast_rd_en[0])
            rd_data0 <= mem_bank0[fast_rd_addr];
    end

    always @(posedge fast_clk) begin
        if (fast_rd_en[1])
            rd_data1 <= mem_bank1[fast_rd_addr];
    end

    always @(posedge fast_clk) begin
        if (fast_rd_en[2])
            rd_data2 <= mem_bank2[fast_rd_addr];
    end

    always @(posedge fast_clk) begin
        if (fast_rd_en[3])
            rd_data3 <= mem_bank3[fast_rd_addr];
    end

    always @(posedge fast_clk or posedge reset) begin
        if (reset)
            fast_rd_valid <= 4'd0;
        else if (fast_clear)
            fast_rd_valid <= 4'd0;
        else
            fast_rd_valid <= fast_rd_en;
    end

    assign fast_rd_data = {rd_data3, rd_data2, rd_data1, rd_data0};
endmodule

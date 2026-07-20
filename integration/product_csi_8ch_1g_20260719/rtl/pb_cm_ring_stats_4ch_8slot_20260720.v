`timescale 1ns / 1ps

// Four-channel, eight-slot channel-major raw ring. Each 1024x36 logical
// address is {slot[2:0], channel[1:0], word[4:0]}. slot[2] explicitly selects
// one of two 512x36 BSRAMs; the remaining nine bits address that BSRAM.
module pb_cm_ring_stats_4ch_8slot_20260720 (
    input  wire         cap_clk,
    input  wire         fast_clk,
    input  wire         cap_reset,
    input  wire         fast_reset,
    input  wire         cap_clear,
    input  wire         fast_clear,

    input  wire         capture_enable,
    input  wire         slot_available,
    input  wire         next_block_permit,
    input  wire [3:0]   channel_enable,
    input  wire         channel_any_enabled,
    input  wire         source_valid,
    input  wire [31:0]  channel_major,
    input  wire [3:0]   byte_changed,

    output reg          input_block_done,
    output reg          block_commit,
    output reg  [2:0]   capture_slot,
    output wire         sample_accept,
    output reg          capacity_stop,
    output reg          error,

    input  wire         fast_rd_en,
    input  wire [9:0]   fast_rd_addr,
    output wire [35:0]  fast_rd_data,
    output reg          fast_rd_valid
);
    reg [35:0] mem_slot0_3 [0:511];
    reg [35:0] mem_slot4_7 [0:511];

    wire ring_clear = cap_clear;
    (* syn_keep = "true" *) reg run_clear_q;
    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run_clear_q <= 1'b1;
        else
            run_clear_q <= cap_clear;
    end

    reg        block_active;
    reg [4:0]  word_index;
    reg        word30_phase;
    reg        word31_phase;
    reg [3:0]  pack_phase_oh;
    reg [95:0] stage_buffer;
    reg [23:0] run_m1_sat;

    reg        pending_valid;
    reg [1:0]  pending_channel;
    reg [2:0]  pending_slot;
    reg [4:0]  pending_word_idx;
    reg        pending_word31;
    reg [11:0] pending_meta;

    wire can_start_block = capture_enable && channel_any_enabled &&
                           slot_available && !capacity_stop &&
                           !ring_clear && !cap_reset;
    wire start_sample = source_valid && can_start_block;
    wire continue_sample = source_valid && block_active &&
                            !ring_clear && !cap_reset;
    wire accept_sample = start_sample || continue_sample;
    assign sample_accept = accept_sample;
    wire direct_write = continue_sample && pack_phase_oh[3];
    wire last_sample = direct_write && (&word_index);
    wire stats_last_sample = direct_write && word31_phase;

    function [5:0] sat_run_next;
        input [5:0] old_run_m1;
        input       changed;
        begin
            if (changed && old_run_m1 != 6'h3f)
                sat_run_next = old_run_m1 + 6'd1;
            else
                sat_run_next = old_run_m1;
        end
    endfunction

    wire [23:0] run_advance;
    genvar run_ch;
    generate
        for (run_ch = 0; run_ch < 4; run_ch = run_ch + 1) begin : gen_run
            assign run_advance[run_ch * 6 +: 6] = sat_run_next(
                run_m1_sat[run_ch * 6 +: 6], byte_changed[run_ch]);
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
        stage_buffer[71:64], stage_buffer[39:32], stage_buffer[7:0]};
    wire [31:0] complete_ch1 = {channel_major[15:8],
        stage_buffer[79:72], stage_buffer[47:40], stage_buffer[15:8]};
    wire [31:0] complete_ch2 = {channel_major[23:16],
        stage_buffer[87:80], stage_buffer[55:48], stage_buffer[23:16]};
    wire [31:0] complete_ch3 = {channel_major[31:24],
        stage_buffer[95:88], stage_buffer[63:56], stage_buffer[31:24]};

    wire [31:0] pending_data =
        (pending_channel == 2'd1) ? stage_buffer[31:0] :
        (pending_channel == 2'd2) ? stage_buffer[63:32] :
                                    stage_buffer[95:64];
    wire [3:0] pending_sideband =
        (pending_channel == 2'd1) ? pending_meta[3:0] :
        (pending_channel == 2'd2) ? pending_meta[7:4] :
                                    pending_meta[11:8];
    wire [3:0] direct_sideband = stats_sideband(
        word30_phase, word31_phase, run_advance[5:0]);

    wire write_collision = direct_write && pending_valid;
    wire ring_write_enable = pending_valid || direct_write;
    wire [9:0] direct_addr = {capture_slot, 2'd0, word_index};
    wire [9:0] pending_addr = {pending_slot, pending_channel,
                               pending_word_idx};
    wire [9:0] ring_write_addr = pending_valid ? pending_addr : direct_addr;
    wire [35:0] ring_write_data = pending_valid ?
        {pending_sideband, pending_data} :
        {direct_sideband, complete_ch0};

    reg        ram_write_valid_q;
    reg [9:0]  ram_write_addr_q;
    reg [35:0] ram_write_data_q;
    reg        ram_write_commit_q;

    always @(posedge cap_clk) begin
        if (!cap_reset && !ring_clear && ram_write_valid_q &&
            !ram_write_addr_q[9])
            mem_slot0_3[ram_write_addr_q[8:0]] <= ram_write_data_q;
    end

    always @(posedge cap_clk) begin
        if (!cap_reset && !ring_clear && ram_write_valid_q &&
            ram_write_addr_q[9])
            mem_slot4_7[ram_write_addr_q[8:0]] <= ram_write_data_q;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            stage_buffer[31:0] <= 32'd0;
        else if (source_valid) begin
            if (pack_phase_oh[0])
                stage_buffer[31:0] <= channel_major;
            else if (pack_phase_oh[3])
                stage_buffer[31:0] <= complete_ch1;
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            stage_buffer[63:32] <= 32'd0;
        else if (source_valid) begin
            if (pack_phase_oh[1])
                stage_buffer[63:32] <= channel_major;
            else if (pack_phase_oh[3])
                stage_buffer[63:32] <= complete_ch2;
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            stage_buffer[95:64] <= 32'd0;
        else if (source_valid) begin
            if (pack_phase_oh[2])
                stage_buffer[95:64] <= channel_major;
            else if (pack_phase_oh[3])
                stage_buffer[95:64] <= complete_ch3;
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run_m1_sat <= 24'd0;
        else if (run_clear_q || stats_last_sample)
            run_m1_sat <= 24'd0;
        else if (continue_sample)
            run_m1_sat <= run_advance;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            pending_valid <= 1'b0;
            pending_channel <= 2'd1;
            pending_slot <= 3'd0;
            pending_word_idx <= 5'd0;
            pending_word31 <= 1'b0;
            pending_meta <= 12'd0;
            ram_write_valid_q <= 1'b0;
            ram_write_addr_q <= 10'd0;
            ram_write_data_q <= 36'd0;
            ram_write_commit_q <= 1'b0;
            input_block_done <= 1'b0;
            block_commit <= 1'b0;
            capture_slot <= 3'd0;
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else if (ring_clear) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            pending_valid <= 1'b0;
            pending_channel <= 2'd1;
            pending_slot <= 3'd0;
            pending_word_idx <= 5'd0;
            pending_word31 <= 1'b0;
            ram_write_valid_q <= 1'b0;
            ram_write_commit_q <= 1'b0;
            input_block_done <= 1'b0;
            block_commit <= 1'b0;
            capture_slot <= 3'd0;
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else begin
            input_block_done <= 1'b0;
            block_commit <= ram_write_commit_q;
            ram_write_valid_q <= ring_write_enable;
            ram_write_commit_q <= ring_write_enable && pending_valid &&
                pending_channel == 2'd3 && pending_word31 &&
                !write_collision;
            ram_write_addr_q <= ring_write_addr;
            ram_write_data_q <= ring_write_data;

            if (pending_valid) begin
                if (pending_channel == 2'd3) begin
                    pending_valid <= 1'b0;
                    pending_channel <= 2'd1;
                end else begin
                    pending_channel <= pending_channel + 2'd1;
                end
            end

            if (accept_sample) begin
                pack_phase_oh <= {pack_phase_oh[2:0], pack_phase_oh[3]};
                if (pack_phase_oh[3]) begin
                    word_index <= word_index + 5'd1;
                    word30_phase <= word_index == 5'd29;
                    word31_phase <= word_index == 5'd30;
                end
                if (!block_active)
                    block_active <= 1'b1;

                if (direct_write) begin
                    if (pending_valid) begin
                        error <= 1'b1;
                        capacity_stop <= 1'b1;
`ifdef SIM
                        $display("ERROR 4ch 8-slot CM ring: write collision");
                        $stop;
`endif
                    end else begin
                        pending_valid <= 1'b1;
                        pending_channel <= 2'd1;
                        pending_slot <= capture_slot;
                        pending_word_idx <= word_index;
                        pending_word31 <= word31_phase;
                        pending_meta <= {
                            stats_sideband(word30_phase, word31_phase,
                                           run_advance[23:18]),
                            stats_sideband(word30_phase, word31_phase,
                                           run_advance[17:12]),
                            stats_sideband(word30_phase, word31_phase,
                                           run_advance[11:6])};
                    end
                end

                if (last_sample) begin
                    input_block_done <= 1'b1;
                    block_active <= 1'b0;
                    capture_slot <= capture_slot + 3'd1;
                    if (!next_block_permit)
                        capacity_stop <= 1'b1;
                end
            end

            if (capture_enable && channel_any_enabled && !block_active &&
                !slot_available)
                capacity_stop <= 1'b1;
        end
    end

    reg [35:0] rd_data_low;
    reg [35:0] rd_data_high;
    reg        rd_bank_q;
    always @(posedge fast_clk) begin
        if (fast_rd_en && !fast_rd_addr[9])
            rd_data_low <= mem_slot0_3[fast_rd_addr[8:0]];
        if (fast_rd_en && fast_rd_addr[9])
            rd_data_high <= mem_slot4_7[fast_rd_addr[8:0]];
        if (fast_rd_en)
            rd_bank_q <= fast_rd_addr[9];
    end

    always @(posedge fast_clk or posedge fast_reset) begin
        if (fast_reset)
            fast_rd_valid <= 1'b0;
        else if (fast_clear)
            fast_rd_valid <= 1'b0;
        else
            fast_rd_valid <= fast_rd_en;
    end

    assign fast_rd_data = rd_bank_q ? rd_data_high : rd_data_low;

    wire unused_channel_enable = ^channel_enable;
endmodule

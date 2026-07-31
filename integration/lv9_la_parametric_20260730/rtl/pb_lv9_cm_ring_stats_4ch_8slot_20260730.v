`timescale 1ns / 1ps

// Four-channel, eight-slot channel-major raw ring. Each 1024x36 logical
// address is {slot[2:0], channel[1:0], word[4:0]}. slot[2] explicitly selects
// one of two 512x36 BSRAMs; the remaining nine bits address that BSRAM.
// Word 30 sideband is the run_minus_1 low nibble through byte 123. Word 31
// carries the final high two bits and >=64 saturation flag through byte 127.
// The encoder reconstructs the final low nibble from bytes 123..127.
module pb_lv9_cm_ring_stats_4ch_8slot_20260730 #(
    parameter integer PREQUALIFIED_SOURCE = 0,
    parameter integer KEEP_SCHEDULER_CHECKS = 1,
    parameter integer REGISTER_SOURCE = 0
) (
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

    reg        block_active;
    reg [4:0]  word_index;
    reg        word30_phase;
    reg        word31_phase;
    reg [3:0]  pack_phase_oh;
    reg [95:0] stage_buffer;
    reg [31:0] stage_phase3_q;
    (* syn_preserve = 1 *)
    reg        source_valid_q;
    reg [31:0] source_channel_major_q;
    reg [3:0]  source_byte_changed_q;
    reg [5:0]  run0_q;
    reg [5:0]  run1_q;
    reg [5:0]  run2_q;
    reg [5:0]  run3_q;
    reg [3:0]  run_sat_q;

    reg        pending_valid;
    reg [1:0]  pending_channel;
    reg [2:0]  pending_slot;
    reg [4:0]  pending_word_idx;
    reg        pending_word30;
    reg        pending_word31;
    reg [11:0] pending_sideband_shift_q;
    reg [95:0] pending_stage_data_q;
    (* syn_preserve = 1 *) reg pending_stage0_valid_q;
    (* syn_preserve = 1 *) reg pending_stage1_valid_q;
    (* syn_preserve = 1 *) reg pending_stage2_valid_q;
    (* syn_preserve = 1 *) reg [1:0] pending_stage0_channel_q;
    (* syn_preserve = 1 *) reg [1:0] pending_stage1_channel_q;
    (* syn_preserve = 1 *) reg [1:0] pending_stage2_channel_q;

    wire can_start_block = capture_enable && channel_any_enabled &&
                           slot_available && !capacity_stop &&
                           !ring_clear;
    wire legacy_start_sample =
        source_valid && !block_active && can_start_block;
    wire legacy_continue_sample = source_valid && block_active;
    wire legacy_accept_sample =
        legacy_start_sample || legacy_continue_sample;
    wire input_accept_sample = (PREQUALIFIED_SOURCE != 0) ?
        source_valid : legacy_accept_sample;
    wire accept_sample = (REGISTER_SOURCE != 0) ?
        source_valid_q : input_accept_sample;
    wire [31:0] capture_channel_major = (REGISTER_SOURCE != 0) ?
        source_channel_major_q : channel_major;
    wire [3:0] capture_byte_changed = (REGISTER_SOURCE != 0) ?
        source_byte_changed_q : byte_changed;
    wire continue_sample = accept_sample && block_active;
    assign sample_accept = input_accept_sample;
    wire direct_write = accept_sample && pack_phase_oh[3];
    wire last_sample = direct_write && word31_phase;

    wire [3:0] run0_low_after =
        run0_q[3:0] + {3'd0, capture_byte_changed[0]};
    wire [3:0] run1_low_after =
        run1_q[3:0] + {3'd0, capture_byte_changed[1]};
    wire [3:0] run2_low_after =
        run2_q[3:0] + {3'd0, capture_byte_changed[2]};
    wire [3:0] run3_low_after =
        run3_q[3:0] + {3'd0, capture_byte_changed[3]};
    wire [1:0] run0_high_after =
        run0_q[5:4] +
        {1'd0, capture_byte_changed[0] && (&run0_q[3:0])};
    wire [1:0] run1_high_after =
        run1_q[5:4] +
        {1'd0, capture_byte_changed[1] && (&run1_q[3:0])};
    wire [1:0] run2_high_after =
        run2_q[5:4] +
        {1'd0, capture_byte_changed[2] && (&run2_q[3:0])};
    wire [1:0] run3_high_after =
        run3_q[5:4] +
        {1'd0, capture_byte_changed[3] && (&run3_q[3:0])};
    wire [5:0] run0_after = {
        run0_high_after, run0_low_after
    };
    wire [5:0] run1_after = {
        run1_high_after, run1_low_after
    };
    wire [5:0] run2_after = {
        run2_high_after, run2_low_after
    };
    wire [5:0] run3_after = {
        run3_high_after, run3_low_after
    };
    wire [3:0] run_sat_after = run_sat_q | {
        capture_byte_changed[3] &&
            run3_q[5:4] == 2'd3 && run3_q[3:0] == 4'd14,
        capture_byte_changed[2] &&
            run2_q[5:4] == 2'd3 && run2_q[3:0] == 4'd14,
        capture_byte_changed[1] &&
            run1_q[5:4] == 2'd3 && run1_q[3:0] == 4'd14,
        capture_byte_changed[0] &&
            run0_q[5:4] == 2'd3 && run0_q[3:0] == 4'd14
    };

    function [3:0] stats_sideband;
        input       is_word30;
        input       is_word31;
        input [5:0] final_run_m1;
        input       saturated;
        reg [5:0]   effective_run_m1;
        begin
            effective_run_m1 =
                saturated ? 6'h3f : final_run_m1;
            if (is_word30)
                stats_sideband = effective_run_m1[3:0];
            else if (is_word31)
                stats_sideband = {1'b0,
                                  saturated,
                                  effective_run_m1[5:4]};
            else
                stats_sideband = 4'd0;
        end
    endfunction

    wire [31:0] complete_ch0 = {stage_phase3_q[7:0],
        stage_buffer[71:64], stage_buffer[39:32], stage_buffer[7:0]};
    wire [31:0] complete_ch1 = {stage_phase3_q[15:8],
        stage_buffer[79:72], stage_buffer[47:40], stage_buffer[15:8]};
    wire [31:0] complete_ch2 = {stage_phase3_q[23:16],
        stage_buffer[87:80], stage_buffer[55:48], stage_buffer[23:16]};
    wire [31:0] complete_ch3 = {stage_phase3_q[31:24],
        stage_buffer[95:88], stage_buffer[63:56], stage_buffer[31:24]};

    wire write_collision =
        direct_write && pending_valid && pending_channel != 2'd0;
    wire [31:0] pending_data =
        (pending_channel == 2'd1) ?
            complete_ch1 : pending_stage_data_q[31:0];
    wire [3:0] live_sideband0 = stats_sideband(
        pending_word30, pending_word31, run0_q, run_sat_q[0]);
    wire [3:0] live_sideband1 = stats_sideband(
        pending_word30, pending_word31, run1_q, run_sat_q[1]);
    wire [3:0] live_sideband2 = stats_sideband(
        pending_word30, pending_word31, run2_q, run_sat_q[2]);
    wire [3:0] live_sideband3 = stats_sideband(
        pending_word30, pending_word31, run3_q, run_sat_q[3]);
    wire [3:0] pending_sideband =
        (pending_channel == 2'd1) ?
            live_sideband1 : pending_sideband_shift_q[3:0];
    wire ring_write_enable = pending_valid;
    wire [9:0] ring_write_addr = {
        pending_slot, pending_channel, pending_word_idx
    };
    wire [35:0] ring_write_data = {
        pending_sideband, pending_data
    };

    reg        ram_write_valid_q;
    reg [9:0]  ram_write_addr_q;
    reg [35:0] ram_write_data_q;
    reg        ram_write_commit_q;

    always @(posedge cap_clk) begin
        if (ram_write_valid_q && !ram_write_addr_q[9])
            mem_slot0_3[ram_write_addr_q[8:0]] <= ram_write_data_q;
    end

    always @(posedge cap_clk) begin
        if (ram_write_valid_q && ram_write_addr_q[9])
            mem_slot4_7[ram_write_addr_q[8:0]] <= ram_write_data_q;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            source_valid_q <= 1'b0;
        end else if (ring_clear) begin
            source_valid_q <= 1'b0;
        end else begin
            source_valid_q <= input_accept_sample;
        end
    end

    always @(posedge cap_clk) begin
        source_channel_major_q <= channel_major;
        source_byte_changed_q <= byte_changed;
    end

    // Stage payload is always overwritten before its phase is consumed.
    // Valid/phase state carries the reset semantics, so data registers do
    // not need the high-fanout session clear.
    always @(posedge cap_clk) begin
        if (pack_phase_oh[0])
            stage_buffer[31:0] <= capture_channel_major;
    end

    always @(posedge cap_clk) begin
        if (pack_phase_oh[1])
            stage_buffer[63:32] <= capture_channel_major;
    end

    always @(posedge cap_clk) begin
        if (pack_phase_oh[2])
            stage_buffer[95:64] <= capture_channel_major;
    end

    always @(posedge cap_clk) begin
        if (pack_phase_oh[3])
            stage_phase3_q <= capture_channel_major;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run0_q <= 6'd0;
        else if (accept_sample && !block_active)
            run0_q <= 6'd0;
        else if (continue_sample)
            run0_q <= run0_after;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run1_q <= 6'd0;
        else if (accept_sample && !block_active)
            run1_q <= 6'd0;
        else if (continue_sample)
            run1_q <= run1_after;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run2_q <= 6'd0;
        else if (accept_sample && !block_active)
            run2_q <= 6'd0;
        else if (continue_sample)
            run2_q <= run2_after;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run3_q <= 6'd0;
        else if (accept_sample && !block_active)
            run3_q <= 6'd0;
        else if (continue_sample)
            run3_q <= run3_after;
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset)
            run_sat_q <= 4'd0;
        else if (accept_sample && !block_active)
            run_sat_q <= 4'd0;
        else if (continue_sample)
            run_sat_q <= run_sat_after;
    end

    always @(posedge cap_clk) begin
        if (pending_stage0_valid_q &&
            pending_stage0_channel_q == 2'd1)
            pending_stage_data_q[31:0] <= complete_ch2;
        else if (pending_stage0_valid_q)
            pending_stage_data_q[31:0] <=
                pending_stage_data_q[63:32];
    end

    always @(posedge cap_clk) begin
        if (pending_stage1_valid_q &&
            pending_stage1_channel_q == 2'd1)
            pending_stage_data_q[63:32] <= complete_ch3;
        else if (pending_stage1_valid_q)
            pending_stage_data_q[63:32] <=
                pending_stage_data_q[95:64];
    end

    always @(posedge cap_clk) begin
        if (pending_stage2_valid_q &&
            pending_stage2_channel_q == 2'd1)
            pending_stage_data_q[95:64] <= complete_ch0;
        else if (pending_stage2_valid_q)
            pending_stage_data_q[95:64] <= 32'd0;
    end

    always @(posedge cap_clk) begin
        if (pending_valid && pending_channel == 2'd1)
            pending_sideband_shift_q <= {
                live_sideband0, live_sideband3, live_sideband2
            };
        else if (pending_valid && pending_channel != 2'd1)
            pending_sideband_shift_q <= {
                4'd0, pending_sideband_shift_q[11:4]
            };
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            input_block_done <= 1'b0;
            capture_slot <= 3'd0;
        end else if (ring_clear) begin
            block_active <= 1'b0;
            word_index <= 5'd0;
            word30_phase <= 1'b0;
            word31_phase <= 1'b0;
            pack_phase_oh <= 4'b0001;
            input_block_done <= 1'b0;
            capture_slot <= 3'd0;
        end else begin
            input_block_done <= 1'b0;

            if (accept_sample) begin
                pack_phase_oh <= {pack_phase_oh[2:0], pack_phase_oh[3]};
                if (pack_phase_oh[3]) begin
                    word_index <= word_index + 5'd1;
                    word30_phase <= word_index == 5'd29;
                    word31_phase <= word_index == 5'd30;
                end
                if (!block_active)
                    block_active <= 1'b1;

                if (last_sample) begin
                    input_block_done <= 1'b1;
                    block_active <= 1'b0;
                    capture_slot <= capture_slot + 3'd1;
                end
            end
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            pending_valid <= 1'b0;
            pending_stage0_valid_q <= 1'b0;
            pending_stage1_valid_q <= 1'b0;
            pending_stage2_valid_q <= 1'b0;
            ram_write_valid_q <= 1'b0;
            ram_write_commit_q <= 1'b0;
            block_commit <= 1'b0;
        end else if (ring_clear) begin
            pending_valid <= 1'b0;
            pending_stage0_valid_q <= 1'b0;
            pending_stage1_valid_q <= 1'b0;
            pending_stage2_valid_q <= 1'b0;
            ram_write_valid_q <= 1'b0;
            ram_write_commit_q <= 1'b0;
            block_commit <= 1'b0;
        end else begin
            block_commit <= ram_write_commit_q;
            ram_write_valid_q <= ring_write_enable;
            ram_write_commit_q <= ring_write_enable &&
                pending_channel == 2'd0 && pending_word31;

            if (pending_valid) begin
                if (pending_channel == 2'd0) begin
                    if (direct_write) begin
                        pending_valid <= 1'b1;
                        pending_stage0_valid_q <= 1'b1;
                        pending_stage1_valid_q <= 1'b1;
                        pending_stage2_valid_q <= 1'b1;
                    end else begin
                        pending_valid <= 1'b0;
                        pending_stage0_valid_q <= 1'b0;
                        pending_stage1_valid_q <= 1'b0;
                        pending_stage2_valid_q <= 1'b0;
                    end
                end
            end else if (direct_write) begin
                pending_valid <= 1'b1;
                pending_stage0_valid_q <= 1'b1;
                pending_stage1_valid_q <= 1'b1;
                pending_stage2_valid_q <= 1'b1;
            end
        end
    end

    // The validity pipeline owns reset semantics. Address, payload metadata,
    // and channel phase are overwritten before valid can expose them, so
    // keeping them outside the asynchronous-reset block removes reset from
    // the sustained one-write-per-cycle scheduler.
    always @(posedge cap_clk) begin
        ram_write_addr_q <= ring_write_addr;
        ram_write_data_q <= ring_write_data;

        if (pending_valid) begin
            pending_channel <=
                (pending_channel == 2'd3) ?
                    2'd0 : pending_channel + 2'd1;
            pending_stage0_channel_q <=
                (pending_stage0_channel_q == 2'd3) ?
                    2'd0 : pending_stage0_channel_q + 2'd1;
            pending_stage1_channel_q <=
                (pending_stage1_channel_q == 2'd3) ?
                    2'd0 : pending_stage1_channel_q + 2'd1;
            pending_stage2_channel_q <=
                (pending_stage2_channel_q == 2'd3) ?
                    2'd0 : pending_stage2_channel_q + 2'd1;
        end else begin
            pending_channel <= 2'd1;
            pending_stage0_channel_q <= 2'd1;
            pending_stage1_channel_q <= 2'd1;
            pending_stage2_channel_q <= 2'd1;
        end

        if (direct_write) begin
                pending_slot <= capture_slot;
                pending_word_idx <= word_index;
                pending_word30 <= word30_phase;
                pending_word31 <= word31_phase;
        end
    end

    always @(posedge cap_clk or posedge cap_reset) begin
        if (cap_reset) begin
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else if (ring_clear) begin
            capacity_stop <= 1'b0;
            error <= 1'b0;
        end else begin
            if ((KEEP_SCHEDULER_CHECKS != 0) && write_collision) begin
                error <= 1'b1;
                capacity_stop <= 1'b1;
`ifdef SIM
                $display("ERROR 4ch 8-slot CM ring: write collision");
                $stop;
`endif
            end

            if (capture_enable && channel_any_enabled && !block_active &&
                !slot_available)
                capacity_stop <= 1'b1;

            if (last_sample && !next_block_permit)
                capacity_stop <= 1'b1;
        end
    end

    reg [35:0] rd_data_low;
    reg [35:0] rd_data_high;
    reg        rd_bank_q;
    reg [35:0] fast_rd_data_q;
    reg        fast_rd_response_pending_q;
    always @(posedge fast_clk) begin
        if (fast_rd_en && !fast_rd_addr[9])
            rd_data_low <= mem_slot0_3[fast_rd_addr[8:0]];
        if (fast_rd_en && fast_rd_addr[9])
            rd_data_high <= mem_slot4_7[fast_rd_addr[8:0]];
        if (fast_rd_en)
            rd_bank_q <= fast_rd_addr[9];
        if (fast_rd_response_pending_q)
            fast_rd_data_q <= rd_bank_q ? rd_data_high : rd_data_low;
    end

    always @(posedge fast_clk or posedge fast_reset) begin
        if (fast_reset) begin
            fast_rd_response_pending_q <= 1'b0;
            fast_rd_valid <= 1'b0;
        end else if (fast_clear) begin
            fast_rd_response_pending_q <= 1'b0;
            fast_rd_valid <= 1'b0;
        end else begin
            fast_rd_response_pending_q <= fast_rd_en;
            fast_rd_valid <= fast_rd_response_pending_q;
        end
    end

    assign fast_rd_data = fast_rd_data_q;

    wire unused_channel_enable = ^channel_enable;
endmodule

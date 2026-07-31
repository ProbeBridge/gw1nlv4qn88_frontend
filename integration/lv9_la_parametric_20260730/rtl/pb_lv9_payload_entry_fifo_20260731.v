`timescale 1ns / 1ps

// One producer entry contains one to three ordered 32-bit payload words.
// Storing an entry with one write port lets Gowin map the 98x32 array to
// BSRAM, while the output hold register serializes it at one word per clock.
// The producer is an internal non-stallable pulse source; valid while ready is
// low is reported as an invariant violation rather than retained by the FIFO.
module pb_lv9_payload_entry_fifo_20260731 (
    input  wire         clk,
    input  wire         reset,
    input  wire         clear,

    input  wire         enqueue_valid,
    input  wire [1:0]   enqueue_count,
    input  wire [95:0]  enqueue_words,
    output wire         enqueue_ready,

    output wire         out_valid,
    output wire [31:0]  out_data,
    input  wire         out_ready,

    output reg  [6:0]   word_level,
    output reg  [5:0]   entry_level,
    output reg          error
);
    (* syn_ramstyle = "block_ram" *)
    reg [97:0] entry_mem [0:31];

    reg [4:0] entry_wr_ptr_q;
    reg [4:0] entry_rd_ptr_q;
    reg [97:0] entry_mem_rd_data_q;
    reg entry_mem_rd_valid_q;
    reg [95:0] stage0_words_q;
    reg [1:0] stage0_word_count_q;

    assign out_valid = stage0_word_count_q != 2'd0;
    assign out_data = stage0_words_q[31:0];
    wire out_accept = out_valid && out_ready;
    wire stage0_pop =
        out_accept && stage0_word_count_q == 2'd1;
    wire prefetch_take =
        entry_mem_rd_valid_q && (!out_valid || stage0_pop);
    wire entry_mem_rd_en =
        entry_level != 6'd0 &&
        (!entry_mem_rd_valid_q || prefetch_take);
    wire [6:0] total_entry_level =
        {1'b0, entry_level} +
        {6'd0, entry_mem_rd_valid_q} +
        {6'd0, out_valid};

    assign enqueue_ready =
        total_entry_level < 7'd32 || stage0_pop;
    wire enqueue_accept =
        enqueue_valid && enqueue_count != 2'd0 &&
        enqueue_ready;

    // The memory itself is never reset. Pointer/valid reset makes old contents
    // unreachable and preserves clean block-RAM inference.
    always @(posedge clk) begin
        if (!reset && !clear && enqueue_accept)
            entry_mem[entry_wr_ptr_q] <=
                {enqueue_count, enqueue_words};
        if (!reset && !clear && entry_mem_rd_en)
            entry_mem_rd_data_q <= entry_mem[entry_rd_ptr_q];
    end

    // The active entry is the only fabric data stage.  The registered BSRAM
    // output holds the prefetched successor until this stage becomes free.
    always @(posedge clk) begin
        if (!reset && !clear) begin
            if (prefetch_take)
                stage0_words_q <= entry_mem_rd_data_q[95:0];
            else if (out_accept)
                stage0_words_q <= {32'd0, stage0_words_q[95:32]};
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            entry_wr_ptr_q <= 5'd0;
            entry_rd_ptr_q <= 5'd0;
            entry_mem_rd_valid_q <= 1'b0;
            stage0_word_count_q <= 2'd0;
            word_level <= 7'd0;
            entry_level <= 6'd0;
            error <= 1'b0;
        end else if (clear) begin
            entry_wr_ptr_q <= 5'd0;
            entry_rd_ptr_q <= 5'd0;
            entry_mem_rd_valid_q <= 1'b0;
            stage0_word_count_q <= 2'd0;
            word_level <= 7'd0;
            entry_level <= 6'd0;
            error <= 1'b0;
        end else begin
            if (entry_mem_rd_en)
                entry_mem_rd_valid_q <= 1'b1;
            else if (prefetch_take)
                entry_mem_rd_valid_q <= 1'b0;

            if (enqueue_accept)
                entry_wr_ptr_q <= entry_wr_ptr_q + 5'd1;
            if (entry_mem_rd_en)
                entry_rd_ptr_q <= entry_rd_ptr_q + 5'd1;
            case ({enqueue_accept, entry_mem_rd_en})
                2'b10: entry_level <= entry_level + 6'd1;
                2'b01: entry_level <= entry_level - 6'd1;
                default: entry_level <= entry_level;
            endcase

            case ({enqueue_accept, out_accept})
                2'b10: word_level <=
                    word_level + {5'd0, enqueue_count};
                2'b01: word_level <= word_level - 7'd1;
                2'b11: word_level <=
                    word_level + {5'd0, enqueue_count} - 7'd1;
                default: word_level <= word_level;
            endcase

            if (prefetch_take)
                stage0_word_count_q <= entry_mem_rd_data_q[97:96];
            else if (out_accept)
                stage0_word_count_q <= stage0_word_count_q - 2'd1;

            if (enqueue_valid && enqueue_count != 2'd0 &&
                !enqueue_ready)
                error <= 1'b1;
            if (enqueue_valid && enqueue_count == 2'd0)
                error <= 1'b1;
            if (entry_level > 6'd32 ||
                total_entry_level > 7'd32 ||
                word_level > 7'd96)
                error <= 1'b1;
            if (stage0_word_count_q > 2'd3 ||
                (prefetch_take &&
                 entry_mem_rd_data_q[97:96] == 2'd0))
                error <= 1'b1;
        end
    end
endmodule

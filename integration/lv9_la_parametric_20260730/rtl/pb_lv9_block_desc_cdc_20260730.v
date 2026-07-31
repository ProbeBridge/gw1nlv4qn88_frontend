`timescale 1ns/1ps

module pb_lv9_block_desc_cdc_20260730 #(
    parameter integer DEPTH = 8
) (
    input  wire         cap_clk,
    input  wire         cap_reset_n,
    input  wire         cap_desc_valid,
    output wire         cap_desc_ready,
    input  wire [15:0]  cap_block_id,
    input  wire [15:0]  cap_channel_mask,
    input  wire         cap_trigger,
    input  wire         cap_source,
    input  wire [3:0]   cap_group_mask,
    input  wire [2:0]   cap_slot,
    output wire         cap_full,
    output wire [4:0]   cap_consumer_count,

    input  wire         enc_clk,
    input  wire         enc_reset_n,
    output wire         enc_desc_valid,
    input  wire         enc_desc_ready,
    output wire [15:0]  enc_block_id,
    output wire [15:0]  enc_channel_mask,
    output wire         enc_trigger,
    output wire         enc_source,
    output wire [3:0]   enc_group_mask,
    output wire [2:0]   enc_slot,
    output wire         enc_owner_active,
    input  wire         enc_group_done_valid,
    input  wire [3:0]   enc_group_done_mask,
    output wire [3:0]   enc_group_pending_mask,
    output reg          enc_release_pulse,
    output wire         enc_empty
);
    localparam integer ADDR_WIDTH = (DEPTH == 16) ? 4 : 3;
    localparam integer PTR_WIDTH = ADDR_WIDTH + 1;
    localparam integer DESC_WIDTH = 41;

    function [PTR_WIDTH-1:0] bin_to_gray;
        input [PTR_WIDTH-1:0] value;
        begin
            bin_to_gray = (value >> 1) ^ value;
        end
    endfunction

    function [PTR_WIDTH-1:0] gray_to_bin;
        input [PTR_WIDTH-1:0] value;
        integer bit_index;
        begin
            gray_to_bin[PTR_WIDTH-1] = value[PTR_WIDTH-1];
            for (bit_index = PTR_WIDTH-2; bit_index >= 0;
                 bit_index = bit_index - 1)
                gray_to_bin[bit_index] =
                    gray_to_bin[bit_index+1] ^ value[bit_index];
        end
    endfunction

    /*
     * This is the FF oracle. The descriptor word is written before the
     * producer Gray pointer can cross the two-stage synchronizer.
     */
    (* syn_ramstyle = "registers", syn_preserve = 1 *)
    reg [DESC_WIDTH-1:0] desc_mem [0:DEPTH-1];

    reg [PTR_WIDTH-1:0] wr_bin_cap;
    reg [PTR_WIDTH-1:0] wr_gray_cap;
    reg                 cap_full_q;
    reg                 cap_write_q;
    reg [ADDR_WIDTH-1:0] cap_write_addr_q;
    reg [DESC_WIDTH-1:0] cap_write_data_q;
    reg [PTR_WIDTH-1:0] rd_bin_enc;
    reg [PTR_WIDTH-1:0] rd_gray_enc;

    (* ASYNC_REG = "TRUE", syn_preserve = 1 *)
    reg [PTR_WIDTH-1:0] rd_gray_cap_meta;
    (* ASYNC_REG = "TRUE", syn_preserve = 1 *)
    reg [PTR_WIDTH-1:0] rd_gray_cap_sync;
    (* ASYNC_REG = "TRUE", syn_preserve = 1 *)
    reg [PTR_WIDTH-1:0] wr_gray_enc_meta;
    (* ASYNC_REG = "TRUE", syn_preserve = 1 *)
    reg [PTR_WIDTH-1:0] wr_gray_enc_sync;

    reg [DESC_WIDTH-1:0] enc_head_q;
    reg                  enc_head_valid_q;
    reg                  enc_queue_nonempty_q;
    reg [DESC_WIDTH-1:0] enc_fetch_base_q;
    reg [DESC_WIDTH-1:0] enc_fetch_alt_q;
    reg                  enc_fetch_select_pre_q;
    reg                  enc_fetch_pending_q;
    reg [DESC_WIDTH-1:0] enc_desc_q;
    reg                  enc_owner_active_q;
    reg [3:0]            enc_group_done_q;
    reg                  enc_release_pending_q;

    wire [DESC_WIDTH-1:0] cap_desc_word = {
        cap_block_id,
        cap_channel_mask,
        cap_trigger,
        cap_source,
        cap_group_mask,
        cap_slot
    };

    wire [PTR_WIDTH-1:0] rd_gray_full_compare = {
        ~rd_gray_cap_sync[PTR_WIDTH-1:PTR_WIDTH-2],
        rd_gray_cap_sync[PTR_WIDTH-3:0]
    };
    wire cap_accept = cap_desc_valid && cap_desc_ready;
    wire cap_write = cap_write_q;
    wire [PTR_WIDTH-1:0] wr_bin_cap_incremented =
        wr_bin_cap + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
    wire [PTR_WIDTH-1:0] wr_gray_cap_incremented =
        bin_to_gray(wr_bin_cap_incremented);
    wire cap_full_current =
        wr_gray_cap == rd_gray_full_compare;
    wire cap_full_after_write =
        wr_gray_cap_incremented == rd_gray_full_compare;
    wire cap_full_next =
        cap_write ? cap_full_after_write : cap_full_current;

    assign cap_full = cap_full_q;
    assign cap_desc_ready = !cap_full_q && !cap_write_q;
    wire [PTR_WIDTH-1:0] rd_bin_cap_sync =
        gray_to_bin(rd_gray_cap_sync);
    assign cap_consumer_count = (DEPTH == 16) ?
        rd_bin_cap_sync : {1'b0, rd_bin_cap_sync};

    always @(posedge cap_clk) begin
        if (cap_write)
            desc_mem[cap_write_addr_q] <= cap_write_data_q;
        if (cap_accept) begin
            cap_write_addr_q <= wr_bin_cap[ADDR_WIDTH-1:0];
            cap_write_data_q <= cap_desc_word;
        end
    end

    always @(posedge cap_clk or negedge cap_reset_n) begin
        if (!cap_reset_n) begin
            wr_bin_cap <= {PTR_WIDTH{1'b0}};
            wr_gray_cap <= {PTR_WIDTH{1'b0}};
            cap_full_q <= 1'b0;
            cap_write_q <= 1'b0;
            rd_gray_cap_meta <= {PTR_WIDTH{1'b0}};
            rd_gray_cap_sync <= {PTR_WIDTH{1'b0}};
        end else begin
            rd_gray_cap_meta <= rd_gray_enc;
            rd_gray_cap_sync <= rd_gray_cap_meta;
            cap_full_q <= cap_full_next;
            cap_write_q <= cap_accept;

            if (cap_write) begin
                wr_bin_cap <= wr_bin_cap_incremented;
                wr_gray_cap <= wr_gray_cap_incremented;
            end
        end
    end

    wire enc_queue_empty = rd_gray_enc == wr_gray_enc_sync;
    wire [PTR_WIDTH-1:0] rd_bin_enc_advanced =
        rd_bin_enc + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
    wire [PTR_WIDTH-1:0] rd_gray_enc_advanced =
        bin_to_gray(rd_bin_enc_advanced);
    wire enc_queue_nonempty_next =
        rd_gray_enc != wr_gray_enc_sync;
    /*
     * Pointer synchronization starts a two-stage registered head fetch.
     * Two half-depth candidates followed by one 2:1 mux avoid placing the
     * complete FF-array read tree between rd_bin_enc and enc_head_q.
     */
    wire enc_head_fetch =
        !enc_head_valid_q &&
        !enc_fetch_pending_q &&
        !enc_owner_active_q &&
        !enc_release_pending_q &&
        !enc_release_pulse &&
        enc_queue_nonempty_q;
    wire enc_claim =
        enc_head_valid_q && !enc_owner_active_q && enc_desc_ready;
    wire [DESC_WIDTH-1:0] enc_visible_desc =
        enc_owner_active_q ? enc_desc_q : enc_head_q;
    wire [3:0] enc_done_accept_mask =
        enc_group_done_mask & enc_desc_q[6:3];
    wire [3:0] enc_done_merged =
        enc_group_done_q | enc_done_accept_mask;
    wire enc_all_groups_done =
        ((enc_done_merged & enc_desc_q[6:3]) == enc_desc_q[6:3]);
    assign enc_empty = enc_queue_empty;
    assign enc_desc_valid =
        enc_head_valid_q && !enc_owner_active_q;
    assign enc_owner_active = enc_owner_active_q;
    assign enc_group_pending_mask = enc_owner_active_q
        ? (enc_desc_q[6:3] & ~enc_group_done_q)
        : 4'b0000;

    assign enc_block_id = enc_visible_desc[40:25];
    assign enc_channel_mask = enc_visible_desc[24:9];
    assign enc_trigger = enc_visible_desc[8];
    assign enc_source = enc_visible_desc[7];
    assign enc_group_mask = enc_visible_desc[6:3];
    assign enc_slot = enc_visible_desc[2:0];

    wire [DESC_WIDTH-1:0] enc_fetch_candidate0;
    wire [DESC_WIDTH-1:0] enc_fetch_candidate1;
    wire enc_fetch_select;
    generate
        if (DEPTH == 8) begin : gen_fetch_depth8
            assign enc_fetch_candidate0 = rd_bin_enc[2] ?
                (rd_bin_enc[0] ? desc_mem[5] : desc_mem[4]) :
                (rd_bin_enc[0] ? desc_mem[1] : desc_mem[0]);
            assign enc_fetch_candidate1 = rd_bin_enc[2] ?
                (rd_bin_enc[0] ? desc_mem[7] : desc_mem[6]) :
                (rd_bin_enc[0] ? desc_mem[3] : desc_mem[2]);
            assign enc_fetch_select = rd_bin_enc[1];
        end else begin : gen_fetch_depth16
            assign enc_fetch_candidate0 =
                desc_mem[{rd_bin_enc[3], 1'b0, rd_bin_enc[1:0]}];
            assign enc_fetch_candidate1 =
                desc_mem[{rd_bin_enc[3], 1'b1, rd_bin_enc[1:0]}];
            assign enc_fetch_select = rd_bin_enc[2];
        end
    endgenerate

    always @(posedge enc_clk) begin
        enc_fetch_base_q <= enc_fetch_candidate0;
        enc_fetch_alt_q <= enc_fetch_candidate1;
        enc_fetch_select_pre_q <= enc_fetch_select;
        if (enc_fetch_pending_q)
            enc_head_q <= enc_fetch_select_pre_q ?
                enc_fetch_alt_q : enc_fetch_base_q;
    end

    always @(posedge enc_clk or negedge enc_reset_n) begin
        if (!enc_reset_n) begin
            rd_bin_enc <= {PTR_WIDTH{1'b0}};
            rd_gray_enc <= {PTR_WIDTH{1'b0}};
            wr_gray_enc_meta <= {PTR_WIDTH{1'b0}};
            wr_gray_enc_sync <= {PTR_WIDTH{1'b0}};
            enc_head_valid_q <= 1'b0;
            enc_queue_nonempty_q <= 1'b0;
            enc_fetch_pending_q <= 1'b0;
            enc_desc_q <= {DESC_WIDTH{1'b0}};
            enc_owner_active_q <= 1'b0;
            enc_group_done_q <= 4'b0000;
            enc_release_pending_q <= 1'b0;
            enc_release_pulse <= 1'b0;
        end else begin
            wr_gray_enc_meta <= wr_gray_cap;
            wr_gray_enc_sync <= wr_gray_enc_meta;
            enc_queue_nonempty_q <= enc_queue_nonempty_next;
            enc_release_pulse <= 1'b0;

            if (enc_head_fetch) begin
                enc_fetch_pending_q <= 1'b1;
            end

            if (enc_fetch_pending_q) begin
                enc_head_valid_q <= 1'b1;
                enc_fetch_pending_q <= 1'b0;
            end

            if (enc_claim) begin
                enc_desc_q <= enc_head_q;
                enc_head_valid_q <= 1'b0;
                enc_owner_active_q <= 1'b1;
                enc_group_done_q <= 4'b0000;
            end

            if (enc_owner_active_q &&
                !enc_release_pending_q &&
                enc_group_done_valid) begin
                enc_group_done_q <= enc_done_merged;
                if (enc_all_groups_done) begin
                    enc_release_pending_q <= 1'b1;
                end
            end

            /*
             * Release is deliberately a separate registered stage.  The
             * last group completion no longer also drives the ownership and
             * binary/Gray pointer update muxes in the same cycle.
             */
            if (enc_release_pending_q) begin
                enc_owner_active_q <= 1'b0;
                enc_group_done_q <= 4'b0000;
                enc_release_pending_q <= 1'b0;
                rd_bin_enc <= rd_bin_enc_advanced;
                rd_gray_enc <= rd_gray_enc_advanced;
                enc_release_pulse <= 1'b1;
            end
        end
    end
endmodule

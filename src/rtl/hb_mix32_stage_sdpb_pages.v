`timescale 1ns/1ps

/*
 * One 512x36 SDPB stage buffer split into two or four logical pages.
 * Memory word format is {tag[3:0], data[31:0]}.
 */
module hb_mix32_stage_sdpb_pages #(
    parameter integer STAGE_PAGES = 4
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        wr_en,
    input  wire [1:0]  wr_page,
    input  wire [8:0]  wr_index,
    input  wire [3:0]  wr_tag,
    input  wire [31:0] wr_data,

    input  wire        commit_en,
    input  wire [1:0]  commit_page,
    input  wire [8:0]  commit_words,

    output reg  [3:0]  page_busy,
    output reg         drain_valid,
    output reg  [1:0]  drain_page,
    output reg  [8:0]  drain_index,
    output wire [3:0]  drain_tag,
    output wire [31:0] drain_data,
    output reg  [15:0] frames_drained,
    output reg  [31:0] words_drained
);
    reg [8:0] page_len0;
    reg [8:0] page_len1;
    reg [8:0] page_len2;
    reg [8:0] page_len3;

    reg        rd_active;
    reg [1:0]  rd_page;
    reg [8:0]  rd_index;
    reg [8:0]  rd_len;
    reg        rd_req;
    reg        rd_req_d;
    reg        rd_last_req;
    reg        rd_last_d;
    reg [1:0]  rd_page_d;
    reg [8:0]  rd_index_d;

    wire [35:0] rd_word;
    wire [8:0] wr_addr = page_addr(wr_page, wr_index);
    wire [8:0] rd_addr = page_addr(rd_page, rd_index);

    assign drain_tag = rd_word[35:32];
    assign drain_data = rd_word[31:0];

    function [8:0] page_addr;
        input [1:0] page;
        input [8:0] index;
        begin
            if (STAGE_PAGES == 2) begin
                page_addr = {page[0], index[7:0]};
            end else begin
                page_addr = {page[1:0], index[6:0]};
            end
        end
    endfunction

    la_board_sdp36 stage_ram (
        .clk(clk),
        .reset(reset),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data({wr_tag, wr_data}),
        .rd_addr(rd_addr),
        .rd_data(rd_word)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            page_busy <= 4'd0;
            page_len0 <= 9'd0;
            page_len1 <= 9'd0;
            page_len2 <= 9'd0;
            page_len3 <= 9'd0;
            rd_active <= 1'b0;
            rd_page <= 2'd0;
            rd_index <= 9'd0;
            rd_len <= 9'd0;
            rd_req <= 1'b0;
            rd_req_d <= 1'b0;
            rd_last_req <= 1'b0;
            rd_last_d <= 1'b0;
            rd_page_d <= 2'd0;
            rd_index_d <= 9'd0;
            drain_valid <= 1'b0;
            drain_page <= 2'd0;
            drain_index <= 9'd0;
            frames_drained <= 16'd0;
            words_drained <= 32'd0;
        end else begin
            rd_req <= 1'b0;
            rd_last_req <= 1'b0;
            drain_valid <= rd_req_d;
            drain_page <= rd_page_d;
            drain_index <= rd_index_d;

            if (rd_req_d) begin
                words_drained <= words_drained + 32'd1;
                if (rd_last_d) begin
                    frames_drained <= frames_drained + 16'd1;
                end
            end

            if (commit_en) begin
                page_busy[commit_page] <= 1'b1;
                case (commit_page)
                    2'd0: page_len0 <= commit_words;
                    2'd1: page_len1 <= commit_words;
                    2'd2: page_len2 <= commit_words;
                    default: page_len3 <= commit_words;
                endcase
            end

            if (rd_active) begin
                rd_req <= 1'b1;
                rd_last_req <= (rd_index == (rd_len - 9'd1));
                if (rd_index == (rd_len - 9'd1)) begin
                    page_busy[rd_page] <= 1'b0;
                    rd_active <= 1'b0;
                end else begin
                    rd_index <= rd_index + 9'd1;
                end
            end else if (!(rd_req_d && rd_last_d)) begin
                if (page_busy[0]) begin
                    rd_active <= 1'b1;
                    rd_page <= 2'd0;
                    rd_index <= 9'd0;
                    rd_len <= page_len0;
                end else if (page_busy[1]) begin
                    rd_active <= 1'b1;
                    rd_page <= 2'd1;
                    rd_index <= 9'd0;
                    rd_len <= page_len1;
                end else if ((STAGE_PAGES > 2) && page_busy[2]) begin
                    rd_active <= 1'b1;
                    rd_page <= 2'd2;
                    rd_index <= 9'd0;
                    rd_len <= page_len2;
                end else if ((STAGE_PAGES > 2) && page_busy[3]) begin
                    rd_active <= 1'b1;
                    rd_page <= 2'd3;
                    rd_index <= 9'd0;
                    rd_len <= page_len3;
                end
            end

            rd_req_d <= rd_req;
            rd_last_d <= rd_last_req;
            rd_page_d <= rd_page;
            rd_index_d <= rd_index;
        end
    end
endmodule

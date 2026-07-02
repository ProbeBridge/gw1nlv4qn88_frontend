`timescale 1ns/1ps

module la_bank128_replay_stage64 (
    input  wire         clk,
    input  wire         reset,

    output reg          bank_rd_ready,
    input  wire         bank_rd_issued,
    input  wire         bank_rd_valid,
    input  wire [5:0]   bank_rd_chunk,
    input  wire [2:0]   bank_rd_pair,
    input  wire [127:0] bank_rd_data,

    input  wire [15:0]  active_mask,
    input  wire         emit_ready,
    output wire         emit_valid,
    output wire [5:0]   emit_chunk,
    output wire [3:0]   emit_ch,
    output wire [63:0]  emit_data,

    output reg          row_fifo_overflow,
    output wire [2:0]   row_fifo_level,
    output wire [2:0]   outstanding_level
);
    reg        request_pending;
    reg [15:0] request_mask;
    reg [15:0] issue_mask_hold;
    reg [1:0]  issue_wait;

    reg        return_valid;
    reg [5:0]  return_chunk;
    reg [2:0]  return_pair;
    reg [127:0] return_data;
    reg [15:0] return_mask;

    reg        stage_row_valid;
    reg [5:0]  stage_row_chunk;
    reg [2:0]  stage_row_pair;
    reg [127:0] stage_row_data;
    reg [15:0] stage_row_mask;
    reg        stage_ready_q;

    wire stage_row_ready;
    wire stage_accept = stage_row_valid && stage_row_ready;
    wire stage_can_load = !stage_row_valid && stage_ready_q;
    wire load_return_to_stage = return_valid && stage_can_load;
    wire load_bank_to_stage = bank_rd_valid && !return_valid && stage_can_load;

    wire issue_busy = bank_rd_ready || (issue_wait != 2'd0);
    wire can_pulse_ready = !row_fifo_overflow && !request_pending &&
                           !return_valid && !issue_busy;

    assign row_fifo_level = {2'd0, return_valid};
    assign outstanding_level = {2'd0, request_pending};

    la_row128_channel_stage64 stage (
        .clk(clk),
        .reset(reset),
        .row_ready(stage_row_ready),
        .row_valid(stage_row_valid),
        .row_chunk(stage_row_chunk),
        .row_pair(stage_row_pair),
        .row_data(stage_row_data),
        .active_mask(stage_row_mask),
        .emit_ready(emit_ready),
        .emit_valid(emit_valid),
        .emit_chunk(emit_chunk),
        .emit_ch(emit_ch),
        .emit_data(emit_data)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            request_pending <= 1'b0;
            request_mask <= 16'd0;
            issue_mask_hold <= 16'd0;
            issue_wait <= 2'd0;
            bank_rd_ready <= 1'b0;
            return_valid <= 1'b0;
            return_chunk <= 6'd0;
            return_pair <= 3'd0;
            return_data <= 128'd0;
            return_mask <= 16'd0;
            stage_row_valid <= 1'b0;
            stage_row_chunk <= 6'd0;
            stage_row_pair <= 3'd0;
            stage_row_data <= 128'd0;
            stage_row_mask <= 16'd0;
            stage_ready_q <= 1'b0;
            row_fifo_overflow <= 1'b0;
        end else begin
            stage_ready_q <= stage_row_ready;

            if (bank_rd_ready) begin
                bank_rd_ready <= 1'b0;
                issue_wait <= 2'd2;
            end else if (bank_rd_issued) begin
                issue_wait <= 2'd0;
            end else if (issue_wait != 2'd0) begin
                issue_wait <= issue_wait - 2'd1;
            end else if (can_pulse_ready) begin
                bank_rd_ready <= 1'b1;
                issue_mask_hold <= active_mask;
            end

            if (bank_rd_issued) begin
                if (request_pending) begin
                    row_fifo_overflow <= 1'b1;
                end
                request_pending <= 1'b1;
                request_mask <= issue_mask_hold;
            end

            if (bank_rd_valid) begin
                if (!request_pending) begin
                    row_fifo_overflow <= 1'b1;
                end
                request_pending <= 1'b0;
            end

            if (load_return_to_stage) begin
                stage_row_valid <= 1'b1;
                stage_row_chunk <= return_chunk;
                stage_row_pair <= return_pair;
                stage_row_data <= return_data;
                stage_row_mask <= return_mask;
                return_valid <= 1'b0;
            end else if (load_bank_to_stage) begin
                stage_row_valid <= 1'b1;
                stage_row_chunk <= bank_rd_chunk;
                stage_row_pair <= bank_rd_pair;
                stage_row_data <= bank_rd_data;
                stage_row_mask <= request_mask;
            end else if (stage_accept) begin
                stage_row_valid <= 1'b0;
            end

            if (bank_rd_valid && !load_bank_to_stage) begin
                if (return_valid && !load_return_to_stage) begin
                    row_fifo_overflow <= 1'b1;
                end else begin
                    return_valid <= 1'b1;
                    return_chunk <= bank_rd_chunk;
                    return_pair <= bank_rd_pair;
                    return_data <= bank_rd_data;
                    return_mask <= request_mask;
                end
            end
        end
    end
endmodule

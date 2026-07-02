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
    localparam [2:0] ROW_FIFO_DEPTH = 3'd4;

    reg [5:0]   row_chunk_mem [0:3];
    reg [2:0]   row_pair_mem [0:3];
    reg [127:0] row_data_mem [0:3];
    reg [15:0]  row_mask_mem [0:3];
    reg [2:0]   row_count;

    reg [15:0] mask_mem [0:3];
    reg [1:0]  mask_wr_ptr;
    reg [1:0]  mask_rd_ptr;
    reg [2:0]  outstanding_count;
    reg        stage_row_valid;
    reg [5:0]  stage_row_chunk;
    reg [2:0]  stage_row_pair;
    reg [127:0] stage_row_data;
    reg [15:0] stage_row_mask;
    reg        stage_busy_q;

    wire stage_row_ready;
    wire stage_accept = stage_row_valid && stage_row_ready;
    wire stage_load = (!stage_row_valid || stage_accept) && (row_count != 3'd0);
    wire row_pop = stage_load;
    wire row_push_space = (row_count != ROW_FIFO_DEPTH) || row_pop;
    wire row_push = bank_rd_valid && row_push_space;
    wire [2:0] row_insert_index = row_count - {2'd0, row_pop};
    wire [4:0] slots_used = {2'd0, row_count} + {2'd0, outstanding_count} +
                             {4'd0, stage_row_valid} + {4'd0, stage_busy_q};
    assign row_fifo_level = row_count;
    assign outstanding_level = outstanding_count;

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
            row_count <= 3'd0;
            mask_wr_ptr <= 2'd0;
            mask_rd_ptr <= 2'd0;
            outstanding_count <= 3'd0;
            row_fifo_overflow <= 1'b0;
            bank_rd_ready <= 1'b0;
            stage_row_valid <= 1'b0;
            stage_row_chunk <= 6'd0;
            stage_row_pair <= 3'd0;
            stage_row_data <= 128'd0;
            stage_row_mask <= 16'd0;
            stage_busy_q <= 1'b0;
        end else begin
            stage_busy_q <= !stage_row_ready;
            bank_rd_ready <= !row_fifo_overflow && (slots_used < 5'd3);

            if (stage_load) begin
                stage_row_valid <= 1'b1;
                stage_row_chunk <= row_chunk_mem[0];
                stage_row_pair <= row_pair_mem[0];
                stage_row_data <= row_data_mem[0];
                stage_row_mask <= row_mask_mem[0];
            end else if (stage_accept) begin
                stage_row_valid <= 1'b0;
            end

            if (bank_rd_issued) begin
                mask_mem[mask_wr_ptr] <= active_mask;
                mask_wr_ptr <= mask_wr_ptr + 2'd1;
            end

            if (bank_rd_valid) begin
                mask_rd_ptr <= mask_rd_ptr + 2'd1;
            end

            case ({bank_rd_issued, bank_rd_valid})
                2'b10: outstanding_count <= outstanding_count + 3'd1;
                2'b01: begin
                    if (outstanding_count != 3'd0) begin
                        outstanding_count <= outstanding_count - 3'd1;
                    end else begin
                        row_fifo_overflow <= 1'b1;
                    end
                end
                default: outstanding_count <= outstanding_count;
            endcase

            if (bank_rd_valid && !row_push_space) begin
                row_fifo_overflow <= 1'b1;
            end

            if (row_pop) begin
                row_chunk_mem[0] <= row_chunk_mem[1];
                row_chunk_mem[1] <= row_chunk_mem[2];
                row_chunk_mem[2] <= row_chunk_mem[3];
                row_pair_mem[0] <= row_pair_mem[1];
                row_pair_mem[1] <= row_pair_mem[2];
                row_pair_mem[2] <= row_pair_mem[3];
                row_data_mem[0] <= row_data_mem[1];
                row_data_mem[1] <= row_data_mem[2];
                row_data_mem[2] <= row_data_mem[3];
                row_mask_mem[0] <= row_mask_mem[1];
                row_mask_mem[1] <= row_mask_mem[2];
                row_mask_mem[2] <= row_mask_mem[3];
            end

            if (row_push) begin
                case (row_insert_index)
                    3'd0: begin
                        row_chunk_mem[0] <= bank_rd_chunk;
                        row_pair_mem[0] <= bank_rd_pair;
                        row_data_mem[0] <= bank_rd_data;
                        row_mask_mem[0] <= mask_mem[mask_rd_ptr];
                    end
                    3'd1: begin
                        row_chunk_mem[1] <= bank_rd_chunk;
                        row_pair_mem[1] <= bank_rd_pair;
                        row_data_mem[1] <= bank_rd_data;
                        row_mask_mem[1] <= mask_mem[mask_rd_ptr];
                    end
                    3'd2: begin
                        row_chunk_mem[2] <= bank_rd_chunk;
                        row_pair_mem[2] <= bank_rd_pair;
                        row_data_mem[2] <= bank_rd_data;
                        row_mask_mem[2] <= mask_mem[mask_rd_ptr];
                    end
                    default: begin
                        row_chunk_mem[3] <= bank_rd_chunk;
                        row_pair_mem[3] <= bank_rd_pair;
                        row_data_mem[3] <= bank_rd_data;
                        row_mask_mem[3] <= mask_mem[mask_rd_ptr];
                    end
                endcase
            end

            case ({row_push, row_pop})
                2'b10: row_count <= row_count + 3'd1;
                2'b01: row_count <= row_count - 3'd1;
                default: row_count <= row_count;
            endcase
        end
    end
endmodule

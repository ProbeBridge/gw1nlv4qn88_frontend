`timescale 1ns/1ps

module la_channel_tile64_bank128 (
    input  wire         pclk,
    input  wire         reset,
    input  wire         capture_enable,
    input  wire [127:0] channel_major,
    input  wire         rd_ready,
    output reg          rd_issued,
    output reg          capture_overflow,
    output reg          rd_valid,
    output reg  [5:0]   rd_chunk,
    output reg  [2:0]   rd_pair,
    output reg  [127:0] rd_data,
    output reg  [15:0]  rd_crc,
    output reg  [7:0]   committed_chunks
);
    reg [127:0] active_pair [0:7];
    reg [127:0] wr_queue [0:7];

    reg [2:0] cap_phase;
    reg [5:0] cap_chunk;
    reg       wr_busy;
    reg [2:0] wr_count;
    reg [5:0] wr_chunk;
    reg       wr_commit_pending;
    reg       ram_wr_en;
    reg [8:0] ram_wr_addr;
    reg [127:0] ram_wr_data;

    reg [8:0] ram_rd_addr;
    wire [127:0] ram_rd_data;
    reg [7:0] chunks_issued;
    reg [2:0] rd_issue_pair;
    reg [2:0] rd_pipe0_pair;
    reg [5:0] rd_pipe0_chunk;
    reg       rd_pipe0_valid;
    reg [2:0] rd_pipe1_pair;
    reg [5:0] rd_pipe1_chunk;
    reg       rd_pipe1_valid;
    reg [2:0] rd_pipe2_pair;
    reg [5:0] rd_pipe2_chunk;
    reg       rd_pipe2_valid;

    integer i;
    reg [127:0] pair_next;
    reg [7:0] low_byte;
    reg [7:0] high_byte;
    wire writer_free = !wr_busy || (wr_busy && (wr_count == 3'd7));

    la_board_raw_bank128_dc #(
        .READ_MODE(1'b1)
    ) raw_bank (
        .wr_clk(pclk),
        .rd_clk(pclk),
        .reset(reset),
        .wr_en(ram_wr_en),
        .wr_addr(ram_wr_addr),
        .wr_data(ram_wr_data),
        .rd_addr(ram_rd_addr),
        .rd_data(ram_rd_data)
    );

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            cap_phase <= 3'd0;
            cap_chunk <= 6'd0;
            capture_overflow <= 1'b0;
            wr_busy <= 1'b0;
            wr_count <= 3'd0;
            wr_chunk <= 6'd0;
            wr_commit_pending <= 1'b0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 128'd0;
            ram_rd_addr <= 9'd0;
            chunks_issued <= 8'd0;
            rd_issue_pair <= 3'd0;
            rd_pipe0_pair <= 3'd0;
            rd_pipe0_chunk <= 6'd0;
            rd_pipe0_valid <= 1'b0;
            rd_pipe1_pair <= 3'd0;
            rd_pipe1_chunk <= 6'd0;
            rd_pipe1_valid <= 1'b0;
            rd_pipe2_pair <= 3'd0;
            rd_pipe2_chunk <= 6'd0;
            rd_pipe2_valid <= 1'b0;
            rd_issued <= 1'b0;
            rd_valid <= 1'b0;
            rd_chunk <= 6'd0;
            rd_pair <= 3'd0;
            rd_data <= 128'd0;
            rd_crc <= 16'd0;
            committed_chunks <= 8'd0;
            for (i = 0; i < 8; i = i + 1) begin
                active_pair[i] <= 128'd0;
                wr_queue[i] <= 128'd0;
            end
        end else begin
            ram_wr_en <= 1'b0;

            if (wr_commit_pending) begin
                committed_chunks <= committed_chunks + 8'd1;
                wr_commit_pending <= 1'b0;
            end

            if (wr_busy) begin
                ram_wr_en <= 1'b1;
                ram_wr_addr <= {wr_chunk, wr_count};
                ram_wr_data <= wr_queue[0];
                for (i = 0; i < 7; i = i + 1) begin
                    wr_queue[i] <= wr_queue[i + 1];
                end

                if (wr_count == 3'd7) begin
                    wr_busy <= 1'b0;
                    wr_commit_pending <= 1'b1;
                end else begin
                    wr_count <= wr_count + 3'd1;
                end
            end

            if (capture_enable && !capture_overflow) begin
                for (i = 0; i < 8; i = i + 1) begin
                    low_byte = channel_major[(i * 16) +: 8];
                    high_byte = channel_major[(i * 16 + 8) +: 8];
                    pair_next = active_pair[i];
                    case (cap_phase)
                        3'd0: begin
                            pair_next[7:0] = low_byte;
                            pair_next[71:64] = high_byte;
                        end
                        3'd1: begin
                            pair_next[15:8] = low_byte;
                            pair_next[79:72] = high_byte;
                        end
                        3'd2: begin
                            pair_next[23:16] = low_byte;
                            pair_next[87:80] = high_byte;
                        end
                        3'd3: begin
                            pair_next[31:24] = low_byte;
                            pair_next[95:88] = high_byte;
                        end
                        3'd4: begin
                            pair_next[39:32] = low_byte;
                            pair_next[103:96] = high_byte;
                        end
                        3'd5: begin
                            pair_next[47:40] = low_byte;
                            pair_next[111:104] = high_byte;
                        end
                        3'd6: begin
                            pair_next[55:48] = low_byte;
                            pair_next[119:112] = high_byte;
                        end
                        default: begin
                            pair_next[63:56] = low_byte;
                            pair_next[127:120] = high_byte;
                        end
                    endcase
                    active_pair[i] <= pair_next;
                    if ((cap_phase == 3'd7) && writer_free) begin
                        wr_queue[i] <= pair_next;
                    end
                end

                if (cap_phase == 3'd7) begin
                    if (writer_free) begin
                        wr_busy <= 1'b1;
                        wr_count <= 3'd0;
                        wr_chunk <= cap_chunk;
                        cap_chunk <= cap_chunk + 6'd1;
                    end else begin
                        capture_overflow <= 1'b1;
                    end
                    cap_phase <= 3'd0;
                end else begin
                    cap_phase <= cap_phase + 3'd1;
                end
            end

            rd_pipe0_valid <= 1'b0;
            rd_issued <= 1'b0;
            if (rd_ready && (chunks_issued != committed_chunks)) begin
                ram_rd_addr <= {chunks_issued[5:0], rd_issue_pair};
                rd_pipe0_chunk <= chunks_issued[5:0];
                rd_pipe0_pair <= rd_issue_pair;
                rd_pipe0_valid <= 1'b1;
                rd_issued <= 1'b1;

                if (rd_issue_pair == 3'd7) begin
                    rd_issue_pair <= 3'd0;
                    chunks_issued <= chunks_issued + 8'd1;
                end else begin
                    rd_issue_pair <= rd_issue_pair + 3'd1;
                end
            end

            rd_pipe1_valid <= rd_pipe0_valid;
            rd_pipe1_chunk <= rd_pipe0_chunk;
            rd_pipe1_pair <= rd_pipe0_pair;
            rd_pipe2_valid <= rd_pipe1_valid;
            rd_pipe2_chunk <= rd_pipe1_chunk;
            rd_pipe2_pair <= rd_pipe1_pair;
            rd_valid <= rd_pipe2_valid;
            rd_chunk <= rd_pipe2_chunk;
            rd_pair <= rd_pipe2_pair;
            rd_data <= ram_rd_data;
            if (rd_pipe2_valid) begin
                rd_crc <= rd_crc ^ ram_rd_data[15:0] ^ ram_rd_data[31:16] ^
                          ram_rd_data[47:32] ^ ram_rd_data[63:48] ^
                          ram_rd_data[79:64] ^ ram_rd_data[95:80] ^
                          ram_rd_data[111:96] ^ ram_rd_data[127:112] ^
                          {7'd0, rd_pipe2_chunk, rd_pipe2_pair};
            end
        end
    end
endmodule

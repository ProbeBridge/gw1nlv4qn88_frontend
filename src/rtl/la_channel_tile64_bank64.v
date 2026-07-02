`timescale 1ns/1ps

module la_channel_tile64_bank64 (
    input  wire         pclk,
    input  wire         ram_clk,
    input  wire         reset,
    input  wire         capture_enable,
    input  wire [127:0] channel_major,
    output reg          capture_overflow,
    output reg          rd_valid,
    output reg  [4:0]   rd_chunk,
    output reg  [3:0]   rd_ch,
    output reg  [63:0]  rd_data,
    output reg  [15:0]  rd_crc,
    output reg  [7:0]   committed_chunks
);
    reg [63:0] active [0:15];
    reg [63:0] snap0 [0:15];
    reg [63:0] snap1 [0:15];

    reg [2:0] cap_phase;
    reg       cap_slot_sel;
    reg [1:0] req_toggle;
    reg [1:0] ack_sync1;
    reg [1:0] ack_sync2;
    wire [1:0] cap_slot_free = ~(req_toggle ^ ack_sync2);

    reg [1:0] req_sync1;
    reg [1:0] req_sync2;
    reg [1:0] ack_toggle;
    wire [1:0] ram_slot_pending = req_sync2 ^ ack_toggle;

    reg        wr_active;
    reg        wr_slot;
    reg [4:0]  wr_issue_count;
    reg [4:0]  wr_write_count;
    reg [4:0]  wr_chunk;
    reg        ram_wr_en;
    reg [8:0]  ram_wr_addr;
    reg [63:0] ram_wr_data;
    reg        wr_pipe_valid;
    reg [8:0]  wr_pipe_addr;
    reg [1:0]  wr_pipe_lane;
    reg [63:0] wr_pipe_word0;
    reg [63:0] wr_pipe_word1;
    reg [63:0] wr_pipe_word2;
    reg [63:0] wr_pipe_word3;

    reg [8:0] ram_rd_addr;
    wire [63:0] ram_rd_data;
    reg [7:0] chunks_issued;
    reg [3:0] rd_scan_ch;
    reg [3:0] rd_issue_ch;
    reg [4:0] rd_issue_chunk;
    reg       rd_issue_valid;
    reg [3:0] rd_pipe_ch;
    reg [4:0] rd_pipe_chunk;
    reg       rd_pipe_valid;
    reg [3:0] rd_data_ch;
    reg [4:0] rd_data_chunk;
    reg       rd_data_valid;

    integer i;
    reg [63:0] cap_next_word;
    reg [7:0] cap_byte;

    la_board_raw_bank64_dc #(
        .READ_MODE(1'b1)
    ) raw_bank (
        .wr_clk(ram_clk),
        .rd_clk(ram_clk),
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
            cap_slot_sel <= 1'b0;
            req_toggle <= 2'b00;
            ack_sync1 <= 2'b00;
            ack_sync2 <= 2'b00;
            capture_overflow <= 1'b0;
            for (i = 0; i < 16; i = i + 1) begin
                active[i] <= 64'd0;
                snap0[i] <= 64'd0;
                snap1[i] <= 64'd0;
            end
        end else begin
            ack_sync1 <= ack_toggle;
            ack_sync2 <= ack_sync1;

            if (capture_enable && !capture_overflow) begin
                for (i = 0; i < 16; i = i + 1) begin
                    cap_byte = channel_major[i * 8 +: 8];
                    cap_next_word = active[i];
                    case (cap_phase)
                        3'd0: cap_next_word[7:0] = cap_byte;
                        3'd1: cap_next_word[15:8] = cap_byte;
                        3'd2: cap_next_word[23:16] = cap_byte;
                        3'd3: cap_next_word[31:24] = cap_byte;
                        3'd4: cap_next_word[39:32] = cap_byte;
                        3'd5: cap_next_word[47:40] = cap_byte;
                        3'd6: cap_next_word[55:48] = cap_byte;
                        default: cap_next_word[63:56] = cap_byte;
                    endcase
                    active[i] <= cap_next_word;

                    if (cap_phase == 3'd7 && cap_slot_free[cap_slot_sel]) begin
                        if (cap_slot_sel) begin
                            snap1[i] <= cap_next_word;
                        end else begin
                            snap0[i] <= cap_next_word;
                        end
                    end
                end

                if (cap_phase == 3'd7) begin
                    if (cap_slot_free[cap_slot_sel]) begin
                        req_toggle[cap_slot_sel] <= ~req_toggle[cap_slot_sel];
                        cap_slot_sel <= ~cap_slot_sel;
                    end else begin
                        capture_overflow <= 1'b1;
                    end
                    cap_phase <= 3'd0;
                end else begin
                    cap_phase <= cap_phase + 1'b1;
                end
            end
        end
    end

    always @(posedge ram_clk or posedge reset) begin
        if (reset) begin
            req_sync1 <= 2'b00;
            req_sync2 <= 2'b00;
            ack_toggle <= 2'b00;
            wr_active <= 1'b0;
            wr_slot <= 1'b0;
            wr_issue_count <= 5'd0;
            wr_write_count <= 5'd0;
            wr_chunk <= 5'd0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 9'd0;
            ram_wr_data <= 64'd0;
            wr_pipe_valid <= 1'b0;
            wr_pipe_addr <= 9'd0;
            wr_pipe_lane <= 2'd0;
            wr_pipe_word0 <= 64'd0;
            wr_pipe_word1 <= 64'd0;
            wr_pipe_word2 <= 64'd0;
            wr_pipe_word3 <= 64'd0;
            ram_rd_addr <= 9'd0;
            chunks_issued <= 8'd0;
            rd_scan_ch <= 4'd0;
            committed_chunks <= 8'd0;
            rd_issue_ch <= 4'd0;
            rd_issue_chunk <= 5'd0;
            rd_issue_valid <= 1'b0;
            rd_pipe_ch <= 4'd0;
            rd_pipe_chunk <= 5'd0;
            rd_pipe_valid <= 1'b0;
            rd_data_ch <= 4'd0;
            rd_data_chunk <= 5'd0;
            rd_data_valid <= 1'b0;
            rd_valid <= 1'b0;
            rd_chunk <= 5'd0;
            rd_ch <= 4'd0;
            rd_data <= 64'd0;
            rd_crc <= 16'd0;
        end else begin
            req_sync1 <= req_toggle;
            req_sync2 <= req_sync1;
            ram_wr_en <= wr_pipe_valid;
            ram_wr_addr <= wr_pipe_addr;
            case (wr_pipe_lane)
                2'd0: ram_wr_data <= wr_pipe_word0;
                2'd1: ram_wr_data <= wr_pipe_word1;
                2'd2: ram_wr_data <= wr_pipe_word2;
                default: ram_wr_data <= wr_pipe_word3;
            endcase
            if (wr_pipe_valid) begin
                wr_write_count <= wr_write_count + 1'b1;
            end

            if (!wr_active) begin
                wr_issue_count <= 5'd0;
                wr_write_count <= 5'd0;
                wr_pipe_valid <= 1'b0;
                if (ram_slot_pending[0]) begin
                    wr_active <= 1'b1;
                    wr_slot <= 1'b0;
                end else if (ram_slot_pending[1]) begin
                    wr_active <= 1'b1;
                    wr_slot <= 1'b1;
                end
            end else begin
                wr_pipe_valid <= (wr_issue_count < 5'd16);
                wr_pipe_addr <= {wr_chunk, wr_issue_count[3:0]};
                wr_pipe_lane <= wr_issue_count[1:0];
                if (wr_slot) begin
                    case (wr_issue_count[3:2])
                        2'd0: begin
                            wr_pipe_word0 <= snap1[0];
                            wr_pipe_word1 <= snap1[1];
                            wr_pipe_word2 <= snap1[2];
                            wr_pipe_word3 <= snap1[3];
                        end
                        2'd1: begin
                            wr_pipe_word0 <= snap1[4];
                            wr_pipe_word1 <= snap1[5];
                            wr_pipe_word2 <= snap1[6];
                            wr_pipe_word3 <= snap1[7];
                        end
                        2'd2: begin
                            wr_pipe_word0 <= snap1[8];
                            wr_pipe_word1 <= snap1[9];
                            wr_pipe_word2 <= snap1[10];
                            wr_pipe_word3 <= snap1[11];
                        end
                        default: begin
                            wr_pipe_word0 <= snap1[12];
                            wr_pipe_word1 <= snap1[13];
                            wr_pipe_word2 <= snap1[14];
                            wr_pipe_word3 <= snap1[15];
                        end
                    endcase
                end else begin
                    case (wr_issue_count[3:2])
                        2'd0: begin
                            wr_pipe_word0 <= snap0[0];
                            wr_pipe_word1 <= snap0[1];
                            wr_pipe_word2 <= snap0[2];
                            wr_pipe_word3 <= snap0[3];
                        end
                        2'd1: begin
                            wr_pipe_word0 <= snap0[4];
                            wr_pipe_word1 <= snap0[5];
                            wr_pipe_word2 <= snap0[6];
                            wr_pipe_word3 <= snap0[7];
                        end
                        2'd2: begin
                            wr_pipe_word0 <= snap0[8];
                            wr_pipe_word1 <= snap0[9];
                            wr_pipe_word2 <= snap0[10];
                            wr_pipe_word3 <= snap0[11];
                        end
                        default: begin
                            wr_pipe_word0 <= snap0[12];
                            wr_pipe_word1 <= snap0[13];
                            wr_pipe_word2 <= snap0[14];
                            wr_pipe_word3 <= snap0[15];
                        end
                    endcase
                end

                if (wr_issue_count < 5'd16) begin
                    wr_issue_count <= wr_issue_count + 1'b1;
                end

                if (wr_pipe_valid && (wr_write_count == 5'd15)) begin
                    ack_toggle[wr_slot] <= req_sync2[wr_slot];
                    wr_active <= 1'b0;
                    wr_chunk <= wr_chunk + 1'b1;
                    committed_chunks <= committed_chunks + 1'b1;
                end
            end

            rd_pipe_valid <= rd_issue_valid;
            rd_pipe_chunk <= rd_issue_chunk;
            rd_pipe_ch <= rd_issue_ch;
            rd_data_valid <= rd_pipe_valid;
            rd_data_chunk <= rd_pipe_chunk;
            rd_data_ch <= rd_pipe_ch;
            rd_valid <= rd_data_valid;
            rd_chunk <= rd_data_chunk;
            rd_ch <= rd_data_ch;
            rd_data <= ram_rd_data;
            if (rd_data_valid) begin
                rd_crc <= rd_crc ^ ram_rd_data[15:0] ^ ram_rd_data[31:16] ^
                          ram_rd_data[47:32] ^ ram_rd_data[63:48] ^
                          {7'd0, rd_data_chunk, rd_data_ch};
            end

            rd_issue_valid <= 1'b0;
            if (chunks_issued != committed_chunks) begin
                ram_rd_addr <= {chunks_issued[4:0], rd_scan_ch};
                rd_issue_chunk <= chunks_issued[4:0];
                rd_issue_ch <= rd_scan_ch;
                rd_issue_valid <= 1'b1;

                if (rd_scan_ch == 4'd15) begin
                    rd_scan_ch <= 4'd0;
                    chunks_issued <= chunks_issued + 1'b1;
                end else begin
                    rd_scan_ch <= rd_scan_ch + 1'b1;
                end
            end
        end
    end
endmodule

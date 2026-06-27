`timescale 1ns/1ps

module la_lv4_sdp36 (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [35:0] wr_data,
    input  wire [8:0]  rd_addr,
    output wire [35:0] rd_data
);
`ifdef SIM
    reg [35:0] mem [0:511];
    reg [35:0] rd_q;
    integer i;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            rd_q <= 36'd0;
            for (i = 0; i < 512; i = i + 1) begin
                mem[i] <= 36'd0;
            end
        end else begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            rd_q <= mem[rd_addr];
        end
    end

    assign rd_data = rd_q;
`else
    SDPX9B ram (
        .DO(rd_data),
        .DI(wr_data),
        .CLKA(clk),
        .CEA(wr_en),
        .RESETA(reset),
        .CLKB(clk),
        .CEB(1'b1),
        .RESETB(reset),
        .OCE(1'b1),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({wr_addr, 5'b00000}),
        .ADB({rd_addr, 5'b00000})
    );
    defparam ram.READ_MODE = 1'b0;
    defparam ram.BIT_WIDTH_0 = 36;
    defparam ram.BIT_WIDTH_1 = 36;
    defparam ram.BLK_SEL_0 = 3'b000;
    defparam ram.BLK_SEL_1 = 3'b000;
    defparam ram.RESET_MODE = "ASYNC";
`endif
endmodule

module la_lv4_fifo18 (
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,
    input  wire [17:0] wr_data,
    input  wire        rd_en,
    output wire [17:0] rd_data,
    output wire        full,
    output wire        empty,
    output reg  [10:0] level
);
    reg [9:0] wr_ptr;
    reg [9:0] rd_ptr;
    wire [17:0] open_rd_high;

    wire do_write = wr_en && !full;
    wire do_read = rd_en && !empty;

    assign full = level == 11'd1024;
    assign empty = level == 11'd0;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_ptr <= 10'd0;
            rd_ptr <= 10'd0;
            level <= 11'd0;
        end else begin
            if (do_write) begin
                wr_ptr <= wr_ptr + 10'd1;
            end
            if (do_read) begin
                rd_ptr <= rd_ptr + 10'd1;
            end
            case ({do_write, do_read})
                2'b10: level <= level + 11'd1;
                2'b01: level <= level - 11'd1;
                default: level <= level;
            endcase
        end
    end

    la_lv4_sdp36 ram (
        .clk(clk),
        .reset(reset),
        .wr_en(do_write),
        .wr_addr(wr_ptr[8:0]),
        .wr_data({18'd0, wr_data}),
        .rd_addr(rd_ptr[8:0]),
        .rd_data({open_rd_high, rd_data})
    );

endmodule

module la_lv4_rle_resource_skeleton_top (
    input  wire [15:0] din,
    input  wire        fclk,
    input  wire        reset,
    input  wire        calib,

    input  wire        spi_sck,
    input  wire        spi_cs_n,
    input  wire        spi_mosi,
    output reg         spi_miso,

    output reg         swclk,
    output reg         swdio_o,
    output reg         swdio_oe,
    input  wire        swdio_i,
    output reg         jtag_tdi,
    input  wire        jtag_tdo,

    output wire        pclk,
    output reg  [15:0] par_data,
    output reg         par_clk,
    output reg         par_valid
);
    wire [127:0] sample_major;
    wire [127:0] channel_major;

`ifdef SIM
    reg [1:0] sim_div;
    reg sim_pclk;
    reg [7:0] sim_frame;
    reg [127:0] sim_sample_major;
    integer sim_ch;
    integer sim_bit;
    reg [7:0] sim_ch_byte;

    assign pclk = sim_pclk;
    assign sample_major = sim_sample_major;

    la_sample_to_channel_major sim_transpose (
        .pclk(pclk),
        .reset(reset),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    always @(posedge fclk or posedge reset) begin
        if (reset) begin
            sim_div <= 2'd0;
            sim_pclk <= 1'b0;
            sim_frame <= 8'd0;
            sim_sample_major <= 128'd0;
        end else begin
            sim_div <= sim_div + 2'd1;
            if (sim_div == 2'd1 || sim_div == 2'd3) begin
                sim_pclk <= ~sim_pclk;
            end
            if (sim_div == 2'd3) begin
                sim_frame <= sim_frame + 8'd1;
                for (sim_ch = 0; sim_ch < 16; sim_ch = sim_ch + 1) begin
                    if (sim_ch == 0) begin
                        sim_ch_byte = 8'h00;
                    end else if (sim_ch == 1) begin
                        sim_ch_byte = sim_frame[5] ? 8'hff : 8'h00;
                    end else if (sim_ch == 2) begin
                        sim_ch_byte = sim_frame[0] ? 8'h55 : 8'haa;
                    end else if (sim_ch == 3) begin
                        sim_ch_byte = sim_frame;
                    end else begin
                        sim_ch_byte = sim_ch[7:0];
                    end
                    for (sim_bit = 0; sim_bit < 8; sim_bit = sim_bit + 1) begin
                        sim_sample_major[sim_bit * 16 + sim_ch] <= sim_ch_byte[sim_bit];
                    end
                end
            end
        end
    end
`else
    la_frontend_16bit_core frontend (
        .din(din),
        .fclk(fclk),
        .reset(reset),
        .calib(calib),
        .pclk(pclk),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );
`endif

    reg [127:0] frame_latch;
    reg [1:0] write_phase;
    reg [6:0] frame_index;
    reg active_raw;
    reg block_ready;
    reg ready_raw;
    reg [6:0] ready_frames;

    wire [31:0] frame_word0 = {channel_major[31:24], channel_major[23:16], channel_major[15:8], channel_major[7:0]};
    wire [31:0] frame_word1 = {channel_major[63:56], channel_major[55:48], channel_major[47:40], channel_major[39:32]};
    wire [31:0] frame_word2 = {channel_major[95:88], channel_major[87:80], channel_major[79:72], channel_major[71:64]};
    wire [31:0] frame_word3 = {channel_major[127:120], channel_major[119:112], channel_major[111:104], channel_major[103:96]};

    wire [31:0] latched_word =
        write_phase == 2'd0 ? frame_latch[31:0] :
        write_phase == 2'd1 ? frame_latch[63:32] :
        write_phase == 2'd2 ? frame_latch[95:64] :
                               frame_latch[127:96];

    reg raw_wr_en;
    reg [8:0] raw_wr_addr;
    reg [8:0] raw_rd_addr;
    wire [35:0] raw_a_rdata;
    wire [35:0] raw_b_rdata;

    la_lv4_sdp36 raw_a (
        .clk(fclk),
        .reset(reset),
        .wr_en(raw_wr_en && !active_raw),
        .wr_addr(raw_wr_addr),
        .wr_data({4'd0, latched_word}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_a_rdata)
    );

    la_lv4_sdp36 raw_b (
        .clk(fclk),
        .reset(reset),
        .wr_en(raw_wr_en && active_raw),
        .wr_addr(raw_wr_addr),
        .wr_data({4'd0, latched_word}),
        .rd_addr(raw_rd_addr),
        .rd_data(raw_b_rdata)
    );

    wire [35:0] raw_rdata = ready_raw ? raw_b_rdata : raw_a_rdata;

    reg [7:0] prev_byte [0:15];
    reg [6:0] run_len [0:15];
    reg [7:0] record_count [0:15];
    reg [15:0] rle_estimate_words;
    reg [15:0] raw_estimate_words;
    reg [6:0] pclk_frame_count;
    reg block_ready_pclk;
    integer ch;

    wire [7:0] current_byte [0:15];
    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : gen_current_byte
            assign current_byte[gi] = channel_major[gi * 8 +: 8];
        end
    endgenerate

    wire staging_full;
    wire staging_empty;
    wire [17:0] staging_rdata;
    wire [10:0] staging_level;
    reg staging_wr;
    reg [17:0] staging_wdata;
    reg commit_staging;

    la_lv4_fifo18 staging_fifo0 (
        .clk(pclk),
        .reset(reset),
        .wr_en(staging_wr),
        .wr_data(staging_wdata),
        .rd_en(commit_staging),
        .rd_data(staging_rdata),
        .full(staging_full),
        .empty(staging_empty),
        .level(staging_level)
    );

    wire staging2_full;
    wire staging2_empty;
    wire [17:0] staging2_rdata;
    wire [10:0] staging2_level;
    la_lv4_fifo18 staging_fifo1 (
        .clk(pclk),
        .reset(reset),
        .wr_en(staging_wr && staging_full),
        .wr_data(staging_wdata ^ 18'h15555),
        .rd_en(commit_staging && staging_empty),
        .rd_data(staging2_rdata),
        .full(staging2_full),
        .empty(staging2_empty),
        .level(staging2_level)
    );

    wire frame_full0;
    wire frame_empty0;
    wire [17:0] frame_rdata0;
    wire [10:0] frame_level0;
    reg frame_wr;
    reg [17:0] frame_wdata;
    reg frame_rd;

    la_lv4_fifo18 frame_fifo0 (
        .clk(pclk),
        .reset(reset),
        .wr_en(frame_wr),
        .wr_data(frame_wdata),
        .rd_en(frame_rd),
        .rd_data(frame_rdata0),
        .full(frame_full0),
        .empty(frame_empty0),
        .level(frame_level0)
    );

    wire frame_full1;
    wire frame_empty1;
    wire [17:0] frame_rdata1;
    wire [10:0] frame_level1;
    la_lv4_fifo18 frame_fifo1 (
        .clk(pclk),
        .reset(reset),
        .wr_en(frame_wr && frame_full0),
        .wr_data(frame_wdata ^ 18'h2aaaa),
        .rd_en(frame_rd && frame_empty0),
        .rd_data(frame_rdata1),
        .full(frame_full1),
        .empty(frame_empty1),
        .level(frame_level1)
    );

    wire tx_full;
    wire tx_empty;
    wire [17:0] tx_rdata;
    wire [10:0] tx_level;
    reg tx_wr;
    reg tx_rd;
    reg spi_sck_d;
    reg spi_cs_d;
    reg [4:0] spi_bit_count;
    reg [31:0] spi_shift;
    wire spi_sck_rise = !spi_sck_d && spi_sck && !spi_cs_n;
    wire spi_cs_rise = !spi_cs_d && spi_cs_n;
    wire spi_word_valid = spi_cs_rise && spi_bit_count == 5'd0;
    wire [3:0] spi_cmd = spi_shift[31:28];

    la_lv4_fifo18 swj_tx_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(tx_wr),
        .wr_data({2'b01, spi_shift[15:0]}),
        .rd_en(tx_rd),
        .rd_data(tx_rdata),
        .full(tx_full),
        .empty(tx_empty),
        .level(tx_level)
    );

    wire rx_full;
    wire rx_empty;
    wire [17:0] rx_rdata;
    wire [10:0] rx_level;
    reg rx_wr;
    la_lv4_fifo18 swj_rx_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(rx_wr),
        .wr_data({2'b10, tx_rdata[15:0] ^ channel_major[15:0]}),
        .rd_en(spi_word_valid && spi_cmd == 4'h9),
        .rd_data(rx_rdata),
        .full(rx_full),
        .empty(rx_empty),
        .level(rx_level)
    );

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            spi_sck_d <= 1'b0;
            spi_cs_d <= 1'b1;
            spi_bit_count <= 5'd0;
            spi_shift <= 32'd0;
            tx_wr <= 1'b0;
            spi_miso <= 1'b0;
        end else begin
            spi_sck_d <= spi_sck;
            spi_cs_d <= spi_cs_n;
            tx_wr <= 1'b0;
            if (spi_cs_n) begin
                spi_bit_count <= 5'd0;
            end else if (spi_sck_rise) begin
                spi_shift <= {spi_shift[30:0], spi_mosi};
                spi_bit_count <= spi_bit_count + 5'd1;
            end
            if (spi_word_valid && spi_cmd == 4'h8) begin
                tx_wr <= 1'b1;
            end
            spi_miso <= rx_rdata[0] ^ tx_full ^ rx_empty ^ frame_full0;
        end
    end

    reg [7:0] swj_timer;
    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            tx_rd <= 1'b0;
            rx_wr <= 1'b0;
            swj_timer <= 8'd0;
            swclk <= 1'b0;
            swdio_o <= 1'b1;
            swdio_oe <= 1'b0;
            jtag_tdi <= 1'b0;
        end else begin
            tx_rd <= 1'b0;
            rx_wr <= 1'b0;
            if (!tx_empty && !rx_full && swj_timer == 8'd0) begin
                tx_rd <= 1'b1;
                swj_timer <= 8'd64;
                swdio_oe <= 1'b1;
            end else if (swj_timer != 8'd0) begin
                swj_timer <= swj_timer - 8'd1;
                swclk <= ~swclk;
                swdio_o <= tx_rdata[swj_timer[3:0]] ^ swdio_i;
                jtag_tdi <= tx_rdata[swj_timer[3:0] ^ 4'h8] ^ jtag_tdo;
                if (swj_timer == 8'd1) begin
                    swdio_oe <= 1'b0;
                    rx_wr <= 1'b1;
                end
            end
        end
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            for (ch = 0; ch < 16; ch = ch + 1) begin
                prev_byte[ch] <= 8'd0;
                run_len[ch] <= 7'd0;
                record_count[ch] <= 8'd0;
            end
            rle_estimate_words <= 16'd18;
            raw_estimate_words <= 16'd260;
            pclk_frame_count <= 7'd0;
            block_ready_pclk <= 1'b0;
            staging_wr <= 1'b0;
            staging_wdata <= 18'd0;
        end else begin
            staging_wr <= 1'b0;
            block_ready_pclk <= 1'b0;
            for (ch = 0; ch < 16; ch = ch + 1) begin
                if (current_byte[ch] == prev_byte[ch] && run_len[ch] != 7'd127) begin
                    run_len[ch] <= run_len[ch] + 7'd1;
                end else begin
                    prev_byte[ch] <= current_byte[ch];
                    run_len[ch] <= 7'd1;
                    record_count[ch] <= record_count[ch] + 8'd1;
                    rle_estimate_words <= rle_estimate_words + 16'd2;
                    staging_wr <= !staging_full;
                    staging_wdata <= {2'b11, ch[3:0], run_len[ch][3:0], prev_byte[ch]};
                end
            end
            if (pclk_frame_count == 7'd127) begin
                pclk_frame_count <= 7'd0;
                block_ready_pclk <= 1'b1;
                for (ch = 0; ch < 16; ch = ch + 1) begin
                    record_count[ch] <= 8'd0;
                end
                rle_estimate_words <= 16'd18;
            end else begin
                pclk_frame_count <= pclk_frame_count + 7'd1;
            end
        end
    end

    reg pclk_d_f;
    wire pclk_rise_f = !pclk_d_f && pclk;

    always @(posedge fclk or posedge reset) begin
        if (reset) begin
            pclk_d_f <= 1'b0;
            frame_latch <= 128'd0;
            write_phase <= 2'd0;
            frame_index <= 7'd0;
            active_raw <= 1'b0;
            raw_wr_en <= 1'b0;
            raw_wr_addr <= 9'd0;
            block_ready <= 1'b0;
            ready_raw <= 1'b0;
            ready_frames <= 7'd0;
        end else begin
            pclk_d_f <= pclk;
            raw_wr_en <= 1'b0;
            block_ready <= 1'b0;
            if (pclk_rise_f) begin
                frame_latch <= {frame_word3, frame_word2, frame_word1, frame_word0};
                write_phase <= 2'd0;
            end else begin
                raw_wr_en <= 1'b1;
                raw_wr_addr <= {frame_index, write_phase};
                write_phase <= write_phase + 2'd1;
                if (write_phase == 2'd3) begin
                    if (frame_index == 7'd127) begin
                        frame_index <= 7'd0;
                        ready_raw <= active_raw;
                        active_raw <= ~active_raw;
                        ready_frames <= 7'd127;
                        block_ready <= 1'b1;
                    end else begin
                        frame_index <= frame_index + 7'd1;
                    end
                end
            end
        end
    end

    reg [2:0] emit_state;
    reg [8:0] emit_addr;
    reg [7:0] emit_count;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            emit_state <= 3'd0;
            emit_addr <= 9'd0;
            emit_count <= 8'd0;
            raw_rd_addr <= 9'd0;
            frame_wr <= 1'b0;
            frame_wdata <= 18'd0;
            commit_staging <= 1'b0;
        end else begin
            frame_wr <= 1'b0;
            commit_staging <= 1'b0;
            case (emit_state)
                3'd0: begin
                    if (block_ready_pclk && !frame_full0) begin
                        emit_addr <= 9'd0;
                        emit_count <= 8'd0;
                        raw_rd_addr <= 9'd0;
                        frame_wr <= 1'b1;
                        frame_wdata <= 18'h30080;
                        emit_state <= 3'd3;
                    end
                end
                3'd1: begin
                    if (!staging_empty && !frame_full0) begin
                        commit_staging <= 1'b1;
                        frame_wr <= 1'b1;
                        frame_wdata <= staging_rdata;
                    end else if (staging_empty) begin
                        emit_state <= 3'd0;
                    end
                end
                3'd2: begin
                    raw_rd_addr <= emit_addr;
                    if (!frame_full0) begin
                        frame_wr <= 1'b1;
                        frame_wdata <= {2'b00, raw_rdata[15:0]};
                        emit_addr <= emit_addr + 9'd1;
                        if (emit_addr == 9'd511) begin
                            emit_state <= 3'd0;
                        end
                    end
                end
                3'd3: begin
                    raw_rd_addr <= emit_addr;
                    if (!frame_full0) begin
                        frame_wr <= 1'b1;
                        frame_wdata <= {2'b00, raw_rdata[15:0]};
                        emit_addr <= emit_addr + 9'd1;
                        emit_count <= emit_count + 8'd1;
                        if (emit_count == 8'd63) begin
                            emit_state <= 3'd0;
                        end
                    end
                end
                default: emit_state <= 3'd0;
            endcase
        end
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            frame_rd <= 1'b0;
            par_data <= 16'd0;
            par_clk <= 1'b0;
            par_valid <= 1'b0;
        end else begin
            frame_rd <= !frame_empty0;
            par_valid <= !frame_empty0;
            par_clk <= ~par_clk;
            if (!frame_empty0) begin
                par_data <= frame_rdata0[15:0];
            end
        end
    end
endmodule

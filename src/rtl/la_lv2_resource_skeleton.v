`timescale 1ns/1ps

module la_bram_fifo18 (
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

    wire do_full = wr_en && !full;
    wire do_read = rd_en && !empty;

    assign full = level == 11'd1024;
    assign empty = level == 11'd0;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_ptr <= 10'd0;
            rd_ptr <= 10'd0;
            level <= 11'd0;
        end else begin
            if (do_full) begin
                wr_ptr <= wr_ptr + 10'd1;
            end
            if (do_read) begin
                rd_ptr <= rd_ptr + 10'd1;
            end
            case ({do_full, do_read})
                2'b10: level <= level + 11'd1;
                2'b01: level <= level - 11'd1;
                default: level <= level;
            endcase
        end
    end

    wire [35:0] bram_do;

    SDPX9B fifo_ram (
        .DO(bram_do),
        .DI({18'd0, wr_data}),
        .CLKA(clk),
        .CEA(do_full),
        .RESETA(reset),
        .CLKB(clk),
        .CEB(1'b1),
        .RESETB(reset),
        .OCE(1'b1),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({wr_ptr, 4'b0000}),
        .ADB({rd_ptr, 4'b0000})
    );
    defparam fifo_ram.READ_MODE = 1'b0;
    defparam fifo_ram.BIT_WIDTH_0 = 18;
    defparam fifo_ram.BIT_WIDTH_1 = 18;
    defparam fifo_ram.BLK_SEL_0 = 3'b000;
    defparam fifo_ram.BLK_SEL_1 = 3'b000;
    defparam fifo_ram.RESET_MODE = "ASYNC";

    assign rd_data = bram_do[17:0];
endmodule

module la_lv2_resource_skeleton_top (
    input  wire [15:0] din,
    input  wire        fclk,
    input  wire        reset,

    input  wire        spi_sck,
    input  wire        spi_cs_n,
    input  wire        spi_mosi,
    output reg         spi_miso,

    output reg         swclk,
    input  wire        swdio_i,
    output reg         swdio_o,
    output reg         swdio_oe,
    output reg         jtag_tdi,
    input  wire        jtag_tdo,

    output wire        pclk,
    output reg  [15:0] par_data
);
    wire [127:0] sample_major;
    wire [127:0] channel_major;

    la_frontend_16bit_core frontend (
        .din(din),
        .fclk(fclk),
        .reset(reset),
        .calib(1'b0),
        .pclk(pclk),
        .sample_major(sample_major),
        .channel_major(channel_major)
    );

    reg [4:0] spi_bit_count;
    reg [31:0] spi_shift;
    reg spi_sck_d;
    reg spi_cs_d;
    reg [17:0] trigger_pattern;
    reg [17:0] trigger_mask;
    reg trigger_latched;

    wire spi_sck_rise = !spi_sck_d && spi_sck && !spi_cs_n;
    wire spi_cs_rise = !spi_cs_d && spi_cs_n;
    wire spi_word_valid = spi_cs_rise && spi_bit_count == 5'd0;
    wire [3:0] spi_cmd = spi_shift[31:28];
    wire [17:0] spi_payload = spi_shift[17:0];

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            spi_sck_d <= 1'b0;
            spi_cs_d <= 1'b1;
            spi_bit_count <= 5'd0;
            spi_shift <= 32'd0;
            trigger_pattern <= 18'h00000;
            trigger_mask <= 18'h3ffff;
            spi_miso <= 1'b0;
        end else begin
            spi_sck_d <= spi_sck;
            spi_cs_d <= spi_cs_n;
            if (spi_cs_n) begin
                spi_bit_count <= 5'd0;
            end else if (spi_sck_rise) begin
                spi_shift <= {spi_shift[30:0], spi_mosi};
                spi_bit_count <= spi_bit_count + 5'd1;
            end
            if (spi_word_valid && spi_cmd == 4'h1) begin
                trigger_pattern <= spi_payload;
            end
            if (spi_word_valid && spi_cmd == 4'h2) begin
                trigger_mask <= spi_payload;
            end
            spi_miso <= swdio_i ^ trigger_latched ^ ^channel_major[31:0] ^ tx_full ^ rx_empty ^ rle_empty;
        end
    end

    wire tx_wr = spi_word_valid && (spi_cmd == 4'h8 || spi_cmd == 4'ha);
    wire [17:0] tx_wdata = spi_cmd == 4'ha ? {2'b11, spi_payload[15:0]} : {2'b01, spi_payload[15:0]};
    wire [17:0] tx_rdata;
    wire tx_full;
    wire tx_empty;
    wire [10:0] tx_level;

    reg tx_rd;
    la_bram_fifo18 swd_tx_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(tx_wr),
        .wr_data(tx_wdata),
        .rd_en(tx_rd),
        .rd_data(tx_rdata),
        .full(tx_full),
        .empty(tx_empty),
        .level(tx_level)
    );

    reg rx_wr;
    reg [17:0] rx_wdata;
    wire [17:0] rx_rdata;
    wire rx_full;
    wire rx_empty;
    wire [10:0] rx_level;

    la_bram_fifo18 swd_rx_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(rx_wr),
        .wr_data(rx_wdata),
        .rd_en(spi_word_valid && spi_cmd == 4'h9),
        .rd_data(rx_rdata),
        .full(rx_full),
        .empty(rx_empty),
        .level(rx_level)
    );

    reg [4:0] swd_state;
    reg [17:0] swd_cmd;
    reg [7:0] swd_bit_timer;
    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            swd_state <= 5'd0;
            swd_cmd <= 18'd0;
            swd_bit_timer <= 8'd0;
            tx_rd <= 1'b0;
            rx_wr <= 1'b0;
            rx_wdata <= 18'd0;
            swclk <= 1'b0;
            swdio_o <= 1'b1;
            swdio_oe <= 1'b0;
            jtag_tdi <= 1'b0;
        end else begin
            tx_rd <= 1'b0;
            rx_wr <= 1'b0;
            case (swd_state)
                5'd0: begin
                    if (!tx_empty && !rx_full) begin
                        tx_rd <= 1'b1;
                        swd_state <= 5'd1;
                    end
                end
                5'd1: begin
                    swd_cmd <= tx_rdata;
                    swd_bit_timer <= 8'd0;
                    swdio_oe <= 1'b1;
                    swd_state <= 5'd2;
                end
                5'd2: begin
                    swclk <= ~swclk;
                    if (swd_cmd[17:16] == 2'b11) begin
                        swdio_o <= swd_cmd[swd_bit_timer[3:0]];
                        jtag_tdi <= swd_cmd[swd_bit_timer[3:0] ^ 4'h8];
                    end else begin
                        swdio_o <= swd_cmd[swd_bit_timer[3:0]] ^ swdio_i;
                        jtag_tdi <= 1'b0;
                    end
                    swd_bit_timer <= swd_bit_timer + 8'd1;
                    if (swd_bit_timer == 8'd63) begin
                        swdio_oe <= 1'b0;
                        swd_state <= 5'd3;
                    end
                end
                5'd3: begin
                    rx_wdata <= swd_cmd[17:16] == 2'b11
                        ? {2'b10, swd_cmd[15:0] ^ {16{jtag_tdo}}}
                        : {2'b10, swd_cmd[15:0] ^ channel_major[15:0]};
                    rx_wr <= 1'b1;
                    swd_state <= 5'd0;
                end
                default: swd_state <= 5'd0;
            endcase
        end
    end

    reg [7:0] prev_byte [0:15];
    reg [5:0] run_len [0:15];
    reg [3:0] rle_chan;
    reg rle_wr;
    reg [17:0] rle_wdata;
    wire [17:0] rle_rdata;
    wire rle_full;
    wire rle_empty;
    wire [10:0] rle_level;

    la_bram_fifo18 rle_record_fifo (
        .clk(pclk),
        .reset(reset),
        .wr_en(rle_wr),
        .wr_data(rle_wdata),
        .rd_en(!rle_empty),
        .rd_data(rle_rdata),
        .full(rle_full),
        .empty(rle_empty),
        .level(rle_level)
    );

    integer i;
    wire [7:0] current_byte = channel_major[rle_chan * 8 +: 8];
    wire trigger_hit = (({2'b00, channel_major[15:0]} ^ trigger_pattern) & trigger_mask) == 18'd0;

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            for (i = 0; i < 16; i = i + 1) begin
                prev_byte[i] <= 8'd0;
                run_len[i] <= 6'd0;
            end
            rle_chan <= 4'd0;
            rle_wr <= 1'b0;
            rle_wdata <= 18'd0;
            trigger_latched <= 1'b0;
        end else begin
            rle_wr <= 1'b0;
            trigger_latched <= trigger_latched | trigger_hit;
            if (!rle_full) begin
                if (current_byte == prev_byte[rle_chan] && run_len[rle_chan] != 6'd63) begin
                    run_len[rle_chan] <= run_len[rle_chan] + 6'd1;
                end else begin
                    rle_wdata <= {2'b11, rle_chan[1:0], run_len[rle_chan], prev_byte[rle_chan]};
                    rle_wr <= 1'b1;
                    prev_byte[rle_chan] <= current_byte;
                    run_len[rle_chan] <= 6'd1;
                end
                rle_chan <= rle_chan + 4'd1;
            end
        end
    end

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            par_data <= 16'd0;
        end else begin
            par_data <= rle_empty ? {rx_rdata[7:0], tx_level[7:0]} : rle_rdata[15:0];
        end
    end
endmodule

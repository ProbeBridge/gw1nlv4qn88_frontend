`timescale 1ns/1ps

module tb_spi_frame_fifo_2enc;
    reg sys_clk = 1'b0;
    reg sys_reset = 1'b1;
    reg spi_cs_n = 1'b1;
    reg spi_sck = 1'b0;
    reg spi_mosi = 1'b0;
    wire spi_miso;
    wire irq;

    always #10 sys_clk = ~sys_clk;

    wire bus_wr_en;
    wire bus_rd_en;
    wire [7:0] bus_addr;
    wire [7:0] bus_wdata;
    reg  [7:0] bus_rdata;

    spi_reg_bridge spi_bridge (
        .sys_clk(sys_clk),
        .sys_reset(sys_reset),
        .spi_cs_n(spi_cs_n),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_miso_dbg(),
        .irq(irq),
        .sys_wr_en(bus_wr_en),
        .sys_rd_en(bus_rd_en),
        .sys_addr(bus_addr),
        .sys_wdata(bus_wdata),
        .sys_rdata(bus_rdata),
        .dbg_spi_req_toggle(),
        .dbg_sys_wr_toggle(),
        .dbg_sys_rd_toggle()
    );

    reg fifo_sel;
    reg fifo0_pop_req;
    reg fifo1_pop_req;
    reg clear_req;

    wire [3:0] enc0_desc_rd_en;
    wire [3:0] enc1_desc_rd_en;
    reg [63:0] enc0_desc_data;
    reg [63:0] enc1_desc_data;
    reg enc0_desc_valid;
    reg enc1_desc_valid;
    reg [2:0] enc0_desc_idx;
    reg [2:0] enc1_desc_idx;
    wire [3:0] enc0_desc_empty = {3'b111, (enc0_desc_idx >= 3'd4)};
    wire [3:0] enc1_desc_empty = {3'b111, (enc1_desc_idx >= 3'd4)};

    wire [8:0] enc0_raw0_addr;
    wire [8:0] enc0_raw1_addr;
    wire [8:0] enc0_raw2_addr_unused;
    wire [8:0] enc0_raw3_addr_unused;
    wire [8:0] enc1_raw0_addr;
    wire [8:0] enc1_raw1_addr;
    wire [8:0] enc1_raw2_addr_unused;
    wire [8:0] enc1_raw3_addr_unused;
    reg [31:0] enc0_raw0_d0;
    reg [31:0] enc0_raw0_d1;
    reg [31:0] enc1_raw0_d0;
    reg [31:0] enc1_raw0_d1;

    wire fifo0_wr_en;
    wire [3:0] fifo0_wr_tag;
    wire [31:0] fifo0_wr_data;
    wire fifo0_pop_valid;
    wire [3:0] fifo0_pop_tag;
    wire [31:0] fifo0_pop_data;
    wire [9:0] fifo0_used_words;
    wire fifo0_empty;
    wire fifo0_full;
    wire fifo0_almost_full;
    wire [15:0] fifo0_words_written;
    wire [15:0] fifo0_words_popped;
    wire fifo0_write_blocked;
    wire enc0_busy;
    wire [15:0] enc0_frames_encoded;
    wire enc0_overflow_error;
    wire enc0_capture_stop_req;

    wire fifo1_wr_en;
    wire [3:0] fifo1_wr_tag;
    wire [31:0] fifo1_wr_data;
    wire fifo1_pop_valid;
    wire [3:0] fifo1_pop_tag;
    wire [31:0] fifo1_pop_data;
    wire [9:0] fifo1_used_words;
    wire fifo1_empty;
    wire fifo1_full;
    wire fifo1_almost_full;
    wire [15:0] fifo1_words_written;
    wire [15:0] fifo1_words_popped;
    wire fifo1_write_blocked;
    wire enc1_busy;
    wire [15:0] enc1_frames_encoded;
    wire enc1_overflow_error;
    wire enc1_capture_stop_req;

    wire selected_pop_valid = fifo_sel ? fifo1_pop_valid : fifo0_pop_valid;
    wire [3:0] selected_pop_tag = fifo_sel ? fifo1_pop_tag : fifo0_pop_tag;
    wire [31:0] selected_pop_data = fifo_sel ? fifo1_pop_data : fifo0_pop_data;
    wire [9:0] selected_used_words = fifo_sel ? fifo1_used_words : fifo0_used_words;
    wire selected_empty = fifo_sel ? fifo1_empty : fifo0_empty;
    wire selected_full = fifo_sel ? fifo1_full : fifo0_full;
    wire selected_almost_full = fifo_sel ? fifo1_almost_full : fifo0_almost_full;
    wire [15:0] selected_words_written = fifo_sel ? fifo1_words_written : fifo0_words_written;
    wire [15:0] selected_words_popped = fifo_sel ? fifo1_words_popped : fifo0_words_popped;
    wire [15:0] selected_frames_encoded = fifo_sel ? enc1_frames_encoded : enc0_frames_encoded;

    hb_replay16_frame_encoder_20260710 enc0 (
        .clk(sys_clk),
        .reset(sys_reset || clear_req),
        .enable(1'b1),
        .desc_rd_en(enc0_desc_rd_en),
        .desc0_data(enc0_desc_data),
        .desc1_data(64'd0),
        .desc2_data(64'd0),
        .desc3_data(64'd0),
        .desc_valid({3'b000, enc0_desc_valid}),
        .desc_empty(enc0_desc_empty),
        .raw0_rd_addr(enc0_raw0_addr),
        .raw1_rd_addr(enc0_raw1_addr),
        .raw2_rd_addr(enc0_raw2_addr_unused),
        .raw3_rd_addr(enc0_raw3_addr_unused),
        .raw0_rd_data({4'h0, enc0_raw0_d1}),
        .raw1_rd_data(36'd0),
        .raw2_rd_data(36'd0),
        .raw3_rd_data(36'd0),
        .rel_wr_en(),
        .rel0_ch(),
        .rel1_ch(),
        .rel2_ch(),
        .rel3_ch(),
        .rel0_slot(),
        .rel1_slot(),
        .rel2_slot(),
        .rel3_slot(),
        .fifo_full(fifo0_full),
        .fifo_almost_full(fifo0_almost_full),
        .fifo_wr_en(fifo0_wr_en),
        .fifo_wr_tag(fifo0_wr_tag),
        .fifo_wr_data(fifo0_wr_data),
        .busy(enc0_busy),
        .frames_encoded(enc0_frames_encoded),
        .overflow_error(enc0_overflow_error),
        .capture_stop_req(enc0_capture_stop_req)
    );

    hb_replay16_frame_encoder_20260710 enc1 (
        .clk(sys_clk),
        .reset(sys_reset || clear_req),
        .enable(1'b1),
        .desc_rd_en(enc1_desc_rd_en),
        .desc0_data(enc1_desc_data),
        .desc1_data(64'd0),
        .desc2_data(64'd0),
        .desc3_data(64'd0),
        .desc_valid({3'b000, enc1_desc_valid}),
        .desc_empty(enc1_desc_empty),
        .raw0_rd_addr(enc1_raw0_addr),
        .raw1_rd_addr(enc1_raw1_addr),
        .raw2_rd_addr(enc1_raw2_addr_unused),
        .raw3_rd_addr(enc1_raw3_addr_unused),
        .raw0_rd_data({4'h0, enc1_raw0_d1}),
        .raw1_rd_data(36'd0),
        .raw2_rd_data(36'd0),
        .raw3_rd_data(36'd0),
        .rel_wr_en(),
        .rel0_ch(),
        .rel1_ch(),
        .rel2_ch(),
        .rel3_ch(),
        .rel0_slot(),
        .rel1_slot(),
        .rel2_slot(),
        .rel3_slot(),
        .fifo_full(fifo1_full),
        .fifo_almost_full(fifo1_almost_full),
        .fifo_wr_en(fifo1_wr_en),
        .fifo_wr_tag(fifo1_wr_tag),
        .fifo_wr_data(fifo1_wr_data),
        .busy(enc1_busy),
        .frames_encoded(enc1_frames_encoded),
        .overflow_error(enc1_overflow_error),
        .capture_stop_req(enc1_capture_stop_req)
    );

    hb_spi_frame_fifo_20260710 #(
        .ALMOST_FULL_RESERVE_WORDS(500)
    ) fifo0 (
        .clk(sys_clk),
        .reset(sys_reset || clear_req),
        .wr_en(fifo0_wr_en),
        .wr_tag(fifo0_wr_tag),
        .wr_data(fifo0_wr_data),
        .pop_req(fifo0_pop_req),
        .pop_valid(fifo0_pop_valid),
        .pop_tag(fifo0_pop_tag),
        .pop_data(fifo0_pop_data),
        .used_words(fifo0_used_words),
        .empty(fifo0_empty),
        .full(fifo0_full),
        .almost_full(fifo0_almost_full),
        .words_written(fifo0_words_written),
        .words_popped(fifo0_words_popped),
        .write_blocked(fifo0_write_blocked)
    );

    hb_spi_frame_fifo_20260710 #(
        .ALMOST_FULL_RESERVE_WORDS(500)
    ) fifo1 (
        .clk(sys_clk),
        .reset(sys_reset || clear_req),
        .wr_en(fifo1_wr_en),
        .wr_tag(fifo1_wr_tag),
        .wr_data(fifo1_wr_data),
        .pop_req(fifo1_pop_req),
        .pop_valid(fifo1_pop_valid),
        .pop_tag(fifo1_pop_tag),
        .pop_data(fifo1_pop_data),
        .used_words(fifo1_used_words),
        .empty(fifo1_empty),
        .full(fifo1_full),
        .almost_full(fifo1_almost_full),
        .words_written(fifo1_words_written),
        .words_popped(fifo1_words_popped),
        .write_blocked(fifo1_write_blocked)
    );

    function [63:0] make_desc;
        input [3:0] group_id;
        input [1:0] local_ch;
        input [7:0] seq;
        input mode_rle;
        input [7:0] run_count;
        input [7:0] first_b;
        input [7:0] last_b;
        begin
            make_desc = {group_id, local_ch, 2'd0, seq, mode_rle,
                         run_count, first_b, last_b, 23'd0};
        end
    endfunction

    function [63:0] desc_at;
        input [3:0] group_id;
        input [2:0] idx;
        begin
            case (idx)
            3'd0: desc_at = make_desc(group_id, 2'd0, 8'd0, 1'b1, 8'd1,   8'hff, 8'hff);
            3'd1: desc_at = make_desc(group_id, 2'd1, 8'd0, 1'b1, 8'd2,   8'h00, 8'hff);
            3'd2: desc_at = make_desc(group_id, 2'd2, 8'd0, 1'b0, 8'd128, 8'haa, 8'h55);
            default: desc_at = make_desc(group_id, 2'd3, 8'd0, 1'b1, 8'd1, 8'h0f, 8'h0f);
            endcase
        end
    endfunction

    function [31:0] raw_at;
        input [8:0] addr;
        reg [1:0] ch;
        reg [4:0] idx;
        begin
            ch = addr[8:7];
            idx = addr[4:0];
            case (ch)
            2'd0: raw_at = 32'hffff_ffff;
            2'd1: raw_at = (idx < 5'd16) ? 32'h0000_0000 : 32'hffff_ffff;
            2'd2: raw_at = 32'h55aa_55aa;
            default: raw_at = 32'h0f0f_0f0f;
            endcase
        end
    endfunction

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            enc0_desc_idx <= 3'd0;
            enc1_desc_idx <= 3'd0;
            enc0_desc_data <= 64'd0;
            enc1_desc_data <= 64'd0;
            enc0_desc_valid <= 1'b0;
            enc1_desc_valid <= 1'b0;
            enc0_raw0_d0 <= 32'd0;
            enc0_raw0_d1 <= 32'd0;
            enc1_raw0_d0 <= 32'd0;
            enc1_raw0_d1 <= 32'd0;
        end else begin
            enc0_desc_valid <= 1'b0;
            enc1_desc_valid <= 1'b0;
            if (enc0_desc_rd_en[0] && enc0_desc_idx < 3'd4) begin
                enc0_desc_data <= desc_at(4'd0, enc0_desc_idx);
                enc0_desc_valid <= 1'b1;
                enc0_desc_idx <= enc0_desc_idx + 3'd1;
            end
            if (enc1_desc_rd_en[0] && enc1_desc_idx < 3'd4) begin
                enc1_desc_data <= desc_at(4'd2, enc1_desc_idx);
                enc1_desc_valid <= 1'b1;
                enc1_desc_idx <= enc1_desc_idx + 3'd1;
            end

            enc0_raw0_d0 <= raw_at(enc0_raw0_addr);
            enc0_raw0_d1 <= enc0_raw0_d0;
            enc1_raw0_d0 <= raw_at(enc1_raw0_addr);
            enc1_raw0_d1 <= enc1_raw0_d0;
        end
    end

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            fifo_sel <= 1'b0;
            fifo0_pop_req <= 1'b0;
            fifo1_pop_req <= 1'b0;
            clear_req <= 1'b0;
        end else begin
            fifo0_pop_req <= 1'b0;
            fifo1_pop_req <= 1'b0;
            clear_req <= 1'b0;
            if (bus_wr_en) begin
                case (bus_addr)
                8'h60: begin
                    fifo_sel <= bus_wdata[2];
                    fifo0_pop_req <= bus_wdata[0] && !bus_wdata[2];
                    fifo1_pop_req <= bus_wdata[0] && bus_wdata[2];
                    clear_req <= bus_wdata[1];
                end
                default: begin end
                endcase
            end
        end
    end

    always @* begin
        case (bus_addr)
        8'h00: bus_rdata = 8'ha9;
        8'h01: bus_rdata = 8'h68;
        8'h3c: bus_rdata = 8'h26;
        8'h60: bus_rdata = {selected_pop_valid, selected_almost_full,
                             selected_full, selected_empty,
                             (enc0_busy | enc1_busy),
                             (enc0_overflow_error | enc1_overflow_error),
                             2'b00};
        8'h61: bus_rdata = selected_used_words[7:0];
        8'h62: bus_rdata = {6'd0, selected_used_words[9:8]};
        8'h63: bus_rdata = {3'd0, selected_pop_valid, selected_pop_tag};
        8'h64: bus_rdata = selected_pop_data[7:0];
        8'h65: bus_rdata = selected_pop_data[15:8];
        8'h66: bus_rdata = selected_pop_data[23:16];
        8'h67: bus_rdata = selected_pop_data[31:24];
        8'h68: bus_rdata = selected_words_written[7:0];
        8'h69: bus_rdata = selected_words_written[15:8];
        8'h6a: bus_rdata = selected_words_popped[7:0];
        8'h6b: bus_rdata = selected_words_popped[15:8];
        8'h6c: bus_rdata = selected_frames_encoded[7:0];
        8'h6d: bus_rdata = selected_frames_encoded[15:8];
        8'h6e: bus_rdata = {fifo_sel, (enc0_capture_stop_req | enc1_capture_stop_req),
                             (fifo0_write_blocked | fifo1_write_blocked),
                             fifo1_almost_full, fifo0_almost_full,
                             1'b0, fifo1_empty, fifo0_empty};
        default: bus_rdata = 8'd0;
        endcase
    end

    task spi_xfer_byte;
        input [7:0] din;
        output [7:0] dout;
        integer i;
        begin
            dout = 8'd0;
            for (i = 7; i >= 0; i = i - 1) begin
                spi_mosi = din[i];
                #100;
                spi_sck = 1'b1;
                #100;
                dout = {dout[6:0], spi_miso};
                spi_sck = 1'b0;
                #100;
            end
        end
    endtask

    task write8;
        input [7:0] addr;
        input [7:0] data;
        reg [7:0] dummy;
        begin
            spi_cs_n = 1'b0;
            #200;
            spi_xfer_byte(8'h02, dummy);
            spi_xfer_byte(addr, dummy);
            spi_xfer_byte(data, dummy);
            #200;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #1200;
        end
    endtask

    task read8;
        input [7:0] addr;
        output [7:0] data;
        reg [7:0] dummy;
        begin
            spi_cs_n = 1'b0;
            #200;
            spi_xfer_byte(8'h03, dummy);
            spi_xfer_byte(addr, dummy);
            spi_xfer_byte(8'h00, data);
            #200;
            spi_cs_n = 1'b1;
            spi_mosi = 1'b0;
            #1200;
        end
    endtask

    task read_level;
        input fifo;
        output [9:0] level;
        reg [7:0] lo;
        reg [7:0] hi;
        begin
            write8(8'h60, fifo ? 8'h04 : 8'h00);
            read8(8'h61, lo);
            read8(8'h62, hi);
            level = {hi[1:0], lo};
        end
    endtask

    task pop_word;
        input fifo;
        output [3:0] tag;
        output [31:0] data;
        reg [7:0] meta;
        integer n;
        begin
            write8(8'h60, fifo ? 8'h05 : 8'h01);
            meta = 8'd0;
            for (n = 0; n < 20 && !meta[4]; n = n + 1) begin
                read8(8'h63, meta);
            end
            if (!meta[4]) begin
                $display("FAIL fifo%0d pop timeout meta=%02x", fifo, meta);
                $finish;
            end
            tag = meta[3:0];
            read8(8'h64, data[7:0]);
            read8(8'h65, data[15:8]);
            read8(8'h66, data[23:16]);
            read8(8'h67, data[31:24]);
        end
    endtask

    function [31:0] frame_header;
        input [3:0] ch;
        input mode_rle;
        input [8:0] payload_words;
        begin
            frame_header = {8'hfb, ch, 8'd0, mode_rle, payload_words, 2'd0};
        end
    endfunction

    task check_word;
        input fifo;
        input integer idx;
        input [3:0] tag;
        input [31:0] data;
        integer base;
        begin
            base = fifo ? 8 : 0;
            case (idx)
            0: if (tag != 4'hf || data != frame_header(base[3:0], 1'b1, 9'd1)) begin
                $display("FAIL fifo%0d header0 tag=%x data=%08x", fifo, tag, data); $finish; end
            1: if (tag != 4'h2 || data != 32'h0000_80ff) begin
                $display("FAIL fifo%0d rle0 tag=%x data=%08x", fifo, tag, data); $finish; end
            2: if (tag != 4'hf || data != frame_header((base + 1) & 4'hf, 1'b1, 9'd1)) begin
                $display("FAIL fifo%0d header1 tag=%x data=%08x", fifo, tag, data); $finish; end
            3: if (tag != 4'h2 || data != 32'h40ff_4000) begin
                $display("FAIL fifo%0d rle1 tag=%x data=%08x", fifo, tag, data); $finish; end
            4: if (tag != 4'hf || data != frame_header((base + 2) & 4'hf, 1'b0, 9'd32)) begin
                $display("FAIL fifo%0d header2 tag=%x data=%08x", fifo, tag, data); $finish; end
            5: if (tag != 4'h1 || data != 32'h55aa_55aa) begin
                $display("FAIL fifo%0d raw0 tag=%x data=%08x", fifo, tag, data); $finish; end
            default: begin end
            endcase
        end
    endtask

    task drain_fifo;
        input fifo;
        integer idx;
        reg [9:0] level;
        reg [3:0] tag;
        reg [31:0] data;
        begin
            idx = 0;
            read_level(fifo, level);
            while (level != 10'd0) begin
                pop_word(fifo, tag, data);
                if (idx < 6) begin
                    check_word(fifo, idx, tag, data);
                end
                idx = idx + 1;
                read_level(fifo, level);
            end
            if (idx < 37) begin
                $display("FAIL fifo%0d drained only %0d u32 words", fifo, idx);
                $finish;
            end
            $display("PASS fifo%0d drained %0d u32 words", fifo, idx);
        end
    endtask

    initial begin
        repeat (8) @(posedge sys_clk);
        sys_reset = 1'b0;

        wait (enc0_capture_stop_req && enc1_capture_stop_req);
        if (!enc0_overflow_error || !enc1_overflow_error) begin
            $display("FAIL missing overflow flags enc0=%0d enc1=%0d", enc0_overflow_error, enc1_overflow_error);
            $finish;
        end

        drain_fifo(1'b0);
        drain_fifo(1'b1);

        $display("PASS tb_spi_frame_fifo_2enc");
        $finish;
    end

    initial begin
        #20000000;
        $display("FAIL tb_spi_frame_fifo_2enc timeout");
        $finish;
    end
endmodule

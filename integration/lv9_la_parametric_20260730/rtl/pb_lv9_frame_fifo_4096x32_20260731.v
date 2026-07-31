`timescale 1ns / 1ps

// Single-clock frame FIFO for the 125 MHz encoder/CSI path.  The 4096x36
// declaration maps naturally to eight 512x36 Gowin BSRAMs; the upper four
// bits are reserved so the physical memory width remains compatible with the
// block RAM mode used elsewhere in the capture path.
module pb_lv9_frame_fifo_4096x32_20260731 (
    input  wire         clk,
    input  wire         reset,
    input  wire         clear,

    input  wire         write_valid,
    output wire         write_ready,
    input  wire [31:0]  write_data,

    output wire         read_valid,
    input  wire         read_ready,
    output wire [31:0]  read_data,

    output wire         full,
    output wire         empty,
    output wire [12:0]  level,
    output wire [12:0]  free_words
);
    localparam [12:0] DEPTH_WORDS = 13'd4096;

    (* syn_ramstyle = "block_ram" *)
    reg [35:0] storage [0:4095];

    reg [11:0] write_addr_q;
    reg [11:0] read_addr_q;
    reg [12:0] ram_level_q;
    reg [12:0] level_q;
    reg [35:0] output_word_q;
    reg output_valid_q;
    reg full_q;

    wire read_fire;
    wire write_fire;
    wire output_slot_available;
    wire load_from_ram;

    assign full = full_q;
    assign empty = level_q == 13'd0;
    assign level = level_q;
    assign free_words = DEPTH_WORDS - level_q;

    assign read_valid = !reset && !clear && output_valid_q;
    assign read_data = output_word_q[31:0];
    assign read_fire = read_valid && read_ready;

    // Full is registered so the 13-bit level comparator cannot feed back
    // through write_ready into the level counter in one cycle. A concurrent
    // read still permits a replacement write while full.
    assign write_ready =
        !reset && !clear && (!full_q || read_fire);
    assign write_fire = write_valid && write_ready;

    // The RAM output register is refilled on the same edge that consumes its
    // current word.  When the FIFO was empty, the first accepted write spends
    // one clock in RAM before read_valid asserts, matching synchronous BSRAM
    // read latency.
    assign output_slot_available = !output_valid_q || read_fire;
    assign load_from_ram =
        !reset && !clear && output_slot_available &&
        (ram_level_q != 13'd0);

    // Keep the inferred memory in a reset-free clocked process.  Resetting the
    // validity and pointers is sufficient and preserves BSRAM inference.
    always @(posedge clk) begin
        if (write_fire)
            storage[write_addr_q] <= {4'd0, write_data};
        if (load_from_ram)
            output_word_q <= storage[read_addr_q];
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            write_addr_q <= 12'd0;
            read_addr_q <= 12'd0;
            ram_level_q <= 13'd0;
            level_q <= 13'd0;
            output_valid_q <= 1'b0;
            full_q <= 1'b0;
        end else if (clear) begin
            write_addr_q <= 12'd0;
            read_addr_q <= 12'd0;
            ram_level_q <= 13'd0;
            level_q <= 13'd0;
            output_valid_q <= 1'b0;
            full_q <= 1'b0;
        end else begin
            if (write_fire)
                write_addr_q <= write_addr_q + 12'd1;
            if (load_from_ram)
                read_addr_q <= read_addr_q + 12'd1;

            case ({write_fire, load_from_ram})
                2'b10: ram_level_q <= ram_level_q + 13'd1;
                2'b01: ram_level_q <= ram_level_q - 13'd1;
                default: begin end
            endcase

            case ({write_fire, read_fire})
                2'b10: begin
                    level_q <= level_q + 13'd1;
                    if (level_q == (DEPTH_WORDS - 13'd1))
                        full_q <= 1'b1;
                end
                2'b01: begin
                    level_q <= level_q - 13'd1;
                    full_q <= 1'b0;
                end
                default: begin end
            endcase

            if (load_from_ram)
                output_valid_q <= 1'b1;
            else if (read_fire)
                output_valid_q <= 1'b0;
        end
    end
endmodule

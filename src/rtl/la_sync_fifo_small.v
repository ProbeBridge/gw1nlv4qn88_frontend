`timescale 1ns/1ps

module la_sync_fifo_small #(
    parameter integer DATA_WIDTH = 8,
    parameter integer ADDR_BITS = 3
) (
    input  wire                  clk,
    input  wire                  reset,
    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  full,
    input  wire                  rd_en,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output reg                   rd_valid,
    output wire                  empty
);
    reg [DATA_WIDTH-1:0] mem0;
    reg [DATA_WIDTH-1:0] mem1;
    reg [DATA_WIDTH-1:0] mem2;
    reg [DATA_WIDTH-1:0] mem3;
    reg [DATA_WIDTH-1:0] mem4;
    reg [DATA_WIDTH-1:0] mem5;
    reg [DATA_WIDTH-1:0] mem6;
    reg [DATA_WIDTH-1:0] mem7;
    reg [ADDR_BITS-1:0] wr_ptr;
    reg [ADDR_BITS-1:0] rd_ptr;
    reg [ADDR_BITS:0] level;

    wire do_write = wr_en && !full;
    wire do_read = rd_en && !empty;

    assign full = level == (1 << ADDR_BITS);
    assign empty = level == {ADDR_BITS+1{1'b0}};

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            wr_ptr <= {ADDR_BITS{1'b0}};
            rd_ptr <= {ADDR_BITS{1'b0}};
            level <= {ADDR_BITS+1{1'b0}};
            rd_data <= {DATA_WIDTH{1'b0}};
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= do_read;

            if (do_write) begin
                case (wr_ptr)
                    3'd0: mem0 <= wr_data;
                    3'd1: mem1 <= wr_data;
                    3'd2: mem2 <= wr_data;
                    3'd3: mem3 <= wr_data;
                    3'd4: mem4 <= wr_data;
                    3'd5: mem5 <= wr_data;
                    3'd6: mem6 <= wr_data;
                    default: mem7 <= wr_data;
                endcase
                wr_ptr <= wr_ptr + 1'b1;
            end

            if (do_read) begin
                case (rd_ptr)
                    3'd0: rd_data <= mem0;
                    3'd1: rd_data <= mem1;
                    3'd2: rd_data <= mem2;
                    3'd3: rd_data <= mem3;
                    3'd4: rd_data <= mem4;
                    3'd5: rd_data <= mem5;
                    3'd6: rd_data <= mem6;
                    default: rd_data <= mem7;
                endcase
                rd_ptr <= rd_ptr + 1'b1;
            end

            case ({do_write, do_read})
                2'b10: level <= level + 1'b1;
                2'b01: level <= level - 1'b1;
                default: level <= level;
            endcase
        end
    end
endmodule

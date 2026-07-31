`timescale 1ns / 1ps

// Synchronizes sticky status levels before they participate in system-domain
// control. Each bit may originate from a different clock domain.
module pb_lv9_status_level_cdc_20260731 #(
    parameter integer WIDTH = 1
) (
    input  wire                 clk,
    input  wire                 reset,
    input  wire [WIDTH-1:0]     async_levels,
    output reg  [WIDTH-1:0]     sync_levels
);
    (* syn_preserve = 1 *)
    reg [WIDTH-1:0] level_meta;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            level_meta <= {WIDTH{1'b0}};
            sync_levels <= {WIDTH{1'b0}};
        end else begin
            level_meta <= async_levels;
            sync_levels <= level_meta;
        end
    end
endmodule

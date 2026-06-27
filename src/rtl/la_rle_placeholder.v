`timescale 1ns/1ps

module la_rle_placeholder (
    input  wire        pclk,
    input  wire        reset,
    input  wire [127:0] sample_major,
    input  wire [127:0] channel_major,
    output reg  [7:0]  probe
);
    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            probe <= 8'd0;
        end else begin
            probe[0] <= ^channel_major[15:0];
            probe[1] <= ^channel_major[31:16];
            probe[2] <= ^channel_major[47:32];
            probe[3] <= ^channel_major[63:48];
            probe[4] <= ^channel_major[79:64];
            probe[5] <= ^channel_major[95:80];
            probe[6] <= ^channel_major[111:96];
            probe[7] <= ^channel_major[127:112] ^ ^sample_major;
        end
    end
endmodule

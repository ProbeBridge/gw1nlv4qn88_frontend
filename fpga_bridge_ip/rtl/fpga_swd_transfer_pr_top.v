`timescale 1ns/1ps

module fpga_swd_transfer_pr_top (
    input  wire       clk,
    input  wire       reset_n,
    input  wire       swdio_in,
    output wire       swclk,
    output wire       swdio_out,
    output wire       swdio_oe,
    output wire [7:0] debug
);
    wire reset = ~reset_n;

    reg start;
    reg [3:0] request;
    reg [31:0] write_data;
    reg [15:0] gap_count;
    reg [7:0] transfer_count;
    reg [7:0] checksum;

    wire busy;
    wire done;
    wire [2:0] ack;
    wire [3:0] response;
    wire [31:0] read_data;
    wire parity_error;
    wire protocol_error;

    fpga_swd_transfer swd_transfer (
        .clk(clk),
        .reset(reset),
        .start(start),
        .request(request),
        .write_data(write_data),
        .turnaround(3'd1),
        .idle_cycles(8'd1),
        .data_phase(1'b1),
        .half_period(16'd1),
        .swdio_in(swdio_in),
        .swclk(swclk),
        .swdio_out(swdio_out),
        .swdio_oe(swdio_oe),
        .busy(busy),
        .done(done),
        .ack(ack),
        .response(response),
        .read_data(read_data),
        .parity_error(parity_error),
        .protocol_error(protocol_error)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            start <= 1'b0;
            request <= 4'b0010;
            write_data <= 32'h1e000000;
            gap_count <= 16'd0;
            transfer_count <= 8'd0;
            checksum <= 8'd0;
        end else begin
            start <= 1'b0;

            if (done) begin
                transfer_count <= transfer_count + 8'd1;
                checksum <= checksum ^ read_data[7:0] ^ read_data[15:8] ^
                            read_data[23:16] ^ read_data[31:24] ^
                            {4'd0, response} ^ {5'd0, ack};
                request <= transfer_count[0] ? 4'b0010 : 4'b0000;
                write_data <= {write_data[30:0], write_data[31] ^ write_data[21] ^ write_data[1] ^ write_data[0]};
                gap_count <= 16'd32;
            end else if (!busy) begin
                if (gap_count != 16'd0) begin
                    gap_count <= gap_count - 16'd1;
                end else begin
                    start <= 1'b1;
                end
            end
        end
    end

    assign debug = checksum ^ transfer_count ^ {busy, done, parity_error, protocol_error, response};
endmodule

`timescale 1ns/1ps

module la_parlio_tx8_bram_dump #(
    parameter integer HALF_PERIOD_CYCLES = 4
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        in_valid,
    input  wire [15:0] in_data,
    output wire        in_overflow,
    output wire [9:0]  fifo_level,
    output wire        busy,

    output reg         par_clk,
    output reg         par_valid,
    output reg  [7:0]  par_d
);
    localparam integer COUNT_BITS = 8;
    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_WAIT  = 3'd1;
    localparam [2:0] S_LOAD  = 3'd2;
    localparam [2:0] S_LOW   = 3'd3;
    localparam [2:0] S_HIGH  = 3'd4;

    wire fifo_full;
    wire fifo_empty;
    wire fifo_rd_valid;
    wire [15:0] fifo_rd_data;
    reg fifo_rd_en;
    reg overflow_r;
    reg in_valid_q;
    reg [15:0] in_data_q;

    reg [15:0] word_buf;
    reg [7:0] byte_buf;
    reg high_pending;
    reg [2:0] state;
    reg [COUNT_BITS-1:0] phase_count;

    wire fifo_wr_en = in_valid_q && !fifo_full;
    wire phase_last = phase_count == (HALF_PERIOD_CYCLES - 1);

    assign in_overflow = overflow_r;
    assign busy = (state != S_IDLE) || high_pending || fifo_rd_valid || !fifo_empty;

    la_bram_fifo16 fifo (
        .clk(clk),
        .reset(reset),
        .wr_en(fifo_wr_en),
        .wr_data(in_data_q),
        .full(fifo_full),
        .rd_en(fifo_rd_en),
        .rd_data(fifo_rd_data),
        .rd_valid(fifo_rd_valid),
        .empty(fifo_empty),
        .level(fifo_level)
    );

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            fifo_rd_en <= 1'b0;
            overflow_r <= 1'b0;
            in_valid_q <= 1'b0;
            in_data_q <= 16'd0;
            word_buf <= 16'd0;
            byte_buf <= 8'd0;
            high_pending <= 1'b0;
            state <= S_IDLE;
            phase_count <= {COUNT_BITS{1'b0}};
            par_clk <= 1'b0;
            par_valid <= 1'b0;
            par_d <= 8'd0;
        end else begin
            fifo_rd_en <= 1'b0;
            in_valid_q <= in_valid;
            in_data_q <= in_data;

            if (in_valid_q && fifo_full) begin
                overflow_r <= 1'b1;
            end

            case (state)
                S_IDLE: begin
                    par_clk <= 1'b0;
                    par_valid <= 1'b0;
                    phase_count <= {COUNT_BITS{1'b0}};

                    if (high_pending) begin
                        byte_buf <= word_buf[15:8];
                        par_d <= word_buf[15:8];
                        par_valid <= 1'b1;
                        high_pending <= 1'b0;
                        state <= S_LOW;
                    end else if (fifo_rd_valid) begin
                        word_buf <= fifo_rd_data;
                        byte_buf <= fifo_rd_data[7:0];
                        high_pending <= 1'b1;
                        state <= S_LOAD;
                    end else if (!fifo_empty) begin
                        fifo_rd_en <= 1'b1;
                        state <= S_WAIT;
                    end
                end

                S_WAIT: begin
                    par_clk <= 1'b0;
                    par_valid <= 1'b0;
                    phase_count <= {COUNT_BITS{1'b0}};
                    state <= S_IDLE;
                end

                S_LOAD: begin
                    par_clk <= 1'b0;
                    par_valid <= 1'b1;
                    par_d <= byte_buf;
                    phase_count <= {COUNT_BITS{1'b0}};
                    state <= S_LOW;
                end

                S_LOW: begin
                    par_clk <= 1'b0;
                    par_valid <= 1'b1;
                    par_d <= byte_buf;
                    if (phase_last) begin
                        phase_count <= {COUNT_BITS{1'b0}};
                        state <= S_HIGH;
                    end else begin
                        phase_count <= phase_count + {{COUNT_BITS-1{1'b0}}, 1'b1};
                    end
                end

                S_HIGH: begin
                    par_clk <= 1'b1;
                    par_valid <= 1'b1;
                    par_d <= byte_buf;
                    if (phase_last) begin
                        phase_count <= {COUNT_BITS{1'b0}};
                        state <= S_IDLE;
                    end else begin
                        phase_count <= phase_count + {{COUNT_BITS-1{1'b0}}, 1'b1};
                    end
                end

                default: begin
                    par_clk <= 1'b0;
                    par_valid <= 1'b0;
                    phase_count <= {COUNT_BITS{1'b0}};
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule

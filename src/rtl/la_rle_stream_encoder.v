`timescale 1ns/1ps

module la_rle_stream_encoder (
    input  wire        pclk,
    input  wire        reset,
    input  wire        frame_valid,
    input  wire        trigger,
    input  wire [127:0] channel_major,
    input  wire        flush,
    output reg         out_valid,
    output reg  [15:0] out_word,
    output reg         busy
);
    localparam S_IDLE       = 3'd0;
    localparam S_SCAN       = 3'd1;
    localparam S_EMIT_HDR   = 3'd2;
    localparam S_EMIT_VALUE = 3'd3;
    localparam S_FLUSH      = 3'd4;
    localparam S_MARK       = 3'd5;

    reg [2:0] state;
    reg [3:0] chan;
    reg [7:0] current [0:15];
    reg [7:0] prev [0:15];
    reg [5:0] run_len [0:15];
    reg [3:0] emit_chan;
    reg [5:0] emit_len;
    reg [7:0] emit_value;
    reg have_prev;
    reg flushing;
    integer i;

    wire [7:0] scan_value = current[chan];

    always @(posedge pclk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            chan <= 4'd0;
            emit_chan <= 4'd0;
            emit_len <= 6'd0;
            emit_value <= 8'd0;
            have_prev <= 1'b0;
            flushing <= 1'b0;
            out_valid <= 1'b0;
            out_word <= 16'd0;
            busy <= 1'b0;
            for (i = 0; i < 16; i = i + 1) begin
                current[i] <= 8'd0;
                prev[i] <= 8'd0;
                run_len[i] <= 6'd0;
            end
        end else begin
            out_valid <= 1'b0;
            busy <= state != S_IDLE;

            case (state)
                S_IDLE: begin
                    if (frame_valid) begin
                        for (i = 0; i < 16; i = i + 1) begin
                            current[i] <= channel_major[i * 8 +: 8];
                        end
                        chan <= 4'd0;
                        state <= trigger ? S_MARK : S_SCAN;
                    end else if (flush && have_prev) begin
                        chan <= 4'd0;
                        flushing <= 1'b1;
                        state <= S_FLUSH;
                    end
                end

                S_SCAN: begin
                    if (!have_prev) begin
                        prev[chan] <= scan_value;
                        run_len[chan] <= 6'd1;
                    end else if (scan_value == prev[chan] && run_len[chan] != 6'd63) begin
                        run_len[chan] <= run_len[chan] + 6'd1;
                    end else begin
                        emit_chan <= chan;
                        emit_len <= run_len[chan];
                        emit_value <= prev[chan];
                        prev[chan] <= scan_value;
                        run_len[chan] <= 6'd1;
                        state <= S_EMIT_HDR;
                    end

                    if (state == S_SCAN) begin
                        if (chan == 4'd15) begin
                            have_prev <= 1'b1;
                            state <= S_IDLE;
                        end
                        chan <= chan + 4'd1;
                    end
                end

                S_EMIT_HDR: begin
                    out_valid <= 1'b1;
                    out_word <= {4'ha, emit_chan, emit_len - 6'd1, 2'b00};
                    state <= S_EMIT_VALUE;
                end

                S_EMIT_VALUE: begin
                    out_valid <= 1'b1;
                    out_word <= {8'h5a, emit_value};
                    if (flushing) begin
                        if (emit_chan == 4'd15) begin
                            have_prev <= 1'b0;
                            flushing <= 1'b0;
                            state <= S_IDLE;
                        end else begin
                            state <= S_FLUSH;
                        end
                    end else if (chan == 4'd15) begin
                        have_prev <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        state <= S_SCAN;
                    end
                end

                S_MARK: begin
                    out_valid <= 1'b1;
                    out_word <= 16'hf001;
                    state <= S_SCAN;
                end

                S_FLUSH: begin
                    emit_chan <= chan;
                    emit_len <= run_len[chan];
                    emit_value <= prev[chan];
                    run_len[chan] <= 6'd0;
                    state <= S_EMIT_HDR;
                    chan <= chan + 4'd1;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

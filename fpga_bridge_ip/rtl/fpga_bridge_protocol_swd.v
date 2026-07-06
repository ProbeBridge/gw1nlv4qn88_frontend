`timescale 1ns/1ps

module fpga_bridge_protocol_swd #(
    parameter integer FIFO_ADDR_BITS = 11,
    parameter [31:0] BUILD_ID = 32'h20260706
) (
    input  wire                    clk,
    input  wire                    reset,

    output reg                     rx_rd_en,
    input  wire [7:0]              rx_rd_data,
    input  wire                    rx_rd_valid,
    input  wire                    rx_empty,
    input  wire [FIFO_ADDR_BITS:0] rx_level,

    output reg                     tx_wr_en,
    output reg  [7:0]              tx_wr_data,
    input  wire                    tx_full,
    input  wire [FIFO_ADDR_BITS:0] tx_space,

    output reg                     swd_start,
    output reg  [3:0]              swd_request,
    output reg  [31:0]             swd_write_data,
    output reg  [2:0]              swd_turnaround,
    output reg  [7:0]              swd_idle_cycles,
    output reg                     swd_data_phase,

    input  wire                    swd_busy,
    input  wire                    swd_done,
    input  wire [2:0]              swd_ack,
    input  wire [3:0]              swd_response,
    input  wire [31:0]             swd_read_data,
    input  wire                    swd_parity_error,
    input  wire                    swd_protocol_error,

    output reg  [7:0]              state_debug,
    output reg  [7:0]              error_flags
);
    localparam [7:0] MAGIC0 = 8'h46;
    localparam [7:0] MAGIC1 = 8'h42;
    localparam [7:0] VERSION = 8'h01;
    localparam [7:0] HEADER_LEN = 8'h10;

    localparam [7:0] PROTO_CTRL = 8'h00;
    localparam [7:0] PROTO_SWD  = 8'h02;

    localparam [7:0] CTRL_HELLO = 8'h01;
    localparam [7:0] CTRL_FLUSH = 8'h04;
    localparam [7:0] CTRL_PING  = 8'h06;
    localparam [7:0] SWD_BATCH  = 8'h01;
    localparam [7:0] SWD_OP_TRANSFER = 8'h10;

    localparam [7:0] STS_OK                = 8'h00;
    localparam [7:0] STS_BAD_FRAME         = 8'h01;
    localparam [7:0] STS_UNSUPPORTED_PROTO = 8'h03;
    localparam [7:0] STS_UNSUPPORTED_MSG   = 8'h04;
    localparam [7:0] STS_BAD_PAYLOAD       = 8'h05;
    localparam [7:0] STS_BUSY              = 8'h06;
    localparam [7:0] STS_TARGET_FAULT      = 8'h08;
    localparam [7:0] STS_SWD_PARITY        = 8'h80;
    localparam [7:0] STS_SWD_PROTOCOL      = 8'h81;
    localparam [7:0] STS_SWD_ERROR         = 8'h82;

    localparam [4:0] S_HDR_REQ      = 5'd0;
    localparam [4:0] S_HDR_WAIT     = 5'd1;
    localparam [4:0] S_AFTER_HEADER = 5'd2;
    localparam [4:0] S_PAY_REQ      = 5'd3;
    localparam [4:0] S_PAY_WAIT     = 5'd4;
    localparam [4:0] S_EVAL_PAYLOAD = 5'd5;
    localparam [4:0] S_DISCARD_REQ  = 5'd6;
    localparam [4:0] S_DISCARD_WAIT = 5'd7;
    localparam [4:0] S_WAIT_SWD     = 5'd8;
    localparam [4:0] S_WAIT_TX      = 5'd9;
    localparam [4:0] S_WRITE_RESP   = 5'd10;

    localparam [2:0] RESP_EMPTY = 3'd0;
    localparam [2:0] RESP_HELLO = 3'd1;
    localparam [2:0] RESP_PING  = 3'd2;
    localparam [2:0] RESP_SWD   = 3'd3;

    localparam [3:0] DAP_OK    = 4'h1;
    localparam [3:0] DAP_WAIT  = 4'h2;
    localparam [3:0] DAP_FAULT = 4'h4;

    reg [4:0] state;
    reg [7:0] header_index;
    reg [7:0] payload_index;
    reg [15:0] payload_len;
    reg [15:0] payload_remaining;
    reg [15:0] discard_remaining;
    reg frame_bad;

    reg [7:0] proto_id;
    reg [7:0] msg_id;
    reg [7:0] frame_flags;
    reg [15:0] seq;

    reg [7:0] payload_mem [0:31];
    reg [7:0] flush_mask;

    reg [7:0] resp_proto;
    reg [7:0] resp_msg;
    reg [7:0] resp_flags;
    reg [7:0] resp_status;
    reg [15:0] resp_seq;
    reg [15:0] resp_payload_len;
    reg [15:0] resp_total_len;
    reg [2:0] resp_type;
    reg [15:0] tx_index;

    reg active_swd_read;
    reg [7:0] swd_record_status;
    reg [7:0] swd_resp_data_len;
    reg [7:0] swd_resp_ack;
    reg [31:0] swd_resp_read_data;

    wire [15:0] record_len = {payload_mem[3], payload_mem[2]};
    wire payload_is_read = payload_mem[4][1];
    wire [15:0] payload_len_plus_header = resp_payload_len + 16'd16;

    task set_response;
        input [7:0] status_value;
        input [2:0] type_value;
        input [15:0] payload_len_value;
        begin
            resp_proto <= proto_id;
            resp_msg <= msg_id;
            resp_flags <= 8'd0;
            resp_status <= status_value;
            resp_seq <= seq;
            resp_payload_len <= payload_len_value;
            resp_total_len <= payload_len_value + 16'd16;
            resp_type <= type_value;
        end
    endtask

    task set_error_response;
        input [7:0] status_value;
        input [7:0] flag_mask;
        begin
            set_response(status_value, RESP_EMPTY, 16'd0);
            error_flags <= error_flags | flag_mask;
        end
    endtask

    function [7:0] hello_payload_byte;
        input [4:0] index;
        begin
            case (index)
                5'd0:  hello_payload_byte = 8'h01;
                5'd1:  hello_payload_byte = 8'h01;
                5'd2:  hello_payload_byte = 8'h00;
                5'd3:  hello_payload_byte = 8'h04;
                5'd4:  hello_payload_byte = 8'h00;
                5'd5:  hello_payload_byte = 8'h08;
                5'd6:  hello_payload_byte = 8'h00;
                5'd7:  hello_payload_byte = 8'h08;
                5'd8:  hello_payload_byte = 8'h10;
                5'd9:  hello_payload_byte = 8'h00;
                5'd10: hello_payload_byte = 8'h00;
                5'd11: hello_payload_byte = 8'h00;
                5'd12: hello_payload_byte = 8'h05;
                5'd13: hello_payload_byte = 8'h00;
                5'd14: hello_payload_byte = 8'h00;
                5'd15: hello_payload_byte = 8'h00;
                5'd16: hello_payload_byte = 8'h00;
                5'd17: hello_payload_byte = 8'h00;
                5'd18: hello_payload_byte = 8'h00;
                5'd19: hello_payload_byte = 8'h00;
                5'd20: hello_payload_byte = BUILD_ID[7:0];
                5'd21: hello_payload_byte = BUILD_ID[15:8];
                5'd22: hello_payload_byte = BUILD_ID[23:16];
                5'd23: hello_payload_byte = BUILD_ID[31:24];
                default: hello_payload_byte = 8'd0;
            endcase
        end
    endfunction

    function [7:0] response_byte;
        input [15:0] index;
        reg [15:0] pindex;
        begin
            if (index < 16'd16) begin
                case (index[3:0])
                    4'd0:  response_byte = MAGIC0;
                    4'd1:  response_byte = MAGIC1;
                    4'd2:  response_byte = VERSION;
                    4'd3:  response_byte = HEADER_LEN;
                    4'd4:  response_byte = resp_proto;
                    4'd5:  response_byte = resp_msg;
                    4'd6:  response_byte = resp_flags;
                    4'd7:  response_byte = resp_status;
                    4'd8:  response_byte = resp_seq[7:0];
                    4'd9:  response_byte = resp_seq[15:8];
                    4'd10: response_byte = resp_payload_len[7:0];
                    4'd11: response_byte = resp_payload_len[15:8];
                    4'd12: response_byte = 8'd0;
                    4'd13: response_byte = 8'd0;
                    4'd14: response_byte = 8'd0;
                    default: response_byte = 8'd0;
                endcase
            end else begin
                pindex = index - 16'd16;
                case (resp_type)
                    RESP_HELLO: begin
                        response_byte = hello_payload_byte(pindex[4:0]);
                    end
                    RESP_PING: begin
                        response_byte = payload_mem[pindex[4:0]];
                    end
                    RESP_SWD: begin
                        case (pindex)
                            16'd0: response_byte = SWD_OP_TRANSFER;
                            16'd1: response_byte = swd_record_status;
                            16'd2: response_byte = swd_resp_data_len;
                            16'd3: response_byte = 8'd0;
                            16'd4: response_byte = swd_resp_ack;
                            16'd5: response_byte = swd_resp_read_data[7:0];
                            16'd6: response_byte = swd_resp_read_data[15:8];
                            16'd7: response_byte = swd_resp_read_data[23:16];
                            16'd8: response_byte = swd_resp_read_data[31:24];
                            default: response_byte = 8'd0;
                        endcase
                    end
                    default: begin
                        response_byte = 8'd0;
                    end
                endcase
            end
        end
    endfunction

    integer init_i;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_HDR_REQ;
            header_index <= 8'd0;
            payload_index <= 8'd0;
            payload_len <= 16'd0;
            payload_remaining <= 16'd0;
            discard_remaining <= 16'd0;
            frame_bad <= 1'b0;
            proto_id <= 8'd0;
            msg_id <= 8'd0;
            frame_flags <= 8'd0;
            seq <= 16'd0;
            flush_mask <= 8'd0;
            resp_proto <= 8'd0;
            resp_msg <= 8'd0;
            resp_flags <= 8'd0;
            resp_status <= 8'd0;
            resp_seq <= 16'd0;
            resp_payload_len <= 16'd0;
            resp_total_len <= 16'd0;
            resp_type <= RESP_EMPTY;
            tx_index <= 16'd0;
            active_swd_read <= 1'b0;
            swd_record_status <= 8'd0;
            swd_resp_data_len <= 8'd0;
            swd_resp_ack <= 8'd0;
            swd_resp_read_data <= 32'd0;
            rx_rd_en <= 1'b0;
            tx_wr_en <= 1'b0;
            tx_wr_data <= 8'd0;
            swd_start <= 1'b0;
            swd_request <= 4'd0;
            swd_write_data <= 32'd0;
            swd_turnaround <= 3'd2;
            swd_idle_cycles <= 8'd2;
            swd_data_phase <= 1'b1;
            state_debug <= 8'd0;
            error_flags <= 8'd0;
            for (init_i = 0; init_i < 32; init_i = init_i + 1) begin
                payload_mem[init_i] <= 8'd0;
            end
        end else begin
            rx_rd_en <= 1'b0;
            tx_wr_en <= 1'b0;
            swd_start <= 1'b0;
            state_debug <= {3'd0, state};

            case (state)
                S_HDR_REQ: begin
                    if (!rx_empty) begin
                        rx_rd_en <= 1'b1;
                        state <= S_HDR_WAIT;
                    end
                end

                S_HDR_WAIT: begin
                    if (rx_rd_valid) begin
                        case (header_index)
                            8'd0: frame_bad <= (rx_rd_data != MAGIC0);
                            8'd1: frame_bad <= frame_bad | (rx_rd_data != MAGIC1);
                            8'd2: frame_bad <= frame_bad | (rx_rd_data != VERSION);
                            8'd3: frame_bad <= frame_bad | (rx_rd_data != HEADER_LEN);
                            8'd4: proto_id <= rx_rd_data;
                            8'd5: msg_id <= rx_rd_data;
                            8'd6: frame_flags <= rx_rd_data;
                            8'd8: seq[7:0] <= rx_rd_data;
                            8'd9: seq[15:8] <= rx_rd_data;
                            8'd10: payload_len[7:0] <= rx_rd_data;
                            8'd11: payload_len[15:8] <= rx_rd_data;
                            default: begin
                            end
                        endcase

                        if (header_index == 8'd15) begin
                            state <= S_AFTER_HEADER;
                        end else begin
                            header_index <= header_index + 8'd1;
                            state <= S_HDR_REQ;
                        end
                    end
                end

                S_AFTER_HEADER: begin
                    if (frame_bad || frame_flags[0] || frame_flags[2] || frame_flags[3] ||
                        (payload_len > 16'd1024)) begin
                        set_error_response(STS_BAD_FRAME, 8'h01);
                        discard_remaining <= payload_len;
                        state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                    end else if (proto_id == PROTO_CTRL) begin
                        if ((msg_id == CTRL_HELLO) && (payload_len == 16'd0)) begin
                            set_response(STS_OK, RESP_HELLO, 16'd24);
                            state <= S_WAIT_TX;
                        end else if ((msg_id == CTRL_FLUSH) && (payload_len == 16'd1)) begin
                            payload_index <= 8'd0;
                            payload_remaining <= payload_len;
                            state <= S_PAY_REQ;
                        end else if ((msg_id == CTRL_PING) && (payload_len <= 16'd32)) begin
                            payload_index <= 8'd0;
                            payload_remaining <= payload_len;
                            state <= (payload_len == 16'd0) ? S_EVAL_PAYLOAD : S_PAY_REQ;
                        end else if ((msg_id == CTRL_HELLO) || (msg_id == CTRL_FLUSH) || (msg_id == CTRL_PING)) begin
                            set_error_response(STS_BAD_PAYLOAD, 8'h02);
                            discard_remaining <= payload_len;
                            state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                        end else begin
                            set_error_response(STS_UNSUPPORTED_MSG, 8'h04);
                            discard_remaining <= payload_len;
                            state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                        end
                    end else if ((proto_id == PROTO_SWD) && (msg_id == SWD_BATCH)) begin
                        if ((payload_len == 16'd5) || (payload_len == 16'd9)) begin
                            payload_index <= 8'd0;
                            payload_remaining <= payload_len;
                            state <= S_PAY_REQ;
                        end else begin
                            set_error_response(STS_BAD_PAYLOAD, 8'h02);
                            discard_remaining <= payload_len;
                            state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                        end
                    end else if (proto_id == PROTO_SWD) begin
                        set_error_response(STS_UNSUPPORTED_MSG, 8'h04);
                        discard_remaining <= payload_len;
                        state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                    end else begin
                        set_error_response(STS_UNSUPPORTED_PROTO, 8'h04);
                        discard_remaining <= payload_len;
                        state <= (payload_len == 16'd0) ? S_WAIT_TX : S_DISCARD_REQ;
                    end
                end

                S_PAY_REQ: begin
                    if (!rx_empty) begin
                        rx_rd_en <= 1'b1;
                        state <= S_PAY_WAIT;
                    end
                end

                S_PAY_WAIT: begin
                    if (rx_rd_valid) begin
                        if (payload_index < 8'd32) begin
                            payload_mem[payload_index[4:0]] <= rx_rd_data;
                        end
                        payload_index <= payload_index + 8'd1;
                        payload_remaining <= payload_remaining - 16'd1;
                        if (payload_remaining <= 16'd1) begin
                            state <= S_EVAL_PAYLOAD;
                        end else begin
                            state <= S_PAY_REQ;
                        end
                    end
                end

                S_EVAL_PAYLOAD: begin
                    if ((proto_id == PROTO_CTRL) && (msg_id == CTRL_PING)) begin
                        set_response(STS_OK, RESP_PING, payload_len);
                        state <= S_WAIT_TX;
                    end else if ((proto_id == PROTO_CTRL) && (msg_id == CTRL_FLUSH)) begin
                        flush_mask <= payload_mem[0];
                        if (payload_mem[0][3]) begin
                            error_flags <= 8'd0;
                        end
                        set_response(STS_OK, RESP_EMPTY, 16'd0);
                        state <= S_WAIT_TX;
                    end else if ((proto_id == PROTO_SWD) && (msg_id == SWD_BATCH)) begin
                        if ((payload_mem[0] != SWD_OP_TRANSFER) ||
                            !((record_len == 16'd1) || (record_len == 16'd5)) ||
                            (payload_len != (record_len + 16'd4)) ||
                            (payload_is_read && (record_len != 16'd1)) ||
                            (!payload_is_read && (record_len != 16'd5))) begin
                            set_error_response(STS_BAD_PAYLOAD, 8'h02);
                            state <= S_WAIT_TX;
                        end else if (swd_busy) begin
                            set_error_response(STS_BUSY, 8'h08);
                            state <= S_WAIT_TX;
                        end else begin
                            active_swd_read <= payload_is_read;
                            swd_request <= payload_mem[4][3:0];
                            swd_write_data <= {payload_mem[8], payload_mem[7], payload_mem[6], payload_mem[5]};
                            swd_turnaround <= 3'd2;
                            swd_idle_cycles <= 8'd2;
                            swd_data_phase <= 1'b1;
                            swd_start <= 1'b1;
                            state <= S_WAIT_SWD;
                        end
                    end else begin
                        set_error_response(STS_BAD_PAYLOAD, 8'h02);
                        state <= S_WAIT_TX;
                    end
                end

                S_DISCARD_REQ: begin
                    if (discard_remaining == 16'd0) begin
                        state <= S_WAIT_TX;
                    end else if (!rx_empty) begin
                        rx_rd_en <= 1'b1;
                        state <= S_DISCARD_WAIT;
                    end
                end

                S_DISCARD_WAIT: begin
                    if (rx_rd_valid) begin
                        discard_remaining <= discard_remaining - 16'd1;
                        if (discard_remaining <= 16'd1) begin
                            state <= S_WAIT_TX;
                        end else begin
                            state <= S_DISCARD_REQ;
                        end
                    end
                end

                S_WAIT_SWD: begin
                    if (swd_done) begin
                        swd_resp_ack <= {5'd0, swd_ack};
                        swd_resp_read_data <= swd_read_data;
                        if (swd_protocol_error) begin
                            swd_record_status <= STS_SWD_PROTOCOL;
                            swd_resp_data_len <= 8'd1;
                            error_flags <= error_flags | 8'h10;
                        end else if (swd_parity_error) begin
                            swd_record_status <= STS_SWD_PARITY;
                            swd_resp_data_len <= 8'd1;
                            error_flags <= error_flags | 8'h10;
                        end else if (swd_response == DAP_OK) begin
                            swd_record_status <= STS_OK;
                            swd_resp_data_len <= active_swd_read ? 8'd5 : 8'd1;
                        end else if (swd_response == DAP_WAIT) begin
                            swd_record_status <= STS_BUSY;
                            swd_resp_data_len <= 8'd1;
                        end else if (swd_response == DAP_FAULT) begin
                            swd_record_status <= STS_TARGET_FAULT;
                            swd_resp_data_len <= 8'd1;
                            error_flags <= error_flags | 8'h10;
                        end else begin
                            swd_record_status <= STS_SWD_ERROR;
                            swd_resp_data_len <= 8'd1;
                            error_flags <= error_flags | 8'h10;
                        end
                        set_response(STS_OK, RESP_SWD, active_swd_read && (swd_response == DAP_OK) &&
                                     !swd_parity_error && !swd_protocol_error ? 16'd9 : 16'd5);
                        state <= S_WAIT_TX;
                    end
                end

                S_WAIT_TX: begin
                    if (tx_space >= payload_len_plus_header) begin
                        tx_index <= 16'd0;
                        state <= S_WRITE_RESP;
                    end
                end

                S_WRITE_RESP: begin
                    tx_wr_en <= 1'b1;
                    tx_wr_data <= response_byte(tx_index);
                    if ((tx_index + 16'd1) >= resp_total_len) begin
                        header_index <= 8'd0;
                        payload_index <= 8'd0;
                        payload_len <= 16'd0;
                        frame_bad <= 1'b0;
                        state <= S_HDR_REQ;
                    end else begin
                        tx_index <= tx_index + 16'd1;
                    end
                end

                default: begin
                    header_index <= 8'd0;
                    payload_index <= 8'd0;
                    payload_len <= 16'd0;
                    frame_bad <= 1'b0;
                    state <= S_HDR_REQ;
                end
            endcase
        end
    end

    wire unused_inputs = tx_full | (|rx_level);
endmodule

`timescale 1ns/1ps

module fpga_swd_transfer_cdc (
    input  wire        ctrl_clk,
    input  wire        ctrl_reset,
    input  wire        ctrl_start,
    input  wire [3:0]  ctrl_request,
    input  wire [31:0] ctrl_write_data,
    input  wire [2:0]  ctrl_turnaround,
    input  wire [7:0]  ctrl_idle_cycles,
    input  wire        ctrl_data_phase,
    output wire        ctrl_busy,
    output reg         ctrl_done,
    output reg  [2:0]  ctrl_ack,
    output reg  [3:0]  ctrl_response,
    output reg  [31:0] ctrl_read_data,
    output reg         ctrl_parity_error,
    output reg         ctrl_protocol_error,

    input  wire        swd_clk,
    input  wire        swd_reset,
    output reg         swd_start,
    output reg  [3:0]  swd_request,
    output reg  [31:0] swd_write_data,
    output reg  [2:0]  swd_turnaround,
    output reg  [7:0]  swd_idle_cycles,
    output reg         swd_data_phase,
    input  wire        swd_busy,
    input  wire        swd_done,
    input  wire [2:0]  swd_ack,
    input  wire [3:0]  swd_response,
    input  wire [31:0] swd_read_data,
    input  wire        swd_parity_error,
    input  wire        swd_protocol_error
);
    reg [3:0] cmd_request_ctrl;
    reg [31:0] cmd_write_data_ctrl;
    reg [2:0] cmd_turnaround_ctrl;
    reg [7:0] cmd_idle_cycles_ctrl;
    reg cmd_data_phase_ctrl;
    reg req_toggle_ctrl;
    reg ctrl_busy_r;
    reg [2:0] done_sync_ctrl;
    reg done_seen_ctrl;

    reg [2:0] resp_ack_swd;
    reg [3:0] resp_response_swd;
    reg [31:0] resp_read_data_swd;
    reg resp_parity_error_swd;
    reg resp_protocol_error_swd;
    reg done_toggle_swd;
    reg [2:0] req_sync_swd;
    reg req_seen_swd;
    reg swd_in_flight;

    assign ctrl_busy = ctrl_busy_r;

    always @(posedge ctrl_clk or posedge ctrl_reset) begin
        if (ctrl_reset) begin
            cmd_request_ctrl <= 4'd0;
            cmd_write_data_ctrl <= 32'd0;
            cmd_turnaround_ctrl <= 3'd0;
            cmd_idle_cycles_ctrl <= 8'd0;
            cmd_data_phase_ctrl <= 1'b0;
            req_toggle_ctrl <= 1'b0;
            ctrl_busy_r <= 1'b0;
            done_sync_ctrl <= 3'd0;
            done_seen_ctrl <= 1'b0;
            ctrl_done <= 1'b0;
            ctrl_ack <= 3'd0;
            ctrl_response <= 4'd0;
            ctrl_read_data <= 32'd0;
            ctrl_parity_error <= 1'b0;
            ctrl_protocol_error <= 1'b0;
        end else begin
            ctrl_done <= 1'b0;
            done_sync_ctrl <= {done_sync_ctrl[1:0], done_toggle_swd};

            if (ctrl_busy_r && (done_sync_ctrl[2] != done_seen_ctrl)) begin
                done_seen_ctrl <= done_sync_ctrl[2];
                ctrl_busy_r <= 1'b0;
                ctrl_done <= 1'b1;
                ctrl_ack <= resp_ack_swd;
                ctrl_response <= resp_response_swd;
                ctrl_read_data <= resp_read_data_swd;
                ctrl_parity_error <= resp_parity_error_swd;
                ctrl_protocol_error <= resp_protocol_error_swd;
            end

            if (ctrl_start && !ctrl_busy_r) begin
                cmd_request_ctrl <= ctrl_request;
                cmd_write_data_ctrl <= ctrl_write_data;
                cmd_turnaround_ctrl <= ctrl_turnaround;
                cmd_idle_cycles_ctrl <= ctrl_idle_cycles;
                cmd_data_phase_ctrl <= ctrl_data_phase;
                req_toggle_ctrl <= ~req_toggle_ctrl;
                ctrl_busy_r <= 1'b1;
            end
        end
    end

    always @(posedge swd_clk or posedge swd_reset) begin
        if (swd_reset) begin
            resp_ack_swd <= 3'd0;
            resp_response_swd <= 4'd0;
            resp_read_data_swd <= 32'd0;
            resp_parity_error_swd <= 1'b0;
            resp_protocol_error_swd <= 1'b0;
            done_toggle_swd <= 1'b0;
            req_sync_swd <= 3'd0;
            req_seen_swd <= 1'b0;
            swd_in_flight <= 1'b0;
            swd_start <= 1'b0;
            swd_request <= 4'd0;
            swd_write_data <= 32'd0;
            swd_turnaround <= 3'd0;
            swd_idle_cycles <= 8'd0;
            swd_data_phase <= 1'b0;
        end else begin
            swd_start <= 1'b0;
            req_sync_swd <= {req_sync_swd[1:0], req_toggle_ctrl};

            if ((req_sync_swd[2] != req_seen_swd) && !swd_in_flight && !swd_busy) begin
                req_seen_swd <= req_sync_swd[2];
                swd_request <= cmd_request_ctrl;
                swd_write_data <= cmd_write_data_ctrl;
                swd_turnaround <= cmd_turnaround_ctrl;
                swd_idle_cycles <= cmd_idle_cycles_ctrl;
                swd_data_phase <= cmd_data_phase_ctrl;
                swd_start <= 1'b1;
                swd_in_flight <= 1'b1;
            end

            if (swd_in_flight && swd_done) begin
                resp_ack_swd <= swd_ack;
                resp_response_swd <= swd_response;
                resp_read_data_swd <= swd_read_data;
                resp_parity_error_swd <= swd_parity_error;
                resp_protocol_error_swd <= swd_protocol_error;
                done_toggle_swd <= ~done_toggle_swd;
                swd_in_flight <= 1'b0;
            end
        end
    end
endmodule

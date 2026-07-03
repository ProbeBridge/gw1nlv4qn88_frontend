`timescale 1ns/1ps

module la_codec_decision_dispatcher8 (
    input  wire        clk,
    input  wire        reset,

    input  wire        decision_valid,
    input  wire        selected_valid,
    input  wire [2:0]  selected_id,
    input  wire [3:0]  selected_mode,
    input  wire [15:0] selected_cost,
    input  wire [15:0] selected_cycles,
    input  wire [31:0] selected_meta,
    input  wire        overflow_required,

    output reg         out_valid,
    output reg  [15:0] out_data,
    output wire        busy,
    output wire [2:0]  decision_level,
    output reg         decision_fifo_overflow,
    output reg  [15:0] dispatched_blocks
);
    reg pending_valid;
    reg pending_selected_valid;
    reg [2:0] pending_id;
    reg [3:0] pending_mode;
    reg [15:0] pending_cost;
    reg [15:0] pending_cycles;
    reg [31:0] pending_meta;
    reg pending_overflow_required;

    reg        enc_busy;
    reg [2:0]  enc_id;
    reg [3:0]  enc_mode;
    reg [15:0] enc_cost;
    reg [15:0] enc_cycles_left;
    reg [31:0] enc_meta;
    reg        enc_error;
    reg [15:0] enc_word_index;

    wire do_pop = !enc_busy && pending_valid;
    wire can_accept = !pending_valid || do_pop;

    assign busy = enc_busy;
    assign decision_level = {2'd0, pending_valid};

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pending_valid <= 1'b0;
            pending_selected_valid <= 1'b0;
            pending_id <= 3'd0;
            pending_mode <= 4'd0;
            pending_cost <= 16'd0;
            pending_cycles <= 16'd0;
            pending_meta <= 32'd0;
            pending_overflow_required <= 1'b0;
            decision_fifo_overflow <= 1'b0;
            enc_busy <= 1'b0;
            enc_id <= 3'd0;
            enc_mode <= 4'd0;
            enc_cost <= 16'd0;
            enc_cycles_left <= 16'd0;
            enc_meta <= 32'd0;
            enc_error <= 1'b0;
            enc_word_index <= 16'd0;
            out_valid <= 1'b0;
            out_data <= 16'd0;
            dispatched_blocks <= 16'd0;
        end else begin
            out_valid <= 1'b0;

            if (decision_valid && !can_accept) begin
                decision_fifo_overflow <= 1'b1;
            end

            if (do_pop) begin
                enc_busy <= 1'b1;
                enc_id <= pending_id;
                enc_mode <= pending_mode;
                enc_cost <= pending_cost;
                enc_meta <= pending_meta;
                enc_error <= pending_overflow_required || !pending_selected_valid;
                enc_cycles_left <= (pending_overflow_required || !pending_selected_valid) ?
                                   16'd1 :
                                   ((pending_cycles == 16'd0) ? 16'd1 : pending_cycles);
                enc_word_index <= 16'd0;
            end else if (enc_busy) begin
                out_valid <= 1'b1;
                if (enc_error) begin
                    out_data <= 16'hee00;
                end else if (enc_word_index == 16'd0) begin
                    out_data <= {4'hc, enc_mode, 1'b0, enc_id, enc_cost[3:0]};
                end else begin
                    out_data <= enc_meta[15:0] ^ enc_cost ^ enc_word_index;
                end

                enc_word_index <= enc_word_index + 16'd1;
                if (enc_cycles_left <= 16'd1) begin
                    enc_busy <= 1'b0;
                    enc_cycles_left <= 16'd0;
                    dispatched_blocks <= dispatched_blocks + 16'd1;
                end else begin
                    enc_cycles_left <= enc_cycles_left - 16'd1;
                end
            end

            if (decision_valid && can_accept) begin
                pending_valid <= 1'b1;
                pending_selected_valid <= selected_valid;
                pending_id <= selected_id;
                pending_mode <= selected_mode;
                pending_cost <= selected_cost;
                pending_cycles <= selected_cycles;
                pending_meta <= selected_meta;
                pending_overflow_required <= overflow_required;
            end else if (do_pop) begin
                pending_valid <= 1'b0;
            end
        end
    end
endmodule

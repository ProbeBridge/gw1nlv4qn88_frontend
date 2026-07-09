`timescale 1ns / 1ps

module hb_ila_sdp36 #(
    parameter integer ADDR_W = 9,
    parameter integer DATA_W = 36
) (
    input  wire                 clk,
    input  wire                 reset,
    input  wire                 arm,
    input  wire                 disarm,
    input  wire                 clear_done,
    input  wire                 force_trigger,
    input  wire [DATA_W-1:0]    probe_data,
    input  wire [DATA_W-1:0]    trig_mask,
    input  wire [DATA_W-1:0]    trig_value,
    input  wire [ADDR_W-1:0]    post_depth,
    input  wire [ADDR_W-1:0]    rd_addr,
    output reg  [DATA_W-1:0]    rd_data,
    output reg                  armed,
    output reg                  triggered,
    output reg                  done,
    output reg  [ADDR_W-1:0]    trigger_addr,
    output reg  [ADDR_W-1:0]    final_wr_addr,
    output reg  [ADDR_W-1:0]    wr_addr,
    output reg  [ADDR_W-1:0]    sample_count
);
    localparam integer DEPTH = (1 << ADDR_W);

    reg [DATA_W-1:0] mem [0:DEPTH-1];
    reg [ADDR_W-1:0] post_count;
    wire trig_match = (|trig_mask) && (((probe_data ^ trig_value) & trig_mask) == {DATA_W{1'b0}});
    wire trig_now = force_trigger || trig_match;

    integer init_i;
    initial begin
        for (init_i = 0; init_i < DEPTH; init_i = init_i + 1) begin
            mem[init_i] = {DATA_W{1'b0}};
        end
        rd_data = {DATA_W{1'b0}};
        armed = 1'b0;
        triggered = 1'b0;
        done = 1'b0;
        trigger_addr = {ADDR_W{1'b0}};
        final_wr_addr = {ADDR_W{1'b0}};
        wr_addr = {ADDR_W{1'b0}};
        sample_count = {ADDR_W{1'b0}};
        post_count = {ADDR_W{1'b0}};
    end

    always @(posedge clk) begin
        rd_data <= mem[rd_addr];
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            armed <= 1'b0;
            triggered <= 1'b0;
            done <= 1'b0;
            trigger_addr <= {ADDR_W{1'b0}};
            final_wr_addr <= {ADDR_W{1'b0}};
            wr_addr <= {ADDR_W{1'b0}};
            sample_count <= {ADDR_W{1'b0}};
            post_count <= {ADDR_W{1'b0}};
        end else begin
            if (clear_done) begin
                done <= 1'b0;
                triggered <= 1'b0;
            end

            if (disarm) begin
                armed <= 1'b0;
            end

            if (arm) begin
                armed <= 1'b1;
                triggered <= 1'b0;
                done <= 1'b0;
                trigger_addr <= {ADDR_W{1'b0}};
                final_wr_addr <= {ADDR_W{1'b0}};
                wr_addr <= {ADDR_W{1'b0}};
                sample_count <= {ADDR_W{1'b0}};
                post_count <= {ADDR_W{1'b0}};
            end else if (armed && !done) begin
                mem[wr_addr] <= probe_data;

                if (sample_count != {ADDR_W{1'b1}}) begin
                    sample_count <= sample_count + {{(ADDR_W-1){1'b0}}, 1'b1};
                end

                if (!triggered && trig_now) begin
                    triggered <= 1'b1;
                    trigger_addr <= wr_addr;
                    post_count <= {ADDR_W{1'b0}};
                    if (post_depth == {ADDR_W{1'b0}}) begin
                        done <= 1'b1;
                        armed <= 1'b0;
                        final_wr_addr <= wr_addr;
                    end
                end else if (triggered) begin
                    if (post_count == post_depth) begin
                        done <= 1'b1;
                        armed <= 1'b0;
                        final_wr_addr <= wr_addr;
                    end else begin
                        post_count <= post_count + {{(ADDR_W-1){1'b0}}, 1'b1};
                    end
                end

                wr_addr <= wr_addr + {{(ADDR_W-1){1'b0}}, 1'b1};
            end
        end
    end
endmodule

`timescale 1ns / 1ps

module pb_dsi_rx_lp_hs_ctrl_20260721 (
    input  wire        sys_clk,
    input  wire        sys_reset,
    input  wire [1:0]  lp_clk_async,
    input  wire [1:0]  lp_data0_async,
    input  wire        arm_pulse,
    input  wire        clear_pulse,
    input  wire        force_pulse,
    input  wire        release_pulse,

    output wire        clk_hs_en,
    output wire        clk_term_en,
    output wire        data_hs_en,
    output wire        data_term_en,
    output reg         release_hold,
    output reg  [1:0]  lp_clk_sample,
    output reg  [1:0]  lp_data0_sample,
    output reg  [15:0] hs_entry_count
);
    // LP states are long enough to pass through two 50 MHz synchronizer
    // stages. Detection then responds in roughly 40 ns, within the following
    // HS prepare/zero interval even at the initial 80 Mbps test rate.
    (* syn_keep = "true" *) reg [1:0] lp_clk_meta;
    (* syn_keep = "true" *) reg [1:0] lp_data0_meta;
    reg saw_clk_lp01;
    reg saw_data_lp01;
    reg saw_clk_lp11;
    reg saw_data_lp11;
    reg clk_term_latched;
    reg data_hs_latched;

    wire clk_entry_now = !release_hold && !clk_term_latched &&
                         saw_clk_lp01 &&
                         (lp_clk_sample == 2'b00);
    wire data_entry_now = !release_hold && !data_hs_latched &&
                          saw_data_lp01 &&
                          (lp_data0_sample == 2'b00);

    assign clk_hs_en = 1'b1;
    assign clk_term_en = !release_hold &&
                         (clk_term_latched | clk_entry_now);
    assign data_hs_en = !release_hold &&
                        (data_hs_latched | data_entry_now);
    assign data_term_en = data_hs_en;

    always @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset) begin
            lp_clk_meta <= 2'b11;
            lp_data0_meta <= 2'b11;
            lp_clk_sample <= 2'b11;
            lp_data0_sample <= 2'b11;
            saw_clk_lp01 <= 1'b0;
            saw_data_lp01 <= 1'b0;
            saw_clk_lp11 <= 1'b0;
            saw_data_lp11 <= 1'b0;
            clk_term_latched <= 1'b0;
            data_hs_latched <= 1'b0;
            release_hold <= 1'b1;
            hs_entry_count <= 16'd0;
        end else begin
            lp_clk_meta <= lp_clk_async;
            lp_data0_meta <= lp_data0_async;
            lp_clk_sample <= lp_clk_meta;
            lp_data0_sample <= lp_data0_meta;

            if (clear_pulse) begin
                saw_clk_lp01 <= 1'b0;
                saw_data_lp01 <= 1'b0;
                saw_clk_lp11 <= 1'b0;
                saw_data_lp11 <= 1'b0;
                clk_term_latched <= 1'b0;
                data_hs_latched <= 1'b0;
                release_hold <= 1'b0;
                hs_entry_count <= 16'd0;
            end else if (force_pulse) begin
                saw_clk_lp01 <= 1'b0;
                saw_data_lp01 <= 1'b0;
                saw_clk_lp11 <= 1'b0;
                saw_data_lp11 <= 1'b0;
                clk_term_latched <= 1'b1;
                data_hs_latched <= 1'b1;
                release_hold <= 1'b0;
            end else if (arm_pulse) begin
                // Releasing termination is required before observing the next
                // LP entry sequence.
                saw_clk_lp01 <= 1'b0;
                saw_data_lp01 <= 1'b0;
                saw_clk_lp11 <= 1'b0;
                saw_data_lp11 <= 1'b0;
                clk_term_latched <= 1'b0;
                data_hs_latched <= 1'b0;
                release_hold <= 1'b0;
            end else if (release_pulse) begin
                // Keep both HS termination branches off until a deliberate
                // clear, arm, or force command resumes automatic operation.
                saw_clk_lp01 <= 1'b0;
                saw_data_lp01 <= 1'b0;
                saw_clk_lp11 <= 1'b0;
                saw_data_lp11 <= 1'b0;
                clk_term_latched <= 1'b0;
                data_hs_latched <= 1'b0;
                release_hold <= 1'b1;
            end else if (!release_hold) begin
                if (!clk_term_latched) begin
                    if (lp_clk_sample == 2'b11) begin
                        saw_clk_lp11 <= 1'b1;
                        saw_clk_lp01 <= 1'b0;
                    end else if (saw_clk_lp11 &&
                                 (lp_clk_sample == 2'b01)) begin
                        saw_clk_lp01 <= 1'b1;
                    end
                    if (clk_entry_now) begin
                        saw_clk_lp01 <= 1'b0;
                        clk_term_latched <= 1'b1;
                    end
                end

                if (!data_hs_latched) begin
                    if (lp_data0_sample == 2'b11) begin
                        saw_data_lp11 <= 1'b1;
                        saw_data_lp01 <= 1'b0;
                    end else if (saw_data_lp11 &&
                                 (lp_data0_sample == 2'b01)) begin
                        saw_data_lp01 <= 1'b1;
                    end
                    if (data_entry_now) begin
                        saw_data_lp01 <= 1'b0;
                        data_hs_latched <= 1'b1;
                        hs_entry_count <= hs_entry_count + 16'd1;
                    end
                end
            end
        end
    end
endmodule

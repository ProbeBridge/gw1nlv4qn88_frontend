`timescale 1ns/1ps

module tb_pb_lv9_block_desc_cdc_20260730 #(
    parameter integer DEPTH = 8
);
    localparam integer TARGET = 320;
    localparam integer DESC_WIDTH = 41;

    reg cap_clk = 1'b0;
    reg enc_clk = 1'b0;
    always #3.5 cap_clk = ~cap_clk;
    initial begin
        #1.25;
        forever #5.5 enc_clk = ~enc_clk;
    end

    reg cap_reset_n = 1'b0;
    reg enc_reset_n = 1'b0;

    reg         cap_desc_valid = 1'b0;
    wire        cap_desc_ready;
    reg [15:0]  cap_block_id = 16'd0;
    reg [15:0]  cap_channel_mask = 16'd0;
    reg         cap_trigger = 1'b0;
    reg         cap_source = 1'b0;
    reg [3:0]   cap_group_mask = 4'd0;
    reg [2:0]   cap_slot = 3'd0;
    wire        cap_full;
    wire [4:0]  cap_consumer_count;

    wire        enc_desc_valid;
    reg         enc_desc_ready = 1'b0;
    wire [15:0] enc_block_id;
    wire [15:0] enc_channel_mask;
    wire        enc_trigger;
    wire        enc_source;
    wire [3:0]  enc_group_mask;
    wire [2:0]  enc_slot;
    wire        enc_owner_active;
    reg         enc_group_done_valid = 1'b0;
    reg [3:0]   enc_group_done_mask = 4'd0;
    wire [3:0]  enc_group_pending_mask;
    wire        enc_release_pulse;
    wire        enc_empty;

    pb_lv9_block_desc_cdc_20260730 #(
        .DEPTH(DEPTH)
    ) dut (
        .cap_clk(cap_clk),
        .cap_reset_n(cap_reset_n),
        .cap_desc_valid(cap_desc_valid),
        .cap_desc_ready(cap_desc_ready),
        .cap_block_id(cap_block_id),
        .cap_channel_mask(cap_channel_mask),
        .cap_trigger(cap_trigger),
        .cap_source(cap_source),
        .cap_group_mask(cap_group_mask),
        .cap_slot(cap_slot),
        .cap_full(cap_full),
        .cap_consumer_count(cap_consumer_count),
        .enc_clk(enc_clk),
        .enc_reset_n(enc_reset_n),
        .enc_desc_valid(enc_desc_valid),
        .enc_desc_ready(enc_desc_ready),
        .enc_block_id(enc_block_id),
        .enc_channel_mask(enc_channel_mask),
        .enc_trigger(enc_trigger),
        .enc_source(enc_source),
        .enc_group_mask(enc_group_mask),
        .enc_slot(enc_slot),
        .enc_owner_active(enc_owner_active),
        .enc_group_done_valid(enc_group_done_valid),
        .enc_group_done_mask(enc_group_done_mask),
        .enc_group_pending_mask(enc_group_pending_mask),
        .enc_release_pulse(enc_release_pulse),
        .enc_empty(enc_empty)
    );

    reg [DESC_WIDTH-1:0] expected [0:TARGET-1];
    integer produced = 0;
    integer claimed = 0;
    integer released = 0;
    integer failures = 0;
    integer cap_stalls = 0;
    integer enc_stalls = 0;
    integer partial_done_count = 0;
    integer staged_release_count = 0;
    integer cap_release_steps = 0;
    integer cap_consumer_previous = 0;
    integer cap_consumer_now = 0;
    integer cap_consumer_delta = 0;
    reg full_seen = 1'b0;
    reg block_id_wrap_seen = 1'b0;
    reg drain_enable = 1'b0;
    reg model_owner_active = 1'b0;
    reg model_release_pending = 1'b0;
    reg [3:0] model_group_mask = 4'd0;
    reg [3:0] model_done_mask = 4'd0;
    reg [31:0] cap_lfsr = 32'h1234abcd;
    reg [31:0] enc_lfsr = 32'h5aa55aa5;
    reg [DESC_WIDTH-1:0] stalled_desc = {DESC_WIDTH{1'b0}};
    reg stalled_desc_valid = 1'b0;
    reg [DESC_WIDTH-1:0] stalled_enc_desc = {DESC_WIDTH{1'b0}};
    reg stalled_enc_desc_valid = 1'b0;

    function [3:0] make_group_mask;
        input integer index;
        begin
            case (index & 3)
                0: make_group_mask = 4'b0001;
                1: make_group_mask = 4'b0011;
                2: make_group_mask = 4'b0111;
                default: make_group_mask = 4'b1111;
            endcase
        end
    endfunction

    function [DESC_WIDTH-1:0] pack_inputs;
        begin
            pack_inputs = {
                cap_block_id,
                cap_channel_mask,
                cap_trigger,
                cap_source,
                cap_group_mask,
                cap_slot
            };
        end
    endfunction

    function [DESC_WIDTH-1:0] pack_outputs;
        begin
            pack_outputs = {
                enc_block_id,
                enc_channel_mask,
                enc_trigger,
                enc_source,
                enc_group_mask,
                enc_slot
            };
        end
    endfunction

    task fail;
        input [8*120-1:0] reason;
        begin
            failures = failures + 1;
            $display("FAIL t=%0t %0s", $time, reason);
        end
    endtask

    task load_descriptor;
        input integer index;
        begin
            cap_block_id = 16'hfff0 + index[15:0];
            cap_channel_mask =
                (16'h0001 << (index & 15)) |
                (16'h8000 >> ((index * 3) & 15));
            cap_trigger = ((index % 17) == 0);
            cap_source = index[0];
            cap_group_mask = make_group_mask(index);
            cap_slot = index[2:0];
        end
    endtask

    always @(posedge cap_clk) begin
        if (!cap_reset_n) begin
            produced = 0;
            full_seen = 1'b0;
            block_id_wrap_seen = 1'b0;
            cap_stalls = 0;
            cap_release_steps = 0;
            cap_consumer_previous = 0;
            stalled_desc_valid = 1'b0;
        end else begin
            cap_consumer_now =
                cap_consumer_count & ((2 * DEPTH) - 1);
            cap_consumer_delta =
                (cap_consumer_now - cap_consumer_previous +
                 (2 * DEPTH)) % (2 * DEPTH);
            if (cap_consumer_delta > DEPTH)
                fail("cap consumer pointer jumped backwards");
            cap_release_steps =
                cap_release_steps + cap_consumer_delta;
            cap_consumer_previous = cap_consumer_now;

            if (cap_desc_valid && cap_desc_ready) begin
                expected[produced] = pack_inputs();
                if (cap_block_id == 16'h0000)
                    block_id_wrap_seen = 1'b1;
                produced = produced + 1;
                stalled_desc_valid = 1'b0;
            end else if (cap_desc_valid && !cap_desc_ready) begin
                cap_stalls = cap_stalls + 1;
                full_seen = 1'b1;
                if (stalled_desc_valid && pack_inputs() !== stalled_desc)
                    fail("capture descriptor changed while backpressured");
                stalled_desc = pack_inputs();
                stalled_desc_valid = 1'b1;
            end else begin
                stalled_desc_valid = 1'b0;
            end

            if (cap_full && cap_desc_ready)
                fail("cap_full asserted while cap_desc_ready");
        end
    end

    always @(negedge cap_clk) begin
        if (!cap_reset_n) begin
            cap_desc_valid = 1'b0;
            load_descriptor(0);
            cap_lfsr = 32'h1234abcd;
        end else begin
            cap_lfsr = {
                cap_lfsr[30:0],
                cap_lfsr[31] ^ cap_lfsr[21] ^ cap_lfsr[1] ^ cap_lfsr[0]
            };

            if (cap_desc_valid && cap_desc_ready) begin
                cap_desc_valid = 1'b0;
                if (produced < TARGET)
                    load_descriptor(produced);
            end

            if (!cap_desc_valid && produced < TARGET) begin
                if ((produced < DEPTH) || cap_lfsr[2:0] != 3'b000)
                    cap_desc_valid = 1'b1;
            end
        end
    end

    reg sampled_claim;
    reg sampled_done;
    reg [3:0] sampled_done_mask;
    reg sampled_release_due;
    reg sampled_last_group_done;
    reg [DESC_WIDTH-1:0] sampled_expected_desc;

    always @(posedge enc_clk) begin
        if (!enc_reset_n) begin
            claimed = 0;
            released = 0;
            model_owner_active = 1'b0;
            model_release_pending = 1'b0;
            model_group_mask = 4'd0;
            model_done_mask = 4'd0;
            enc_stalls = 0;
            partial_done_count = 0;
            stalled_enc_desc_valid = 1'b0;
        end else begin
            sampled_claim = enc_desc_valid && enc_desc_ready;
            sampled_done = enc_owner_active && enc_group_done_valid;
            sampled_done_mask = enc_group_done_mask;
            sampled_release_due = model_release_pending;
            sampled_last_group_done = 1'b0;
            sampled_expected_desc = {DESC_WIDTH{1'b0}};

            if (enc_desc_valid && !enc_desc_ready) begin
                enc_stalls = enc_stalls + 1;
                if (stalled_enc_desc_valid &&
                    pack_outputs() !== stalled_enc_desc)
                    fail("encoder descriptor changed while ready was stalled");
                stalled_enc_desc = pack_outputs();
                stalled_enc_desc_valid = 1'b1;
            end else begin
                stalled_enc_desc_valid = 1'b0;
            end

            if (sampled_claim) begin
                if (model_owner_active)
                    fail("new descriptor claimed before prior ownership release");
                if (claimed >= produced)
                    fail("descriptor claimed before scoreboard publication");
                sampled_expected_desc = expected[claimed];
            end

            if (sampled_done) begin
                if (!model_owner_active)
                    fail("group completion observed without model owner");
                model_done_mask =
                    model_done_mask | (sampled_done_mask & model_group_mask);
                sampled_last_group_done =
                    ((model_done_mask & model_group_mask) == model_group_mask);
                if (sampled_last_group_done)
                    model_release_pending = 1'b1;
                else
                    partial_done_count = partial_done_count + 1;
            end

            #1;

            if (sampled_claim) begin
                if (pack_outputs() !== sampled_expected_desc) begin
                    $display(
                        "FAIL t=%0t descriptor mismatch index=%0d got=%011x expected=%011x",
                        $time, claimed, pack_outputs(), sampled_expected_desc
                    );
                    failures = failures + 1;
                end
                model_owner_active = 1'b1;
                model_group_mask = sampled_expected_desc[6:3];
                model_done_mask = 4'b0000;
                claimed = claimed + 1;
            end

            if (sampled_release_due) begin
                if (!enc_release_pulse)
                    fail("registered release stage did not pulse");
                if (enc_owner_active)
                    fail("owner remained active after registered release");
                model_owner_active = 1'b0;
                model_release_pending = 1'b0;
                model_group_mask = 4'b0000;
                model_done_mask = 4'b0000;
                released = released + 1;
                staged_release_count = staged_release_count + 1;
            end else if (enc_release_pulse) begin
                fail("ownership released before all groups completed");
            end

            if (sampled_done && sampled_last_group_done &&
                (!enc_owner_active || enc_release_pulse))
                fail("last group completion bypassed registered release stage");

            if (enc_owner_active &&
                enc_group_pending_mask !==
                    (model_group_mask & ~model_done_mask))
                fail("pending group mask disagrees with ownership model");
        end
    end

    integer bit_index;
    reg [3:0] chosen_done_mask;

    always @(negedge enc_clk) begin
        if (!enc_reset_n) begin
            enc_desc_ready = 1'b0;
            enc_group_done_valid = 1'b0;
            enc_group_done_mask = 4'b0000;
            enc_lfsr = 32'h5aa55aa5;
        end else begin
            enc_lfsr = {
                enc_lfsr[30:0],
                enc_lfsr[31] ^ enc_lfsr[28] ^ enc_lfsr[3] ^ enc_lfsr[0]
            };
            enc_desc_ready = drain_enable && enc_lfsr[1:0] != 2'b00;
            enc_group_done_valid = 1'b0;
            enc_group_done_mask = 4'b0000;

            if (enc_owner_active && enc_lfsr[3:2] != 2'b00) begin
                chosen_done_mask = 4'b0000;
                for (bit_index = 0; bit_index < 4; bit_index = bit_index + 1)
                    if (enc_group_pending_mask[bit_index] &&
                        (chosen_done_mask == 4'b0000))
                        chosen_done_mask[bit_index] = 1'b1;

                if (enc_lfsr[6] && (enc_group_pending_mask & 4'b1010) != 0)
                    chosen_done_mask =
                        chosen_done_mask |
                        (enc_group_pending_mask & 4'b1010);

                enc_group_done_valid = chosen_done_mask != 4'b0000;
                enc_group_done_mask = chosen_done_mask;
            end
        end
    end

    integer cap_wait_cycles;
    initial begin
        $dumpfile("tb_pb_lv9_block_desc_cdc_20260730.vcd");
        $dumpvars(0, tb_pb_lv9_block_desc_cdc_20260730);

        #40;
        cap_reset_n = 1'b1;
        enc_reset_n = 1'b1;

        cap_wait_cycles = 0;
        while (!full_seen && cap_wait_cycles < 100) begin
            @(posedge cap_clk);
            cap_wait_cycles = cap_wait_cycles + 1;
        end
        if (!full_seen)
            fail("queue did not reach full during forced fill");

        repeat (7) @(posedge cap_clk);
        drain_enable = 1'b1;

        fork : timeout_or_done
            begin
                wait (released == TARGET);
                repeat (8) @(posedge enc_clk);
                disable timeout_or_done;
            end
            begin
                #1000000;
                fail("simulation timeout");
                disable timeout_or_done;
            end
        join

        repeat (4) @(posedge cap_clk);
        if (produced != TARGET)
            fail("not all descriptors were produced");
        if (claimed != TARGET)
            fail("not all descriptors were claimed");
        if (released != TARGET)
            fail("not all descriptors were released");
        if (cap_release_steps != TARGET)
            fail("cap consumer count lost one or more releases");
        if (!full_seen || cap_stalls == 0)
            fail("full/backpressure coverage missing");
        if (enc_stalls == 0)
            fail("encoder stall coverage missing");
        if (partial_done_count == 0)
            fail("partial group completion coverage missing");
        if (staged_release_count != TARGET)
            fail("registered release stage coverage missing");
        if (!block_id_wrap_seen)
            fail("block_id wrap coverage missing");
        if (enc_owner_active)
            fail("owner active at end of test");
        if (!enc_empty)
            fail("encoder queue not empty at end of test");

        if (failures == 0) begin
            $display(
                "PASS descriptors=%0d releases=%0d cap_stalls=%0d enc_stalls=%0d partial_done=%0d staged_releases=%0d",
                produced, released, cap_stalls, enc_stalls,
                partial_done_count, staged_release_count
            );
        end else begin
            $display("FAIL total_failures=%0d", failures);
            $fatal(1);
        end
        $finish;
    end
endmodule

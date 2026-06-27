# LV4 Maximum FCLK and RLE Clocking Assessment

Date: 2026-06-28

## Question

If the logic analyzer targets the highest sampling rate the chip can support, for example 1 Gsample/s per channel, does that imply `fclk=500MHz` and `pclk=125MHz`, and should RLE run at that high rate?

## Datasheet Reading

The relevant Gowin documents were refreshed under `download/` and `download/text/`. FIFO IP documentation was also added:

- `download/IPUG105E_Gowin_FIFO_IP_User_Guide.pdf`
- `download/text/IPUG105E_Gowin_FIFO_IP_User_Guide.txt`
- `download/IPUG760E_Gowin_FIFO_HS_IP_User_Guide.pdf`
- `download/text/IPUG760E_Gowin_FIFO_HS_IP_User_Guide.txt`

From `DS100E_GW1N_series_FPGA_Products_Data_Sheet.txt`, Table 3-17 Gearbox Timing Parameters:

- For `GW1N-1/4/9`, `FMAXIDESx` for 1:8/1:10 gearbox is 1100 Mbps at C7/I6, 1000 Mbps at C6/I5, and 900 Mbps at C5/I4.
- For `GW1N-1P5/2`, `FMAXIDESx` for 1:8/1:10/1:16 gearbox is 1200 Mbps at C7/I6, 1100 Mbps at C6/I5, and 1000 Mbps at C5/I4.
- The same table notes that LVDS IO speed can be up to 1Gbps, but internal core speed can be the limiting factor for some gearbox modes.

From `UG289E_Gowin_Programmable_IO_GPIO_User_Guide.txt`, the IDES8 description says IDES8 performs 1:8 serial-to-parallel conversion, and `PCLK` is usually obtained by dividing `FCLK` by 4.

Therefore, for IDES8 DDR-style sampling:

- 1 Gsample/s serial sampling implies `FCLK=500MHz`.
- IDES8 fabric output clock is `PCLK=125MHz`.
- Fabric receives one 8-sample byte per channel per `PCLK` cycle.
- For 16 channels, fabric receives 16 bytes per `PCLK` cycle, or 2 GB/s raw input at 1 Gsample/s/channel.

## Can GW1N-LV4 Support 1 Gsample/s?

From the published gearbox maximum, a GW1N-4 C7/I6 speed-grade device is numerically capable of 1.0Gbps IDES8 input because the listed 1:8/1:10 maximum serial input rate is 1.1Gbps.

This is not yet a complete board-level signoff. The practical limit also depends on:

- Exact speed grade fitted on the board.
- IO standard and signal integrity.
- Whether the capture input is LVDS or single-ended.
- Pin placement into valid high-speed IO/clock regions.
- Input timing constraints and margin.

For the current architectural plan, 1 Gsample/s should be treated as a plausible top-end target for GW1N-4 C7/I6, but it still requires a dedicated high-speed IO timing/PnR pass and board-level validation.

## Should RLE Run at 500MHz?

No. RLE should not run at `FCLK=500MHz`.

`FCLK` is the high-speed clock used by the IOLOGIC deserializer. The usable parallel data exits IDES8 in the `PCLK` domain. For 1 Gsample/s/channel with IDES8, that means the RLE pipeline should run at 125MHz, not 500MHz.

The correct naming for the next RTL pass should avoid ambiguity:

- `ides_fclk`: high-speed IOLOGIC clock, e.g. 500MHz.
- `sample_clk` or `ides_pclk`: fabric-side IDES8 output clock, e.g. 125MHz.
- `tx_clk`: PARLIO transmit clock toward ESP32-P4, likely much lower than the sample-side raw rate.

The previous report used `fclk` too loosely for the capture-side fabric domain. Going forward, RLE and raw ping-pong should be described as running in the IDES parallel output clock domain, not the high-speed serial IOLOGIC clock.

## Is 125MHz RLE Feasible?

125MHz is much more plausible than 500MHz, but the implementation must be parallel and budgeted.

At 1 Gsample/s/channel:

- Every `sample_clk` cycle contains 8 time samples for all 16 channels.
- This is 128 raw bits, or 16 channel-major bytes per cycle.
- A 2048-byte raw ping-pong bank contains 128 `sample_clk` cycles.
- At 125MHz, that bank covers only 1.024 us of capture time.

Therefore, the RLE scan cannot be a slow byte-at-a-time engine. To sustain continuous capture, the RLE front end must consume one 16-channel beat per `sample_clk` cycle:

- 16 parallel 8-bit comparators.
- 16 per-channel current value registers.
- 16 per-channel run-length counters.
- A bounded record scheduler/packer after the compare stage.

This can update RLE state at line rate, but worst-case output is still not sustainable. If all channels change every byte, the encoder may need to emit up to 16 records per `sample_clk` cycle. No small LV4 fabric plus 80 MB/s PARLIO path can carry that continuously.

## Compression Requirement at 1 Gsample/s

At 16 channels and 1 Gsample/s/channel:

- Raw input rate = `16 * 1e9 / 8 = 2 GB/s`.
- If ESP32-P4 PARLIO receive path is 80 MB/s continuous, the average output must be <= 4% of raw input.
- This is a 25:1 average compression requirement.

That means RLE is useful only when the signal has long runs relative to 8-sample channel bytes. It cannot provide lossless continuous capture for arbitrary high-entropy data at 1 Gsample/s.

The design should explicitly include a per-frame budget policy:

- Encode as RLE while records fit the frame budget.
- If a block is not compressible enough, mark the frame as overflow/truncated or use bounded raw fallback only for short triggered windows.
- Never let incompressible data stall or overwrite live capture without a visible status flag.

## FIFO IP Note

The newly added FIFO documents show two relevant IP families:

- `IPUG105` standard Gowin FIFO.
- `IPUG760` Gowin FIFO HS.

For GW1N-4 examples in the FIFO HS guide, BSRAM FIFO HS reaches about 141MHz write / 144MHz read for 512x16 without optional features, and about 124MHz write / 86MHz read with optional features enabled. This is closer to the 125MHz sample-side requirement than the standard FIFO table, but it is still not a blanket guarantee for the final exact LV4 configuration.

Recommendation:

- Use FIFO HS or a carefully constrained custom async FIFO for the high-rate frame FIFO boundary.
- Avoid optional FIFO features in the high-rate path unless required.
- Keep wide RLE state update in the sample clock domain and use the FIFO only for final frame words or packed record bursts.

## Recommended Next Architecture

1. Treat IDES8 as the only logic that sees `ides_fclk`.
2. Put transpose, raw ping-pong write, RLE state update, and frame-budget accounting in `sample_clk = ides_pclk`.
3. Process all 16 channel bytes per `sample_clk` cycle.
4. Use a small multi-lane record staging queue in `sample_clk` to serialize changed-channel records into the frame FIFO.
5. Cross to `tx_clk` through FIFO HS/custom async FIFO.
6. PARLIO TX reads final frame words only.
7. Add overflow/compression-fail metadata in the frame header.

## Immediate Verification Plan

1. Create a `sample_clk=125MHz`, `tx_clk` target regression with randomized relative phase.
2. Add line-rate assertions:
   - raw ping-pong accepts one 16-channel beat per `sample_clk`;
   - RLE state update consumes one beat per `sample_clk`;
   - raw bank is not overwritten before release;
   - overflow is flagged when frame budget is exceeded.
3. Build a Gowin target with the high-rate sample-side constraints:
   - `ides_fclk=500MHz` into IOLOGIC/CLKDIV;
   - `sample_clk=125MHz` for fabric-side capture/RLE;
   - `tx_clk` for PARLIO output.
4. Compare Gowin timing with standard FIFO vs FIFO HS if IP generation is available.

## Current Conclusion

For GW1N-LV4 C7/I6, 1 Gsample/s/channel is plausible from the published IDES8 gearbox maximum, but it is not yet proven in this board/project. RLE should not run at 500MHz. The viable architecture is to let IDES8 absorb the 500MHz serial clock and run a parallel 16-lane RLE update pipeline at the 125MHz IDES parallel output clock.

The hard system limit is not only FPGA timing; it is the compression ratio. At 1 Gsample/s/channel, the design needs <=4% average output bandwidth to fit an 80 MB/s PARLIO receive path. Therefore the design must include explicit overflow/truncation or triggered-window behavior for incompressible data.

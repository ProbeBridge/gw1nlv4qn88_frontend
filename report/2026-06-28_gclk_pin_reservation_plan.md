# GCLK Pin Reservation Plan

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Issue

The latest TLVDS CSI TX probe reported `GCLK pin 3/3`. This is not acceptable for the final logic-analyzer front end. One package GCLK pin must remain available for an external active oscillator or precision sampling reference; otherwise the LA sample-rate accuracy depends on an unsuitable on-board or internally generated reference.

## Why the probe used all GCLK pins

The current timing/resource probe is not the final LA integration top. It exposes all MIPI serializer clocks as top-level ports:

- `byteclk`
- `clk_bit`
- `clk_bit_90`

The sweep script constrains those three ports to package clock pins:

- `byteclk` on pin 11
- `clk_bit` on pin 52
- `clk_bit_90` on pin 35

The GUI-exported MIPI TX Advance variants currently used in the probe have `INTERNAL_PLL=false`, so the generated IP expects the bit clock and 90-degree bit clock to come from outside the IP. That is useful for a focused timing stress test, but it consumes all three external GCLK pins and cannot be carried into the final LA design.

## Final-design rule

The final GW1N-LV4QN88 LA front end must reserve at least one package GCLK pin for the external active oscillator or precision sample reference.

Target rule:

- Preferred final package GCLK use: `1/3`
- Maximum acceptable package GCLK use before review: `2/3`
- Unacceptable final package GCLK use: `3/3`

The external oscillator/reference should be the only mandatory top-level clock input for the LA timing base. The MIPI clocks should be generated internally from that reference, either by:

1. re-exporting the MIPI TX Advance IP with its internal PLL enabled, if the GUI/IP supports the required TLVDS mode and phase relationship on GW1N-LV4QN88; or
2. adding a Gowin PLL/clock wrapper that generates `sclk/byteclk`, `clk_bit`, and `clk_bit_90` from the external reference, then feeding those clocks to the existing MIPI TX Advance IP internally.

Do not route `clk_bit` and `clk_bit_90` as board-level clock inputs in the final design.

## Important distinction

`GCLK pin 3/3` is a package pin problem. It is different from internal global clock network usage such as `PRIMARY 3/8`.

The final design may still need multiple internal clock networks for the sample, RLE/frame, and MIPI byte/serializer domains. That is acceptable if timing closes. What is not acceptable is consuming all dedicated external GCLK package pins, because one must be reserved for the precision LA timebase.

## Effect on previous timing results

The 125 MHz TLVDS packetizer timing result remains useful as a byte-clock-domain stress result. The small custom packetizer still closed much better than the encrypted Gowin CSI packetizer path.

However, the `GCLK pin 3/3` resource line is not a valid final integration result. The next integration run must use a single external reference clock and internally generated MIPI clocks before the resource report can be treated as final.

## Next implementation plan

1. Create a clocked integration/probe top with one external reference input, named for example `osc_ref` or `sample_ref`.
2. Generate MIPI `sclk/byteclk`, `clk_bit`, and `clk_bit_90` internally from that reference.
3. Keep the external active oscillator as the LA sample-rate authority.
4. Rerun PnR and require package GCLK usage to drop from `3/3` to `1/3` or, after explicit review, `2/3`.
5. If the current MIPI TX Advance export cannot generate the needed clocks internally, ask for either:
   - a TLVDS MIPI TX Advance export with internal PLL enabled; or
   - a Gowin PLL IP export that can produce the required byte clock, bit clock, and 90-degree bit clock for the OSER path.

Risk to verify: at the current 125 MHz byte-clock target, 8:1 serialization implies a 1.0 GHz bit clock. This is at the practical edge of the current GW1N-LV4QN88 TLVDS soft-DPHY experiment, so the internal PLL/clocking solution must be validated by PnR, timing, and hardware bring-up before considering the CSI path stable.

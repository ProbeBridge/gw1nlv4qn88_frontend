# C4 external-clock PNR checkpoint

## Clock-source signoff rule

The product uses only the board oscillator connected to top-level `osc_50m` on
package pin 98. This signal directly clocks the 50 MHz encoder/control domain
and is the reference for both rPLLs. On-chip oscillator primitives (`OSC*` and
`ROSC*`) are forbidden unless a human explicitly authorizes a reviewed source
change. No runtime or build-script override exists.

The source, synthesized-netlist, and pin audits passed for all three PNR
strategies:

- 17 listed and 17 transitively expanded enabled Verilog sources.
- Zero on-chip oscillator primitives.
- Two rPLLs, both driven from the pin-98 input buffer.
- Two DCS instances and one CLKDIV instance.

## Functional gates

- Sample-clock start/fault model: three clean releases, 100000-cycle external
  lock qualification, and restart after lock loss.
- CSI PHY clock start: OSER8 reset releases with both DCS outputs at zero; HS
  clocks start after at least four complete byte-clock cycles.
- Four-channel ring/encoder oracle: 136 reads per block and exact E3 output for
  RAW, RLE, trigger tag, eight slots, wrap, and capacity cases.
- Encoder budget: all cases complete within the 320-clock source interval;
  worst case is front-loaded 63-run RLE at 311 clocks.
- CSI CRC miter: 10033 matrix checks over 2208 cycles, including frame restarts.
- CSI end-to-end: 1920 x 8 and consecutive-frame restart cases pass.

## PNR result

Run ID: `c4_extclk_final_gate_20260721`.
Signoff tool: Gowin EDA `1.9.12.03`; `build.ps1` requires this exact installed
version rather than silently falling back to an older release.

| Strategy | Setup endpoints | Hold endpoints | Worst slack |
| --- | ---: | ---: | ---: |
| Place 0 / route 1 baseline | 1 | 0 | -0.034 ns |
| Place 1 / route 1 timing | 0 | 0 | +0.484 ns |
| Place 0 / route 1, replicated | 0 | 0 | +0.261 ns |

The selected parallel-PNR timing strategy uses 2885/4608 logic, 1860/3756 registers,
1842/2304 CLS, and 10/10 BSRAM. It also uses four IDES8 and three OSER8
instances. The bitstream SHA256 is
`3a56945e8bb5e205a92539b3b60a1e5542d9bdc4b4e6f34465fd941aa1341cda`.
The subsequent main-workspace build reproduced the same resource and timing
figures and generated SHA256
`337965c74d5605d3c420e3f4488fa84cbf05e02d432095b9da5dc1016ccd302a`.
Gowin bitstreams are recorded per build; identical hashes are not assumed.

All 12 timing constraints are active. The only design-specific false path is
setup from `phy_reset_n_s0/Q` to the RESET pins of exactly three CSI OSER8
instances. Those outputs have their two DCS clock inputs held at zero during
reset release, verified by the dedicated start-sequence simulation. No data
path, IDES reset path, or removal path is exempted. This setup exception also
removes recovery analysis for those three OSER8 RESET endpoints; their safety
claim comes from the stopped-clock sequence test, not STA. Among the remaining
analyzed paths, the selected strategy reports minimum recovery and removal
slacks of +3.336 ns and +1.036 ns respectively.

## Margin assessment

The project defines reserve as `1 - target/Fmax`: a 30% reserve means the
target clock is no more than 70% of reported Fmax.

| Domain | Target | Reported Fmax | Clock-period reserve | 30% target Fmax |
| --- | ---: | ---: | ---: | ---: |
| Encoder/control | 50 MHz | 60.793 MHz | 17.8% | 71.429 MHz |
| Sample parallel | 20 MHz | 65.551 MHz | 69.5% | 28.571 MHz |
| CSI byte | 125 MHz | 136.190 MHz | 8.2% | 178.571 MHz |

The 80 MHz FCLK and 500 MHz serializer clocks terminate in hard I/O resources;
Gowin reports no fabric paths from which to calculate their Fmax.

This checkpoint proves ordinary static timing at the requested 1 Gbps/lane
CSI rate and 1.6 Gbps encoder-port rate, but it does not meet the 30% objective
in the encoder/control or CSI byte domains. It must not be called production
timing signoff.

Available product decisions are:

1. Keep 1 Gbps/lane as a characterized high-performance mode and continue
   architectural pipelining before production signoff.
2. Reduce the CSI byte clock to at most about 95 MHz for 30% reserve with the
   current 136.190 MHz result, reducing each lane to about 760 Mbps.
3. Move the full implementation to GW1N-9 and rerun the same audited constraints
   and three-strategy signoff flow on actual target hardware.

The encoder cannot simply be slowed below 50 MHz: its worst 311-clock service
time leaves only nine clocks before the next 1024-sample four-channel block.
Further encoder margin requires less logic depth and/or more overlapped work,
not an internal oscillator or an unconstrained clock substitution.

# LQ144 1GS/s-Equivalent Downstream Self-Test

Date: 2026-06-30
Target: GW1N-LV4LQ144C6/I5
Top: `la_capture_1g4b_selftest_lq144`

## Goal

This target validates the downstream data path without relying on real IDES8 input sampling:

```text
50 MHz osc on IOR9A/GCLKT_2
  -> rPLL 500 MHz
  -> CLKDIV /4 pclk 125 MHz
  -> pclk-domain 16-bit counter expanded to 8 samples per pclk
  -> sample-major to channel-major transpose
  -> 4-BSRAM address-partitioned ping-pong raw buffer
  -> RAW packet streamer
  -> 8-bit strobed parallel output for PC logic-analyzer capture
```

The counter source represents 16 channels at 1GS/s equivalent because each 125 MHz pclk cycle carries eight consecutive 16-bit samples. This is a downstream self-test only; it does not validate true IDES8 sampling order, input edge placement, TLVDS electrical behavior, or the final RLE/raw-mix encoder.

## Implementation Notes

- The first attempted 4-BSRAM plan used a 250 MHz two-phase 64-bit BSRAM write path. Gowin PnR exposed setup violations in the BSRAM write/address paths, so that structure was dropped.
- The passing implementation keeps the RAM path in the 125 MHz pclk domain. Four 36-bit SDPX9B blocks are combined as one 128-bit-wide memory. The ping-pong bank is encoded in the RAM address high bit instead of using separate physical banks.
- `par_d/par_valid` are registered on pclk. `par_clk` is the inverted gated pclk so the external logic analyzer samples near the center of the data-valid window.
- `la_board_raw_bank128` was split into its own module file so Icarus, ModelSim, and Gowin all resolve the same BSRAM wrapper cleanly.

## Simulation

Open-source simulator:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_selftest_lq144_sim.ps1
```

ModelSim, using `C:\intelFPGA\20.1\modelsim_ase\win32aloem`:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_modelsim_1g4b_selftest_lq144.ps1
```

Both simulations pass and generate the same PC-capture artifacts:

```text
PASS tb_la_capture_1g4b_selftest_lq144 byte_count=2201 overflow=1
PASS 1g4b selftest packets=2 raw=2 first_seq=0 last_seq=1
first_sample=0x0038 last_sample=0x0437 samples=1024
```

Generated wave artifacts:

- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.vcd`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.sr`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.dsl`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144_parallel8.csv`

The overflow flag is expected in this RAW-only continuous-counter test. The input-side synthetic source can fill two 64-frame banks much faster than the 8-bit RAW output can drain. The test still proves packet framing, RAM read/write order, byte output order, and PC-side reconstruction of the counter stream.

## PnR Result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_1g4b_selftest_lq144.ps1
```

PnR completed and generated bitstream files under `impl/pnr/`.

Resource summary:

```text
Logic:    345/4608   8%
Register: 362/3756   10%
I/O Port: 60/120     50%
BSRAM:    4/10       40%   (4 SDPX9B)
CLKDIV:   1/6        17%
rPLL:     1/2        50%
```

Timing summary from `fpga_la_capture_1g4b_selftest_lq144_tr_content.html` and `timing_paths`:

```text
Setup violated endpoints: 0
Hold violated endpoints:  0
ides_pclk constraint:     125.000 MHz
ides_pclk actual Fmax:    129.690 MHz
Worst setup slack:        +0.289 ns
Worst hold slack:         +0.596 ns
```

Tracked report artifacts:

- `report/artifacts/la_capture_1g4b_selftest_lq144/fpga_la_capture_1g4b_selftest_lq144.rpt.txt`
- `report/artifacts/la_capture_1g4b_selftest_lq144/fpga_la_capture_1g4b_selftest_lq144.timing_paths`
- `report/artifacts/la_capture_1g4b_selftest_lq144/fpga_la_capture_1g4b_selftest_lq144_tr_content.html`
- `report/artifacts/la_capture_1g4b_selftest_lq144/gw_sh.log`
- `report/artifacts/la_capture_1g4b_selftest_lq144/vlog.log`
- `report/artifacts/la_capture_1g4b_selftest_lq144/vsim.log`

## Limits

- RAW-only streamer; final product target remains RLE/raw-mix compression.
- No real IDES8 or TLVDS input validation in this target.
- Continuous no-overflow 1GS/s x16 RAW output is impossible on the 8-bit parallel debug port. Overflow in this test is a bandwidth indicator, not a functional failure.
- No board-level output delay constraints are present yet for the PC logic analyzer cable; this is an internal PnR closure plus simulation artifact target.

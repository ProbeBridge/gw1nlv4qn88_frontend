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
  -> optional per-channel IIR glitch filter
  -> RLE/RAW mix encoder block buffer
  -> 8-bit strobed parallel output for PC logic-analyzer capture
```

The counter source represents 16 channels at 1GS/s equivalent because each 125 MHz pclk cycle carries eight consecutive 16-bit samples. This is a downstream self-test only; it does not validate true IDES8 sampling order, input edge placement, or TLVDS electrical behavior.

## Implementation Notes

- The first attempted RAW-only 4-BSRAM plan used a 250 MHz two-phase 64-bit BSRAM write path. Gowin PnR exposed setup violations in the BSRAM write/address paths, so that structure was dropped.
- The earlier RAW-only implementation kept the RAM path in the 125 MHz pclk domain and closed timing with four SDPX9B blocks as one 128-bit-wide memory.
- The current RLE/RAW encoder uses one 128-bit raw RAM with the ping-pong bank encoded in address bit 8, so the raw capture buffer consumes four SDPX9B blocks total.
- `par_d/par_valid` are registered on pclk. `par_clk` is the inverted gated pclk so the external logic analyzer samples near the center of the data-valid window.
- `la_board_raw_bank128` was split into its own module file so Icarus, ModelSim, and Gowin all resolve the same BSRAM wrapper cleanly.
- The current implementation uses `la_raw_rle_mix_encoder8` with `enable`, runtime `force_raw`, and synthesis-time `FORCE_RAW_ONLY`. The self-test top exposes `COUNTER_START`, `CAPTURE_BLOCKS`, and `FORCE_RAW`.
- `la_iir_glitch_filter16` is inserted between transpose and encoder. Default `FILTER_RATE_SEL=0` leaves all channels in transparent 1 GS/s mode; 500/250/125 MS/s modes use 2/4/8-sample saturating IIR windows and expand the filtered bit back into the source window.
- Automatic mode is now true per-channel MIX_BLOCK. Payload starts with `rle_channel_mask`, then each channel emits either `BLOCK_FRAMES` raw bytes or `record_count + (run_len,value)` RLE records.
- The current LV4-fit RLE subset is constant-channel only: a channel that is constant across the 64-frame block emits one RLE record `(64,value)`, and any channel with a byte change is emitted as RAW. Multi-record per-channel RLE was explored but did not fit the device/timing budget cleanly.
- Encoder start is aligned to the registered transpose, filter, and capture-write pipeline so the first reconstructed sample remains `0x0000`. Capture limiting uses capture-start count, not emitted `block_seq`.
- Timing-oriented changes added registered BSRAM write controls, RAW byte output through a 128-bit shift register, staged MIX RAW-channel byte selection, RLE value readback from raw buffer frame 0, and constant-channel flags instead of multi-record RLE counters.

## Simulation

Open-source simulator:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0
```

ModelSim, using `C:\intelFPGA\20.1\modelsim_ase\win32aloem`:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_modelsim_1g4b_selftest_lq144.ps1 -ForceRaw 1
powershell -ExecutionPolicy Bypass -File scripts\run_modelsim_1g4b_selftest_lq144.ps1 -ForceRaw 0
```

Both simulators pass in both modes:

```text
ForceRaw=1:
PASS tb_la_capture_1g4b_selftest_lq144 byte_count=1034 overflow=0
PASS 1g4b selftest packets=1 raw=1 mix=0 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512

ForceRaw=0:
PASS tb_la_capture_1g4b_selftest_lq144 byte_count=426 overflow=0
PASS 1g4b selftest packets=1 raw=0 mix=1 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512
```

The automatic MIX packet has payload length 416 bytes and mask `0xfe07`: ch0/ch1/ch2 and ch9..ch15 are constant-channel RLE, while ch3..ch8 are RAW. Total output is 426 bytes including the 10-byte packet header.

Generated wave artifacts:

- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.vcd`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.sr`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144.dsl`
- `wave/la_capture_1g4b_selftest_lq144/la_capture_1g4b_selftest_lq144_parallel8.csv`

The latest generated wave files are from the automatic MIX run unless the script is rerun with `-ForceRaw 1`. The test proves packet framing, RAM read/write order, byte output order, forced RAW selection, automatic per-channel MIX selection, and PC-side reconstruction of the counter stream.

## PnR Result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_1g4b_selftest_lq144.ps1
```

PnR completed and generated bitstream files under `impl/pnr/`, but the current full encoder does not meet the 125 MHz self-test timing constraint.

Resource summary:

```text
Logic:    694/4608   16%
Register: 626/3756   17%
I/O Port: 60/120     50%
BSRAM:    4/10       40%   (4 SDPX9B)
CLKDIV:   1/6        17%
rPLL:     1/2        50%
```

Timing summary from `fpga_la_capture_1g4b_selftest_lq144_tr_content.html` and `timing_paths`:

```text
Setup violated endpoints: 135
Hold violated endpoints:  0
ides_pclk constraint:     125.000 MHz
ides_pclk actual Fmax:    92.571 MHz
Endpoints TNS:            -143.370 ns
```

The original post-merge worst path was `pending_count_ch -> enc_payload_len` in `E_SUM`. The final constant-channel pass removes the multi-record `pending_count_ch` datapath and reduces resources substantially. Timing is still not closed; the remaining worst paths are pclk-domain FSM/control paths, including `scan_ch`/state transitions and debug/status control.

Current generated report artifacts:

- `impl/pnr/fpga_la_capture_1g4b_selftest_lq144.rpt.txt`
- `impl/pnr/fpga_la_capture_1g4b_selftest_lq144.timing_paths`
- `impl/pnr/fpga_la_capture_1g4b_selftest_lq144_tr_content.html`
- `reports/gowin_la_capture_1g4b_selftest_lq144/gw_sh.log`
- `reports/sim/1g4b_selftest_lq144/modelsim/vlog.log`
- `reports/sim/1g4b_selftest_lq144/modelsim/vsim.log`

## Limits

- The constant-channel MIX encoder in this 125 MHz pclk domain is not timing-clean yet.
- No real IDES8 or TLVDS input validation in this target.
- No board-level output delay constraints are present yet for the PC logic analyzer cable; this is currently a functional simulation artifact target plus a failing timing-analysis result.
- Further local FSM patching has diminishing returns. The next hardware-facing step should use the known timing-clean RAW-only path for electrical bring-up, or split 125 MHz capture from lower-speed packet output through an elastic FIFO.

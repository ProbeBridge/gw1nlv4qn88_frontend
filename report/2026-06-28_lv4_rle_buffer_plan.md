# LV4 RLE Buffer Plan and Verification Task

## Decision

The LA front-end target for the compressed capture path is now GW1N-LV4 QN88, not GW1N-LV2. LV2 remains useful as a lower-bound feasibility reference, but the real design should use LV4 resources.

## Bandwidth

With the current IDES8 setup:

```text
fclk = 100 MHz
pclk = fclk / 4 = 25 MHz
one pclk frame = 16 channels * 8 samples = 128 bits = 16 bytes
raw input rate = 25 MHz * 16 bytes = 400 MB/s
```

ESP32-P4 PARLIO RX is assumed able to continuously receive about 80 MB/s. The P4 side can move GDMA data from internal SRAM to PSRAM using DMA2D at about 100 MB/s, so the P4 memory movement path is not the first bottleneck. The FPGA must still reduce the average stream to 80 MB/s or less for continuous no-loss capture:

```text
required average compressed/raw ratio <= 80 / 400 = 20%
```

Random or incompressible data cannot meet this. The design must emit overflow/gap markers or reduce capture rate in that case.

## Buffer Architecture

Use ping-pong raw block buffers on LV4:

```text
raw_buffer_a: 128 frames * 16 bytes = 2048 bytes = 16 Kbit
raw_buffer_b: 128 frames * 16 bytes = 2048 bytes = 16 Kbit
```

Each buffer maps well to one 18 Kbit BSRAM if implemented as 512 x 36-bit words. Because one pclk frame is 128 bits, write the captured frame into the active raw buffer over four fclk cycles as four 32-bit words. This matches fclk = 4 * pclk and avoids needing a 128-bit wide RAM port.

Use channel-major logical layout inside the raw buffer:

```text
address = frame_index * 4 + word_index
word0 = ch0..ch3 bytes
word1 = ch4..ch7 bytes
word2 = ch8..ch11 bytes
word3 = ch12..ch15 bytes
```

## RLE Strategy

During capture, update all 16 per-channel RLE states in parallel:

```text
prev_byte[ch]
run_len[ch]
record_count[ch]
rle_size_estimate
```

Do not wait until the block is full and then scan 2048 bytes one byte per pclk. That would take too long. For a 128-frame block at 25 MHz:

```text
block time = 128 / 25 MHz = 5.12 us
single-byte replay of 2048 bytes at 25 MHz = 81.92 us
```

The first LV4 architecture should therefore do statistics during capture. A later implementation can also generate speculative RLE records into an encoded staging FIFO during capture, then either commit those records or discard them based on the final RAW-vs-RLE estimate.

## BSRAM Budget

Initial LV4 target allocation:

```text
2 BSRAM: raw ping-pong buffers
2 BSRAM: encoded staging FIFO
2 BSRAM: output/frame FIFO
1 BSRAM: SWJ/SPI TX command FIFO
1 BSRAM: SWJ/SPI RX result FIFO
```

Expected total: 8 of roughly 10 LV4 BSRAM blocks. This leaves about two BSRAM blocks for margin or later buffering.

## Verification Scope

This task should build a resource-verification skeleton rather than the complete final compressor:

1. Instantiate the 16-bit IDES8 front-end and channel-major transpose.
2. Model the LV4 buffering structure with two raw BSRAM blocks, staging FIFO BSRAM, output FIFO BSRAM, and SWJ TX/RX BSRAM.
3. Include parallel 16-channel RLE state/statistics update logic so LUT/FF estimates are meaningful.
4. Run simulation to produce VCD plus key `.sr` and `.dsl` captures.
5. Run Gowin synthesis/place-and-route for the LV4 skeleton and record resource/timing results.

## 2026-06-28 Verification Result

Implemented the first LV4 RLE resource skeleton and simulation flow:

```text
equivalent IDES sample_major/q[127:0]
-> sample_major to channel_major transpose
-> raw ping-pong BSRAM model
-> parallel RLE statistics/staging skeleton
-> frame FIFO
-> 16-bit PARLIO TX words
```

The main simulation does not instantiate Gowin IDES8. It generates equivalent sample-major IDES frames, then feeds the pipeline after the IDES boundary. This keeps the compression/buffering regression independent from Gowin IO primitive behavior.

Generated key waveform/capture artifacts under:

```text
caputure/lv4_skeleton/
```

Key files:

```text
tb_lv4_rle_resource_skeleton.vcd
lv4_skeleton_parlio.csv
lv4_skeleton_parlio_lo.sr
lv4_skeleton_parlio_hi.sr
lv4_skeleton_parlio_lo.dsl
lv4_skeleton_parlio_hi.dsl
decoded_parlio_lo.txt
decoded_parlio_hi.txt
```

`lv4_skeleton_parlio_lo.dsl` and `lv4_skeleton_parlio_hi.dsl` were generated with `D:\hbpn\tools\sr_to_dsview_fast.py` and include HBView/DSView decoder JSON for the built-in `parallel` decoder. No custom PARLIO decoder was used.

Simulation result:

```text
PASS tb_lv4_rle_resource_skeleton
PARLIO lo SR/DSL sample count: 4288
PARLIO hi SR/DSL sample count: 4288
sigrok-cli built-in parallel decoder produced decoded_parlio_lo.txt and decoded_parlio_hi.txt
```

Gowin LV4 PnR result for `fpga_la_frontend_lv4_rle_skeleton.gprj`:

```text
PnR/bitstream: completed
Logic:    1070/4608 (24%)
Register:  916/3624 (26%)
I/O Port:   48/71   (68%)
IOLOGIC:    32/56   (16 IDES8)
BSRAM:       6/10   (6 SDPX9B)
CLKDIV:      1/6
```

Important limitations found:

1. The two second-stage placeholder FIFOs were optimized away, so the current PnR validates 6 BSRAM, not the full planned 8 BSRAM budget. The next resource pass should force real use of the second staging/output FIFO blocks or implement proper FIFO cascading.
2. Timing analysis reports violations: 21 setup-violated endpoints and 293 hold-violated endpoints. This is expected for the current rough skeleton because it mixes fclk-side raw-buffer writes with pclk-side emission without final CDC constraints/handshake discipline. This PnR confirms area feasibility, not timing signoff.
3. The current emitter writes a deterministic block header and a bounded raw-buffer smoke stream to prove frame-FIFO-to-PARLIO visibility. It is not yet the final RAW-vs-RLE commit/discard policy.

Next engineering step:

```text
Split the design into:
  la_lv4_capture_pipeline:
    pclk-domain sample_major input, channel-major transpose, RLE statistics, frame FIFO, PARLIO TX
  la_lv4_impl_top:
    real Gowin IDES8 frontend feeding the pipeline

Then add a disciplined fclk/pclk raw-buffer writer boundary, or keep the whole first resource model pclk-domain until the fclk write scheduler is ready.
```

The current result supports the LV4 direction: LUT/FF/BSRAM resources are plausible, and waveform tooling now produces `.sr`/`.dsl` artifacts with built-in decoder configuration. Timing and full 8-BSRAM budget validation remain open.

## Waveform Policy

All task waveform artifacts go under `caputure/` per project convention. Commit only key waveforms useful for later inspection. Temporary debug VCDs or failed-run traces should stay in ignored report/output folders.

For each important simulation, produce:

```text
.vcd  raw simulator waveform, if useful and not too large
.sr   sigrok srzip capture
.dsl  HBView/DSView native capture with decoder JSON
```

Use sigrok/HBView built-in decoders for generic protocols:

```text
SPI: built-in spi decoder
PARLIO/parallel-with-clock: built-in parallel decoder
JTAG: built-in jtag decoder
SWD: built-in swd decoder
```

Do not hand-write protocol decoders for generic buses unless the built-in decoder cannot represent the bus. Hand-written Python checks may still be used as deterministic regression oracles, but they must not be the only inspection path.

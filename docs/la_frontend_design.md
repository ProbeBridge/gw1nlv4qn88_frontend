# GW1N-LV4 QN88 LA Front-End Design

## Current Project

Target device:

- `GW1N-LV4QN88C6/I5`

Current Gowin-generated IDES IP:

- 16-lane IDES8: `src/gowin_ddr/gowin_ddr.v`
- 1-lane IDES8 reference: `src/gowin_ddr_input1bit/gowin_ddr.v`

Both generated files use module name `Gowin_DDR`. Keep them in separate Gowin projects unless the IP is regenerated with distinct module names. The 1bitx16 implementation project references only the 1-lane file and generates the shared `pclk` with a wrapper-level `CLKDIV`.

Current product compression baseline update:

- Do not implement a generic token compressor in the FPGA.
- The product compression path is `RAW_BLOCK` plus `CH_RLE_BLOCK` mix.
- `CH_DELTA_BLOCK`, `CLOCK_HINT_BLOCK`, and older token wording are historical design options only unless a later trace-driven pass proves they are needed.

The 16-lane IP output is `q[127:0]`. Its layout is sample-major:

```text
q[15:0]     = sample0, ch15..ch0
q[31:16]    = sample1, ch15..ch0
q[47:32]    = sample2, ch15..ch0
q[63:48]    = sample3, ch15..ch0
q[79:64]    = sample4, ch15..ch0
q[95:80]    = sample5, ch15..ch0
q[111:96]   = sample6, ch15..ch0
q[127:112]  = sample7, ch15..ch0
```

## Implementation Boundary

The 128-bit `q`/`sample_major` bus and the 128-bit `channel_major` bus are internal datapath signals only. They must not be FPGA package IOs.

The implementation top should expose only capture inputs, clocks/resets, control/status, and the eventual compressed output interface. Do not add package-level `probe` pins just to observe internal RLE state. Verify RLE records, frame headers, and output packet timing in simulation, then decode the simulated capture with sigrok tooling where useful.

## Decisions So Far

The current measured implementation is the 16-lane Gowin-generated IDES8 IP plus registered sample-major to channel-major transpose and an RLE placeholder sink.

Both 16-lane and 16x one-lane variants have now completed Gowin PnR under the same clock-only constraints. The current comparison does not show a meaningful resource or timing difference between the two front-end shapes.

Do not compress the 16-bit sample words directly. A single high-frequency clock-like channel would make every 16-bit sample appear changed and would destroy compression for the other low-entropy channels.

Insert a sample-major to channel-major transpose stage immediately after the 16-lane IDES8 output.

The transpose relation is pure rewiring:

```verilog
ch_byte[ch][bit] = q[bit * 16 + ch];
```

Recommended registered output layout:

```text
channel_major[7:0]       = ch0 samples 0..7
channel_major[15:8]      = ch1 samples 0..7
...
channel_major[127:120]   = ch15 samples 0..7
```

The transpose itself is pure rewiring before the register stage. Add one `pclk` register stage after transpose for timing and clean module boundaries. This costs 128 FFs, which is acceptable on GW1N-LV4.

Measured 16-lane baseline with `constraints/la_frontend_16bit.sdc`:

```text
Logic:     85/4608 (2%)
Register: 136/3624 (4%)
IO Port:   28/71   (40%)
IOLOGIC:   32/56   (16 IDES8)
CLKDIV:     1/6
```

Current timing constraint baseline:

```text
fclk: 10.000 ns, 100 MHz
pclk: 40.000 ns, 25 MHz, constrained on Gowin net pclk_d
Worst setup slack: 26.434 ns
Worst hold slack:   1.328 ns
```

The first constrained PnR run completed bitstream generation with no TA1132 uncreated-clock warnings. This is a useful baseline for the current wrapper, but it is not a final board-level timing signoff because input/output delay constraints are still not defined.

Measured 16x one-lane baseline with `constraints/la_frontend_1bitx16.sdc`:

```text
Logic:     84/4608 (2%)
Register: 136/3624 (4%)
IO Port:   28/71   (40%)
IOLOGIC:   32/56   (16 IDES8)
CLKDIV:     1/6
Worst setup slack: 26.346 ns
Worst hold slack:   1.281 ns
```

Comparison under the current clock-only constraints:

```text
Variant       Logic  Register  IO Port  IOLOGIC       CLKDIV  Worst setup  Worst hold
16bit         85     136       28       32, 16 IDES8  1       26.434 ns    1.328 ns
1bitx16       84     136       28       32, 16 IDES8  1       26.346 ns    1.281 ns
```

The 16-lane generated IP remains the simpler baseline because it is one generated IP block instead of sixteen wrapper instances. The 1bitx16 wrapper is useful as a structural comparison point, but it does not currently save IOLOGIC or register resources.

## SPI-to-DAP/SWJ Bridge Direction

The debug bridge should support both SWD and JTAG behind the same SPI command FIFO and result FIFO. Treat it as an SPI-to-DAP/SWJ batch executor, not as an FPGA-side CMSIS-DAP implementation.

Shared transport:

```text
ESP32-P4 SPI master -> FPGA command FIFO -> SWJ executor -> FPGA result FIFO -> ESP32-P4 SPI master
```

Minimum target pins:

```text
SWCLK/TCK
SWDIO/TMS
TDI
TDO
target_reset_n, optional but strongly recommended at board level
```

SWD mode uses `SWCLK` plus bidirectional `SWDIO`. JTAG mode reuses `TCK` and `TMS`, and additionally drives `TDI` and samples `TDO`. This adds two required FPGA pins compared with SWD-only. On GW1N-LV2 QN88, that pushes the realistic top-level IO count past the 43 regular-I/O default, so the design must either enable Gowin dual-purpose pins as GPIO or reduce another interface.

First FPGA command set:

```text
SET_MODE: SWD or JTAG
SWD_BITS: shift fixed-count SWD request/data bits with turnaround controlled by opcode flags
JTAG_BITS: shift TMS/TDI vectors and capture TDO bits
SET_CLK_DIV: choose SWJ bit clock divider
LINE_RESET: emit SWD/JTAG line reset sequence
TARGET_RESET: drive optional target reset pin
```

Keep packet parsing simple: P4 prepares DAP transfers and batches bit-level or word-level operations; FPGA executes them with deterministic gaps and returns packed status/data words. Do not put the full DAP transaction scheduler or CMSIS-DAP command layer in the FPGA.

## Compression Direction

Compression should be channel-major. Each channel provides one byte per `pclk`, representing 8 time-adjacent samples for that channel.

This makes the common case efficient:

- Idle channel: many `8'h00` or `8'hff` bytes
- Slow digital signal: long repeated bytes, sparse changes
- Clock-like channel: only that channel becomes high-rate
- Mixed real-world capture: high-frequency channels do not pollute low-frequency channels

## Random/Incompressible Waveform Policy

Random data must not be forced through a non-raw encoded path. A random 16-channel waveform has near-full entropy, so the best possible encoded size is close to raw size. The compressor must detect this and switch to a raw block format with minimal header overhead.

Design target:

- In incompressible cases, output/input byte ratio should be close to `1.00`.
- Header overhead should be below 1% for practical block sizes.
- The raw path should preserve the original IDES data without unnecessary per-channel masks or per-sample headers.

Recommended raw block mode:

```text
RAW_BLOCK header: 32 bits
RAW_BLOCK payload: N frames of raw q[127:0]
```

Each IDES frame is 128 bits = 16 bytes. Header overhead:

```text
N = 16 frames:  4 / (16 * 16) = 1.56%
N = 32 frames:  4 / (32 * 16) = 0.78%
N = 64 frames:  4 / (64 * 16) = 0.39%
N = 128 frames: 4 / (128 * 16) = 0.20%
```

Use `N = 32` or `N = 64` as the first implementation target. `N = 64` is a good balance: low overhead, simple buffering, and acceptable latency.

For random data, prefer transmitting original sample-major `q[127:0]` payload in the raw block. The receiver can understand the raw block layout. This avoids spending logic on a transpose path that will not reduce the data size.

## Adaptive Block Encoder

Use micro-block based encoding instead of deciding the output mode for every `pclk` independently.

Block input:

```text
N IDES frames, each 128 bits
```

During block collection, compute low-cost statistics:

- Per-channel repeated byte count
- Per-channel byte changed count
- Count of `8'h00`, `8'hff`, `8'h55`, `8'haa`
- Estimated encoded size for CH_RLE mode
- Raw size = `N * 16 + 4` bytes

At the end of the block, choose one mode:

```text
if estimated_ch_rle_size + safety_margin < raw_size:
    emit CH_RLE_BLOCK
else:
    emit RAW_BLOCK
```

This guarantees that random data does not expand much. It also avoids pathological cases where a clock channel makes a mixed sample-major RLE stream larger than raw.

Compression statistics are channel-major. Do not estimate compressibility by RLE on the 16-bit sample-major word, because one active clock channel would make all 16-bit samples look different and hide idle channels.

Use two independent estimates:

```text
raw_estimate       = 4 + N * 16
channel_estimate   = 4 + sum(per-channel estimated payload bytes)
```

The selected block mode is the one with the smallest estimate, with a margin requirement:

```text
if channel_estimate + margin < raw_estimate:
    CH_RLE_BLOCK
else:
    RAW_BLOCK
```

Recommended first margin:

```text
margin = 4 bytes
```

This avoids selecting CH_RLE mode for marginal wins that may disappear due to alignment or FIFO packing.

## Block Header Format

Use a fixed 32-bit block header for every block. A 32-bit header is easy to generate in FPGA logic, naturally aligns with FIFO/OSPI words, and keeps random-data overhead below 1% with 32 or more raw frames per block.

Header layout:

```text
31:28  type
27:24  flags
23:16  frame_count_minus1
15:0   aux
```

Fields:

```text
type:
  0x0 RAW_BLOCK
  0x1 CH_DELTA_BLOCK
  0x2 CH_RLE_BLOCK
  0x3 CLOCK_HINT_BLOCK, reserved for later
  0xf GAP_OR_OVERFLOW

flags:
  bit0: first block after start/trigger
  bit1: last block or capture stopped
  bit2: overflow happened before this block
  bit3: aux field valid for this block type

frame_count_minus1:
  Number of IDES pclk frames in this block minus one.
  Each frame contains 8 time samples per channel.

aux:
  RAW_BLOCK: optional sequence low 16 bits, or 0 in first implementation
  CH_DELTA_BLOCK: optional changed-channel summary, or 0
  CH_RLE_BLOCK: optional channel mask, or 0
  GAP_OR_OVERFLOW: dropped block count modulo 65536
```

First implementation should set `aux = 0` except for `GAP_OR_OVERFLOW`. Keep a separate 32-bit sequence counter internally if needed; do not put it in every block unless receiver debugging proves it is worth the bandwidth.

## Optional CH_DELTA Payload Format

This section is not part of the current product baseline. Keep it as a later option only if RAW/CH_RLE field traces show a real bandwidth gap.

### CH_DELTA_BLOCK

This mode is frame-local but channel-major aware. It is good when only a few channels change per `pclk` frame.

Payload per IDES frame:

```text
uint16 active_mask
uint8  changed_channel_byte[]  // in channel order, ch0..ch15
```

Meaning:

```text
if active_mask[ch] == 1:
    consume one byte from payload and update channel ch
else:
    repeat previous byte for channel ch
```

Worst case for one frame:

```text
2 + 16 = 18 bytes
```

Raw frame is 16 bytes, so if many channels are active this mode is worse than raw. The encoder must estimate this and choose RAW_BLOCK.

Block estimate:

```text
ch_delta_estimate = 4 + N * 2 + total_active_channel_count
```

Select this only when:

```text
ch_delta_estimate + margin < raw_estimate
```

### CH_RLE_BLOCK

This mode is per-channel run-length encoding. It is good for idle channels or slowly changing channels.

Payload starts with a 16-bit channel mask:

```text
uint16 encoded_channel_mask
```

For each encoded channel in channel order, emit a channel stream:

```text
uint8 channel_id_and_record_count
record[]
```

To keep the first implementation simple, use fixed 16-bit records:

```text
15:14 record_type
13:8  run_len_minus1
7:0   value
```

Record types:

```text
00: repeat value for run_len frames
01: raw byte follows in value, run_len should be 1 in first implementation
10: reserved
11: end-of-channel, optional if record_count is used
```

The first implementation can skip `channel_id_and_record_count` and instead emit a fixed record count per channel, but variable record count is more compact. Keep run length limited to 64 frames for a 6-bit field; longer runs become multiple records.

Select CH_RLE only when its estimated payload is smaller than raw by the margin. Otherwise use RAW_BLOCK.

## First RLE/RAW Modes

Start with these modes only:

```text
0x0 RAW_BLOCK
0x2 CH_RLE_BLOCK
```

### RAW_BLOCK

Payload is raw sample-major `q[127:0]` frames.

Use when:

- Random data
- Many channels are changing
- CH_RLE estimate is not clearly smaller than raw

### CH_RLE_BLOCK

Payload is per-channel repeated byte/run records.

Use when:

- Many channels are idle
- Long repeated `8'h00` or `8'hff` bytes dominate

### CLOCK_HINT_BLOCK

Optional later together with CH_DELTA. Detect channels that repeatedly emit `8'h55` or `8'haa` and represent them as clock-like channels with phase and run length. Do not add this in the first implementation unless RAW/CH_RLE are already verified and field traces show the need.

## Buffering

A block encoder needs temporary storage for raw frames until the mode decision is made.

For `N = 64`:

```text
64 * 16 bytes = 1024 bytes per block
```

Use ping-pong buffering:

- One block is being filled from IDES
- One completed block is being encoded/emitted

Minimum raw staging buffer:

```text
2 * 1024 bytes = 2 KB
```

This fits comfortably in GW1N-LV4 BSRAM.

## Overflow Policy

The compressor must expose:

- `overflow`
- `dropped_block_count`
- `raw_block_count`
- `ch_rle_block_count`
- optional `max_fifo_level`

If the output FIFO is full:

- Prefer dropping whole blocks over corrupting encoded block streams.
- Emit a discontinuity marker when output resumes.
- The receiver must treat dropped-block markers as capture gaps.

## GW1N-LV4 Resource Estimate, CH_RLE First

GW1N-LV4 resources used for planning:

```text
LUT4:      4608
BSRAM:     180 Kbit
PLL:       2
User IO:   QN88 class, around 71 user IO depending configuration pins
```

The IDES8 deserializers are hard IOLOGIC and should not be counted as LUT shift-register cost.

### Recommended First Implementation

Implement first:

```text
IDES8 16-lane IP
sample-major to channel-major registered transpose
N=64 block collector
RAW_BLOCK output
CH_RLE_BLOCK output
adaptive mode decision
small output FIFO
overflow/gap marker
```

Defer:

```text
CH_DELTA_BLOCK
CLOCK_HINT_BLOCK
large history/statistics windows
```

The design is now CH_RLE first. RAW_BLOCK remains mandatory as the incompressible-data fallback.

### Estimated Resource Breakdown

Approximate resources for the CH_RLE-first implementation:

```text
sample-major -> channel-major transpose:
  LUT:   0-20
  FF:    128
  BSRAM: 0

block raw ping-pong buffer, N=64:
  payload per block: 64 * 128 bit = 8192 bit = 1024 byte
  ping-pong: 16384 bit = 2048 byte
  BSRAM: 1 block in an ideal true-dual-port packing, 2 blocks if simpler banking is used
  LUT:   50-150 address/control
  FF:    80-160

per-channel statistics and mode estimator:
  LUT:   150-300
  FF:    200-400
  BSRAM: 0

RAW_BLOCK emitter:
  LUT:   80-180
  FF:    80-160
  BSRAM: 0

CH_RLE_BLOCK estimator:
  LUT:   250-500
  FF:    250-450
  BSRAM: 0

CH_RLE_BLOCK emitter, fixed simple record format:
  LUT:   450-900
  FF:    350-750
  BSRAM: 0-1 block

per-channel run state:
  LUT:   100-220
  FF:    250-500
  BSRAM: 0

small output FIFO:
  BSRAM: 1-2 blocks, depending depth and width
  LUT:   80-180
  FF:    80-180

overflow/gap/status counters:
  LUT:   50-120
  FF:    80-180
  BSRAM: 0
```

Expected CH_RLE-first implementation total:

```text
LUT:   1200-2300
FF:    1300-2600
BSRAM: 2-5 blocks
```

This is still feasible on GW1N-LV4, but it is no longer a very small compressor. It leaves roughly 50-70% LUT headroom before OSPI transmit logic, SPI control, SWD/JTAG bit engine, CDC, and debug/status logic. Timing discipline matters.

### CH_DELTA Cost If Added Later

CH_DELTA_BLOCK is useful for sparse but frequent activity, but it is not required for the CH_RLE-first path.

Estimated additional cost:

```text
LUT:   +250 to +500
FF:    +250 to +500
BSRAM: +0
```

With both CH_RLE and CH_DELTA included, expected compressor total becomes:

```text
LUT:   1500-2800
FF:    1600-3100
BSRAM: 2-5 blocks
```

This is feasible but starts to compete with the rest of the FPGA design. Add CH_DELTA only if traces show CH_RLE leaves too much bandwidth unused for sparse activity cases.

### Practical Recommendation

Use this staged resource plan:

```text
Stage 1:
  RAW_BLOCK only
  Proves IDES capture, block buffering, FIFO, and receiver format.

Stage 2:
  Add CH_RLE_BLOCK
  Handles idle and slow channels with strong compression.

Stage 3:
  Add CH_DELTA_BLOCK if needed
  Improves sparse but frequent activity cases.

Stage 4:
  Add CLOCK_HINT_BLOCK
  Optional optimization for clock-like channels such as 8'h55/8'haa.
```

If GW1N-LV4 timing becomes tight, keep `N=64`, keep RAW + CH_RLE, and drop CH_DELTA/CLOCK_HINT from the FPGA. Let the P4/PC-side decoder do more interpretation.

### CH_RLE-First Encoder Shape

Use a simple block-level CH_RLE encoder rather than a fully streaming variable packer in the first version.

For each channel, scan the N bytes in the block and emit records:

```text
record[15:14] type
record[13:8]  run_len_minus1
record[7:0]   value
```

First-version record types:

```text
00: repeat value for run_len frames
01: raw single byte, run_len should be 1
10: reserved
11: end-of-channel
```

Use a per-channel byte run detector:

```text
prev_byte[ch]
run_len[ch]
record_count[ch]
estimated_bytes[ch]
```

During block collection, update the estimate without emitting records yet. At the end of the block:

```text
raw_estimate = 4 + N * 16
rle_estimate = 4 + 2 + sum(channel_record_bytes)

if rle_estimate + margin < raw_estimate:
    replay block buffer and emit CH_RLE_BLOCK
else:
    emit RAW_BLOCK
```

The extra `2` in `rle_estimate` is the `encoded_channel_mask`.

This needs the raw block buffer anyway, but avoids having to store speculative RLE records that might later be discarded.

## LQ144 Board-Test Mode

The first real board validation target is `la_capture_board_test_lq144`.

Board-test data path:

```text
20 MHz osc
  -> rPLL 200 MHz
  -> Gowin IDES8 + CLKDIV
  -> pclk 50 MHz
  -> sample-major/channel-major selection
  -> 4-BSRAM 128-bit raw ping-pong bank
  -> RAW16/MIX16 encoder
  -> 16-bit strobed parallel output
```

`test_mode=1` bypasses the IDES8 output with a pclk-domain 16-bit counter pattern. This verifies the ping-pong buffer, block encoder, packet framing, output strobe, and PC-side decode before depending on external LA input signal quality. `test_mode=0` selects the real IDES8 sample output.

The board-test packet stream is still byte-decodable, but it is carried on a
16-bit little-endian parallel output. The active packet types are the MIX16
format used by `la_raw_rle_mix_encoder16`:

```text
55 aa 4c
type       03 RAW16, 04 MIX16, 7f OVERFLOW16
seq_lo
seq_hi
frame_count
flags
payload_len_lo
payload_len_hi
payload
```

MIX16 payload words are:

```text
encoded_channel_mask
for each RLE channel:
  record_count
  run_units
  value_word
for each RAW channel and each 2-frame unit:
  value_word
```

For board-test stability, `test_mode=1` pauses capture between blocks while the
encoder drains. This is intentional and does not prove continuous full-rate
streaming. The board-test target uses `ides_pclk=50MHz` and `enc_clk=50MHz`,
so the 16-bit debug output is a 100MB/s validation stream for a PC logic
analyzer, not the final 2Gbps transport proof.

Current LQ144 PnR result at the 400 Msps nominal sample target:

```text
IDES fclk: 200 MHz
IDES pclk: 50 MHz
enc_clk:   50 MHz
Setup violations: 0
Hold violations: 0
ides_pclk Fmax: 89.482 MHz
enc_clk Fmax:   65.431 MHz
Logic/Register: 2477/2639
BSRAM: 4/10
IOLOGIC: 16 IDES8
```

Current simulation regenerates VCD/SR/DSL under
`wave/la_capture_board_test_lq144` and decodes two MIX16 packets with no
overflow.

The 16 LA input pairs are placed on TLVDS-capable P/N pins, but the current Gowin DDR IP samples the P-side top-level pins directly with LVCMOS18 constraints. The N-side pins are retained as threshold/reference placeholders. True TLVDS input electrical validation remains a separate step.

## LQ144 1GS/s-Equivalent Downstream Self-Test

`la_capture_1g4b_selftest_lq144` is a focused downstream self-test target. It does not validate true IDES8 input sampling. Instead, it uses the 50 MHz oscillator on LQ144 `IOR9A/GCLKT_2` to generate a 500 MHz PLL clock and a 125 MHz pclk. Every pclk cycle generates eight consecutive 16-bit counter samples, giving a 16-channel 1GS/s-equivalent synthetic source.

Original RAW-only passing data path:

```text
50 MHz osc
  -> rPLL 500 MHz
  -> CLKDIV /4 pclk 125 MHz
  -> 8-sample-per-pclk counter source
  -> sample-major to channel-major transpose
  -> 4-BSRAM address-partitioned ping-pong raw buffer
  -> RAW packet streamer
  -> 8-bit strobed parallel output
```

The rejected alternative was a 250 MHz two-phase write path using two 64-bit writes per pclk. It kept the 4-BSRAM budget but did not close timing on GW1N-LV4LQ144C6/I5. The passing implementation uses four SDPX9B blocks as one 128-bit-wide pclk-domain memory and encodes the ping-pong bank in the address high bit.

RAW-only PnR result:

```text
pclk constraint: 125.000 MHz
pclk Fmax:       129.690 MHz
setup violations: 0
hold violations:  0
worst setup:    +0.289 ns
worst hold:     +0.596 ns
BSRAM:          4/10
```

The first version of this target was RAW-only and closed timing at 125 MHz with 4 BSRAM. The current integration replaces the RAW streamer with `la_raw_rle_mix_encoder8` so the same self-test can exercise either forced RAW output or automatic per-channel MIX_BLOCK selection.

Current MIX_BLOCK payload:

```text
uint16 rle_channel_mask        // bit=1 RLE channel, bit=0 RAW channel
for ch in 0..15:
  if mask[ch] == 0:
    uint8 raw_byte[BLOCK_FRAMES]
  else:
    uint8 record_count
    record[record_count]:
      uint8 run_len
      uint8 value
```

The currently implemented 125 MHz self-test encoder uses a bounded constant-channel RLE subset:

```text
if a channel is constant across the whole 64-frame block:
  emit record_count = 1, run_len = 64, value = first raw byte
else:
  emit the channel as RAW bytes
```

This is intentionally smaller than the earlier speculative multi-record RLE design. Attempts to keep per-channel RLE record tables in LUT/FF storage exceeded the useful GW1N-LV4 resource/timing budget, and an explicit SSRAM/RAM16-style attempt is not usable on this target device. The constant-channel subset still preserves the RAW/RLE packet contract and protects random or high-activity channels from expansion.

Encoder controls:

```text
COUNTER_START    compile-time counter start for repeated short board tests
CAPTURE_BLOCKS   number of 64-frame blocks to start
FORCE_RAW        top-level force-RAW parameter
force_raw        encoder runtime force-RAW input
FORCE_RAW_ONLY   encoder synthesis-time force-RAW hint
```

`CAPTURE_BLOCKS` is counted by capture starts, not by emitted packet sequence. The sample generator now starts two pclk cycles before the encoder is allowed to capture, compensating for the registered `la_sample_to_channel_major` stage and the registered per-channel filter stage. Once a block has started, `source_advance` stays asserted while `capture_active` is true so the counter does not freeze mid-block.

Simulation status:

```text
ForceRaw=1: 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
ForceRaw=0: 1 MIX packet, 426 bytes, mask 0xfe07, samples 0x0000..0x01ff
```

For the 1G counter test, mask `0xfe07` means ch0/ch1/ch2 and ch9..ch15 are constant-channel RLE, while ch3..ch8 are RAW. Both Icarus and ModelSim 2020.1 pass and regenerate VCD/SR/DSL under `wave/la_capture_1g4b_selftest_lq144`. The latest files are from the automatic MIX run unless the script is rerun with `-ForceRaw 1`.

## Per-Channel IIR Glitch Filter

The first filter implementation is `la_iir_glitch_filter16`, inserted between `la_sample_to_channel_major` and `la_raw_rle_mix_encoder8`. It keeps the existing 16-channel, 8-samples-per-pclk channel-major bus so the current encoder and debug output path remain usable.

Each channel has a 2-bit rate selector:

```text
0: 1 GS/s raw pass-through
1: 500 MS/s IIR windows of 2 samples, output bit expanded over each 2-bit window
2: 250 MS/s IIR windows of 4 samples, output bit expanded over each 4-bit window
3: 125 MS/s IIR windows of 8 samples, output bit expanded over the full byte
```

The low-speed filter is a saturating up/down IIR accumulator. For each window, the update is proportional to `2 * ones - window_width`, so isolated glitches do not flip the output, stable high/low input crosses the threshold after a small number of windows, and equal votes hold the current accumulator direction. The 1 GS/s mode bypasses the filter and remains byte-for-byte transparent.

Simulation artifact status:

```text
IIR filter unit test: PASS
Waveforms: wave/la_iir_glitch_filter/la_iir_glitch_filter.vcd
           wave/la_iir_glitch_filter/la_iir_glitch_filter.sr
           wave/la_iir_glitch_filter/la_iir_glitch_filter.dsl

1G self-test default pass-through + MIX encoder: PASS
ForceRaw=0: 1 MIX packet, 426 bytes, samples 0x0000..0x01ff
ForceRaw=1: 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
```

Timing status:

```text
125 MHz full encoder PnR: not closed
setup violated endpoints: 135
hold violated endpoints:  0
ides_pclk actual Fmax:    92.571 MHz
BSRAM:                    4/10
```

The current constant-channel MIX encoder is therefore a valid functional simulation target, but not yet a valid 1GS/s board bitstream. The design now fits comfortably in LUT/FF/BSRAM, but the pclk-domain control/output FSM still does not meet 125 MHz.

## Raw Ping-Pong BSRAM Budget

The raw capture buffer now uses one 128-bit-wide `la_board_raw_bank128` instance instead of two independent bank instances. The physical memory is four SDPX9B blocks total:

```text
4 * SDPX9B = 512 entries * 128 bit
addr[8]    = ping-pong bank
addr[7:0]  = frame index inside bank
```

This gives two logical raw banks while consuming only four BSRAM:

```text
bank0: 256 frames * 128 bit = 4096 bytes
bank1: 256 frames * 128 bit = 4096 bytes
```

The current self-test still uses `BLOCK_FRAMES=64` to preserve the existing 8-bit `block_frames` packet header and decoder behavior. A production 256-frame block should either define `block_frames=0` as 256 or widen the header field.

Verification after this change:

```text
Icarus ForceRaw=0: PASS, 1 MIX packet, 426 bytes, samples 0x0000..0x01ff
Icarus ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
ModelSim ForceRaw=0: PASS, 1 MIX packet, 426 bytes, samples 0x0000..0x01ff
ModelSim ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
Gowin PnR: bitstream generated
BSRAM: 4/10
```

The full target still does not meet the 125 MHz target. After the BSRAM merge, encoder timing passes made these local changes:

```text
E_SUM split into E_SUM/E_SUM_COST/E_SUM_ACC/E_SUM_COMMIT
capture RAM write enable/address/data registered
top-level capture_enable delay reduced to keep sample alignment correct
MIX RAW-channel byte select split into half/word/pair stages
RLE constant value read back from raw buffer frame 0 instead of a 16-way value mux
per-channel multi-record RLE counters replaced by constant-channel flags
```

The current Gowin timing result is:

```text
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 92.571 MHz
setup violated endpoints: 135
hold violated endpoints: 0
endpoints TNS: -143.370 ns
worst setup paths: scan_ch/FSM state transitions and pclk-domain debug/status control
```

This confirms the BSRAM reduction worked and that the original multi-record `pending_count_ch` datapath has been removed from the practical implementation. The remaining failing paths are not memory capacity problems; they are pclk-domain control/FSM paths. The next hardware-facing step should separate the 125 MHz capture path from a lower-speed packetizer/output path with an async or elastic FIFO, or keep the 125 MHz board self-test RAW-only when true timing closure is required.

## Current 7-BSRAM Direction

The current 16-bit MIX encoder experiment uses this BSRAM budget:

```text
4 BSRAM  raw ping-pong buffer, 128-bit wide, addr[8] as bank select
1 BSRAM  16-bit encoder output FIFO
2 BSRAM  token descriptor ping-pong banks, one descriptor bank per raw bank
```

Total planned use is 7/10 BSRAM on GW1N-LV4LQ144C6/I5. This leaves three BSRAM for later SWD/JTAG/SPI FIFOs or small control-plane buffers.

The descriptor banks hold per-channel block metadata after a raw bank closes. The packetizer can emit block-constant RLE channels from descriptor RAM instead of re-reading raw frame 0/1 and selecting a channel value through the raw replay mux. Functionally this works: MIX16 and RAW16 self-tests pass, board-test output passes, and IIR filter tests pass.

Timing is not solved by the extra two BSRAM. The latest 125 MHz 1G self-test PnR still fails with `ides_pclk` Fmax around 90 MHz, 256 setup-violated endpoints, 0 hold violations, and BSRAM 7/10. The worst paths are still pclk-domain control/output paths: capture block close, encoder state to emit staging, pending descriptor/status control, and FIFO level update.

Therefore the 7-BSRAM shape is a useful resource allocation baseline, but not a timing-closure solution. The next architecture change should split the 125 MHz capture/statistics path from the packet/output micro-engine through a narrow registered boundary or elastic FIFO. Adding more BSRAM to the current single-clock replay FSM is unlikely to close 125 MHz by itself.

## Unit-Major MIX16 RAW Payload

The current MIX16 packet format keeps all RLE records before RAW data, then emits RAW channels in unit-major order:

```text
uint16 rle_channel_mask
for ch in 0..15 where mask[ch] == 1:
  uint16 record_count
  uint16 run_len_units
  uint16 value16
for unit_idx in 0..31:
  for ch in raw_channels_ascending:
    uint16 value16
```

This replaces the earlier channel-major RAW tail. The reason is resource pressure: a channel-major tail wants either a wide per-channel emitter buffer or repeated random channel extraction. Unit-major replay can hold only two raw frames at a time and use a compact RAW channel list plus a registered 128-bit-to-32-bit-to-byte selector pipeline. It does not consume an extra BSRAM for the unit emitter, and it can emit one 16-bit RAW word per pclk cycle after pipeline fill.

The decoder contract is now explicit: after all RLE records have been consumed, the remaining words are nested as `unit_idx` outer, raw channel inner. Both `verify_1g4b_selftest_stream.py` and `verify_board_test_stream.py` use this rule.

Latest verification baseline:

```text
MIX16 selftest: PASS, 398 bytes / 199 words, samples 0x0000..0x01ff
RAW16 selftest: PASS, 1034 bytes / 517 words, samples 0x0000..0x01ff
Board-test: PASS, 3 MIX16 packets, byte_count=1400, word_count=700
IIR filter: PASS
Final selftest wave directory: wave/la_capture_1g4b_selftest_lq144, MIX16 VCD/SR/DSL
```

Latest Gowin result on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: FAIL at 125 MHz pclk
Actual Fmax: 93.727 MHz
Worst setup slack: -2.669 ns
Setup/Hold violated endpoints: 386 / 0
TNS: -680.890 ns
BSRAM: 7/10
```

The remaining timing failures are mostly pclk-domain state/control paths around block summary scan and packet replay (`enc_state` into `scan_ch`/`scan_rle_shift`, descriptor control, and related routing). Local mux pipelining improved function and removed the repeated-channel bug, but did not make the single-clock monolithic encoder signoff-clean. The next timing-closure architecture should separate the 125 MHz capture/statistics side from packet replay with a registered descriptor boundary or a separate credited output engine.

## Timing-Clean Compact Descriptor CDC

The current signoff candidate no longer uses the two BSRAM token descriptor banks. The capture side and encoder side are explicitly split:

```text
cap_clk / ides_pclk 125 MHz:
  channel-major samples
  IIR/filter output
  4-wide 128-bit raw bank write
  constant-channel mask statistic
  compact descriptor async FIFO write

enc_clk 62.5 MHz:
  descriptor read
  MIX/RAW payload decision
  first-frame raw read for RLE value
  unit-major RAW replay
  16-bit output FIFO and parallel output
```

The compact descriptor contains only:

```text
flags[7:0], seq[15:0], const_mask[15:0], slot[2:0]
```

RLE constant values are not stored in a token RAM. For each MIX block, the encoder reads raw frames 0 and 1 from the selected slot and selects the channel byte pair for the RLE value. This moves payload sizing and packet replay out of the 125 MHz capture domain and removes the old descriptor-builder critical path.

Current BSRAM budget:

```text
4 BSRAM  raw ping-pong bank, 512 x 128 bit
1 BSRAM  16-bit encoder output FIFO
5 BSRAM  total used on GW1N-LV4LQ144C6/I5
```

Latest verification:

```text
MIX16 selftest: PASS, 398 bytes / 199 words, samples 0x0000..0x01ff
RAW16 force mode: PASS, 1034 bytes / 517 words, samples 0x0000..0x01ff
Board-test: PASS, 2 MIX16 packets, byte_count=1402, word_count=701
IIR filter: PASS
Final selftest wave directory: wave/la_capture_1g4b_selftest_lq144, MIX16 VCD/SR/DSL
```

Latest Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 127.755 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 71.928 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1520/4608 (33%), Register 1510/3756 (41%), CLS 1318/2304 (58%), BSRAM 5/10, I/O 56/120
```

This supersedes the 7-BSRAM token-bank experiment for GW1N-LV4. The product architecture should keep this compact descriptor boundary: if output credit is insufficient, capture stops on overflow, the encoder drains all ready slots, emits an overflow frame, and the PC displays the successfully captured prefix.

## 2Gbps Output Constraint

The encoder/output side must sustain at least 2Gbps of compressed output stream. For the current 16-bit parallel validation port:

```text
required par_clk = 2Gbps / 16bit = 125MHz
```

Therefore the earlier timing-clean `enc_clk=62.5MHz` implementation is not a final product solution; it only proves the compact-descriptor split and is suitable for lower-risk board bring-up.

A direct 125MHz experiment was run by tying `enc_clk` to `ides_pclk/par_clk_d`, moving the 1G selftest output port to 125MHz, splitting the payload decision over extra states, and using a same-clock descriptor FIFO. Functional simulation remained correct, but PnR did not close:

```text
Timing: FAIL
Constraint: 125.000 MHz on par_clk_d
Actual Fmax: 97.387 MHz
Setup/Hold violated endpoints: 593 / 0
TNS: -543.449 ns
BSRAM: 5/10
```

The remaining critical paths are no longer the descriptor CDC boundary; they are inside packet replay and capture control, especially RAW replay selected-unit muxing, frame latch control, and free-slot/start-capture logic.

Next architecture direction:

```text
Option A:
  125MHz output micro-engine, simplified so it emits one 16-bit word every cycle.

Option B:
  slower packet/control engine emits packed 32-bit words,
  small 32-bit FIFO,
  125MHz 16-bit output shifter emits two halves.
```

Option A is closer to the existing port protocol. Option B may be easier for GW1N-LV4 timing because it keeps the complicated packet/state control below 125MHz while the 125MHz side becomes a simple FIFO shifter. Either way, 2Gbps must be treated as a hard signoff condition, not a later output-clock tweak.

## Current 2Gbps Signoff Baseline

The current implementation uses Option B and is the active signoff baseline for the 16-bit parallel validation output:

```text
cap_clk / ides_pclk 125 MHz:
  capture and statistics
  4-wide 128-bit raw ring write
  compact block descriptor FIFO write

enc_clk 62.5 MHz:
  packet/control FSM
  up to two 16-bit words emitted per cycle
  RAW16 payload replay emits two adjacent channel words per cycle
  MIX16 raw-channel replay emits two raw channels per cycle
  RLE count/length emitted as a pair
  packed FIFO entry = {count[1:0], high[15:0], low[15:0]}

out_clk / ides_pclk 125 MHz:
  packed FIFO read
  low half then high half output
  par_clk = 125 MHz, par_d[15:0] = 2Gbps stream
```

The shallow async FIFO read side uses a registered `rd_can_read` flag. This intentionally adds a conservative read bubble after consuming an entry, but the bubble is hidden by the second half-word output for normal two-word packed entries. It removes the previous `empty_r -> empty_r` timing feedback path on the 125MHz output side.

Latest verification:

```text
MIX16 selftest: PASS, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff
RAW16 force mode: PASS, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
Final selftest wave directory: wave/la_capture_1g4b_selftest_lq144, VCD/SR/DSL generated
```

Latest Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 128.039 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 62.723 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1876/4608 (41%), Register 1805/3756 (49%), CLS 1665/2304 (73%), BSRAM 4/10, I/O 56/120
```

This closes the validation-port timing target, but it does not yet prove indefinite continuous capture for every compressed stream below 2Gbps. Packet overhead, raw-bank read cycles, and descriptor scan cycles still reduce average drain rate. The next design validation item is a multi-block pressure simulation using low-entropy inputs sized near the 2Gbps output limit; if that fills the raw ring, the packet replay scheduler must be made more parallel before real IDES input bring-up.

The `la_capture_board_test_lq144` top has been revalidated as a lower-speed
board bring-up target. In that design `ides_pclk=50MHz` and `enc_clk=50MHz`, so
the 16-bit output is a 100MB/s PC-logic-analyzer stream. It now simulates and
PnRs cleanly with MIX16 enabled, but it is not the 2Gbps validation-port proof;
use `la_capture_1g4b_selftest_lq144` for the 125MHz/2Gbps downstream target.

## Encoder Replay Timing Margin

The MIX16 raw-tail replay path is now pipelined because the direct dual-word emitter put too much muxing in one `enc_clk` cycle. The old critical path was:

```text
raw_issue_count -> raw_list_ch -> frame_byte(frame0/frame1, ch) -> emit_word1
```

The current replay pipeline splits that into:

```text
E_CH_RAW_SEL64:
  choose up to two raw-channel indexes

E_CH_RAW_SEL32:
  choose the 32-bit group from each 128-bit raw frame

E_CH_RAW_SEL16:
  choose the target byte and emit one/two 16-bit words
```

This preserves the unit-major MIX16 payload contract and avoids reintroducing a BSRAM unit emitter. It improves `enc_clk` timing margin at the cost of raw-tail replay throughput.

Current verification:

```text
MIX16 selftest: PASS, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff
RAW16 force mode: PASS, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
```

Current Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 133.038 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 70.681 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1982/4608 (44%), Register 1949/3756 (52%), CLS 1720/2304 (75%), BSRAM 4/10, I/O 56/120
```

Design implication: this version is better for timing signoff, but it is not a final proof of continuous near-2Gbps compressed-stream drain. The raw-tail pipeline emits at most two raw-channel words every three `enc_clk` cycles. For low-entropy RLE-heavy traffic this is acceptable; for many raw channels it may make the raw ring fill earlier. The next architecture decision should be based on a multi-block pressure simulation, not on single-block packet correctness.

## Multi-Block Pressure Result

The pressure bench `tb_la_encoder_pressure16` directly drives the encoder at the current signoff clocks:

```text
cap_clk = 125 MHz
enc_clk = 62.5 MHz
out_clk = 125 MHz
BLOCK_FRAMES = 64
raw ring slots = 8
```

It can mark `N` channels as nonconstant RAW channels and keeps the rest constant for RLE. This makes the compressed bandwidth easy to reason about.

The pressure test found and fixed a control bug: `start_capture_r` could remain high for two capture cycles, causing `free_count` to be decremented twice for one capture start. `start_capture_cond` now gates on `!start_capture_r`, making the start pulse single-cycle.

Current pressure results:

```text
All RLE, 8-block request:
  PASS, overflow=0, max_used_slots=6

All RLE, 10-block request:
  PASS, overflow=0, max_used_slots=7

All RLE, 12-block request:
  PASS, overflow=0, max_used_slots=8

All RLE, 13-block request:
  overflow=1 at captured block 12

1 RAW channel + 15 RLE channels, 32-block request:
  overflow=1 at captured block 8

Force RAW, 16-block request:
  overflow=1 at captured block 8
```

The important case is all-RLE. It produces:

```text
108 bytes/block * 8 / 512 ns = 1.6875 Gbps
```

This is below the 2Gbps output-port limit, but it still overflows for continuous capture because packet replay consumes too many `enc_clk` cycles per block. The current implementation is timing-clean, not throughput-clean.

Current post-fix PnR:

```text
Timing: PASS
ides_pclk actual Fmax: 131.941 MHz
enc_clk actual Fmax: 75.631 MHz
Setup/Hold violated endpoints: 0 / 0
Resource: Logic 1970/4608 (43%), Register 1949/3756 (52%), CLS 1726/2304 (75%), BSRAM 4/10
```

The next architecture target is reducing all-RLE cycles/block toward the output-limited minimum:

```text
All-RLE packet size = 54 16-bit words
At two words per enc_clk cycle, lower bound = 27 enc_clk cycles/block
Available enc_clk cycles per captured block at 62.5 MHz = 32
```

The current path spends additional cycles on descriptor handling, first-frame readback, payload scan, and RLE sequencing. A final realtime design needs a fast all-RLE/RLE-heavy path, likely by skipping the scan when `const_mask == 16'hffff`, pairing payload length with mask, streaming RLE triples through a two-word sequencer, and possibly storing per-slot first-unit values so RLE replay does not need raw frame readback.

## Proposed Realtime Codec Direction

The current block RLE/MIX design can close timing, but pressure simulation shows that it cannot guarantee continuous capture even when the encoded bit rate is below 2Gbps. The root cause is not the output port; it is encoder work per block. A better small-FPGA direction is to stop replaying per-channel blocks and instead encode the 8-sample channel bytes that naturally appear every `ides_pclk`.

Recommended codec family:

```text
Byte-plane delta/event codec with word-aligned tokens
```

Input view per `pclk`:

```text
16 channels * 8 samples = 16 channel bytes
prev_byte[ch] stored for every channel
chg_mask[ch] = channel_byte[ch] != prev_byte[ch]
```

The output is a 16-bit word stream. The output serializer must be the only stage that determines final throughput:

```text
out_clk = 125 MHz
one 16-bit word/cycle when data is pending
max physical stream = 2Gbps
```

Candidate token set:

```text
RUN:
  no channel byte changed for N pclk groups
  very compact for idle buses and static lines

ONE:
  exactly one channel byte changed
  one 16-bit token can hold channel index and new 8-bit byte
  supports one high-speed channel at exactly one word per pclk group

MASK_SEG:
  a repeated active-channel mask segment
  descriptor: active_mask + group_count
  payload: changed channel bytes packed two per 16-bit word for each group
  supports stable active sets such as one/two clock-like channels efficiently

RAW8 / RAW16 fallback:
  emit uncompressed channel bytes or raw samples when many channels are random
  if this exceeds 2Gbps, capture overflow is expected and reported
```

Why this better matches the product:

```text
All-static:
  RUN tokens only, much smaller than current all-RLE block packet.

One fast channel:
  ONE token or MASK_SEG payload, about 1 word per pclk group = 2Gbps worst case.

Two fast channels with stable active mask:
  MASK_SEG payload packs two bytes per word, about 1 word per pclk group.

Random 16ch:
  falls back to RAW; this exceeds output capacity and should overflow cleanly.
```

Implementation shape:

```text
cap_clk / pclk 125 MHz:
  compute 16 byte comparisons in parallel
  classify chg_mask: zero, onehot, repeated mask, or raw fallback
  push compact descriptors and payload bytes into a small elastic FIFO

out_clk 125 MHz:
  serialize tokens at exactly one 16-bit word per cycle
  no per-channel scan, no raw frame readback, no block-level payload replay FSM

optional BSRAM use:
  1 BSRAM for descriptor/payload FIFO
  existing 4 BSRAM raw ring can be kept for debug/bypass or removed later
```

This design intentionally borrows the engineering lesson from word-aligned bitmap compression: align the compressed format to the machine/output word, keep decode simple, and use RLE only where runs actually occur. It also follows trace-compression practice: domain-specific delta/event coding is preferable to a generic dictionary compressor when hardware cost and deterministic line rate matter.

### Refined 2Gbps codec proposal

The recommended product codec is a byte-plane delta codec with bounded event emission. A working name is `BPD2`, because the 2Gbps validation/CSI stream can carry at most two changed channel bytes per `ides_pclk` group:

```text
ides_pclk = 125 MHz
one pclk group = 16 channel bytes = 16 channels * 8 samples
output = 16-bit word * 125 MHz = 250 MB/s = 2Gbps
physical output limit = 2 changed bytes per pclk group
```

This physical limit is important. If a format emits two payload bytes every pclk, there is no remaining bandwidth for per-group metadata. Therefore exact 2Gbps payload modes need a frame-level descriptor configured before payload starts; otherwise the practical safe limit is slightly below 2Gbps after token overhead.

Primary modes:

```text
RUN:
  no channel byte changed from the previous pclk group.
  Emits a count only when the run closes or reaches max count.

BPD_FIXED_MASK:
  frame header declares active channel mask and group count.
  payload is only channel bytes for that mask, packed two bytes per 16-bit word.
  This is the only mode that can carry exactly two 1GS/s changing channels at the
  2Gbps physical limit, because it has no per-pclk metadata.

BPD_EVENT:
  each non-idle pclk group produces a changed-channel mask and changed bytes.
  Good for sparse edges, control buses, and mixed low/high activity channels.
  The encoder may queue short bursts where more than two bytes change, but the
  long-term word rate must stay below one output word per out_clk.

RAW_ESCAPE:
  uncompressed microblock fallback for debug and diagnosis.
  If the raw escape stream is above 2Gbps, overflow is expected and reported.
```

Draft 16-bit token framing:

```text
Frame header:
  0xF0xx  codec mode, flags, active mask width
  mask words and optional total group count

RUN token:
  0b00nn_nnnn_nnnn_nnnn
  advances N+1 pclk groups with no byte changes

EVENT descriptor:
  0b01cc_mmmm_mmmm_mmmm
  cc = payload byte count class or small group count
  following word(s) contain the changed-channel mask if not implied
  following payload bytes are packed two per 16-bit word

FIXED_MASK payload:
  no per-group token; decoder uses frame active_mask and group count.
  payload byte order is pclk-major, then ascending channel number.

CONTROL/escape:
  0b11xx_xxxx_xxxx_xxxx
  sync, overflow, timestamp, trigger, raw microblock, and future extensions.
```

Capture-side implementation:

```text
125 MHz pclk domain:
  prev_byte[0..15] registers
  16 parallel byte comparators
  chg_mask[15:0]
  zero/onehot/popcount<=2 classifier
  byte packer for the selected changed channels
  small credit counter for descriptor/payload FIFO space

Output domain:
  16-bit FIFO pop, one word per 125 MHz cycle
  no channel scan
  no raw-bank replay
  no first-frame readback
```

Expected resource direction on GW1N-LV4:

```text
logic:
  16 byte comparators, mask classifier, byte picker, token FSM
  target: lower than the current block replay encoder

registers:
  prev_byte state, short payload packer, run/event counters
  target: similar or lower than current encoder

BSRAM:
  1 BSRAM for descriptor/payload elastic FIFO is likely enough for the codec path
  the 4-BSRAM raw ring can be retained only for debug/bypass during bring-up
  product path can remove raw replay once BPD2 is signed off
```

Why this is better than optimizing current MIX16:

```text
Current MIX16:
  capture block first, replay later
  needs descriptor scan, raw readback, per-channel output sequencing
  can close timing but overflows even for all-RLE 1.6875Gbps traffic

BPD2:
  creates compressed words while the pclk data is already present
  each emitted word corresponds directly to useful output bandwidth
  if token word rate <= 1 word/pclk, the 2Gbps output path is the limiting factor
```

Research basis used for this direction:

```text
WAH / EWAH bitmap compression:
  word-aligned literal/fill records trade a little compression ratio for simple
  high-throughput processing.

FPGA trace compression:
  successful real-time trace compressors use local prediction or delta coding,
  then pack only the necessary changed information into fixed-width words.

Engineering LA RLE practice:
  RLE is attractive in FPGA because it can operate at full speed with simple
  state, but it must be applied directly to the streaming observation point.
  Delayed block replay can lose the line-rate property.
```

References reviewed:

```text
FastBit WAH overview:
  https://sdm.lbl.gov/fastbit/compression.html

Variable Word Length Word-Aligned Hybrid Compression:
  https://dbis.cs.tu-dortmund.de/storages/dbis-cs/r/papers/2020/vwlwah/vwlwah-submission.pdf

ZipCPU AXI-stream RLE logic analyzer discussion:
  https://zipcpu.com/blog/2020/08/31/run-length-encoding.html

NOEL-V trace encoder discussion of delta address mode:
  https://odr.chalmers.se/bitstreams/2976e7a8-6460-4186-90dd-c9678e4c9530/download
```

Initial verification plan:

```text
1. Write a Python model for BPD2 and run synthetic LA traces:
   static, one clock, two clocks, SPI/UART-like sparse edges, random 16ch.

2. Implement `la_bpd2_encoder16` as a standalone RTL module:
   input: 16 channel bytes per pclk
   output: credited 16-bit word stream
   no raw ring dependency in the first prototype.

3. Add pressure simulation:
   prove no overflow when generated token stream is <= 1 word/pclk after headers.
   prove clean overflow and final overflow frame when above capacity.

4. Replace the current MIX16 encoder in the self-test top only after the
   standalone pressure bench passes.
```

## BPD2 Prototype Result

The first standalone BPD2 model and RTL prototype have been added:

```text
Python model:
  scripts/model_bpd2_codec.py

RTL:
  src/rtl/la_bpd2_encoder16.v

Testbench and runner:
  sim/tb_la_bpd2_encoder16.v
  scripts/run_bpd2_encoder16_sim.ps1
```

Current RTL scope:

```text
single 125 MHz-style clk domain for first proof
start_frame / in_valid / end_frame streaming interface
16 channel bytes per input group
16-bit token output with out_ready
32-word register token FIFO
multi-write token enqueue, one-word-per-cycle output dequeue
```

Implemented token behavior:

```text
frame header:
  F0B2, mode word, active mask, group count

FIXED_MASK:
  active channel count 0: no payload
  active channel count 1: pack two pclk groups per output word
  active channel count 2: emit one output word per pclk group
  active channel count >2: overflow

EVENT:
  0 changed bytes: accumulate RUN
  1 changed byte: emit one 16-bit ONE token
  2 changed bytes: emit TWO descriptor + one payload word
  >2 changed bytes: overflow in this prototype
```

Model result for 1024 pclk groups:

```text
static_event:       6 words total, ~0.002Gbps payload-equivalent
sparse_event:     146 words total in the Python model
one_fast_event:  1029 words total, 1 word/group payload = 2.000Gbps
one_fast_fixed:   517 words total, 0.5 word/group payload = 1.000Gbps
two_fast_fixed:  1029 words total, 1 word/group payload = 2.000Gbps
two_fast_event:  expected overflow because descriptor+payload is about 4Gbps
random16_event:  expected overflow
```

RTL pressure simulation:

```text
Command:
  powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1 -Vcd

Results:
  PASS static_event, overflow=0, out_words=6, max_fifo=4
  PASS sparse_event, overflow=0, out_words=144, max_fifo=4
  PASS one_fast_event, overflow=0, out_words=1029, max_fifo=4
  PASS one_fast_fixed, overflow=0, out_words=517, max_fifo=4
  PASS two_fast_fixed, overflow=0, out_words=1029, max_fifo=4
  PASS two_fast_event_overflow, overflow=1, max_fifo=32
  PASS random16_event_overflow, overflow=1
  PASS three_fast_fixed_overflow, overflow=1
```

Important interpretation:

```text
two_fast_fixed proves the desired 2Gbps payload case:
  1024 pclk groups produce 1024 payload words.
  Header is emitted before/around capture, and END drains after capture.
  FIFO level stays at 4, so the payload path itself is not accumulating backlog.

two_fast_event intentionally overflows:
  without a frame-level mask, each pclk group needs channel metadata plus payload.
  This is about 2 words/group, or 4Gbps, and cannot satisfy the 2Gbps product limit.
```

Prototype limitations before integration:

```text
1. `RAW_ESCAPE` is not implemented yet; EVENT mode overflows when more than two
   channel bytes change in one pclk group.

2. The token FIFO is a register FIFO for fast exploration. Product integration
   should decide whether to keep a small LUT FIFO or move the elastic buffer to
   BSRAM after PnR.

3. This module is not yet connected to the IDES/IIR/selftest top and has not
   been run through Gowin PnR.

4. Frame start currently assumes the receiver can handle a small header before
   the full-rate payload. This is acceptable for the 2Gbps proof, but the final
   CSI/PARLIO framing must make header timing explicit.
```

The result validates the codec direction: a small line-rate encoder can meet the hard 2Gbps stream rule if the full-rate case is described once at frame level (`FIXED_MASK`) and the per-pclk path only emits payload words.

## BPD2 Fixed-Mask 2Gbps PnR

The first timing-signed BPD2 hardware path is the fixed two-channel hot path:

```text
RTL:
  la_bpd2_fixed2_encoder16

Top:
  la_bpd2_selftest_lq144

Project:
  fpga_la_bpd2_selftest_lq144.gprj

Constraints:
  constraints/la_bpd2_selftest_lq144.cst
  constraints/la_bpd2_selftest_lq144.sdc

Runner:
  scripts/run_gowin_la_bpd2_selftest_lq144.ps1
```

This path implements the `BPD_FIXED_MASK` `popcount(mask)=2` case as a dedicated fast lane:

```text
header:
  F0B2, F101, 0003, group_count

payload:
  one 16-bit word per pclk group
  low byte  = configured fast channel 0
  high byte = configured fast channel 1

end:
  F0E0
```

For the standalone PnR target, the two fast channels are fixed to channel 0 and channel 1. The final product should load these channel indexes from the LA configuration register before frame start, then keep them stable through the frame. If arbitrary channel selection does not meet timing as a 16:1 byte mux, the selected bytes should be pre-registered in the capture stage before entering this fixed2 encoder.

Important implementation decision:

```text
The full generic `la_bpd2_encoder16` remains for functional modeling of RUN/EVENT.
The signed 2Gbps hot path is the dedicated `la_bpd2_fixed2_encoder16`.
```

Why this split is needed:

```text
Generic EVENT/RUN path:
  functionally passes simulation, but keeping it in the 125MHz PnR target
  left timing below 125MHz because of variable token generation and event control.

Fixed2 path:
  no event mask scan
  no RLE/RUN state
  no raw replay
  no token FIFO
  emits exactly one payload word per pclk after the frame header
```

Final verification:

```text
Command:
  powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1

Result:
  PASS tb_la_bpd2_encoder16
  static_event / sparse_event / one_fast_event pass
  two_fast_fixed pass at exactly 1024 payload words for 1024 pclk groups
  two_fast_event/random/three-fixed-channel cases overflow as expected

Command:
  powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_bpd2_selftest_lq144.ps1

Gowin result:
  Device: GW1N-LV4LQ144C6/I5
  Bitstream generation: success
  par_clk_d constraint: 125.000 MHz
  par_clk_d actual Fmax: 130.332 MHz
  Setup/Hold violated endpoints: 0 / 0
  TNS: 0.000 ns
  Resource: Logic 132/4608 (3%), Register 117/3756 (4%), CLS 88/2304 (4%), BSRAM 0
```

Conclusion:

```text
The FPGA can sustain the 2Gbps encoder output requirement for the deterministic
two-fast-channel BPD_FIXED_MASK mode. This should be the first product high-speed
mode to integrate with IDES capture and CSI/PARLIO output.

The generic EVENT/RUN path should not yet be treated as a 125MHz signed product
path. It remains a functional codec prototype and needs either deeper pipelining,
a lower-rate mode, or a separate event-specific output budget.
```

## Tile-Hybrid Encoder Five-Step Prototype

This pass executes the agreed five-step architecture experiment as a separate
verification path, without replacing the timing-signed BPD2 fixed2 hot path.

Implemented steps:

```text
1. 4-BSRAM raw ring plus per-tile descriptors.
2. 4-channel-group RAW fallback replay.
3. Per-channel byte-RLE / constant-run classification.
4. Edge-position RLE generated from raw-ring replay.
5. Dedicated fixed2 high-speed special path.
```

Files:

```text
RTL:
  src/rtl/la_bram_fifo16.v
  src/rtl/la_tile_hybrid_encoder16.v
  src/rtl/la_tile_hybrid_selftest_lq144.v

Simulation:
  sim/tb_la_tile_hybrid_encoder16.v
  scripts/run_tile_hybrid_encoder16_sim.ps1

Gowin target:
  fpga_la_tile_hybrid_selftest_lq144.gprj
  constraints/la_tile_hybrid_selftest_lq144.cst
  constraints/la_tile_hybrid_selftest_lq144.sdc
  scripts/run_gowin_la_tile_hybrid_selftest_lq144.ps1
```

Current tile format is deliberately simple:

```text
capture tile:
  32 pclk groups
  each pclk group = 16 channels * 8 samples = 128 raw bits

raw ring:
  4 parallel BSRAM slices
  one 128-bit raw row per pclk group

descriptor:
  tile sequence
  raw group mask, one bit per 4-channel group
  edge channel mask
  per-channel initial bit and edge count
```

The capture hot path stores raw data and counts per-channel edges. It no longer
stores edge-position arrays during capture; edge positions are regenerated by
the packetizer while replaying the raw ring. This was necessary because both
the dynamic edge-position append and the edge bitmap variant produced large
combinational paths in the 125MHz capture domain.

Simulation result:

```text
Command:
  powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1

Result:
  PASS hybrid_tile words=87 edge_ch4=1 raw_group0=1
  PASS fixed2 words=41
  PASS tb_la_tile_hybrid_encoder16
```

Gowin PnR result for `GW1N-LV4LQ144C6/I5`:

```text
Command:
  powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_tile_hybrid_selftest_lq144.ps1

Bitstream generation: success
Resource:
  Logic    904/4608 (20%)
  Register 458/3756 (13%)
  BSRAM    5/10 (50%)

Timing:
  par_clk_d constraint: 125.000 MHz
  par_clk_d actual Fmax: 68.255 MHz
  Setup/Hold violated endpoints: 272 / 0
  Worst setup slack: about -6.651 ns
```

Conclusion:

```text
The five functional steps are now represented in RTL and simulation, and the
Gowin flow can generate a bitstream. However, this prototype is not timing
closed at 125MHz and must not be treated as a signed 1GS/s * 16ch encoder.

The current timing limit moved from large descriptor storage to two remaining
areas:
  capture-side edge counting from cap_frame into per-channel edge_count
  packetizer raw/edge replay paths into the 16-bit output FIFO

The current descriptor copy also inserts a one-cycle tile boundary bubble.
Final continuous capture needs ping-pong tracker banks or a staged clear/copy
scheme so the next tile can start while the previous descriptor is finalized.
```

Recommended next implementation pass:

```text
1. Pipeline the capture-side edge tracker:
   register sample byte / frame index / last bit first, then popcount and update
   edge_count in the next stage.

2. Pipeline the packetizer:
   register raw-ring read data and edge-scan state before writing the output
   FIFO.

3. Replace the single tracker bank with two tracker banks:
   one bank captures the current tile while the other bank is frozen and copied
   into the descriptor slot.

4. Re-run PnR with all 16 trackers preserved:
   the current selftest lets Gowin sweep unused tracker channels, so final
   product timing may be worse than this report unless every channel is active
   or explicitly kept.
```

Follow-up timing optimization result:

```text
Date: 2026-07-01

Kept changes:
  dual tracker banks, removing the one-cycle tile-boundary capture bubble
  registered output-FIFO credit for the packetizer
  split edge replay mux: raw row -> 32-bit group -> byte
  registered raw replay latch before FIFO payload selection
  edge work mask = channel mask AND nonzero edge count

Tried and reverted:
  shift-mask based edge byte replay, because PnR worsened
  extra edge-start state, because PnR worsened
  three-stage edge-count pop pipeline, because PnR worsened
```

Verification after the follow-up pass:

```text
Simulation:
  powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1
  PASS hybrid_tile words=87 edge_ch4=1 raw_group0=1
  PASS fixed2 words=41
  PASS tb_la_tile_hybrid_encoder16

Gowin PnR:
  powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_tile_hybrid_selftest_lq144.ps1
  Bitstream generation: success
  Logic    1063/4608 (24%)
  Register 715/3756 (20%)
  BSRAM    5/10 (50%)
  CLKDIV   1/6
  rPLL     1/2
```

Final timing for this prototype is improved but still not signed off:

```text
par_clk_d constraint: 125.000 MHz
par_clk_d actual Fmax: 91.259 MHz
Setup/Hold violated endpoints: 280 / 0
TNS: -418.929 ns
Worst setup slack: -2.958 ns
```

The worst remaining paths are still same-clock packet/capture control paths:
`edge_ch` to `raw_rd_addr`, `pkt_state` to `edge_ch` enables, header index to
FIFO payload data, output FIFO level feedback, and tracker edge-count updates.
This confirms that local retiming can improve the prototype, but the tile-hybrid
generic encoder still needs a deeper architectural split before it can be used
as the signed 1GS/s * 16ch path on GW1N-LV4.

## Channel-Tile Raw Storage Direction

The 2-BSRAM, 64-bit-wide, 300MHz raw-bank idea was implemented as a focused
prototype to test whether a narrow high-frequency service clock could reduce
BSRAM use while still storing 16 channels at 1GS/s. Functionally, the layout is
good for encoder replay:

```text
8 pclk groups are accumulated per channel
each channel produces one contiguous 64-bit row
row address = {chunk_id, channel_id}
encoder can replay one channel row as 8 consecutive bytes
```

The prototype passed simulation, including the added SDPX9B pipeline-read
latency. The measured Gowin result, however, is not usable as a signed storage
architecture:

```text
Target: GW1N-LV4LQ144C6/I5
Raw RAM: 2 * SDPX9B, 64-bit wide
ram_clk constraint: 300.030 MHz
ram_clk actual Fmax after READ_MODE=1: 132.190 MHz
Setup violated endpoints: 629
```

The key lesson is that BSRAM bandwidth alone is not enough. At 300MHz the local
fabric around the RAM must also meet 3.33ns: snapshot slot selection, channel
muxing, write pipe control, address/data staging, and readback bookkeeping all
become timing-critical. Even after enabling the SDPX9B output pipeline register,
the 300MHz domain is still dominated by these small but wide control/mux paths.

Follow-up microtests clarified the boundary:

```text
2-BSRAM write-only microtest:
  Logic/Register/BSRAM: 2 / 9 / 2
  ram_clk constraint/actual: 300.030 / 304.620 MHz
  setup/hold violations: 0 / 0
  worst setup slack: +0.050 ns

2-BSRAM read-register microtest:
  Logic/Register/BSRAM: 3 / 17 / 2
  ram_clk constraint/actual: 300.030 / 255.615 MHz
  setup/hold violations: 6 / 0
```

This means the resource/congestion explanation is too weak by itself. A
near-primitive write-only BSRAM path can close at 300MHz on GW1N-LV4LQ144C6/I5,
but with only about 50ps setup margin. As soon as the path becomes useful enough
to read into fabric registers and sequence addresses, the timing falls below
300MHz. Therefore the problem is the 300MHz architectural service loop around
the RAM, not the raw BSRAM bitcell capability and not overall LUT/FF capacity.

The first signed storage direction should therefore prefer lower-frequency,
wider banks:

```text
use 4 * SDPX9B as a 128-bit pclk-domain raw bank
keep capture/statistics in the 125MHz pclk domain
store channel-major or channel-pair rows without a 300MHz service clock
run encoder/output on a separate clock only after the raw-bank boundary
```

This costs two more BSRAM than the 64-bit/300MHz branch, but it is much closer
to the earlier RAW-only result that already closed timing with a 128-bit
pclk-domain memory. The 2-BSRAM/300MHz branch should stay documented as a
rejected prototype unless a later floorplanned primitive-level implementation
shows a materially different result. Such a retry would need fixed BSRAM
placement, minimal 300MHz control, registered read data, and a slower registered
boundary to the encoder; it should not be treated as the default product path.

## Channel-Tile64 4-BSRAM Bank128 Result

The accepted storage direction for contiguous channel replay is now the
4-BSRAM 128-bit pclk-domain bank:

```text
capture pclk 125MHz
  -> channel_major[16 x 8-bit]
  -> collect 8 pclk groups
  -> build 8 rows, each row = two adjacent channels x 8 bytes = 128 bits
  -> write one 128-bit row per pclk into four SDPX9B blocks
  -> replay one row as two contiguous 64-bit channel streams
```

The first 4-BSRAM implementation used `snap0/snap1` and selected rows through a
wide `wr_slot/wr_pair` mux. It simulated, but failed timing at 125MHz because
`wr_slot/wr_pair` directly selected `ram_wr_data`.

The timing-clean shape is a streaming queue:

```text
active_pair[0..7] accumulates the open tile
wr_queue[0..7] is loaded when the tile closes
writer emits wr_queue[0] and shifts one row per pclk
```

Measured on `GW1N-4B / GW1N-LV4LQ144C6/I5`:

```text
unit simulation:
  PASS tb_la_channel_tile64_bank128 chunks=12 pairs=96 crc=0000 committed=12

queue-based selftest PnR, capture tied on:
  setup/hold violated endpoints: 0 / 0
  par_clk_d constraint/actual:   125.000 / 142.891 MHz
  resource: Logic 453/4608, Register 713/3756, BSRAM 4/10, rPLL 1/2
```

Dynamic start/stop control must not fan into the wide queue update path. A
selftest version with warmup/capture gating feeding `wr_queue` failed at about
109.869MHz. Product capture enable should therefore be registered at a narrow
tile-boundary controller, while the row-update datapath remains a fixed
line-rate pipeline.

The 128-bit replay row must not be treated as a final output packet buffer. It
is only the physical raw-bank read unit:

```text
row[63:0]    = even channel, 8 contiguous bytes
row[127:64]  = odd channel,  8 contiguous bytes
```

The packet/encoder side should stage at most one 64-bit channel unit before it
knows the packet decision for that channel. The current prototype implements
this as `la_row128_channel_stage64`:

```text
row128 + active_mask
  -> emit selected 64-bit channel unit
  -> if both halves are selected, hold the second half in one 64-bit pending reg
  -> if only one half is selected, drop the unused half
```

This keeps the packet staging small. If later timing or register pressure makes
the pending half unattractive, the replay scheduler can instead read the row
again at a higher encoder clock and always discard the unused half. That trades
read bandwidth for fewer staging registers. With half-row discard, the effective
raw replay bandwidth is one 64-bit channel unit per encoder cycle, so 250MHz is
exactly 16Gbps and 300MHz gives 19.2Gbps. Those numbers are only replay-side
capacity; the final output path must still assert overflow when compressed
payload exceeds the transport/FIFO budget.

Because the raw bank has read latency, `rd_ready` on `la_channel_tile64_bank128`
is an issue-credit signal. It must not be wired directly to
`la_row128_channel_stage64.row_ready` unless an outstanding-read counter or a
small row FIFO is inserted between them.

## Low-Speed Encoder FIFO Dump Target

For the first real board validation with a 16-channel external logic analyzer,
the high-bandwidth parallel debug port was replaced by a low-speed 8-bit dump of
the encoder output FIFO. The goal is to verify the downstream digital path, not
to prove final transport bandwidth:

```text
1GS/s-equivalent counter source
  -> sample-major to channel-major
  -> IIR glitch filter
  -> RAW/MIX16 encoder
  -> encoder output FIFO
  -> one extra 512x16 BSRAM FIFO
  -> 8-bit source-synchronous debug port
```

The debug TX serializes each 16-bit encoder word as low byte then high byte.
The first version dropped every second word because the generated strobe/data
phase and FIFO read path were too direct. The fix was to make the TX a small
state machine with explicit data setup before `par_clk` rises, and to add a
registered load stage between BSRAM read data and `par_d`.

The current debug FIFO is a one-slot-empty BSRAM ring. It has 511 usable
16-bit words, and `fifo_level` is real only under `SIM`; synthesis sees a
constant debug level so the occupancy counter does not become a 125MHz timing
path.

Functional simulation now passes both encoder modes:

```text
MIX mode:
  byte_count=398
  packets=1 raw=0 mix=1
  first_sample=0x0000 last_sample=0x01ff samples=512

Force RAW mode:
  byte_count=1034
  packets=1 raw=1 mix=0
  first_sample=0x0000 last_sample=0x01ff samples=512
```

The Gowin implementation target `la_capture_1g4b_parlio_fifo_lq144` closes
timing on the actual `GW1N-4B / GW1N-LV4LQ144C6/I5` target:

```text
target:       GW1N-4B / GW1N-LV4LQ144C6/I5
setup/hold:   0 / 0 violated endpoints
ides_pclk:    125.000 MHz constraint, 128.727 MHz actual
enc_clk:      62.500 MHz constraint, 78.476 MHz actual
resource:     Logic 2089/4608, Register 2035/3756, BSRAM 5/10
```

This image should be used for the next board step: capture `par_clk`,
`par_valid`, `par_d[7:0]`, and the status pins with the PC logic analyzer, then
decode the byte stream against the generated DSView reference files in
`wave/la_capture_1g4b_parlio_fifo_lq144`.

## Bank128 Replay To Channel-Major Packet Prototype

The bank128 replay experiment adds a read scheduler between
`la_channel_tile64_bank128` and a packet writer:

```text
la_channel_tile64_bank128
  -> issue-credit read interface with rd_issued feedback
  -> la_bank128_replay_stage64
       outstanding read counter
       active_mask capture FIFO
       small row FIFO
       la_row128_channel_stage64
  -> la_cm64_packet16
```

`rd_ready` is now a read-issue credit, and `rd_issued` tells the scheduler when
the bank accepted an issue. The stage module pairs each returned 128-bit row
with the active channel mask that was present when the read was issued.

The packet prototype intentionally uses a new channel-major container instead
of the older RAW/MIX16 unit-major payload order:

```text
magic       0xba64
seq         16 bits
raw_mask    16 bits
chunks      16 bits
total_units 16 bits
payload     chunk-major, active channels ascending, 64-bit/channel unit
```

Keeping the old RAW/MIX16 unit-major raw payload would require caching several
channels from the same chunk before packet emission. That conflicts with the
current "stage at most one channel unit" direction. The CM64 format is therefore
only a replay/packet validation prototype; it has not replaced the stable
RAW/MIX16 debug FIFO path.

Functional checks pass:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bank128_replay_stage64_sim.ps1
PASS tb_la_bank128_replay_stage64 chunks=12 emitted=108 mask=b5a3 row_level=0 outstanding=0 crc=0000

powershell -ExecutionPolicy Bypass -File scripts\run_bank128_replay_packet16_sim.ps1
PASS tb_la_bank128_replay_packet16 chunks=8 active=9 words=293
```

The 125MHz LQ144 packet selftest still does not close timing after two targeted
attempts:

```text
target:       GW1N-4B / GW1N-LV4LQ144C6/I5
constraint:   par_clk_d 125.000 MHz
final Fmax:   87.863 MHz
setup/hold:   1288 / 0 violated endpoints
worst slack:  -3.381 ns
resource:     Logic 1025/4608, Register 1637/3756, BSRAM 4/10
worst family: replay/stage_row_valid -> stage_load/control -> row_data_mem update
```

The first focused fix split `la_row128_channel_stage64` so
`row_pair/active_mask` no longer directly select `emit_data`; that run still
failed with 1103 setup endpoints and 92.256MHz Fmax. The second fix changed the
4-entry row FIFO from pointer read to shift-register read slot0. It kept
simulation correct, but worsened final PnR because the stage-load control still
fans into wide row-data updates.

Current conclusion: the bank128 storage structure remains valid, but this
specific replay scheduler is not a timing-clean 125MHz architecture on
GW1N-4B. The next replay direction should remove wide data movement from
`stage_load` control entirely: predecode read schedule one cycle earlier, use a
fixed registered BSRAM-return-to-packet pipeline, and let backpressure stop
issuing new bank reads instead of shifting or rewriting a 128-bit row FIFO.

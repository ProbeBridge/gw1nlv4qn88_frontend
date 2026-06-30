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
  -> 64-frame ping-pong raw buffer
  -> RAW/RLE mix encoder
  -> 8-bit strobed parallel output
```

`test_mode=1` bypasses the IDES8 output with a pclk-domain 16-bit counter pattern. This verifies the ping-pong buffer, block encoder, packet framing, output strobe, and PC-side decode before depending on external LA input signal quality. `test_mode=0` selects the real IDES8 sample output.

The board-test packet format is byte oriented:

```text
55 aa 4c
type       00 RAW, 02 RLE
seq_lo
seq_hi
frame_count
flags
payload_len_lo
payload_len_hi
payload
```

The current RLE payload uses 3-byte records:

```text
channel[3:0]
run_len
value
```

For board-test stability, `test_mode=1` pauses capture between blocks while the encoder drains. This is intentional and does not prove continuous full-rate streaming. Continuous capture needs a faster encoder front end, record FIFO/staging, or a wider/faster transport.

Current LQ144 PnR result at the 400 Msps nominal sample target:

```text
IDES fclk: 200 MHz
IDES pclk: 50 MHz
Setup violations: 0
Hold violations: 0
ides_pclk Fmax: 61.553 MHz
BSRAM: 8/10
IOLOGIC: 16 IDES8
```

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

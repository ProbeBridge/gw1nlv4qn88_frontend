# CH128 whole-block RLE/RAW statistics plan

## Reference

This plan follows:

```text
G:\agent_test_project\rle_test\reports\2026-07-03_channel_block_rle_raw_eval.md
```

The selected FPGA path is:

```text
CH128_WHOLE_BLOCK_SELECT_RLE_RAW
```

Meaning:

- Each channel block is 128 bytes.
- One decision is made for the whole 128-byte channel block.
- There is no token-level RAW/RLE switching inside the block.
- If a channel's RLE payload is strictly smaller than RAW, emit that whole
  channel block as RLE; otherwise emit that whole channel block as RAW.

## Input Stream

`sm128_to_cm128_tile8` emits one row per clock:

```text
cm_data = {odd_channel[63:0], even_channel[63:0]}
cm_row  = 0..7, mapping to ch0/1, ch2/3, ... ch14/15
```

Each 64-bit channel word contains 8 consecutive bytes for that channel.

Therefore:

```text
1 tile from sm128_to_cm128_tile8 = 8 bytes/channel
16 tiles                         = 128 bytes/channel
1 CH128 block                    = 16 tiles x 8 rows/tile = 128 row clocks
```

The statistics module consumes this stream without backpressure.

## Proposed Module

```verilog
module hb_ch128_rle_raw_stats #(
    parameter integer BLOCK_TILES = 16,   // 16 tiles x 8 B = 128 B/ch
    parameter         ENABLE_SYNC_CHECK = 1'b0
) (
    input  wire         clk,
    input  wire         reset,

    input  wire         in_valid,
    input  wire         in_tile_start,
    input  wire [2:0]   in_row,
    input  wire [127:0] in_data,

    output reg          stat_valid,
    output reg  [15:0]  stat_mode_map,
    output reg          stat_sync_error
);
```

`stat_mode_map[ch]` follows the report:

```text
1 = RLE
0 = RAW
```

This internal interface only emits `stat_mode_map`.

`payload_len` is not required here. The decoded block length is fixed at:

```text
16 channels x 128 bytes/channel
```

The encoded byte count is variable when RLE is selected, but the encoder can
count emitted bytes if a later packet layer needs a length. The decoder can
parse each RLE channel by accumulating decoded bytes until it reconstructs
128 bytes.

`frame_id` is not required if the raw block ring and the mode-map FIFO are
consumed strictly in order. The encoder owns the block read pointer and pops one
mode map per raw block.

`magic` belongs to an external packet/file header, not to the internal
statistics-to-encoder interface. If a later packetizer uses the report's
8-byte header, it should generate:

```text
uint16 magic       = 0x524D
uint16 frame_id
uint16 mode_map
uint16 payload_len
```

## Per-Channel Statistics

For each channel, keep:

```text
run_count[ch]   number of byte-runs in the current 128B channel block
last_byte[ch]   last byte seen for cross-row continuity
```

For each incoming 64-bit channel half:

```text
b0..b7 = chronological bytes
internal_changes = (b1!=b0) + ... + (b7!=b6)
boundary_run     = first segment of block ? 1 : (b0 != last_byte[ch])
run_inc          = boundary_run + internal_changes
run_count[ch]   += run_inc
last_byte[ch]    = b7
```

For block size 128B, the maximum RLE records per channel is 128, so an 8-bit
run counter is sufficient. Use 9 bits internally if we later enable 256B mode.

## Decision Rule

At the end of 16 tiles:

```text
raw_size[ch] = 128
rle_size[ch] = run_count[ch] * 2

if rle_size[ch] < raw_size[ch]:
    mode_map[ch] = 1
    selected_size[ch] = rle_size[ch]
else:
    mode_map[ch] = 0
    selected_size[ch] = raw_size[ch]
```

This intentionally matches the report's strict rule:

```text
if rle_size >= current_channel_block_size, emit RAW
```

## Pipeline

The hot input path must consume one row per clock at 125MHz:

```text
125MHz x 128bit/clk = 16Gb/s
```

The implemented pipeline keeps that throughput and adds fixed latency:

```text
SI  register incoming row/data/tile sideband
S0  select the row-pair state for this row
S1  compare adjacent bytes and register a 7-bit change mask
S2  popcount the registered change mask
S3  add run_count + popcount + boundary_run
S4  write back the row-pair state and update/output mode_map
```

The state is stored as flattened FF vectors, not arrays, to avoid Gowin
inferring tiny RAM/BSRAM structures on the hot path:

```text
run_even_vec[8:0],   run_odd_vec[8:0]     row0, ch0/ch1
run_even_vec[17:9],  run_odd_vec[17:9]    row1, ch2/ch3
...
run_even_vec[71:63], run_odd_vec[71:63]   row7, ch14/ch15
```

Pipeline latency is below the eight row clocks between repeated visits to the
same row-pair, so updated state is written back before that row appears again.

During the final tile of a block, each row writes its two decision bits into
`mode_map_work`. On the final row, the module emits `stat_valid` with the
complete `stat_mode_map`. There is no separate snapshot array and no payload
length calculation in this module.

## Synchronization

The input stream should be strict:

```text
row sequence per tile: 0,1,2,3,4,5,6,7
in_tile_start only when row == 0
```

The module should track an expected row counter. On mismatch:

```text
stat_sync_error <= 1
```

`stat_sync_error` is a bring-up/debug signal for catching integration bugs:
missing rows, duplicated rows, or broken `tile_start`. It is not required for
normal compression. Keep it disabled by default unless debugging:

```verilog
parameter ENABLE_SYNC_CHECK = 1'b0;
```

The previous PR test showed that row-order debug logic can become the reported
worst path even when the data path is clean.

## Relationship To Encoder

This module does not emit compressed data. It emits one decision word per CH128
block:

```text
mode_map
```

The encoder later reads the next raw CH128 block from storage in channel order:

```text
ch0 block, ch1 block, ... ch15 block
```

For each channel:

- If `mode_map[ch] == 0`, output 128 raw bytes.
- If `mode_map[ch] == 1`, replay the 128 bytes and emit 2-byte RLE records:

```text
uint8 run_len_minus_1
uint8 value
```

The encoder can recompute run records while reading raw data. The statistics
module only decides whether each channel should use RLE or RAW.

## Later Options

The report also evaluated 64B/192B/256B blocks. Most datasets prefer 256B, but
CH128 is the recommended low-cost product mode. Keep `BLOCK_TILES` as a
parameter so the same RTL can be stress-tested for:

```text
64B  = 8 tiles
128B = 16 tiles
192B = 24 tiles
256B = 32 tiles
```

First implementation target:

```text
BLOCK_TILES = 16
full blocks only
no partial flush
no backpressure
125MHz PR clean pass on GW1N-LV9LQ144
125MHz x 128bit/clk = 16Gb/s row-processing capacity
```

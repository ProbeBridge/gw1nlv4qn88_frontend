# E3 Streaming Capture Contract

This document defines the host-side contract for an E3 stream with up to eight
channels. It is intentionally separate from the RTL design notes so parser and
FPGA changes can be reviewed independently. The current GW1N-LV4 product
profile implements channels 0..3 only: its legal channel mask is `0x01` through
`0x0f`, it emits only group 0, and the product configuration rejects
`channel_enable` bits above `0x0f`. The manifest has no separate mask for
implemented channels. Group 1 remains reserved for a later GW1N-9 implementation.

## Frame layout

All FIFO words are 32-bit and are serialized little-endian on the host byte
stream.

```
W0 = {8'hf7, trigger_block, source_synthetic, group[1:0],
      channel_mask[3:0], block_id[15:0]}
W1 = {8'he3, rle_mask[3:0], slot[1:0], frame_words[7:0],
      payload_bytes[9:0]}
W2 = {size_ch3, size_ch2, size_ch1, size_ch0}
```

An 8-channel sample block contains the enabled group frames in ascending group
order. With all channels enabled, group 0 (channels 0..3) is followed by group
1 (channels 4..7); a group with no enabled channels is absent. `slot` must equal
`block_id[1:0]`. Each enabled channel expands to exactly 128 channel-major
bytes, or 1024 chronological samples. Bit 0 of each byte is earliest in time.

`W0[23]` is `trigger_block`. Both group frames for a block must carry the same
value. A disagreement is a capture error, not a parser hint.

## Channel payloads

Enabled channels appear in ascending local-channel order and each stored
payload starts on a 32-bit boundary. `payload_bytes` excludes alignment bytes;
`frame_words` includes them. All alignment bytes must be zero.

RAW has size 128. RLE consists of 16-bit little-endian tokens:

```
token[7:0]  = run_length - 1
token[15:8] = byte value
```

The low token is encountered first in a FIFO word. RLE size is an even value
from 2 through 126 bytes, adjacent tokens cannot repeat the same value, and
the expansion must be exactly 128 bytes. The current encoder policy selects
RLE for at most 63 runs and RAW for 64 or more runs.

## Streaming parser

The parser accepts arbitrary byte chunks; a header, word, token, or payload
may cross any chunk boundary. It carries incomplete data internally. It seeks
the paired W0/W1 tags and validates W2-derived length fields before accepting
a candidate, so transport noise and false tag bytes can be skipped without
losing the next valid frame. Resynchronization diagnostics retain byte offsets
and reasons for later transport analysis.

Strict mode is the default for direct FIFO captures. A recognizable partial
frame at end of stream is a truncation error, the first frame must be the first
enabled group, and the last block must contain its complete enabled-group set.

Cut-tolerant mode is explicit and is intended for a P4 ring whose physical
start and end can fall inside E3. It may discard only the suffix of one leading
incomplete enabled-group set while seeking the first enabled group from the
frozen channel mask. That prefix must have valid masks/slots/source and be
block-contiguous with the first retained complete group set. After this lock,
every middle group and block ID remains strict; a gap is never converted into a
boundary diagnostic. At the physical tail, a recognizable partial E3 frame or
a final incomplete group set is discarded and reported in session diagnostics.
Earlier complete blocks, including a complete marked trigger block, remain
available for trigger localization.

## Session contract

The following values are frozen before capture bytes are interpreted:

- trigger mode: off, level, rise, or fall
- trigger mask and value
- 8-bit channel enable mask
- sample rate in hertz

Frames are then checked for exact group order, channel masks, source, slot,
and modulo-65536 block order. Only complete enabled-group sets become sample
blocks. The decoder rejects a missing session configuration and mismatched
group trigger flags.

For trigger localization, the decoder scans only the marked block using the
frozen mask/value. Level chooses the first matching sample. Rise chooses the
first false-to-true aggregate match and fall chooses the first true-to-false
aggregate match. At sample offset 0, edge modes use sample 1023 of the previous
retained block. Therefore an edge-marked first block without its predecessor
cannot be located exactly and is reported as not found. Block-id wrap from
`0xffff` to `0x0000` is contiguous.

An FPGA ARM command is pending until the next complete 1024-sample source-block
boundary. The armed status becomes visible only when that boundary is accepted.
Consequently, a marked block contains no samples captured before ARM became
active, and the host's first matching event in that block is the event that
caused the FPGA trigger.

The golden tests cover level/rise/fall at offsets 0, 7, 8, and 1023, mixed
RAW/RLE channels, one-byte and irregular chunks, resynchronization, block-id
wrap, mismatched group flags, missing config, strict truncation, cut boundaries,
middle discontinuity rejection, and a marked block with no matching event.

## PRLB transport profile

E3 remains an FPGA-to-host word stream. The ESP32-P4 does not need to parse E3
headers, RAW, RLE, groups, or trigger offsets. It only preserves CSI transport
frame boundaries, wraps one to four complete frames in PRLB, and sends those
blocks over the existing two USB IN endpoints.

The existing PRLB envelope is reused without changing its 64-byte size or the
65024-byte physical block allocation. Integer fields are little-endian:

| Offset | Size | Existing field | `CSI_E3_WORD_STREAM` interpretation |
|---:|---:|---|---|
| 0 | 4 | magic | `0x424c5250` (`PRLB`) |
| 4 | 2 | version | container version; initially 1 |
| 6 | 2 | header bytes | 64 |
| 8 | 4 | flags | common FINAL/STOP/WRAP plus profile flags below |
| 12 | 4 | mode | `CSI_E3_WORD_STREAM`; proposed next free value 3 |
| 16 | 8 | PRLB sequence | global block sequence, independent of endpoint |
| 24 | 4 | block index | physical PSRAM slot; never used for ordering |
| 28 | 4 | block bytes | 65024 capacity |
| 32 | 4 | payload bytes | bytes actually transmitted after the header |
| 36 | 4 | frame count | complete 15360-byte CSI transport frames, 1..4 |
| 40 | 4 | sample rate | frozen session sample rate echo |
| 44 | 4 | channel mask | frozen session channel-enable echo |
| 48 | 8 | bytes observed | first CSI transport generation in this block |
| 56 | 4 | raw bytes encoded low | IEEE CRC-32 of the exact PRLB payload |
| 60 | 4 | raw bytes encoded high | IEEE CRC-32 of header bytes 0..59 |

Offsets 48..63 are mode-specific. They retain their legacy cumulative-counter
meaning for PRLE modes 0..2. A generic envelope reader may parse either mode,
but it must dispatch on `mode` before interpreting those fields or the payload.
Existing PRLE pair-frame decoders must reject mode 3 rather than trying to
decode E3 bytes as PRLE. This is the explicit backward-compatibility boundary.

CRC-32 means the reflected IEEE polynomial used by Ethernet/zlib. The initial
value is `0xffffffff` and the final value is XORed with `0xffffffff`. Payload
CRC covers exactly `payload_bytes`, including an optional manifest prefix and
excluding unused PSRAM tail bytes. Header CRC covers bytes 0 through 59, which
includes payload CRC but excludes the header CRC field itself. Current legacy
PRLB modes have no container checksum; CRC is mandatory only for mode 3.

The existing low flag bits keep their meanings:

```
bit 0 FINAL
bit 1 STOP
bit 2 WRAP
bit 8 SESSION_START
bit 9 SESSION_END
bit 10 HAS_MANIFEST
bit 11 DATA_INVALID
```

Unknown flag bits are ignored by an envelope-only forwarder and rejected or
reported by a strict mode-3 host decoder.

The first block carries SESSION_START and HAS_MANIFEST together; no later block
may carry either flag. The final block carries FINAL, STOP, and SESSION_END
together; non-final blocks carry none of those three flags. DATA_INVALID makes
the complete session unusable. WRAP is set only on a non-first block whose
`block index` is zero after the physical PSRAM slot sequence wraps.

### Payload packing

Without a manifest, mode-3 payload is the direct concatenation of `frame_count`
complete CSI transport frames. Therefore:

```
payload_bytes = frame_count * 15360
frame_count   = 1..4
payload_bytes = 15360, 30720, 46080, or 61440
```

Four frames consume 61440 of the available 64960 payload bytes. A CSI frame is
never split across PRLB blocks. The P4 obtains the frame count and first
generation from its CSI capture-ring descriptors; it does not inspect E3.

`first_transport_generation` must advance by the previous block's frame count
after PRLB blocks are sorted by sequence. This check catches a dropped CSI
transport frame independently of E3 block-id checks.

### Session manifest

The recommended initial implementation puts one fixed 128-byte manifest before
the CSI frames in the first payload and sets SESSION_START plus HAS_MANIFEST.
The payload still fits four transport frames: 128 + 61440 = 61568 bytes. The
manifest is not an E3 frame and is removed by the host before bytes are passed
to `E3StreamParser`.

The manifest byte layout is little-endian:

| Offset | Size | Field |
|---:|---:|---|
| 0 | 4 | ASCII `E3SM` |
| 4 | 2 | manifest version, initially 1 |
| 6 | 2 | manifest bytes, initially 128 |
| 8 | 8 | session id |
| 16 | 1 | trigger mode: 0 off, 1 level, 2 rise, 3 fall |
| 17 | 1 | channel count, currently 8 |
| 18 | 2 | manifest flags |
| 20 | 2 | trigger mask |
| 22 | 2 | trigger value |
| 24 | 2 | channel enable |
| 26 | 2 | reserved, zero |
| 28 | 4 | sample rate in hertz |
| 32 | 2 | samples per E3 block, 1024 |
| 34 | 2 | CSI transport frame bytes, 15360 |
| 36 | 4 | ring capacity in CSI frames |
| 40 | 4 | configured pre-trigger frames |
| 44 | 4 | configured prefill frames |
| 48 | 4 | configured post-trigger frames |
| 52 | 4 | configured stop-guard frames |
| 56 | 4 | retained frame count |
| 60 | 4 | capture-ring state flags |
| 64 | 8 | retained first generation, inclusive |
| 72 | 8 | IRQ completed generation, exclusive |
| 80 | 8 | stop generation, exclusive |
| 88 | 4 | CSI lane rate in bits/second per lane |
| 92 | 4 | CSI protocol/receiver error count |
| 96 | 4 | VDMA error count |
| 100 | 4 | dropped CSI frame count |
| 104 | 4 | USB submission/completion error count |
| 108 | 8 | CSI completed frame count at snapshot |
| 116 | 8 | first PRLB sequence for this session |
| 124 | 4 | IEEE CRC-32 of manifest bytes 0..123 |

Manifest flags are:

```
bit 0 TRIGGER_SEEN
bit 1 STOP_TARGET_REACHED
bit 2 MISSING_PRE
bit 3 INCOMPLETE_POST
bit 4 HISTORY_OVERFLOW
bit 5 DATA_INVALID
```

Capture-ring state flags preserve the producer diagnostics at export time:
capacity shortfall, early trigger, multiple IRQ, stop race, history gap, bad
completion, invalid frame, and generation overflow occupy bits 0 through 7.
The four error counters are session snapshots; the producer must saturate them
rather than silently wrap.

`retained_first_generation` and `retained_frame_count` define the exported ring
range. `irq_completed_generation` is the exclusive generation boundary already
complete when the first IRQ was observed. `stop_generation_exclusive` is the
requested exclusive stop boundary. Trigger generation fields are interpreted
only when TRIGGER_SEEN is set; zero is otherwise not assumed to mean generation
zero. Ring capacity, pre/prefill/post/guard values, retained range, coarse
trigger result, and error counters are authoritative manifest data. A host must
not reconstruct them from UI state, PRLB block index, or first-block position.

`payload_bytes = 128 + frame_count * 15360` when HAS_MANIFEST is set. The PRLB
payload CRC includes the manifest. The first data block always carries
SESSION_START and HAS_MANIFEST. An out-of-band session-control response may
return an identical copy for diagnostics, but it does not remove the in-band
manifest or change the first PRLB payload. The manifest, rather than per-frame
E3 parsing on P4, freezes trigger mode/mask/value, channel enable, and sample
rate for host-side trigger localization. The executable pack/unpack helper
validates all fixed constants and the CRC before exposing any field.

### Two-endpoint ordering

Each USB endpoint has independent byte carry and PRLB magic resynchronization.
A block must be completed within the carry buffer for the endpoint on which its
header arrived. Completion order across endpoints 0x85 and 0x86 is not stream
order. After CRC validation, blocks from both endpoints are merged by the
64-bit PRLB sequence, then checked for duplicates and gaps. Only then are the
optional manifest and CSI frame boundaries removed and the resulting bytes fed
chronologically to the pure E3 streaming parser.

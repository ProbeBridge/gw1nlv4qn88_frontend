# R800/R640 Direct Pipeline Validation

Date: 2026-07-07

Scope: isolated verification tree
`integration/r800_r640_full_pipeline_verify_20260707`, following
`docs/r800_r640_pipeline_design_2026-07-07_185517.md`.

## Implemented Integration

- 4x physical 4-channel collector groups.
- Per-channel raw block ring layout:
  `addr[8:0] = {local_ch[1:0], slot[1:0], u32_idx[4:0]}`.
- 128-byte channel blocks, 4 slots per channel.
- Per-channel run-count statistics during collector write.
- Descriptor provides channel, sequence, slot, mode, run_count, payload_u32,
  and valid payload byte count.
- RLE token format is u16 `{value[7:0], len_minus1[7:0]}`.
- Two u16 RLE tokens are packed into one u32 payload entry.
- Two direct 8-channel encoders:
  - encoder0 handles ch0..ch7.
  - encoder1 handles ch8..ch15.
- Encoder respects channel enable masks and skips disabled channels.
- Encoder writes header before payload directly to an independent frame FIFO.
- CSI arbiter probe reads either frame FIFO independently and uses the valid
  byte count from the frame header.
- Overflow path probe covers almost-full, capture stop request, FIFO drain wait,
  and an error frame using the normal header format with error frame type.

## Functional Simulation Results

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_hb_r800_r640_direct_pipeline_sim.ps1
```

Result:

```text
PASS tb_hb_r800_r640_direct_pipeline frames=14 raw=4 rle=10 packets=14
```

Validated checks:

- Four collector groups each committed one 128-byte/channel block.
- No collector overflow in the normal path.
- encoder0 produced 8 channel frames.
- encoder1 produced 6 channel frames and skipped 2 disabled channels.
- Total encoded frames: 14.
- RAW frames: 4.
- RLE frames: 10.
- CSI arbiter emitted 14 packets without requiring both FIFOs to be non-empty.
- Odd RLE token count uses valid byte count, not rounded u32 storage length.
- ch1 multi-run RLE token packing was checked:
  - first payload u32: `32'h221f211f`
  - second payload u32: `32'h241f231f`
- Overflow/error probe emitted one 2-u32 error frame after drain.

## Baseline Snapshot Simulations

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_local_baseline_sims.ps1
```

Result:

```text
PASS tb_hb_r800_r640_prediv8_frontend status=4f active=80000/64000 anchors=00
PASS tb_hb_ch128_rle_raw_stats blocks=4 last_map=fffd
PASS tb_hb_stat16_stage_encoder
PASS tb_csi2_la_packetizer
PASS ... csi2_la_packetizer_words.csv: 78 CSI-2 bytes match expected packet
```

These baseline sims are kept only as reference coverage for copied source files.
The old stage-buffer/const-only encoder variants are not the final direct path.

## Gowin LV4 PR Results

PR top:

```text
hb_r800_r640_direct_pipeline_pr_top
```

The PR top is an internal timing/resource probe for:

```text
collector -> per-channel raw ring -> 2x encoder -> 2x frame FIFO -> CSI arbiter
```

Important: this PR top uses a same-clock one-entry descriptor/release buffer
(`SYNC_FIFOS=2`) to reduce placement pressure. The functional testbench still
validates the default async descriptor/release FIFO path. Do not treat the PR
top buffer mode as the final CDC product structure.

130 MHz command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_hb_r800_r640_direct_pipeline_pr_lv4.ps1 -TargetMHz 130
```

Result:

```text
Placement and routing completed
Bitstream generation completed
Direct pipeline PR timing failed: required >= 130MHz, got 71.647MHz
```

70 MHz command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_hb_r800_r640_direct_pipeline_pr_lv4.ps1 -TargetMHz 70
```

Result:

```text
Placement and routing completed
Bitstream generation completed
Direct pipeline PR timing passed: required >= 70MHz, got 73.935MHz
```

Resource summary from the 130 MHz PR report:

```text
Logic    3702/4608  81%
Register 2865/3756  77%
CLS      2174/2304  95%
BSRAM    6/10       60%
```

Earlier PR attempts:

- Full async descriptor/release FIFOs exceeded placement/resource pressure.
- Smaller async descriptor/release FIFOs synthesized but failed placement with
  114 unplaced registers.
- Same-clock sync FIFOs reduced placement failure to 39 unplaced registers.
- One-entry PR-only descriptor/release buffers placed and routed, but timing is
  currently limited to about 72-74 MHz.

## Current Gap To Product Target

Functional architecture is now connected and verified at simulation level.

Timing is not yet product-ready for 100 MHz PCLK or 130 MHz margin. The current
PR probe closes only at 70 MHz and reports about 72-74 MHz Fmax.

Main timing limiters in the 130 MHz timing report:

- Encoder RLE byte/token path, especially `raw_u32_q`/`rle_byte_idx` to
  `fifo_wr_data` and `token_half`.
- Collector descriptor generation from sample/run state into `desc_pending`.

## Next Required Work

1. Pipeline RLE token generation so byte compare, token creation, token packing,
   and FIFO write data are separated by registers.
2. Register/pipeline descriptor construction in the collector, especially
   mode/payload calculations.
3. Replace PR-only readable frame FIFO with the final BSRAM-backed product frame
   FIFO structure, without simulation-only tag storage.
4. Re-run 100 MHz and 130 MHz LV4 PR after timing pipeline changes.
5. Only after timing closure, connect this direct frame FIFO output to the real
   dynamic CSI packetizer/MIPI TX path.

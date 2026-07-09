# Stage A LA5016 debug capture

Date: 2026-07-09 13:41 CST

Purpose: verify the 16-channel external LA debug port for `spi_stage_a_ila_lq144_top`.

## Wiring and protocol

- LA5016 CH0..CH15 are connected to FPGA pins 23..30 and 38..45.
- CH0 is `dbg_stream_sck`.
- CH1 is `dbg_stream_cs_n`, active low.
- CH2..CH15 are `dbg_stream_data[13:0]`.
- Capture command used 16 channels at 500 MHz with trigger `CH1=f`.
- Each valid frame has eight 14-bit words. `word[13:10]` is the word id and `word[9:0]` is payload.

## Files

- `stage_a_debug_stream.sr`: raw LA5016 sigrok capture.
- `stage_a_debug_stream.dsl`: DSView session converted from the `.sr` file.
- `stage_a_debug_stream.stage_a_bus.csv`: decoded 14-lane debug frames.
- `stage_a_internal_ila.vcd`: internal ILA evidence for the same run.
- `stage_a_internal_ila.sr` / `.dsl`: internal ILA sigrok/DSView exports.

`stage_a_debug_stream.stage_a_bus.json` was not kept because it is a large generated expansion of the `.sr`; regenerate it with `decode_stage_a_la5016_debug.py` when needed.

## Result

- External decoder found 10693 frames, 10692 valid. The first partial frame is expected because the LA trigger can land inside a frame.
- The first valid frame showed `ila_armed=1`, `desc_empty=1`, and all event counters at 0.
- `stage_start_count` changed from 0 to 1 before `capture_active` rose.
- `raw_wr_count` then advanced every frame; `desc_wr_count` advanced; `desc_latch_count` reached 1.
- Internal ILA reported `status=0x30`, `trigger_addr=0x136`, and triggered on `desc_wr_en`.
- Descriptor latch was visible through SPI after capture: `DESC_STATUS=0x09`, descriptor `0x00004022e2000000`.
- The external stream later showed `stage_error=1` after slots filled. This is expected for this standalone probe because no encoder/release path consumes raw slots.

## Commands

```powershell
sigrok-cli `
  --driver kingst-la2016:conn=1.57 `
  --config samplerate=500MHz `
  --config voltage_threshold=1.4-1.4 `
  --channels CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7,CH8,CH9,CH10,CH11,CH12,CH13,CH14,CH15 `
  --samples 10000000 `
  --triggers CH1=f `
  -O srzip `
  -o stage_a_debug_stream.sr

python integration\global_oversample_capture_verify_20260708\scripts\decode_stage_a_la5016_debug.py `
  capture\stage_a_la5016_debug_20260709_134140\stage_a_debug_stream.sr `
  --out-prefix capture\stage_a_la5016_debug_20260709_134140\stage_a_debug_stream `
  --no-json
```

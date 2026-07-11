# 2026-07-11 Stage-A Dual Encoder FIFO and P4 USB-SPI Recovery Validation

## Scope

This stage corrects the S8 frame architecture from one global 2048x32 frame FIFO to the intended product structure:

- 2 replay encoders total.
- encoder0 handles 4ch groups 0 and 1.
- encoder1 handles 4ch groups 2 and 3.
- each encoder owns one 512x32 frame FIFO.
- `GROUP_SEL[1]` selects the frame FIFO exposed through `FRAME_*` USB-SPI registers.
- hardware stop is asserted if either frame FIFO is full or has overflowed.

The target BSRAM budget is therefore 4 raw-ring BSRAM + 2 frame FIFO BSRAM = 6 BSRAM.

## RTL Changes

- `pb_stage_a_frame_top_20260711.v`
  - `BUILD_ID=0x38`.
  - Instantiates `u_replay_encoder0` and `u_replay_encoder1`.
  - Instantiates `u_frame_fifo_enc0` and `u_frame_fifo_enc1`, both `DEPTH_LOG2=9`.
  - Muxes frame readback/status/counts by `GROUP_SEL[1]`.
  - `frame_stop_req = any_frame_fifo_full || any_frame_fifo_overflow_seen`.
- `pb_capture_reg_bank_16ch_20260711.v`
  - `force_stop` now forces `capture_active=0` but no longer blocks non-start register writes.
  - This allows software to change `GROUP_SEL`, clear status, and reconfigure after a frame FIFO full/overflow event.
- `validate_stage_a_frame_mix_spi.py`
  - Verifies encoder0 and encoder1 separately.
  - Checks RAW frames for group0 and group2.
  - Checks OSR8 MIX frames for group0 and group2.

## P4 USB-SPI Fix

Root cause of the earlier P4 lockup: `HBPROBE_REQ_FPGA_SPI_XFER` executed hardware SPI synchronously inside the TinyUSB control transfer callback. If the ESP-IDF SPI polling path stalled, the USB control endpoint thread was blocked, so later SPI status/reset vendor requests also timed out even though the device still enumerated.

Fix in `D:\hbpn\probebridge\code\hbprobe`:

- Move FPGA USB-SPI transaction execution to an `fpga_spi` worker task.
- TinyUSB control callback waits for bounded completion and returns `ESP_ERR_TIMEOUT`/`ESP_ERR_INVALID_STATE` instead of hanging the USB control endpoint.
- Pin the worker to core1, priority 14, below TinyUSB task priority 15, so SPI init and SPI transfer run on the same core as the USB control path.
- Lower per-transfer logs from INFO to DEBUG.
- Expose worker status in `hbprobe_fpga_spi.py status`.

Post-fix stress status after board validation:

```text
fpga_spi: initialized=1 last_error=0 clock_hz=1000000 mode=0 irq=1 xfer=4047 tx_bytes=20714 rx_bytes=3568 last_tx=6 last_rx=0 max_xfer=64
worker: task=1 busy=0 stage=3 timeouts=0 busy_rejects=0 flags=0x0007
```

## Simulation

Commands:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_frame_sim.ps1
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_16ch_capture_sim.ps1
```

Results:

```text
PASS tb_pb_stage_a_frame_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0 frame_words=512 releases=19
PASS tb_pb_stage_a_16ch_capture_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0
```

The frame simulation now checks:

- encoder0 RAW group0 readback.
- encoder1 RAW group2 readback.
- encoder0 OSR8 MIX group0 readback.
- encoder1 OSR8 MIX group2 readback.
- frame FIFO overflow-stop at 512 words.

## Gowin Implementation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_frame_lq144.ps1
```

The outer script hit the local command timeout while `gw_sh` was still running. `gw_sh` completed and generated bitstream/reports at `2026-07-11 19:09:15`.

Result:

| item | value |
| --- | ---: |
| Logic | 2832 / 4608, 62% |
| Register | 3020 / 3756, 81% |
| BSRAM | 6 / 10, 60% |
| I/O Port | 14 / 120 |
| rPLL | 1 / 2 |
| setup violated endpoints | 0 |
| hold violated endpoints | 0 |
| `osc_50m` Fmax | 63.678 MHz |

Synthesis resource hierarchy confirms:

- `u_frame_fifo_enc0`: 1 BSRAM.
- `u_frame_fifo_enc1`: 1 BSRAM.
- `u_group0..u_group3/u_raw_ring`: 4 BSRAM total.

## FPGA SRAM Programming

Command:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py --timeout-ms 120000 upload --target sram integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_frame_lq144.fs --no-progress
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py --timeout-ms 120000 program-sram --program-timeout-ms 120000 --no-progress
```

Result:

| item | value |
| --- | ---: |
| bitstream size | 1773030 bytes |
| CRC32 | `0x00dedb70` / 14599408 |
| IDCODE | `0x1100481b` / 285227035 |
| USERCODE | `0x2b43` / 11075 |
| state | programmed |

## USB-SPI FIFO Readback Validation

Command:

```powershell
python integration\product_stage_a_osr8_only_20260711\scripts\validate_stage_a_frame_mix_spi.py --bypass-ms 0 --osr8-ms 0 --max-words 512 --json
```

Result:

```json
{
  "version": "0xa8",
  "build_id": "0x38",
  "bypass_encoder0": {
    "level_before_pop": 253,
    "popped_words": 253,
    "raw_frame_index": 0,
    "header": {"tag": 247, "group": 0, "mode": 0, "mask": 15, "block_lsb": 1},
    "raw_word": "0x7261503f"
  },
  "bypass_encoder1": {
    "level_before_pop": 120,
    "popped_words": 120,
    "raw_frame_index": 0,
    "header": {"tag": 247, "group": 2, "mode": 0, "mask": 15, "block_lsb": 1},
    "raw_word": "0xf2e1d0bf"
  },
  "osr8_encoder0": {
    "level_before_pop": 48,
    "popped_words": 48,
    "mix_frame_index": 0,
    "header": {"tag": 247, "group": 0, "mode": 3, "mask": 15, "block_lsb": 1},
    "mix_meta": "0xe20e0001",
    "mix_word01": "0x003f5500",
    "mix_word23": "0x003fff3f"
  },
  "osr8_encoder1": {
    "level_before_pop": 16,
    "popped_words": 16,
    "mix_frame_index": 0,
    "header": {"tag": 247, "group": 2, "mode": 3, "mask": 15, "block_lsb": 1},
    "mix_meta": "0xe20e0001",
    "mix_word01": "0x003f5500",
    "mix_word23": "0x003fff3f"
  }
}
```

## Conclusion

S9 passes simulation, Gowin implementation, FPGA SRAM programming, and board-level USB-SPI FIFO content validation. The current frame architecture now matches the product target of two encoders and one frame FIFO per encoder. The active bitstream is `VERSION=0xa8`, `BUILD_ID=0x38`, with BSRAM reduced from 8/10 to 6/10.

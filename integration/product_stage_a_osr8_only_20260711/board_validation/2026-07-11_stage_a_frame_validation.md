# 2026-07-11 Stage-A S7 Replay Encoder and Frame FIFO Validation

## Status

Superseded by S9 `BUILD_ID=0x38`. This S7 report is kept only as historical evidence for the first replay encoder/frame FIFO bring-up. Its single 2048x32 frame FIFO and 8/10 BSRAM usage are not the current product architecture.

## Scope

S7 integrates the 16ch capture groups with a minimal replay encoder and a 2048-word frame FIFO. The product requirement is explicit: when the frame FIFO becomes full or records overflow, FPGA hardware must stop sampling by deasserting `capture_active`. Software must clear the frame FIFO/error state before restarting capture.

Implemented top:

- Project: `fpga_stage_a_frame_lq144.gprj`
- Top: `pb_stage_a_frame_top_20260711`
- Bitstream: `impl/pnr/fpga_stage_a_frame_lq144.fs`
- `VERSION=0xa8`
- `BUILD_ID=0x37`
- Frame FIFO depth: 2048 x 32-bit words
- Frame registers: `0x34..0x3f`

## Debug Pin Map

DSLogic is wired to FPGA pins 23..30.

| DSLogic channel | FPGA pin | S7 signal |
| ---: | ---: | --- |
| CH0 | 23 | FCLK, gated by PLL ready |
| CH1 | 24 | PCLK, gated by PLL ready |
| CH2 | 25 | descriptor pop toggle |
| CH3 | 26 | frame FIFO write toggle |
| CH4 | 27 | raw slot release toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | frame FIFO overflow/full seen |
| CH7 | 30 | frame FIFO underflow seen |

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_frame_sim.ps1
```

Result:

```text
PASS tb_pb_stage_a_frame_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0 frame_words=2049 releases=76
```

The testbench covers bypass, OSR8, descriptor pop, frame word generation, raw slot release, frame FIFO clear, and the final product overflow-stop behavior. The overflow-stop case fills the frame FIFO, checks `STATUS0.capture_active=0`, `STATUS0.overflow=1`, `FRAME_STATUS.full=1`, `FRAME_LEVEL>=2048`, then clears the FIFO and verifies counters return to zero.

S6 regression was also re-run after adding the shared `force_stop` input to the 16ch register bank:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_16ch_capture_sim.ps1
```

Result:

```text
PASS tb_pb_stage_a_16ch_capture_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0
```

## Gowin Implementation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_frame_lq144.ps1
```

Result:

| item | value |
| --- | ---: |
| Logic | 2293 / 4608, 50% |
| LUT / ALU | 1791 / 502 |
| Register | 2792 / 3756, 75% |
| BSRAM | 8 / 10, 80% |
| I/O Port | 14 / 120 |
| rPLL | 1 / 2 |
| setup violated endpoints | 0 |
| hold violated endpoints | 0 |
| `osc_50m` Fmax | 67.878 MHz |
| `spi_sck` Fmax | 85.421 MHz |
| `capture_pclk_20m` Fmax | 69.241 MHz |

Non-blocking warnings remain expected for this stage:

- `NL0002` swept unused OSR8 filter logic.
- `TA1123` reports dynamic PLL mismatch.
- `PR1014` reports generic routing for slow external `spi_sck`.

## SRAM Programming

Command:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py upload --target sram --no-progress integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_frame_lq144.fs
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py program-sram --no-progress
```

Result:

| item | value |
| --- | ---: |
| bitstream size | 1773030 bytes |
| CRC32 | `0x1c13e33f` / 470996799 |
| IDCODE | `0x1100481b` / 285227035 |
| USERCODE | `0x68e5` / 26853 |
| state | programmed |

## USB-SPI Validation

Hardware SPI mode 0 at 1 MHz was used. The host drains the first transaction after reclaim and double-reads changed addresses.

Identity:

| register | value |
| --- | ---: |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x37` |
| `STATUS0` after boot | `0x01` |

### 20MS/s OSR8 All 16 Channels

PLL/profile:

| field | value |
| --- | ---: |
| `IDSEL` | `0x3b` |
| `FBDSEL` | `0x38` |
| `ODSEL` | `0x3c` |
| `PLL_PROFILE_TAG` | `0x21` |
| `SDIV` | 4 |

Per-group result:

| group | count | ptr | blocks | status | drop | overflow | raw bytes |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 0 | 2098 | 50 | 32 | `0x17` | 0 | 8 | `55 00 ff 00` |
| 1 | 2098 | 50 | 32 | `0x17` | 0 | 8 | `55 00 ff 00` |
| 2 | 2098 | 50 | 32 | `0x17` | 0 | 8 | `55 00 ff 00` |
| 3 | 2098 | 50 | 32 | `0x17` | 0 | 8 | `55 00 ff 00` |

Frame result:

| item | value |
| --- | ---: |
| `FRAME_STATUS` | `0x70` |
| `FRAME_LEVEL` | 384 |
| `FRAME_WR_COUNT` | 384 |
| `FRAME_REL_COUNT` | 128 |

The first popped frame words used the expected minimal RAW summary format. Word0 examples included group/mode/mask encodings `0xf7000f01`, `0xf7040f01`, and `0xf7080f01`, confirming mode `3`, all 4 channels enabled per group, and group IDs advancing through the encoder.

### 160MS/s Bypass Group2

PLL/profile:

| field | value |
| --- | ---: |
| `IDSEL` | `0x3b` |
| `FBDSEL` | `0x38` |
| `ODSEL` | `0x3c` |
| `PLL_PROFILE_TAG` | `0x04` |
| `SDIV` | 4 |

Selected group2 result:

| group | count | ptr | blocks | status | drop | overflow | raw bytes |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 2 | 24185 | 121 | 377 | `0x17` | 0 | 94 | `80 91 a2 b3` |

Groups 0, 1, and 3 remained idle with count 0 and status 0. Frame result was `FRAME_STATUS=0x70`, `FRAME_LEVEL=1131`, `FRAME_WR_COUNT=1131`, and `FRAME_REL_COUNT=377`. The first popped frame words all decoded as group2, mode `0`.

### Frame FIFO Overflow Stop

Procedure: start 160MS/s bypass group2 and allow the frame FIFO to fill without draining it.

Result:

| item | value |
| --- | ---: |
| `STATUS0` | `0x11` |
| `STATUS0.capture_active` | 0 |
| `STATUS0.overflow` | 1 |
| `FRAME_STATUS` | `0x76` |
| `FRAME_LEVEL` | 2048 |
| `FRAME_WR_COUNT` | 2049 |
| `FRAME_REL_COUNT` | 683 |

This is the required final-product behavior: full/overflow in the frame FIFO forces hardware stop of sampling. After popping 9 words, `FRAME_LEVEL` dropped to 2039 and `FRAME_STATUS` became `0x74`. After writing `FRAME_CTRL.clear`, `FRAME_STATUS=0x01`, `FRAME_LEVEL=0`, `FRAME_WR_COUNT=0`, and `FRAME_REL_COUNT=0`.

Reserved mode rejection was re-tested after clear. A start with reserved mode still failed and reported `INVALID_CFG=0x02`.

## DSLogic Validation

Captures:

- `captures/ds_stage_a_frame_20m_osr8_events_ch0_ch5.sr`
- `captures/ds_stage_a_frame_20m_osr8_events_ch0_ch5.dsl`
- `captures/ds_stage_a_frame_overflow_stop_ch0_ch6.sr`
- `captures/ds_stage_a_frame_overflow_stop_ch0_ch6.dsl`

20MS/s OSR8 all16 event capture at 1 GS/s:

| channel | signal | measured result |
| ---: | --- | ---: |
| CH0 | FCLK | 79,999,639.79 Hz |
| CH1 | PCLK | 19,999,879.92 Hz |
| CH2 | descriptor pop toggle | 72 rising edges in capture |
| CH3 | frame write toggle | 216 rising edges in capture |
| CH4 | raw slot release toggle | 72 rising edges in capture |
| CH5 | capture active | one rising edge, no falling edge in 1 ms capture |

The CH3/CH2 ratio was approximately 3, matching the three 32-bit words generated per descriptor.

Frame FIFO overflow-stop capture at 1 GS/s:

| channel | signal | measured result |
| ---: | --- | ---: |
| CH0 | FCLK | 79,999,519.71 Hz |
| CH1 | PCLK | 19,999,899.94 Hz |
| CH2 | descriptor pop toggle | 156,249.05 Hz rising-event rate |
| CH3 | frame write toggle | 468,748.12 Hz rising-event rate |
| CH4 | raw slot release toggle | 156,249.05 Hz rising-event rate |
| CH6 | frame FIFO overflow/full seen | rising edge at sample 500010 |
| CH5 | capture active | falling edge at sample 500089 |

The measured delay from `frame_fifo_overflow_seen` rising to `capture_active` falling was 79 ns. `capture_active` was high 10 us before overflow and low after the stop event.

## Conclusion

S7 passed simulation, Gowin implementation, SRAM programming, USB-SPI validation, and DSLogic validation. Frame FIFO full/overflow now stops sampling in hardware, which matches the final product requirement. The main resource concern for the next stage is BSRAM usage: S7 already consumes 8 of 10 available BSRAM blocks.

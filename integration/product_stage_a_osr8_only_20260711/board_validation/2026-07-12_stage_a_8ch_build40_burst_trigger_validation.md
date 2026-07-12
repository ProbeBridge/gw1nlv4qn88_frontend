# Stage-A LV4 8ch Build 0x40 Burst/Trigger Validation

Date: 2026-07-12

## Result

`VERSION=0xa8 BUILD_ID=0x40` passes the complete LV4 8-channel validation scope:

- shared 32-bit CM raw ring and dual-sideband run statistics;
- one 75MHz word-pipeline encoder and one 2048x32 frame FIFO;
- legacy register-pop plus 32-byte and 64-byte SPI frame burst reads;
- host RAW/RLE decode, continuity checks, counter16 integrity checks, JSON and VCD export;
- level, rise, and fall triggers with 0..2 pre-trigger and 0..3 post-trigger blocks;
- sticky fail-stop reporting for zero-length or interrupted burst transactions;
- trigger prefill retention across the 16-bit block-ID wrap;
- direct and divided sample-clock profiles, every individual channel, alternating masks, repeated capture, and P4 SPI recovery.

The current board test uses the existing post-IDES counter16 source. External TLVDS input validation remains intentionally deferred until a second transmitter board is available.

## Image Identity

- Project: `fpga_stage_a_ides_stats_frame_8ch_lq144.gprj`
- Device: GW1N-LV4LQ144
- Bitstream: `impl/pnr/fpga_stage_a_ides_stats_frame_8ch_lq144.fs`
- Bitstream SHA256: `BDBF6AFA075558D4CCD5FB608E6554C421060F2B15EA0C941466ABC777318024`
- File size: 1,773,030 bytes (`.bin` payload: 221,368 bytes)
- SRAM programming: local OpenOCD Gowin driver, 10MHz adapter clock
- JTAG ID: `0x1100381b`
- Gowin user code: `0x0000d73d`
- Final OpenOCD status: `0x0001f020`

## Architecture And Resources

The ring retains a 32-bit data path. It uses four physical 512x36 SDPB memories. Physical bank N owns global channels `N*4..N*4+3`; its 9-bit address is `{slot[1:0], local_ch[1:0], word_idx[4:0]}`. Thus each channel owns four 128-byte raw-block slots. The active LV4 top enables channels 0..7, while the same four-bank structure is retained for the later 16-channel build.

Run statistics use the 4-bit sideband attached to data addresses 30 and 31 inside each channel slot. Address 30 stores the low four bits; address 31 stores the upper two bits plus the 64-run saturation/raw decision. This covers the full 0..64 run range without another BSRAM. The encoder spends two extra reads per 32 data words.

The frame FIFO is 2048x32 and maps to two SDPX9B memories. Final post-route usage is:

| Resource | Used | Device | Utilization |
| --- | ---: | ---: | ---: |
| Logic | 3555 | 4608 | 78% |
| LUT / ALU | 3276 / 279 | - | - |
| Register | 2290 | 3756 | 61% |
| Logic FF | 2287 | 3456 | 67% |
| CLS | 2059 | 2304 | 90% |
| IOLOGIC / IDES8 | 16 / 8 | 100 | 16% |
| BSRAM | 6 (4 SDPB + 2 SDPX9B) | 10 | 60% |
| rPLL | 2 | 2 | 100% |

## Simulation

Final regression directory:

`reports/modelsim_ides_stats_frame_8ch_top/build40_trigger_post_state_20260712`

All testbenches completed with zero errors and zero warnings:

- sample-clock startup/profile/path/lock-drop;
- SPI register access at 1MHz and 10MHz, including exact-length burst reads;
- shared ring CM byte order, stalls, slot wrap, clear, and disabled-channel behavior;
- 30/33/63-run RLE and 64-run RAW boundaries using both sideband words;
- pipeline RAW/RLE framing, ready stalls, atomic FIFO-space rejection, and full dequeue/enqueue replacement;
- level/rise/fall trigger unit tests;
- 65,536-block wrap with saturated prefill readiness;
- interrupted burst detection with sticky underflow;
- full top capture, frame decode, capacity stop, trigger window, and restart.

The word pipeline produced one RAW word per fast clock. At the configured 75MHz clock its port bandwidth is 2.4Gbps. The mixed simulation case achieved 2.06174Gbps source-equivalent bandwidth at 75MHz, above the 2Gbps target.

## Timing

Final Gowin P&R elapsed 2m24s and reports zero setup and hold TNS for all constrained domains. Implementation completed without errors; the retained CK3000/TA1123/TA1117 warnings do not report violated timing endpoints.

| Clock | Constraint | Actual Fmax |
| --- | ---: | ---: |
| `osc_50m` | 50.000MHz | 114.372MHz |
| `sample_pclk_max100` | 100.000MHz | 103.935MHz |
| `encoder_fast_75m` | 75.002MHz | 78.072MHz |

The asynchronous board SPI clock is separately constrained for CDC analysis; functional board validation uses the P4 at 15MHz.

## Burst Read Fix

The first `BUILD_ID=0x3e` 64-byte board run exposed a frame-FIFO underflow. The physical terminal SCK falling edge could issue one additional `burst_take` after the declared payload length. `BUILD_ID=0x3f` counts payload bytes whose transfer has started and permits a pop only while `burst_bytes_started < sys_burst_length`. The bridge testbench checks that a 16-byte command produces exactly 16 take pulses.

`BUILD_ID=0x40` also detects zero-length, header-aborted, and payload-aborted transactions. The early FIFO prefetch remains necessary to meet the 15MHz first-byte deadline and is destructive; an abort therefore sets sticky underflow and requires frame clear/restart. This converts an otherwise silent word loss into an integrity failure that the host always rejects.

The fail-stop path was also exercised on hardware with 2,020 FIFO words queued. Sending only `0b 00` consumed the prefetched word, reduced the level to 2,019, and changed `FRAME_STATUS` from `0xb0` to `0xb8`. A following clear/capture/64-byte-burst cycle again passed with no underflow, overflow, or frame gap.

Final board results:

| Transport | Result |
| --- | --- |
| 64-byte burst | 2/2 frames, one complete 8ch block, counter16 bit-exact, zero gaps/errors/underflow/overflow |
| 32-byte burst | Same result |
| Legacy register-pop | Same result |

The 64-byte VCD reconstructs 1,024 samples at 160MHz across all eight channels; SHA256 is `f8176e02bb30448b4350fcf935b4cf04b39f5abef98fc31d0a61a8fae0f1f4e3`.

## Trigger Validation

The deterministic level-trigger test used mask `0x00ff`, value `0x0000`, two pre-trigger blocks, and one post-trigger block. It fired at block 2 sample 0 and retained blocks 0..3:

- 8/8 frames decoded;
- 4,096 samples reconstructed for all eight channels;
- counter16 bit-exact with zero frame gaps;
- no FIFO underflow, overflow, or encoder error;
- `STATUS0=0x01` after normal trigger completion, so completion is no longer reported as force-stop/error;
- VCD SHA256 `671ae6ab3ec901885283d5a9ce16bf3da955830d61553b42fc0be641359c57c0`.

Independent edge tests on channel 0 fired at the expected offsets: rise at block 0 sample 1 and fall at block 0 sample 2.

## Reliability Matrix

- 12/12 profile/channel cases passed: direct 800MHz input profile, divided 2MHz profile, ch0 through ch7 individually, mask `0x0055`, and mask `0x00aa`.
- 20/20 repeated clear/capture/64-byte-burst runs passed with zero gaps, underflow, or overflow.
- A 15MHz register stress run completed 10,000 iterations and 40,316 SPI transactions in 18.624s with zero mismatches.
- P4 final status after all tests: 53,639 transfers, zero busy rejects, and no active error. Its one timeout and one recovery were generated by the controlled recovery test below.

## P4 Worker Recovery

The P4 worker now uses a 100ms internal lock/transfer timeout under one shared 500ms USB request deadline. Recovery request/done state is a monotonic generation protected by a cross-core critical section, so completion cannot clear a newer request. On failure it releases CS, resets GPSPI3, clears worker ownership, and reinitializes the bus while preserving clock and mode. Status protocol v2 assigns `reserved2[15:8]` to the recovery count; the host keeps conditional v1 parsing.

A corrected one-shot GDB fault injection forced one transaction to return `error=263`. Status then reported stage 8 (`recovered`), `timeouts=1`, and `recoveries=1`; the next 10 FPGA register reads all returned `VERSION=0xa8`. The recovery test preceded the final FPGA download; after downloading the final image, repeated reads returned `BUILD_ID=0x40`. Debugger attempts that left a CPU halted were discarded as test-fixture errors and were not counted as firmware failures.

The P4 ESP-IDF 6.2 build completed successfully; the application binary is 469,696 bytes and was flashed and verified through the P4 built-in JTAG at 24MHz.

## Evidence

Compact committed evidence is under `board_validation/captures`:

- `stage_a_8ch_build40_burst64_20260712.json`
- `stage_a_8ch_build40_burst32_20260712.json`
- `stage_a_8ch_build40_legacy_20260712.json`
- `stage_a_8ch_build40_trigger_counter16_20260712.json`
- `stage_a_8ch_build40_spi15m_stress10k_20260712.json`
- `stage_a_8ch_build40_burst_abort_status_20260712.json`
- `stage_a_8ch_build40_post_abort_recovery_20260712.json`
- `build40_matrix_20260712/summary.json`
- `build40_matrix_20260712/trigger_edge_summary.json`
- `build40_repeat20_20260712/summary.json`

Generated VCDs, per-case JSON/log files, ModelSim work libraries, and implementation products remain local build evidence and are not required in source control.

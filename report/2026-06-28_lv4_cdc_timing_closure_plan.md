# LV4 CDC and Timing Closure Plan

Date: 2026-06-28

## What CDC Means

CDC means clock-domain crossing. In this design, data is produced in the fast capture clock domain and consumed in the slower output clock domain:

- `fclk` domain: IDES-equivalent sample generation, sample-major to channel-major conversion, raw ping-pong buffer write, RLE scan/encode.
- `pclk` domain: PARLIO transmit clock and 16-bit output serialization toward ESP32-P4.

Any control or data signal that crosses from `fclk` to `pclk`, or from `pclk` back to `fclk`, must be passed through a defined CDC structure. Directly using a multi-bit bus, a one-cycle pulse, or a memory address pointer from another clock domain is unsafe and also causes Gowin timing analysis to report setup/hold violations on paths that should not be timed as single-clock synchronous paths.

## What Was Rough in the Current Skeleton

The current LV4 skeleton is useful for estimating area and proving the high-level simulation path, but it is not a timing-signoff implementation.

Main issues:

- The raw buffer is written in the capture side and partially consumed by the output-side emission path without a final asynchronous boundary.
- Some block/full/empty/emit control signals are effectively crossing clock domains as ordinary logic.
- Timing constraints do not yet tell the tool which paths are asynchronous CDC paths and which paths must be synchronous.
- The frame FIFO/placeholder FIFO structure is not final. Two placeholder second stages were optimized away, so the current PnR used 6 BSRAMs instead of the intended 8-BSRAM budget model.

This is why the last Gowin run completed place-and-route and bitstream generation but still reported timing violations: 21 setup-violated endpoints and 293 hold-violated endpoints.

## Recommended Architecture

Keep the expensive data movement inside one domain as much as possible, then cross domains only at packetized boundaries.

Recommended partition:

1. `fclk` domain capture pipeline
   - IDES-equivalent `sample_major[127:0]`.
   - Convert to channel-major bytes.
   - Write raw ping-pong buffers.
   - Run RLE scan and choose frame payload type: RLE payload or bounded raw fallback.
   - Write final 16-bit frame words into an async frame FIFO.

2. CDC boundary
   - Use a true asynchronous FIFO between `fclk` writer and `pclk` reader.
   - FIFO write side is `fclk`.
   - FIFO read side is `pclk`.
   - FIFO payload is already final PARLIO/frame words, not half-processed raw data.
   - FIFO pointers use Gray-code synchronization or Gowin-supported async FIFO/IP if selected.

3. `pclk` domain output pipeline
   - Read 16-bit words from async frame FIFO.
   - Drive `parlio_data[15:0]` and valid/enable logic.
   - Do not look back into raw buffers.
   - Do not perform RLE decisions in `pclk`.

## Ping-Pong Buffer Rule

The raw ping-pong buffer should remain entirely in the `fclk` domain.

Safe sequence:

1. Fill raw bank A while bank B is idle or being scanned.
2. When bank A is full, freeze it and start filling bank B.
3. RLE scans bank A in `fclk` and writes final frame words to the async frame FIFO.
4. Bank A is released only after the `fclk` RLE writer has finished consuming it.

The `pclk` PARLIO side must never directly read raw bank A/B. It only reads final frame words from the CDC FIFO.

## Timing Constraint Plan

The next implementation pass should split timing paths into three categories:

- Synchronous `fclk` paths: constrain to the actual capture-side clock target.
- Synchronous `pclk` paths: constrain to the PARLIO clock target.
- CDC paths: do not time as normal synchronous paths. Constrain through explicit async FIFO modules and set false paths or asynchronous clock groups between unrelated domains where appropriate.

The SDC should define `fclk` and `pclk` as separate clocks and mark them asynchronous unless `pclk` is proven to be a generated clock with a fixed phase relationship inside the same timing model. Even if both come from related hardware in the final chip, treating the frame FIFO boundary as asynchronous is more robust and easier to close.

## Implementation Plan

1. Refactor the skeleton into explicit modules:
   - `la_lv4_capture_fclk`
   - `la_lv4_raw_pingpong_fclk`
   - `la_lv4_rle_fclk`
   - `la_async_frame_fifo`
   - `la_lv4_parlio_tx_pclk`

2. Replace direct emit-from-raw behavior with final-word FIFO writes in `fclk`.

3. Implement or select an async FIFO:
   - First option: behavioral async FIFO for simulation plus Gowin BSRAM implementation wrapper for synthesis.
   - Use Gray-code read/write pointers and two-flop synchronizers for pointer crossing.
   - Keep full/empty flags local to each side.

4. Add CDC-specific simulation checks:
   - Randomize `fclk:pclk` phase ratio.
   - Stall frame FIFO read side.
   - Assert no raw bank is overwritten before release.
   - Assert frame word order is preserved.

5. Update SDC:
   - Define both clocks.
   - Add asynchronous clock grouping or false paths for CDC synchronizer crossings.
   - Keep synchronous paths inside each domain timed normally.

6. Rerun:
   - Icarus simulation with `.vcd`, `.sr`, and `.dsl` exports.
   - Gowin synth/place/route/timing.
   - Confirm no setup/hold violations for real synchronous paths.
   - Confirm planned BSRAM usage, including the real FIFO cascade, not optimized placeholders.

## Expected Result

The expected timing closure target is not to make `fclk` raw-buffer write logic directly meet `pclk` PARLIO timing. The target is to remove those cross-domain combinational paths entirely.

After the refactor, Gowin timing should only need to close:

- Capture/RLE logic inside `fclk`.
- PARLIO output logic inside `pclk`.
- Local pointer/synchronizer logic around the async FIFO.

This should convert the current LV4 skeleton from an area-feasibility result into a timing-signoff candidate.

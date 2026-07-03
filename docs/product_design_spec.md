# ProbeBridge LA Product Design Specification

## Product target

The product target is fixed: the logic analyzer capture path must support up to
1 GS/s across 16 channels. The encoder must process the real-time capture
stream without reducing this target.

At 125 MHz pclk, the front-end presents one 128-bit `channel_major` group per
clock:

- 16 channels per group.
- 8 one-bit samples per channel per group.
- Raw input bandwidth: 16 bytes/cycle * 125 MHz = 2 GB/s = 16 Gbps.

The current bank128 replay/stager prototype emits one selected-channel 64-bit
unit per clock in the hot path:

- Encoder internal selected-unit bandwidth: 8 bytes/cycle * 125 MHz = 1 GB/s =
  8 Gbps.
- The 16-bit parallel transmitter is only one downstream sink, with a peak
  physical output bandwidth of 2 bytes/cycle * 125 MHz = 250 MB/s = 2 Gbps.

Output FIFO full is an error condition, not normal backpressure to capture. If
the compressed stream exceeds the available output bandwidth long enough to
overflow the output FIFO, sampling must stop, the remaining buffered payload must
be drained, and a final error frame must be sent to the PC.

## Compression strategy

The FPGA must improve product value by achieving high compression ratio on a
low-cost device while preserving the maximum capture rate. The ESP32-P4 PSRAM
budget is limited, so compression ratio directly affects usable capture depth.

The capture hot path must evaluate multiple compression candidates in parallel.
The selection must be made per microblock or frame segment, and the selected
mode must be encoded into the output frame.

The required candidate families are:

- RAW/fixed-width pass-through.
- RLE/run-length style coding.
- VCD/event-change style coding.
- Rice/gap or similar low-entropy coding.
- Pattern coding for common LA byte patterns such as `00`, `ff`, `55`, and
  `aa`, because clocks and inverted clocks are common user signals and should
  not force raw fallback.
- BPD/delta-style coding where it is useful.

The first implementation should prefer parallel cost estimators over multiple
complete encoders. Each estimator tracks the expected payload cost and required
state for one algorithm while the raw data is temporarily buffered. After the
microblock is complete, the design selects the lowest-cost valid mode and replays
the buffered data through the selected encoder.

## Storage and replay model

The bank128 storage primitive is the current preferred raw lookahead buffer.
Each bank128 row stores two adjacent channels across eight pclk groups:

- `row_data[63:0]`: one even channel, 8 bytes, 64 samples.
- `row_data[127:64]`: the adjacent odd channel, 8 bytes, 64 samples.

This creates a natural selected-channel unit size of 64 bits. If only one channel
in a row pair is active, the replay path emits one 64-bit unit and drops the
other half. If both channels are active, it emits two 64-bit units from the same
128-bit row.

The replay/packet path must be timing-clean before adding more compression
features. Wide shift FIFOs on the hot path should be avoided. Reads should be
issued only when the fixed-latency return can be accepted, and downstream packet
or output pacing should stop future read issue rather than shifting multiple
128-bit rows.

## Output architecture

The internal encoder-to-output path should use a 64-bit or wider output FIFO.
The 16-bit parallel interface is a formatter/sink after this FIFO, not the
encoder's native width.

The architecture must allow additional output sinks later:

- MIPI CSI TX, initially up to 2 Gbps.
- 16-bit parallel interface.
- Potential PARLIO TX path around 80 MB/s.
- Potential OSPI DDR slave path around 160 MB/s.

Future aggregate output bandwidth can exceed the CSI-only path. The internal
encoder/output FIFO bandwidth must therefore be sized for more than 2 Gbps.

## Device plan

GW1N-4 remains the low-cost target. The first implementation should prove the
minimum viable architecture on GW1N-4:

- Timing-clean bank128 replay/packet path at 125 MHz.
- Parallel cost estimators for multiple compression candidates.
- One selected encoder path.
- 64-bit or wider internal output FIFO.
- FIFO-overflow stop/drain/error-frame behavior.

GW1N-8LQ144 is an allowed product option if the compression architecture is
valuable but cannot close timing or fit on GW1N-4. On GW1N-8, the design may
also evaluate two to four real encoders in parallel and select the best encoded
payload, but this must be justified by simulation and place-and-route results.

## Validation sequence

1. Fix the replay/packet timing prototype first. It must pass simulation and
   Gowin place-and-route at 125 MHz before more compression code is added.
2. Add the microblock cost-estimator framework for RAW, RLE, VCD/event,
   Rice/gap, and BPD/delta candidates.
3. Add selected-mode packet descriptors and verify that each microblock can
   choose the lowest-cost valid mode without changing the 1 GS/s * 16-channel
   product target.
4. Add a 64-bit or wider internal output FIFO and implement FIFO-overflow
   stop/drain/error-frame behavior.
5. Run the same simulation and PnR checks on GW1N-4 targets first. If the result
   cannot close timing or fit, repeat the architecture check on GW1N-8LQ144
   before changing the product direction.

## Codec framework validation status

The current validated direction is a staged estimator framework, not a
single-algorithm encoder. `la_codec_framework8` proves that GW1N-4B can close a
125 MHz validation design with eight candidate slots when the path is split into
registered stages:

- raw/static/fixed/event/rice/pattern/BPD/RLE candidate estimates.
- pipelined 8-way lowest-cost selector.
- decision-driven dispatcher.

The LQ144 self-test PnR passes at 125 MHz with only +0.039 ns worst setup slack
and no setup/hold violations. Resource usage is 777 logic, 1124 registers, 814
CLS, and 0 BSRAM.

This result is useful but narrow. The dispatcher in the validation design is a
1-entry pending queue, not the final output FIFO. Some candidate families are
still simplified placeholders. The next product step should add real emitters
behind the selected decision while preserving the same rule: statistics,
candidate cost, candidate selection, and packet emission must be separated by
registered boundaries.

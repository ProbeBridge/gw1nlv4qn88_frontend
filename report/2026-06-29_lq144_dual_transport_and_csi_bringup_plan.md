# 2026-06-29 LQ144 Dual Transport and CSI Bring-up Plan

## Context

The active FPGA target is changed to:

```text
GW1N-LV4LQ144C6/I5
```

The product direction is no longer QN88-only. LQ144 should provide enough pins to keep both transport options present:

- PARLIO TX as the reliable baseline data path.
- MIPI CSI TX as the higher-bandwidth experimental data path.

Both transports should be implemented at the RTL integration level. If CSI is not validated on real hardware, the product uses PARLIO TX. If CSI is validated, PARLIO should later be repurposed into a bidirectional parallel control/debug interface. That bidirectional PARLIO control mode is explicitly deferred and should not be implemented in the first integration pass.

The newly downloaded Gowin JTAG/SVF programming documents are useful and should be kept. With the package/device change and continuing pin-budget work, JTAG recovery, SVF generation, MODE pin behavior, and JTAG-related dual-purpose pin usage are board-level risks. The documents support later programming automation and "do not lock ourselves out of programming" rules.

## Product Baseline

The reliable low-cost baseline remains:

```text
GW1N-LV4/GW1NR-LV4
  -> IDES8 capture
  -> RAW/CH_RLE compression
  -> PARLIO TX to ESP32-P4
```

CSI should be developed as a parallel backend, not as the only output path. Do not make RLE/frame generation depend on CSI-specific packet timing.

## First Integration Architecture

Create a shared compressed frame stream before selecting the physical transport:

```text
IDES8 16ch
  -> sample-major to channel-major transpose
  -> block collector / raw ping-pong buffer
  -> RAW_BLOCK / CH_RLE_BLOCK adaptive encoder
  -> common frame stream
  -> transport scheduler
       -> PARLIO TX backend
       -> CSI-2 packetizer + MIPI TX backend
```

The key design rule is:

```text
PARLIO and CSI consume the same frame_stream.
Neither backend should re-run compression or reinterpret IDES frames.
```

Recommended initial internal stream:

```verilog
frame_valid
frame_ready
frame_word[15:0]
frame_sof
frame_eof
frame_flags[3:0]   // overflow, trigger, partial, reserved
```

The existing 32-bit block header remains valid and is emitted as two 16-bit words:

```text
word0 = header[15:0]
word1 = header[31:16]
payload follows as 16-bit aligned words
```

The first integration can select the backend with a synthesis parameter:

```verilog
parameter OUTPUT_BACKEND = "PARLIO"; // "PARLIO" or "CSI"
```

Runtime selection can be added later after both backends are separately stable.

## Proposed Module Boundaries

Use explicit module boundaries rather than continuing to grow the current skeleton top:

```text
la_capture_frontend_lq144
  - instantiates Gowin IDES8
  - outputs pclk, sample_major[127:0], channel_major[127:0]

la_block_collector
  - collects N IDES frames
  - writes raw ping-pong buffers
  - computes per-channel RLE estimates
  - emits block descriptors

la_block_encoder
  - chooses RAW_BLOCK or CH_RLE_BLOCK
  - emits common frame_stream

la_transport_mux
  - parameter-selected backend in the first version

la_parlio_tx
  - consumes frame_stream
  - drives par_clk/par_valid/par_data[15:0]

la_csi2_tx_backend
  - consumes frame_stream into a byte-pack FIFO/container builder
  - emits CSI-2 custom long packets
  - drives Gowin MIPI TX Advance
```

## Partial Blocks with External Sample Clock

If `rx_clk` or another external clock is used as the IDES sampling clock, the capture domain can stop or slow independently of the output domain. A block may be valid even when the ping-pong buffer is not full.

The encoder must therefore support sealed partial blocks:

```text
ping-pong buffer write in progress
  frame_count < BLOCK_N
  stop / flush / trigger-window-end / configured timeout
  -> seal current buffer
  -> descriptor FIFO writes {buffer_id, frame_count, flags}
  -> encoder reads exactly frame_count frames
```

The existing block header already has a place for this:

```text
23:16 frame_count_minus1
```

Rules:

- If `frame_count > 0`, emit a legal partial RAW/RLE block.
- If `frame_count == 0`, do not emit a normal data block; emit only a control marker if needed.
- For CH_RLE, force-flush the last run of every encoded channel when sealing the block.
- For RAW_BLOCK, only emit `frame_count * 16` bytes of raw sample-major payload.

Clock-domain rule:

```text
sample domain:
  IDES8, transpose, raw-buffer write, statistics, block sealing

output/system domain:
  descriptor FIFO read, block encode/readback, frame_stream, PARLIO/CSI
```

Do not rely on the external sample clock still running after capture stops. The raw buffer should be implemented with dual-port BSRAM or an equivalent safe CDC structure so the output side can drain partial data after the sample clock is gone.

## CSI Variable-rate Issue

RLE output bandwidth is variable. CSI-2 is packet based and source synchronous, so it must be handled as a packet scheduler problem.

Important conclusions:

1. CSI-2 long packets support variable `Word Count`.
2. A packet can be delayed between packets while the lanes are idle.
3. A packet must not pause in the middle because the FPGA FIFO is empty.
4. ESP32-P4 does not provide sender backpressure over CSI.
5. The stock ESP-IDF CSI camera driver is configured as a fixed `h_res * v_res * bpp` frame receiver.

Therefore:

```text
Do not start a CSI packet unless the FPGA already knows the exact payload length
and has enough data buffered to complete that packet.
```

The existing `payload_ready/payload_valid` handshake inside the packetizer is useful internally, but final hardware should not depend on "waiting for data" in the middle of a long packet. Packet start must be gated by FIFO level or by an already sealed partial packet.

## CSI Container Strategy

The earlier idea of padding every RLE/RAW block to a fixed CSI framebuffer is not acceptable for high-bandwidth operation. It wastes PSRAM space and tempts the P4 side to do real-time compaction before DMA-to-PSRAM, which would reduce throughput.

The corrected plan is:

```text
RLE/RAW block stream
  -> byte pack FIFO
  -> CSI container builder
       accumulate many variable-length blocks
       send when nearly full
       send partial only on stop/flush/latency timeout
  -> CSI long packet
  -> ESP32-P4 fixed-size DMA buffer / PSRAM ring
```

In normal high-throughput operation:

```text
valid_len ~= container_capacity
padding   ~= 0
```

Padding should occur only for:

- final packet after stop,
- explicit flush,
- trigger-window end,
- latency timeout in very low-entropy / low-output-rate situations.

Recommended starting container payload size:

```text
4096 or 8192 bytes
```

P4 receive-side policy:

```text
CSI DMA writes fixed-size buffers into PSRAM ring
ISR/callback reads only the small container header
software records descriptor {buffer_ptr, valid_len, seq, flags}
upper layers consume only valid_len bytes
padding is ignored logically
```

Avoid a real-time path like:

```text
CSI DMA -> inspect header -> DMA2D compact only valid bytes -> PSRAM
```

That path creates small-copy scheduling overhead and may prevent DMA2D from reaching its high-throughput region.

## Optional True Variable-length CSI Probe

CSI-2 itself can carry a different long-packet `Word Count` each packet. However, ESP32-P4 stock driver behavior for arbitrary variable-length custom packets is not yet proven.

Create a dedicated ESP32-P4 CSI RX probe later:

```text
FPGA sends custom packets with word counts:
  256, 1024, 3000, 4096, 8192 bytes

P4 checks:
  DMA completion condition
  received_size behavior
  buffer content
  EOF/frame callbacks
  CSI host/bridge error interrupts
```

If this proves that P4 can reliably expose real received lengths, the CSI backend can move from fixed-size containers to true variable-length long packets. Until then, use large mostly-full containers.

## Low-speed CSI Bring-up with Twisted Pair

There is currently no suitable PCB for high-speed validation. A low-speed twisted-pair test is reasonable as a CSI RX smoke test, but only at reduced lane rates and with limited interpretation.

ESP32-P4 local IDF CSI PLL table supports lane bit rates from about:

```text
90 Mbps/lane to 1500 Mbps/lane
```

Gowin MIPI D-PHY TX Advance documentation lists general single-lane TX line rate starting around:

```text
80 Mbps/lane
```

Recommended first smoke-test point:

```text
lane_rate = 100 Mbps/lane
byteclk   = 12.5 MHz in 8:1 mode
1 lane    ~= 12.5 MB/s raw payload before overhead
2 lanes   ~= 25 MB/s raw payload before overhead
```

Test order:

```text
1. 1 data lane + clock lane at 100 Mbps/lane
2. fixed CSI-2 custom packet, no RLE
3. P4 config: data_lane_num=1, lane_bit_rate_mbps=100, custom data type 0x30
4. check frame callback, buffer content, ECC/CRC/PHY errors
5. add second data lane
6. sweep 100 -> 150 -> 200 -> 300 -> 400 Mbps/lane
```

Wiring guidance:

```text
CSI_CLK_P/N  one twisted pair
CSI_D0_P/N   one twisted pair
CSI_D1_P/N   optional after one-lane works
GND          multiple short ground wires close to the pairs
length       target 5-10 cm, avoid >15 cm
```

This is not a final electrical validation. A failure with loose wires does not disprove the CSI design, and a pass does not prove the final 1.0 Gbps/lane board will work.

Critical caveat:

```text
MIPI D-PHY bring-up may require LP-11 / LP-01 / LP-00 / HS entry behavior.
Bare HS_P/N twisted pairs may not be enough for ESP32-P4 to enter receive state.
```

For a more meaningful test, approximate the Gowin MIPI TX Advance TLVDS/LP/resistor network rather than directly wiring only HS differential pairs.

## PARLIO Role

PARLIO remains the fallback product path:

```text
common frame_stream -> PARLIO TX -> ESP32-P4 PARLIO RX
```

If CSI is later proven reliable, PARLIO should be reserved for a bidirectional parallel control/debug interface. The first LQ144 integration should therefore keep PARLIO pins dedicated and avoid making them CSI-shared.

Do not implement bidirectional PARLIO control in the first pass. Only preserve the module and pin-planning boundary.

## Immediate Engineering Plan

1. Commit the Gowin JTAG/SVF programming documents.
2. Create an LQ144 integration top targeting `GW1N-LV4LQ144C6/I5`.
3. Replace the monolithic LV4 skeleton with explicit capture, block collector, block encoder, transport mux, PARLIO TX, and CSI TX backend modules.
4. Implement sealed partial blocks and descriptor FIFO.
5. Implement byte-pack FIFO and CSI container builder.
6. Keep CSI packetizer payload start gated by known length / FIFO level.
7. Run simulations:
   - random input chooses RAW or near-raw output,
   - low-entropy input emits CH_RLE,
   - partial block flush emits correct frame_count,
   - CSI container header valid_len matches payload,
   - PARLIO and CSI consume the same frame_stream.
8. Run Gowin PnR twice:
   - `OUTPUT_BACKEND="PARLIO"`
   - `OUTPUT_BACKEND="CSI"`
9. Update LQ144 pin audit after PnR, especially:
   - external sample clock/GCLK,
   - JTAG programming pins,
   - dedicated PARLIO pins,
   - dedicated CSI TLVDS/LP pins,
   - bank voltages and true differential-pair usage.
10. When hardware is available, run a 100 Mbps/lane one-lane CSI twisted-pair smoke test before attempting higher rates.

## First-pass Completion Criteria

The first integration pass is complete when:

- LQ144 project builds for PARLIO backend.
- LQ144 project builds for CSI backend.
- Common frame_stream simulation is shared by both backends.
- Partial block flushing is verified.
- CSI packets are emitted only when a complete packet length is known.
- Reports clearly state whether CSI is only simulated/PnR-checked or also hardware-tested.


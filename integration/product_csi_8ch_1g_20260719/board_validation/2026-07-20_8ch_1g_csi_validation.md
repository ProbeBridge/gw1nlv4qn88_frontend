# 8-channel 1 Gbps/lane CSI validation

> Historical `0xc2` eight-channel transport validation. This is not the
> current four-channel `0xc4` product timing signoff.

Date: 2026-07-20

## Configuration

- FPGA: GW1N-LV4LQ144C6/I5
- FPGA version/build: `0xc8` / `0xc2`
- Bitstream SHA256: `eb52e717eba70459329183673db3874f2e846f93ae12a984b6bf2b947c5f5dda`
- Capture source: internal counter16, channel mask `0x00ff`
- Capture rate: 160 MS/s per channel
- P4 receiver: two lanes, 1000 Mbps/lane, RAW8, 1920 x 8, HS frequency code `0x2a`
- P4 control SPI: 15 MHz
- FPGA programming: volatile SRAM through OpenOCD at 10 MHz JTAG

OpenOCD reported JTAG ID `0x1100381b`, final status `0x0001f020`, and usercode
`0x0000cd0e`.

## Results

A single-frame smoke test received exactly 15,360 bytes with checksum
`0xea3a4edf` and first word `0x80020202`. CSI PHY, packet, CRC, ECC, and data-ID
error counters were all zero.

Ten independent clear/re-arm/restart runs passed 10/10. Every run returned the
same length, checksum, first word, and zero error counters. Individual timing is
recorded in `restart_repeat_10.csv`.

Continuous P4 CSI-to-PSRAM capture also passed:

| Requested run | Frames | Bytes | Elapsed | Payload rate | Buffer high-water | Starvation/drops | CSI errors |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 10 s | 42,547 | 653,521,920 | 10.633656 s | 491.663 Mbps | 2 of 4 | 0 / 0 | 0 |
| 60 s | 248,127 | 3,811,230,720 | 60.673121 s | 502.526 Mbps | 2 of 4 | 0 / 0 | 0 |

This stress rate is limited by the synthetic counter16 capture and RLE encoder
production rate. It is not a measurement of the pre-buffered CSI transport
limit, which is 1.846598 Gbps for the current 1920 x 8 packet geometry.

## Simulation and implementation

The FIFO-to-CSI end-to-end simulation passed both cases:

- production: one frame, eight lines, 3840 FIFO words, 7680 two-lane beats
- restart: two frames, four total lines, 1920 FIFO words, 3840 beats

Separate capture/ring/encoder regressions passed, including RLE/RAW boundary
cases and the complete eight-channel synthetic top. The implementation has zero
setup and hold TNS; its minimum reported timing margin is +0.128 ns.

## Scope

The continuous test validates FPGA capture/encoding through P4 CSI RX and its
PSRAM DMA buffers. It does not validate a later DMA2D copy or application-side
consumer. External TLVDS inputs require a separate signal-source board and are
not covered here.

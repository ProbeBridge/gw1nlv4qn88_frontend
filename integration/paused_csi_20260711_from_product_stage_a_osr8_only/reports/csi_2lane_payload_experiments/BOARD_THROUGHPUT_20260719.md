# CSI-2 payload throughput board validation, 2026-07-19

## Scope

These measurements exercise FPGA CSI-2 TX through the ESP32-P4 CSI bridge and
its dedicated DW-GDMA directly into a four-buffer PSRAM ring.  Completed stress
buffers are recycled immediately.  The results therefore prove sustainable
CSI-to-PSRAM capture, not yet the throughput of a downstream USB consumer.

The validated frame is 1920 x 546 RAW8: 546 long packets of 1920 bytes, or
1,048,320 payload bytes per frame.  Every single-shot integrity check expects
FNV-1a `0xd11f88c5` and first word `0x03020100`.

## Integrity matrix

| Build | Lane rate | Geometry | Result | Evidence |
| --- | ---: | ---: | ---: | --- |
| DD | 500 Mbps x2 | 64 x 1 RAW8 | 5/5 | `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_174540.csv` |
| E2 | 500 Mbps x2 | 1920 x 546 RAW8 | 5/5 | `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_174702.csv` |
| E1 | 200 Mbps x2 | 1920 x 546 RAW8 | 3/3 | `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_175243.csv` |

All passing rows have the exact byte count, checksum, and first word, with zero
PHY fatal, packet fatal, boundary, sequence, frame CRC, payload CRC, data-ID,
and corrected-ECC status.

## Frame-gap boundary

The frame gap is programmed in byte-clock cycles at SPI registers `0x13` low
and `0x24` high.

| Lane rate | Byte clock | Last short-test pass | First failure | Safe test value |
| --- | ---: | ---: | ---: | ---: |
| 200 Mbps x2 | 25 MHz | 6 cycles | 3 cycles, boundary/main error | 12 cycles |
| 500 Mbps x2 | 62.5 MHz | 6 cycles | 3 cycles, `main=0x000000e2` | 12 cycles |

At 200 Mbps x2 and a 12-cycle frame gap, a 60.303483-second interval received
2694 frames / 2,824,174,080 bytes at **374.661 Mbps** payload.  At 500 Mbps x2
and the same 12-cycle gap, a 60.257988-second interval received 6730 frames /
7,055,193,600 bytes at **936.665 Mbps** payload.  Both runs had zero starvation,
drop, CSI, CRC, ECC, or frame-boundary errors; ring high-watermark was two of
four buffers.

## Packet-gap boundary

E1 exposes the inter-packet gap at SPI register `0x28`.  Its 200 Mbps x2 board
sweep, with the frame gap fixed at 12 cycles, measured:

| Packet gap | Payload throughput | Result |
| ---: | ---: | --- |
| 64 cycles | 374.631 Mbps | pass |
| 48 cycles | 380.658 Mbps | pass |
| 32 cycles | 386.522 Mbps | pass |
| 24 cycles | 389.520 Mbps | pass |
| 23 cycles | 390.514 Mbps | pass |
| 22 cycles | 0 Mbps | fail, `main=0x000000e6`, boundary `0x00000011` |

The 23-cycle point is a hard short-test boundary, not a production setting.
At 200 Mbps x2, 32 cycles retains nine cycles of margin for only about 0.8%
less payload than 24 cycles.  At 500 Mbps x2 the existing fixed 64-cycle gap is
1.024 us, already close to the 0.92 us boundary observed at 200 Mbps; E3 will
measure the 500 Mbps boundary directly before changing the default.

## Custom packetizer result

The encrypted Gowin packetizer is the byte-clock timing bottleneck, rather than
the CSI-2 header, ECC, CRC, or RAW8 formatting itself.  At 500 Mbps x2, official
build E3 closed at only `+0.081 ns` setup margin with 1757 logic, 1180 registers,
and two BSRAMs.  The fixed-geometry custom FS/RAW8/FE packetizer closes at
`+5.245 ns` with 766 logic, 528 registers, and no BSRAM.  Its bitstream SHA-256
is `0125e7bb92e975e77337122a2d6d9a325dcef4d9b19b5d1e76c0a888361f842d`.

The custom core generates VC0 RAW8 directly, including standard header ECC,
parallel payload CRC, two-lane byte striping, 546 lines, and the FS/FE short
packets.  A full two-frame simulation checks all 548 bursts per frame and both
CRC bytes independently.  The registered shell/PHY-bundle simulation also
checks HS/LP alignment.

The first F1 image used the wrong serialized clock polarity (`AA`) and produced
SoT synchronization errors on both P4 lanes despite correct internal `B8`
telemetry.  Runtime clock inversion passed 10/10 complete frames, and making
that physical polarity the default passed another 3/3 without a control-mask
workaround.  Every passing frame contained exactly 1,048,320 bytes, checksum
`0xd11f88c5`, and first word `0x03020100`, with all CSI error registers clear.
Evidence is in:

- baseline failure: `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_185245.csv`
- runtime polarity proof: `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_185622.csv`
- fixed default polarity: `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_190138.csv`

An F3 diagnostic kept clock ZERO/TRAIL at logic `00` while using active `55`.
It produced all 548 internal bursts but the P4 never recognized clock-lane HS,
and failed 0/3 with no packet-level interrupts.  With the current TLVDS wrapper
and board P/N polarity, F1's logic `FF -> 55` therefore represents the verified
physical HS-0 to forwarded-clock transition.  F3 remains only a failed-control
artifact (`board_matrix_20260719_190958.csv`).

The custom state machine already includes HS EXIT, LPX, PREP, and ZERO around
each packet.  Programming its additional packet gap to zero passed 3/3 full
frames (`board_matrix_20260719_190514.csv`).  A longer stress run recorded a
zero-frame baseline after P4 initialization, then completed 6798 frames /
7,126,479,360 bytes with zero PHY, packet, boundary, CRC, ECC, starvation, or
drop counters.  The 60.882224-second P4 counter delta gives a conservative,
startup-free **936.428 Mbps** payload.  This interval includes the final SPI
disable/read overhead, so it slightly understates throughput while TX is
actually enabled.  The RTL default remains 64 cycles until the zero-gap choice
is also checked at the next lane rate.

At the conservative 64-cycle packet gap, a 60-second TX window completed 6386
frames / 6,694,571,520 bytes, or **892.610 Mbps** payload, again with all error
and drop counters clear and a four-buffer PSRAM-ring high-watermark of two.

The F2 profile removes the runtime packet-gap cone and fixes the gap at zero.
At 800 Mbps x2 (100 MHz byte clock), it closes with zero setup/hold violations,
worst setup `+0.311 ns`, worst hold `+0.708 ns`, and byte-clock Fmax
`103.206 MHz`.  It uses 702 logic, 520 registers, no BSRAM, three OSER8s, two
DCSs, and one rPLL.  The frozen board artifact is:

`../csi_custom_tx_experiments/artifacts/f2_11fe1f48/f2_800m_timing_clean.fs`

Its SHA-256 is
`11fe1f48b9fd8e86a96d990d8c6b1ee53e02e51425d1f476ea3d902cbecadb7b`.
The frozen directory includes the exact source snapshot, synthesis netlist,
PNR reports, two passing simulations, and a verified hash manifest.

F2 passed one initial and then 10/10 repeated complete-frame captures.  Every
frame had the exact 1,048,320-byte count, checksum `0xd11f88c5`, and first word
`0x03020100`, with all PHY, packet, boundary, sequence, CRC, ECC, and corrected
ECC counters clear.  Evidence is in:

- first 800 Mbps pass: `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_194317.csv`
- 10/10 repeat: `../csi_bank25_matrix_clockfix/board/board_matrix_20260719_194418.csv`

A 60-second continuous 800 Mbps x2 stress window completed 10,548 frames /
11,057,679,360 bytes.  The 60.771745-second initialized P4 counter delta gives
a conservative **1,455.634 Mbps** payload rate; dividing by the deliberate
60-second TX interval gives **1,474.357 Mbps**.  The difference is SPI
start/stop/status overhead.  All CSI and DMA error counters remained zero,
with no starvation or drops and a PSRAM-ring high-watermark of two of four.

## 1 Gbps/lane result

F4C reaches the GW1N-4 TLVDS target ceiling of 1,000 Mbps on each of two data
lanes. It keeps F2's verified physical clock convention and zero packet gap,
then removes the remaining 125 MHz critical cones with independent one-hot
next-state equations, parallel state-output predecode, and local phase
counters. PNR reports zero setup/hold violations, setup slack `+0.599 ns`, hold
slack `+0.536 ns`, and byte-clock Fmax `135.111 MHz`. Resources are 705 logic,
536 registers, no BSRAM, three OSER8s, two DCSs, and one rPLL.

Ten independent single-frame captures passed 10/10. Every capture contained
exactly 1,048,320 bytes, checksum `0xd11f88c5`, first word `0x03020100`, 548 HS
bursts, and 548 SoT bytes. All P4 PHY, packet, boundary, sequence, CRC, data-ID,
and ECC status fields were zero. Evidence is in
`../csi_custom_tx_experiments/build_f4c_custom_2lane_1000m_predecode/board/repeat10_board_matrix.csv`.

The 60-second continuous run completed 13,188 frames / 13,825,244,160 bytes.
Subtracting the initialized baseline from the final P4 counter gives
60.788783 seconds and a conservative **1,819.447 Mbps** payload rate. Dividing
by the deliberate 60-second host wait gives a nominal **1,843.366 Mbps**, but
that value includes SPI enable/disable latency. The exact steady-state RTL
schedule is 571,358 byte clocks per frame, giving **1,834.787 Mbps** or
**91.739%** of the 2 Gbps aggregate physical line rate. At that schedule,
13,188 frames occupy 60.280554 seconds, within the logged host timing bounds.
The four-buffer PSRAM ring reached a high-watermark of two; starvation, drops,
CSI error status, CRC/ECC faults, and DMA errors all remained zero. The raw
evidence is
`../csi_custom_tx_experiments/build_f4c_custom_2lane_1000m_predecode/board/stress_60s_20260719_203308.log`.

The frozen board image is
`../csi_custom_tx_experiments/build_f4c_custom_2lane_1000m_predecode/f4c_1000m_timing_clean.fs`
with SHA-256
`dc735c38f668e53e1acb783d4a8c68977d404b18bd377fa28de10ccaec0d1eba`.

The 47,198 non-payload clocks in each current frame consist of 43,840 clocks
for 548 data-lane D-PHY LPX/PREP/ZERO/TRAIL/EXIT sequences, 2,190 clocks for
CSI SoT/header/CRC, 1,092 line staging clocks, and 76 frame-clock/scheduler
clocks. The per-packet data-lane transitions are therefore the dominant loss.

For a data-link profile, the highest-return next step is to reshape the same
1,048,320-byte buffer as 32760 x 32 RAW8. Word count 32760 and P4 bridge
HADR=4095/VADR=32 are supported by the current receiver ABI. Reducing the
frame from 548 to 34 bursts while retaining all current D-PHY margins gives a
cycle-model ceiling of **1,988.641 Mbps**, or **99.432%**. The FPGA change must
widen the payload-word index from 10 to 14 bits and then repeat timing and
board validation; this profile has not yet been built or tested at 1 Gbps.

## P4 DMA path

The current receiver already supplies PSRAM addresses directly to the CSI
driver.  ESP-IDF connects the CSI bridge FIFO as the source of a dedicated
DW-GDMA channel and the caller buffer as its memory destination.  ESP32-P4
DMA2D has M2M/JPEG/PPA routes but no CSI peripheral handshake route, so adding
DMA2D would require an internal-RAM staging copy after CSI reception rather
than replacing the current direct transfer.

Keep the direct CSI-to-PSRAM path unless a future rate test shows clean PHY and
packet status but destination-dependent DW-GDMA loss.  CPU consumers must keep
explicit DMA-to-CPU cache invalidation and ownership states; the immediate
recycle stress mode intentionally does not model that backlog.

# F4c 1 Gbps/lane Timing-Clean Result

Frozen on 2026-07-19 after protocol simulation, shell simulation, synthesis,
place-and-route, and timing-report review.

## Profile

- Two CSI-2 data lanes, RAW8 VC0, 1920 bytes by 546 lines
- 1000 Mbps per lane, 500 MHz OSER8 fast clock, 125 MHz byte clock
- Build ID `0xf4`; byte-clock metadata `125000 kHz`
- Packet gap fixed at zero
- Frame scheduler fixed to the maximum-bandwidth zero-gap behavior; legacy
  frame-gap SPI registers remain readable and writable but do not delay frames
- F2 protocol phase counts retained: LPX/PREP 8, data zero 32, clock zero 24,
  trail 16, and exit 16 byte-clock cycles

## Verification

- Protocol simulation: PASS, two complete frames, 2 x 548 bursts, ECC, CRC,
  byte striping, all phase-cycle counts, and zero packet gap
- Shell simulation: PASS, full profile phase counts, 548 bursts, HS/LP bundle
  alignment, telemetry, packet-gap ABI, build ID, lane-rate metadata, and
  24-bit byte-clock metadata
- Setup violations: 0; worst setup slack: `+0.599 ns`
- Hold violations: 0; worst hold slack: `+0.536 ns`
- Byte-clock Fmax: `135.111 MHz`
- Setup critical path: `line_number[2]` to `packet_kind[1]`, four logic levels
- Hold critical path: `state[19]` to `frame_number[0]` clock enable
- Logic: 705; registers: 536; BSRAM: 0
- OSER8: 3; DCS: 2; rPLL: 1

The one-hot FSM uses independent next-state equations rather than a generic
priority case. Serializer data is a parallel masked predecode, each timed D-PHY
phase has a local counter, and telemetry counters use pipelined high-byte carry.
Telemetry values are exact after the one-cycle carry settles and naturally wrap
instead of saturating.

## Frozen Artifact

- File: `f4c_1000m_timing_clean.fs`
- SHA-256: `dc735c38f668e53e1acb783d4a8c68977d404b18bd377fa28de10ccaec0d1eba`
- Last modified: `2026-07-19 20:20:37.770 +08:00`
- Design-source manifest SHA-256: `9c36e9c9c73cc7f2e02845fc97d278fe1e19bbc0ee41520722488e719303b3a4`
- Latest design-source modification: `2026-07-19 20:19:29.842 +08:00`

The frozen `.tr`, resource report, and synthesized netlist are in `reports/`.
`sim_protocol.log` and `sim_shell.log` are the final full-profile simulation
logs.

## Board Verification

The frozen image was loaded into GW1N-4 SRAM through OpenOCD at 10 MHz. The
programmer verified JTAG ID `0x1100381b` and final SRAM status `0x0001f020`.

P4 single-frame capture passed 10/10 independent receiver/TX restarts. Every
run received exactly 1,048,320 bytes with checksum `0xd11f88c5`, first word
`0x03020100`, 548 HS bursts, and 548 SoT sync bytes. All PHY, packet, boundary,
sequence, frame CRC, payload CRC, data-ID, and corrected-ECC status fields were
zero. The split active-cycle diagnostic counter naturally wraps at 16 bits;
one frame therefore reads 28,366 rather than saturating at 65,535.

A 60-second continuous CSI-to-PSRAM DMA stress window completed 13,188 frames
and 13,825,244,160 payload bytes. The initialized P4 counter delta was
60.788783 seconds, giving a conservative 1,819.447 Mbps payload rate. Dividing
by the deliberate 60-second host wait gives a nominal 1,843.366 Mbps, but that
estimate includes SPI enable/disable latency. The cycle-exact steady frame
period is 571,358 byte clocks, so sustainable payload is 1,834.787 Mbps, or
91.739% of the two-lane 2 Gbps aggregate line rate; 13,188 frames occupy
60.280554 seconds. The four-buffer PSRAM ring reached a high-watermark of two
with zero starvation, drops, CSI errors, or DMA errors.

Board evidence is frozen under `board/`: `repeat10_board_matrix.csv` and its
raw log contain the 10/10 test, while `stress_preflight_5s_20260719_203031.log`
and `stress_60s_20260719_203308.log` contain the continuous results.
`openocd_sram_program_20260719.log` records the 10 MHz SRAM load checks.

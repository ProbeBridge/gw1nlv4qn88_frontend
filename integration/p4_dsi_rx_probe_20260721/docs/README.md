# P4 DSI to FPGA RX Probe

This isolated image replaces the former FPGA-to-P4 CSI transmitter. Program
this image before enabling the P4 DSI transmitter: FPGA pins 79-84 are inputs
only in this design.

## Physical mapping

| P4 DSI signal | FPGA logical signal | LQ144 N/P pins | Former CSI group |
| --- | --- | --- | --- |
| CLK | `dsi_hs_clk` | 81/82 | D1 |
| D0 | `dsi_hs_d0` | 79/80 | CLK |
| D1 | `dsi_hs_d1` | 83/84 | D0 |

LP pins follow the same permutation. The MIPI RX IP uses `LP[0]=N` and
`LP[1]=P`.

The controller boots in release-hold, with both termination branches forced
off and automatic entry detection inhibited. After P4 issues clear and arm, it
samples clock and data lane 0 in the external 50 MHz domain and locks each
termination after the corresponding `LP11 -> LP01 -> LP00` entry. Data
termination and `data_hs_en` assert together. They remain asserted until an
SPI arm, clear, or release command. Release forces both termination branches
off and inhibits further automatic LP entry detection; clear, arm, or force
explicitly resumes receiver operation.

## SPI registers

The existing SPI bridge uses mode 0. Read/write commands are `0x03`/`0x02`
with four address bytes (only the low byte is decoded); reads return data in
the sixth byte. `0x0b` streams up to 127 trace bytes starting at the trace
address.

| Address | Access | Description |
| --- | --- | --- |
| `0x00` | R | Probe ID, `0xd5` |
| `0x01` | R | Build/version, `0x22` |
| `0x02` | W | bit0 arm (clear hold and release current termination), bit1 clear, bit2 force HS, bit3 trace address zero, bit4 release-hold |
| `0x03` | R | status: safe, ready-any, done, active, HS, rate-live, byteclk-seen, present |
| `0x04` | R | D-PHY `ready[3:0]` (known to be tied low by this GW1N IP build) |
| `0x05` | R | `{2'b0, LP_D1, LP_D0, LP_CLK}` |
| `0x06-0x07` | R | latest lane 0/lane 1 bytes |
| `0x08-0x0a` | R | recovered byte-clock edge count, little-endian |
| `0x0b` | R | rate-window exponent, 20 |
| `0x0c-0x0e` | R | byte clocks in the last 2^20 osc50 cycles |
| `0x10-0x11` | R | LP-to-HS data entry count |
| `0x12-0x13` | R | lane 0 `0xb8` count |
| `0x14-0x15` | R | lane 1 `0xb8` count |
| `0x16-0x17` | R | trace capture count, 0-512 |
| `0x18-0x1b` | R | frozen trace hash |
| `0x1c-0x1f` | R | last frozen trace word |
| `0x20-0x21` | R/W | trace word address, 9 bits |
| `0x22` | R | trace format version, 1 |
| `0x23` | R | burst/read state |
| `0x24-0x27` | R | selected trace word, little-endian; reading `0x27` advances |
| `0x28` | R | `{5'b0, release_hold, data_term_en, clk_term_en}` |

Trace word format is `{sample_index[3:0], data_hs_en, data_hs_en,
ready[3:0], LP_CLK[1:0], LP_D1[1:0], LP_D0[1:0], lane1[7:0], lane0[7:0]}`.
Bits 27 and 26 are deliberately identical copies of the sampled HS state in
format version 1; termination state is read separately from register `0x28`.
One 512x36 BSRAM stores 512 valid 32-bit words.

At 1 Gbps/lane, an ideal recovered byte clock contributes 2,621,440 counts
per 2^20-cycle rate window. The measured frequency is
`delta * 50,000,000 / 1,048,576`.

The main implementation is constrained for the initial 80 Mbps/lane test plus
30% frequency margin: 104 Mbps/lane, 52 MHz forwarded HS clock, and 13 MHz
recovered byte clock. It is not a 1 Gbps signoff build.

## Bring-up order

1. Keep P4 DSI disabled and program the RX probe image.
2. Confirm ID `0xd5`, version `0x22`, LP idle `11`, and release status
   `0x28=0x04`.
3. Issue clear and arm while P4 DSI remains disabled, then confirm `0x28=0`.
4. Configure P4 for continuous clock and continuous test data, initially at
   80 or 100 Mbps/lane with LP blanking disabled.
5. Enable P4 DSI, then confirm byte-clock count/rate, HS entry, and a completed
   512-word trace.
6. Inspect raw bytes and `0xb8` counters before adding any DSI packet parser.

The existing FPGA-side TX resistor network is not the documented 50-ohm-per-
leg RX network. Low-rate success is useful for connectivity, but a failure is
not conclusive and 1 Gbps/lane cannot be treated as production-qualified
without correcting the termination network.

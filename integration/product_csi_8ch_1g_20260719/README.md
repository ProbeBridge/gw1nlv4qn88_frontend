# 4-channel capture to 2-lane CSI-2 product integration

This build combines the four-channel IDES8 capture/statistics/encoder path
with the timing-clean custom CSI-2 transmitter at 1 Gbps per lane. It targets
GW1N-LV4LQ144C6/I5 and identifies itself as version `0xc8`, build `0xc4`.
The project and top-level filenames retain their legacy `8ch` names so existing
board scripts keep working; the physical capture ports and active datapath are
four channels.

## Fixed configuration

- External reference: the `osc_50m` top-level port is the board oscillator on
  package pin 98. Despite its legacy name, it is not an on-chip oscillator.
- Sample clock: an rPLL referenced by external `osc_50m` generates 80 MHz
  FCLK and 20 MHz PCLK, or 160 MS/s per channel.
- Encoder/control clock: external `osc_50m` is used directly at 50 MHz. The
  32-bit raw-ring read and frame-FIFO write ports therefore peak at 1.6 Gbps.
- CSI clocking: 125 MHz byte clock; 500 MHz data and quadrature clock serializers.
- CSI format: two lanes, RAW8, 1920 bytes per line, eight lines per frame.
- Default input: synthetic counter16, all four channels enabled.
- CSI starts automatically after at least one complete 480-word line is present.
- Triggering marks E3 blocks but never gates or stops the continuous stream.

The 4096 x 32-bit asynchronous frame FIFO uses eight BSRAMs in parallel. Each
physical BSRAM stores one 4-bit slice at depth 4096; they are not independent
512-word banks and are not partitioned by channel. A 1920 x 8 frame occupies
3840 words (15,360 bytes), leaving 256 physical words (1024 bytes).

The four-channel raw ring uses the remaining two 512 x 36 BSRAMs as one
1024 x 36 logical memory. Its address is
`{slot[2:0], channel[1:0], word[4:0]}`: slots 0 through 3 occupy the first
physical BSRAM and slots 4 through 7 occupy the second. Each slot holds 32
32-bit words plus two four-bit statistics fields for each of four channels,
or 128 raw bytes per channel. The eight slots retain 8192 samples per channel
(51.2 us at 160 MS/s). The complete build therefore intentionally uses all
10 BSRAM blocks: eight for the frame FIFO and two for the raw ring.

The FIFO ports provide 1.600 Gbps write bandwidth and 4.000 Gbps read bandwidth.
The two CSI lanes emit 16 payload bits per 125 MHz byte-clock cycle, so the
payload-state peak remains 2.000 Gbps. Including packet and line overhead plus
the current five-cycle-per-line FIFO adapter latency, a pre-buffered 1920 x 8
frame takes 8318 byte-clock cycles and carries payload at 1.846598 Gbps
(92.3299% link efficiency). Increasing FIFO depth does not raise this link-rate
limit. The four-channel worst-case RAW source rate is 640 Mbps, while the
three-word E3 header raises an all-RAW encoded block stream to 655 Mbps. The
50 MHz x 32-bit encoder/FIFO write port supplies 1.600 Gbps peak bandwidth.
The current worst-case RLE service path completes in 311 of the 320 clocks
between source blocks, so sustained throughput passes but has only nine clocks
(2.81%) of service reserve. This is a checkpoint, not a 30%-margin signoff.

## Clock source policy

On-chip oscillator primitives (`OSC*` and `ROSC*`) are forbidden unless a
human explicitly authorizes a reviewed source change. There is deliberately no
command-line bypass. `build.ps1` and the parallel PNR flow audit every enabled
and transitively included Verilog source before synthesis, then audit the
synthesized netlist and pin report. The required clock tree is one external
pin-98 input buffer feeding both rPLLs, plus one CLKDIV and two DCS instances;
the accepted on-chip oscillator count is zero. The rPLL setting
`CLKFB_SEL="internal"` selects internal PLL feedback and does not select an
oscillator source.

The product geometry remains 1920 x 8 because 1920 is the validated P4 line
width limit. The earlier 32760 x 32 experiment merely preserved the same total
byte count as 1920 x 546 (`1920 * 546 == 32760 * 32`) while reducing packet
overhead; it was not a supported P4 mode and is not used here.

## SPI registers

The main control registers are `0x00` version, `0x01` build ID, `0x04` capture
enable, `0x05` four-channel mask, and `0x07[0]` synthetic-source select.
Dynamic sample-rate programming remains unavailable.

The streaming trigger registers are:

| Address | Meaning |
| --- | --- |
| `0x18` | `[0]` enable; `[2:1]` mode: level, rising, falling, reserved. |
| `0x19-0x1a` | Channel mask, little-endian. Only low four bits are legal and at least one bit must be set. |
| `0x1b-0x1c` | Per-channel trigger value, little-endian. |
| `0x1d` | `[0]` armed, `[1]` fired; `[2]` complete is reserved and currently zero. |
| `0x1e-0x21` | Reserved for trigger location status; currently zero because the PC reconstructs exact position. |
| `0x22` | Command: write `0x01` to ARM or `0x02` to ACK/disarm and clear sticky fired. |

Configure before capture, start the continuous stream, then ARM after the P4
history ring is prefilled. An ARM request remains pending until the next
complete 1024-sample source-block boundary; status `armed` becomes visible only
after that boundary is accepted. If samples 0 through 7 trigger on the boundary
cycle, status can advance directly from pending to `fired`. This guarantees
that a marked block contains no pre-ARM samples and lets the PC find the exact
event by scanning it from offset zero. Configuration writes are guarded while
ARM is pending, armed, or fired; ACK clears all three states. The physical IRQ
is the synchronized sticky fired level; normal SPI transactions no longer
toggle it. E3 `W0[23]` marks the triggered block. Each 1024-sample source block
produces only the group-0 four-channel record.

The frame and CSI page is:

| Address | Meaning |
| --- | --- |
| `0x34` | Write `0x02` to clear the ring, encoder, frame FIFO, and CSI datapath. FIFO pop (`0x01`) is disabled. |
| `0x35` | `[7:0]`: pop-valid, encoder-error, capacity-stop, accepted-write, underflow, overflow, full, empty. Pop-valid and accepted-write are fixed low. |
| `0x36-0x37` | Little-endian FIFO level in 32-bit words; full capacity saturates at 4095. |
| `0x38` | `[7:0]`: PLL lock, HS ready, packetizer busy, HS clock enable, HS data enable, payload underflow, adapter underflow, protocol error. |
| `0x39` | Lines per frame, fixed at 8. |
| `0x3a-0x3b` | Little-endian bytes per line, fixed at 1920 (`0x0780`). |
| `0x3c-0x3d` | Accepted-word count, currently fixed at zero. |
| `0x3e-0x3f` | Little-endian encoder release count. |

CSI exclusively owns the FIFO read port, so SPI frame-pop and burst reads return
no payload data.

## Build and verification

Run `./build.ps1` for synthesis and place-and-route. Run `./run_modelsim.ps1`
for FIFO-to-CSI end-to-end tests at the production 1920 x 8 geometry and a
two-frame restart case. Run `./run_trigger_modelsim.ps1` for the streaming
detector, eight-slot tag/encoder and raw-ring boundary tests, plus the
register-command tests. The latest four-channel `0xc4` main-workspace build
uses the timing-driven place-1/route-1 strategy. Its bitstream SHA256 is
`337965c74d5605d3c420e3f4488fa84cbf05e02d432095b9da5dc1016ccd302a`.

The four-channel checkpoint uses 2885/4608 logic (63%), 1860/3756 registers
(50%), 1842/2304 CLS (80%), 10/10 BSRAM, four IDES8, three OSER8, two rPLLs,
two DCS and one CLKDIV. Setup and hold have zero violated endpoints; the global
minimum reported slack is +0.484 ns. Recovery and removal are also positive
among the paths left under STA. One exact setup exception covers only the three
CSI OSER8 RESET pins released while both serializer DCS outputs are held at
zero; their recovery safety is established by the stopped-clock sequence test.

The reported Fmax values are 60.793 MHz for the 50 MHz encoder/control domain,
136.190 MHz for the 125 MHz CSI byte domain, and 65.551 MHz for the 20 MHz
sample-parallel domain. Using reserve `1 - target/Fmax`, their clock-period
reserves are 17.8%, 8.2%, and 69.5% respectively. The first two do not meet the
30% product objective and must not be represented as production timing signoff.
The 80 MHz FCLK and 500 MHz serializer clocks feed hard I/O resources and have
no fabric timing paths from which Gowin can report an Fmax. See
`docs/2026-07-20_c4_external_clock_pnr_checkpoint.md` for the exact scope and
options, and
`board_validation/2026-07-20_8ch_1g_csi_validation.md` for the earlier P4
transport baseline.

## Flow-control limits

- CSI waits for one line, not a complete eight-line frame. Stopping with fewer
  than eight available lines leaves the packetizer waiting and no frame-end is
  sent. A final partial line of 1 to 479 FIFO words is not transmitted; the next
  capture START clears it. EOF padding and session-tail drain are not supported.
- A whole encoded frame that fails FIFO admission sets sticky `capacity_stop`;
  draining the FIFO does not automatically resume capture.
- Partial transport-frame padding and explicit end-of-stream flushing are not
  implemented.

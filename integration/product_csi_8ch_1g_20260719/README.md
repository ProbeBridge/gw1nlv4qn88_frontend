# 8-channel capture to 2-lane CSI-2 product integration

This build combines the eight-channel IDES8 capture/statistics/encoder path
with the timing-clean custom CSI-2 transmitter at 1 Gbps per lane. It targets
GW1N-LV4LQ144C6/I5 and identifies itself as version `0xc8`, build `0xc2`.

## Fixed configuration

- Sample clock: 80 MHz FCLK and 20 MHz PCLK, or 160 MS/s per channel.
- Encoder clock: 83.333 MHz from CSI PLL `CLKOUTD3` through `CLKDIV/2`.
- CSI clocking: 125 MHz byte clock; 500 MHz data and quadrature clock serializers.
- CSI format: two lanes, RAW8, 1920 bytes per line, eight lines per frame.
- Default input: synthetic counter16, all eight channels enabled.
- CSI starts automatically after at least one complete 480-word line is present.

The 4096 x 32-bit asynchronous frame FIFO uses eight BSRAMs in parallel. Each
physical BSRAM stores one 4-bit slice at depth 4096; they are not independent
512-word banks and are not partitioned by channel. A 1920 x 8 frame occupies
3840 words (15,360 bytes), leaving 256 physical words. The raw ring uses the
remaining two BSRAMs, so the device uses all 10 BSRAM blocks.

The FIFO ports provide 2.667 Gbps write bandwidth and 4.000 Gbps read bandwidth.
The two CSI lanes emit 16 payload bits per 125 MHz byte-clock cycle, so the
payload-state peak remains 2.000 Gbps. Including packet and line overhead plus
the current five-cycle-per-line FIFO adapter latency, a pre-buffered 1920 x 8
frame takes 8318 byte-clock cycles and carries payload at 1.846598 Gbps
(92.3299% link efficiency). Increasing FIFO depth does not raise this link-rate
limit.

## SPI registers

The main control registers are `0x00` version, `0x01` build ID, `0x04` capture
enable, `0x05` eight-channel mask, and `0x07[0]` synthetic-source select.
Dynamic sample-rate and trigger programming are intentionally unavailable.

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
two-frame restart case. The validated bitstream SHA256 is
`eb52e717eba70459329183673db3874f2e846f93ae12a984b6bf2b947c5f5dda`.

The timing-clean build uses 3227/4608 LUT logic, 2325/3756 registers,
2014/2304 CLS, 10/10 BSRAM, eight IDES8, three OSER8, and two rPLLs. Setup,
hold, recovery, removal, and minimum-pulse-width checks pass; the global minimum
margin is +0.128 ns. See `board_validation/2026-07-20_8ch_1g_csi_validation.md`
for P4 results.

## Flow-control limits

- CSI waits for one line, not a complete eight-line frame. Stopping with fewer
  than eight available lines leaves the packetizer waiting and no frame-end is
  sent.
- A whole encoded frame that fails FIFO admission sets sticky `capacity_stop`;
  draining the FIFO does not automatically resume capture.
- Partial transport-frame padding and explicit end-of-stream flushing are not
  implemented.

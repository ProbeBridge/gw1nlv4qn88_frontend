# P4 DSI raw Fmax sink (d5/24 and d5/25)

This is an independent, timing-focused image for measuring the maximum P4 DSI
payload rate. It does not replace or modify the d5/23 raw/transport checker.

## Clocking and wire format

- The only fabric reference is the board `osc_50m` input. No Gowin internal
  oscillator is instantiated.
- The exploratory constraint is 1 Gbps/lane: 500 MHz forwarded DDR clock and
  a divide-by-4 generated 125 MHz byte clock, with no additional timing
  margin. Only the protected RX `u_DHCEN/CE` asynchronous enable path is cut;
  the HS and byte clocks retain their generated-clock relationship.
- The existing two-lane TLVDS 1:8 MIPI RX IP and current LQ144/ribbon pin map
  are reused. The project does not assume that the forwarded clock pin must be
  a GCLK pin.
- A valid SoT establishes a burst and clears a 16-bit sliding header window.
  The scanner accepts only the exact pre-registered target header made from DT
  `0x0e`, the configured WC, and its ECC. EoTp, HS trail, zero blanking, short
  packets, and non-target long packets are otherwise ignored instead of being
  dynamically parsed. WC must be nonzero, even, and match registers
  `0x2d/0x2e`; the reset register value is 2048.
- Each target packet is self-describing: its first low byte is the packet seed,
  its first high byte must equal seed plus one, and every later byte must
  increment modulo 256. The seed byte is excluded from pattern BER because it
  has no fixed cross-packet value, but it remains covered by the native DSI
  CRC16. Every valid target packet is countable immediately; there is no
  cross-packet phase lock or calibration packet. CRC16 uses an explicit 16-bit
  parallel matrix.

## Statistics ABI

FPGA ID/version are `d5/24`. Safety registers `0x00..0x15` and `0x28` retain
the d5/23 layout. Write `0x01` to `0x29` to clear statistics and `0x02` to
request an atomic snapshot. Poll status `0x2a` bit 0 for a toggled ack, write a
selector to `0x2f`, then read the little-endian 64-bit value at `0x30..0x37`.

| Selector | Value |
| --- | --- |
| 0 | external-50-MHz cycles |
| 1 | recovered byte-clock edges |
| 2 | SoT count |
| 3 | completed target packets |
| 4 | completed target DSI payload bytes |
| 5 | CRC- and pattern-clean raw bytes |
| 6 | native CRC16 failures |
| 7 | zero (CRC32C is not present) |
| 8 | raw pattern bit errors |
| 9 | raw pattern bits checked, `(WC - 1) * 8` per target packet |
| 10 | zero (sequence checking is not present) |
| 11 | header ECC / target-WC protocol errors |

A statistics clear does not reset the parser. A target packet that straddles
the clear event is deliberately excluded from the new epoch. It also flushes
every delayed packet-completion stage, so the following target is counted
immediately without requiring a new SoT. `good_user_bytes` still credits the
full WC only when CRC16 and all non-seed pattern checks are clean. Snapshot
buses are held stable until the next request and captured only after a
synchronized toggle acknowledgement.

`protocol_errors` is intentionally narrow for this throughput image. It counts
only a candidate whose first word exactly matches target DT and configured WC
low byte, whose next WC high byte also matches, but whose ECC byte differs from
the precomputed value. Wrong-WC candidates, arbitrary trail words, and
non-target packets do not increment it.

## Commands

```powershell
.\scripts\run_p4_dsi_raw_fmax_modelsim.ps1
.\scripts\run_gowin_p4_dsi_raw_fmax_lq144.ps1
```

The second command is provided for the parent Fmax sweep. It is intentionally
not run as part of the RTL-only construction step.

## Experimental custom TLVDS RX

`variants/custom_rx` replaces only the generated MIPI RX front end. The
default project still instantiates the vendor IP, and its known-good bitstream
is not overwritten. The custom front end contains:

- `TLVDS_IBUF -> DHCEN(CE=0)` for the forwarded HS clock, followed only by
  dedicated `CLKDIV/4` and `IDES8.FCLK` loads;
- `TLVDS_IBUF -> IODELAY -> IDES8` for each data lane;
- a pipelined byte-clock-domain B8 detector and bit aligner, with independent
  0..7-bit shifts for the two lanes;
- the same LP IOBUF receive/low-termination behavior as the generated IP; and
- compile-time `DATA0_DLY` and `DATA1_DLY` IODELAY tap parameters. The checked
  baseline sets both to zero in
  `variants/custom_rx/pb_p4_dsi_raw_fmax_customrx_select_20260721.v`.

The raw HS input has no fabric-register endpoint in the synthesized netlist.
The only consumer of `hs_clk_input` is `DHCEN.CLKIN`; the DHCEN output feeds
the dedicated CLKDIV and IDES8 clock ports. Consequently the timing report
says `No timing paths to get frequency of dsi_hs_clk_target500`, rather than
reporting the vendor IP's raw-HS `opensync` fabric path.

The full checker variant was implemented with Gowin V1.9.12.03 for
GW1N-LV4LQ144C6/I5. Results at the exploratory 125 MHz byte-clock constraint:

| Metric | Vendor-IP baseline | Custom RX |
| --- | ---: | ---: |
| Byte-clock Fmax | 89.034 MHz | 92.529 MHz |
| Worst setup slack | -3.232 ns | -2.807 ns |
| Byte-clock TNS | -149.325 ns | -32.780 ns |
| Hold-violated endpoints | 0 | 0 |
| Logic | 2580 / 4608 (56%) | 2529 / 4608 (55%) |
| Registers | 2262 (61%) | 2097 (56%) |
| CLS | 1968 / 2304 (86%) | 1898 / 2304 (83%) |
| IDES8 / IODELAY / DHCEN / CLKDIV | 2 / 2 / 1 / 1 | 2 / 2 / 1 / 1 |

The custom RX is therefore no longer the worst setup path, but the complete
checker still does not close at 125 MHz. Its current critical paths are the
existing target-header scanner and statistics logic. Absence of a raw-HS
fabric path proves removal of that routing bottleneck; it does not by itself
prove the dedicated I/O primitives operate error-free at 1 Gbps/lane.

Current functional limitations are intentional for this experiment. DHCEN is
always conductive, alignment locks to the first simultaneous two-lane B8
window after `data_hs_en`, inter-lane skew must be below one raw byte, and
there is no automatic re-lock while `data_hs_en` remains asserted. Static
IODELAY tap sweeps and hardware BER testing remain required before using this
front end outside an Fmax experiment.

Run the isolated checks with:

```powershell
.\scripts\run_p4_dsi_custom_rx_aligner_modelsim.ps1
.\variants\custom_rx\run_gowin_custom_rx_lq144.ps1
```

The custom bitstream is generated at
`variants/custom_rx/impl/pnr/fpga_p4_dsi_raw_fmax_customrx_lq144.fs`. The
verified build has SHA-256
`D71C449DDF72C4351FAD024D0D90C3CFCBA8F426BA0A894F838487A48654C39E`.

## 2026-07-22 HBProbe integration and hardware result

The consolidated hardware report is
`../reports/hardware_crc25_official_vs_custom_20260722.md`.

The P4 transmitter is now an optional module in the main HBProbe firmware,
not a replacement test application. CMSIS-DAP, USB bridge, logic-analyzer,
FPGA programming, and CSI functions remain compiled in. DSI defaults to off,
uses a shared MIPI/LDO owner, and blocks FPGA/JTAG mutation while active. A
USB reset or detach requests teardown from a dedicated lifecycle task rather
than deinitializing the DSI peripheral in the USB callback.

The final custom hardware baseline is the `d5/25` CRC16 profile at
`variants/custom_rx_crc16_dynamic_125`, with both data-lane IODELAY taps set
to 34. At 720 Mbps/lane, 80 MHz pixel clock, and 1920x4092 RGB565 geometry,
three final one-second runs passed with zero CRC16 and protocol errors.
Effective payload was 1277.393 to 1277.424 Mbps. The saved result is:

```text
reports/hardware_crc25_custom_rx_t34_720_1920x4092_spi_release_repeat3_20260722.csv
```

The final HBProbe firmware exposes explicit FPGA-SPI release request `0x96`.
Dynamic-delay, trace, and general FPGA-SPI commands release SPI3 on every exit
path. Hardware verified `delay-status` and `delay-set` followed immediately by
SWD SPI initialization, DSI rejection while SWD owns SPI3, and successful
OpenOCD SRAM programming at 10 MHz after DSI STOP. Final state is DSI OFF,
termination `0x04`, taps 34/34, SPI3 free, and SWD dedicated mode enabled.

An official-RX `d5/25` A/B run passed through 586 Mbps/lane, began producing
CRC failures at 588 Mbps/lane, was almost entirely corrupt at 600 Mbps/lane,
and did not establish a usable link at 720 or 800 Mbps/lane. The saved result
is:

```text
reports/hardware_crc25_official_rx_rate80_800_h64_20260722.csv
```

Therefore the simplified RX is the current best implementation on this board,
but 1 Gbps/lane is not validated. The present interconnect was laid out for
FPGA-to-P4 transmission. Gowin's TLVDS MIPI RX topology instead expects each
HS conductor to reach its corresponding LP pin through about 50 ohms so that
driving the LP pins low supplies the HS termination. The current roughly
100-ohm-per-leg network is a likely high-rate limitation. Converting all six
HS-to-LP legs to about 50 ohms (for example, paralleling each existing
100-ohm resistor with another 100 ohms) is the next meaningful hardware test;
a single 100-ohm resistor across a differential pair is not equivalent to
that documented common-mode termination topology.

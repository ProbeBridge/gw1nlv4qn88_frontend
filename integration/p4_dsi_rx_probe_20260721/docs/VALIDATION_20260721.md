# P4 DSI RX probe validation

## Scope

This image is an isolated two-lane P4 DSI transmitter to FPGA receiver probe.
It uses only the board's external 50 MHz clock on pin 98. The synthesized
netlist contains no `OSC`, `OSCH`, `ROSC`, `PLL`, or `RPLL` primitive.

The ribbon permutation is:

| P4 DSI | FPGA RX | LQ144 pins N/P |
| --- | --- | --- |
| CLK | former CSI D1 | 81/82 |
| D0 | former CSI CLK | 79/80 |
| D1 | former CSI D0 | 83/84 |

The final pin report classifies all six HS pins as `in`, `LVDS25`, bank 1 at
2.5 V. Program this image while P4 DSI is disabled, before enabling its DSI
transmitter.

## Reproduction

```powershell
integration\p4_dsi_rx_probe_20260721\scripts\run_p4_dsi_rx_probe_modelsim.ps1
integration\p4_dsi_rx_probe_20260721\scripts\run_gowin_p4_dsi_rx_probe_lq144.ps1
```

ModelSim result:

```text
PASS tb_pb_p4_dsi_rx_probe_core_20260721
Errors: 0, Warnings: 0
```

The test covers power-on release-hold and `0x28=0x04`, independent clock/data
LP entry detection, persistent release-hold (including repeated LP entry while
held), arm/clear/force hold exit, 512 consecutive trace writes, B8 counters,
rolling hash, trace RAM reads, register mapping, and burst address advancement.

## Final implementation

The initial hardware test is 80 Mbps/lane. Static timing uses a 30% frequency
margin, so the constrained line rate is 104 Mbps/lane:

| Clock | Constraint | Achieved Fmax | TNS |
| --- | ---: | ---: | ---: |
| external oscillator | 50.000 MHz | 68.179 MHz | 0.000 ns |
| forwarded DSI HS clock | 51.999 MHz | 64.010 MHz | 0.000 ns |
| recovered byte clock | 13.000 MHz | 97.736 MHz | 0.000 ns |

The report has zero setup-violated endpoints and zero hold-violated endpoints.
Worst reported setup slack is +1.804 ns and worst hold slack is +0.539 ns.
The 30% constraints cover the forwarded and recovered internal clocks; they do
not model the external D-PHY eye, board skew, or receiver sampling aperture.

Resource use:

| Resource | Use |
| --- | ---: |
| Logic | 1247/4608 (28%) |
| Registers | 971/3756 (26%) |
| CLS | 963/2304 (42%) |
| BSRAM | 1/10 (10%) |
| IDES8 | 2 |
| IODELAY | 2 |

Bitstream:

```text
integration/p4_dsi_rx_probe_20260721/impl/pnr/fpga_p4_dsi_rx_probe_lq144.fs
SHA256 78C26E4481B10B614036C0F1FA05153D1CC47D1F8160036F99C9A721A41F520F
```

## Board validation

The final image was programmed to volatile SRAM with OpenOCD at 10 MHz. The
programming log reported JTAG ID `0x1100381b`, status `0x0001f020`, and usercode
`0x7902`. The P4 is ESP32-P4 revision v1.3. Its isolated DSI smoke firmware is:

```text
D:/hbpn/probebridge/code/esp32p4_tb/build-dsi/esp32p4_tb.bin
size 248880 bytes
SHA256 971F2607E03E6F3B9D7089CE0524EF0B3869E5C5E4D666F0554F927081747E2C
```

Before each run, the P4 confirmed FPGA ID/version `d5/22`, HS inactive, and
release-hold status `term=04`. The final two-cycle start/stop/restart regression
on 2026-07-21 produced:

| Check | Cycle 1 | Cycle 2 |
| --- | ---: | ---: |
| natural LP-to-HS entries | 1 | 1 |
| lane 0/lane 1 SoT `0xb8` count | 51/51 | 51/51 |
| stable-capture byte delta | 18177 | 18395 |
| byte clocks per 2^20 osc50 cycles | 209719 | 209718 |
| measured rate per lane | 80.001450 Mbps | 80.001068 Mbps |
| stable trace words | 512 | 512 |
| complete VPG packet byte offset | 400 | 90 |
| host interrupt status 0/1 | 0/0 | 0/0 |
| post-stop termination | `04` | `04` |

Both traces had all 512 HS markers set and all 4-bit sample-index tags in
sequence. Interleaving each word's lane 0 and lane 1 bytes recovered the BER
VPG header `3e c0 00 08` (RGB888 data type `0x3e`, word count 192, ECC `0x08`)
at a nonzero trace offset, followed by the exact payload order
`aa,33,f0,7f,55,cc,0f,80`, 24 bytes per value. The forced capture begins at an
arbitrary position in the continuous HS stream, so validation scans all trace
offsets for the complete 196-byte header-plus-payload motif. Both packets were
followed by CRC bytes `53 4e`, matching the MIPI DSI CRC16 of the 192-byte
payload. An earlier
natural-entry capture, before the VPG stream became stable, independently
recovered the normal RGB565 DPI header `0e 80 00 24` (data type `0x0e`, word
count 128, ECC `0x24`).

The active P4 status confirmed TxClkEsc divider 2 (5 MHz), D-PHY lock, VPG
enabled, and frame/cmd/TE ACK plus BTA all disabled. The lane stop-state bits
can assert when the register snapshot lands between video packets, so they are
logged but are not a hard link criterion; dual-lane SoT and the exact packet
plus CRC are stronger evidence. `int_st0`, `int_st1`, HS timeout, DPI write
error, and DPI underflow were zero in both final cycles. The final protective
stop left DSI powered off, FPGA status `a3`, HS inactive, and release-hold
`term=04`.

The repeatable host-side regression is:

```powershell
& "$env:USERPROFILE\.espressif\python_env\idf6.2_py3.12_env\Scripts\python.exe" `
  D:\hbpn\probebridge\code\esp32p4_tb\tools\validate_dsi_smoke.py `
  --port COM5 --cycles 2
```

## Known limitation

PNR emits one warning, `PR1014`: the ribbon maps DSI CLK to pins 81/82, which
are not a dedicated GCLK differential pair, so the D-PHY `HS_CLK` uses generic
clock routing and may have excessive delay or skew. The current timing target
passes, but this image is a low-rate connectivity probe and not a high-speed or
1 Gbps production signoff. A future high-rate receiver should route P4 DSI CLK
to FPGA pins 83/84, or otherwise to a supported clock-capable differential
pair, and use the documented RX termination network.

The generated GW1N MIPI RX wrapper also ties `ready[3:0]` low. Software must use
the byte-clock, LP-to-HS, capture, B8, and hash counters instead of `ready` when
judging link activity.

The 24-bit live byte counter is exposed as three SPI registers without an
atomic snapshot. A carry between reads can tear a diagnostic count. Capture
completion, exact packet/CRC validation, and the broad rate window prevent this
from being the sole pass criterion; a future production monitor should add an
explicit counter-snapshot command.

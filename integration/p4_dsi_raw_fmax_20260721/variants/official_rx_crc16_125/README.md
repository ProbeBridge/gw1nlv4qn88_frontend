# Official MIPI RX + d5/25 CRC16 profile

This isolated variant keeps the HBProbe d5/25 CRC16-only checker and control
plane while selecting Gowin `MIPI_RX_Advance_TLVDS_2Lane_Top` as the two-lane
D-PHY front end. It is a direct control experiment against
`custom_rx_crc16_dynamic_125` and does not modify that known build.

## Fixed boundaries

- Device: `GW1N-LV4LQ144C6/I5`.
- D-PHY: 1:8, two TLVDS data lanes, per-lane byte alignment and lane
  alignment enabled, static data IODELAY value 0.
- Clocks: external board `osc_50m` and forwarded DSI HS clock only. No
  internal oscillator or PLL is instantiated.
- Target: 500 MHz forwarded DDR clock and 125 MHz recovered byte clock,
  without production timing margin.
- LP entry, HS/termination control, pin mapping, SPI interface, statistics
  selectors, packet format, and d5/25 register map are shared with the custom
  RX profile.
- The vendor core has no run-time IODELAY control in this generated
  configuration. Registers `0x38..0x3d` remain present for ABI compatibility,
  but status `0x3b[0]` (`delay_supported`) is zero and apply requests are
  rejected.

## Checks

```powershell
.\run_crc16_only_modelsim.ps1
.\run_official_rx_abi_modelsim.ps1
.\run_official_rx_structural_modelsim.ps1
.\run_gowin_official_rx_crc16_125_lq144.ps1
```

The parser simulation is the same source and testbench used by the custom RX
d5/25 profile. The ABI simulation additionally locks the official front-end
delay capability and shared control registers. Gowin's generated RX wrapper
is synthesis-oriented protected RTL; physical serializer behavior is not
claimed by the two RTL tests and must be judged separately from PNR timing.
The third test elaborates Gowin's generated structural `.vo` with the official
GW1N primitive models, starts the protected clock chain, and checks repeated
two-lane B8 alignment.

All three ModelSim tests pass. The two RTL tests report zero errors and zero
warnings. The structural smoke test reports zero errors and one ModelSim
Starter Edition capacity warning because loading the full GW1N primitive
library exceeds its recommended instance count; it recovers 199 byte-clock
edges and observes 186 aligned two-lane B8 words.

## Reused-IP provenance

The generated wrapper comes from Gowin V1.9.12.03 `MIPI RX Advance` 2.3. Its
IPC records target `gw1n4-011`, 1:8 mode, two TLVDS lanes, byte alignment on
both lanes, lane alignment enabled, and data-delay value 0. The generated IP
resource report is 255 registers and 245 LUTs; the integrated synthesis report
attributes 255 registers and 244 LUTs to `u_mipi_rx`.

This is the same front end used by the prior d5/22 RX probe. Board validation
at 80 Mbps/lane recovered exact DSI headers, payloads, and CRC16 in two
start/stop cycles. The later d5/24 raw checker remained error-free through
586 Mbps/lane and failed at 588 Mbps/lane in the saved boundary scan. The
integrated d5/25 bitstream was subsequently programmed and reproduced the
same boundary, as detailed below.

## Full implementation result

Gowin V1.9.12.03 completed synthesis, placement, routing, and bitstream
generation for the C6/I5 device. Slow-corner setup is 1.14 V/85 C and
fast-corner hold is 1.26 V/0 C.

| Clock domain | Constraint | Actual Fmax | Worst setup | Setup TNS |
| --- | ---: | ---: | ---: | ---: |
| external oscillator | 50.000 MHz | 61.594 MHz | positive | 0 ns |
| recovered byte clock | 125.000 MHz | 130.799 MHz | +0.355 ns | 0 ns |
| forwarded HS fabric paths | 500.000 MHz | 393.598 MHz | -0.541 ns | -2.239 ns |

The byte checker therefore closes at the requested 125 MHz. The complete
design does not close the 500 MHz official-front-end paths: six setup
endpoints fail in the vendor IP's four-register `opensync` ring. Minimum pulse
width analysis is also invalid at this target, reporting -2.184 ns low-pulse
slack and -1.759 ns high-pulse slack on those registers. Hold has zero
violated endpoints and a worst reported slack of +0.530 ns.

PNR emits `PR1014` because the mapped DSI clock pair, pins 81/82, is not a
dedicated clock pair. It routes `u_mipi_rx/DPHY_RX_INST/HS_CLK` through generic
clock resources before using `PRIMARY RIGHT` and
`BANK2_BANK3_HCLK1`. This is the concrete limitation of the official core in
the current board mapping. It is not caused by the d5/25 checker.

| Resource | Official RX | Custom dynamic RX |
| --- | ---: | ---: |
| Logic | 2124/4608 (47%) | 2169/4608 (48%) |
| Registers | 2036/3756 (55%) | 1969/3756 (53%) |
| CLS | 1802/2304 (79%) | 1753/2304 (77%) |
| IDES8 / IODELAY / DHCEN / CLKDIV | 2 / 2 / 1 / 1 | 2 / 2 / 1 / 1 |
| byte-clock Fmax | 130.799 MHz | 131.280 MHz |

The official front end saves 45 logic cells but costs 67 registers and 49
CLS. Its byte-domain timing is only 0.481 MHz below the custom profile; the
decisive difference is the official `opensync` logic at the forwarded HS
clock. The custom front end has no fabric endpoint in that domain, so its PNR
report cannot validate the physical 500 MHz sampling path.

The vendor configuration itself does not impose a sub-1-Gbps limit. IPUG948
2.2.3 lists 1:8 RX and TLVDS support for GW1N, while DS100 3.3.3 specifies a
1000 Mbps maximum 1:8 serial input rate for GW1N-1/4/9 C6/I5 and notes the
LVDS I/O speed can reach 1 Gbps. This build is exactly at that datasheet
ceiling, with no margin. The failure above is the routed official-IP
implementation on this non-clock pin, not an unsupported IPC selection.

Bitstream:

```text
impl/pnr/fpga_p4_dsi_raw_fmax_official_rx_crc16_125_lq144.fs
SHA256 8114C0F34FA23BEA1D22C854630C9CBCA6ABF1398A36968AB3EDD2F55A468813
```

Neither the generated RX structural netlist nor the integrated synthesized
netlist contains an `OSC`, `OSCH`, `OSCO`, `OSCZ`, `ROSC`, `RPLL`, or `PLL`
instance. Only the external `osc_50m` and forwarded HS clock are used.

## Hardware A/B result

The bitstream was programmed to volatile SRAM through HBProbe/OpenOCD. A
single-point sweep at 1920x64 produced:

| Lane rate | Result | Effective payload | Integrity result |
| ---: | --- | ---: | --- |
| 80 Mbps/lane | PASS | 151.641 Mbps | zero errors |
| 500 Mbps/lane | PASS | 915.634 Mbps | zero errors |
| 580 Mbps/lane | PASS | 1099.110 Mbps | zero errors |
| 586 Mbps/lane | PASS | 1110.497 Mbps | zero errors |
| 588 Mbps/lane | FAIL | 485.931 Mbps | 10323 integrity failures |
| 600 Mbps/lane | FAIL | 0.061 Mbps | 17144 integrity failures |
| 720 Mbps/lane | ERROR | 0 Mbps | P4 start timeout, error `0x103` |
| 800 Mbps/lane | FAIL | 0 Mbps | 9994 integrity failures |

Full CSV:

```text
../../reports/hardware_crc25_official_rx_rate80_800_h64_20260722.csv
```

The official front end therefore does not improve the current board's
high-rate limit. After this comparison, the FPGA was restored to the custom
dynamic `d5/25` image at data taps 34/34; the official image is not the final
image left in SRAM.

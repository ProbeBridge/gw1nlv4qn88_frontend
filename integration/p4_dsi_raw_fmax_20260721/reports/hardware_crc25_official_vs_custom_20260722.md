# HBProbe P4 DSI to FPGA hardware comparison

Date: 2026-07-22

## Scope

This test uses the DSI transmitter integrated into the main HBProbe firmware.
It is not a standalone replacement firmware: CMSIS-DAP, USB bridge, logic
analyzer, FPGA programming, and CSI support remain present. The DSI module
defaults to off and acquires the shared MIPI/LDO owner only during a guarded
start.

P4 firmware artifact:

```text
D:/hbpn/probebridge/code/hbprobe/build_dsi_spi_ownership_clean/hbprobe.bin
size 475856 bytes
SHA256 CC642AFEA63A9DD05E0018E014BAC45EF2501112D60421E7DA3991BBAF22B475
```

The DSI-enabled and DSI-disabled HBProbe configurations both build. The final
host/source suite passes 70 Python tests. While DSI was active, an OpenOCD
connection attempt was rejected and DSI continued for about 15.96 seconds
with zero CRC16/protocol failures. After STOP, OpenOCD at 10 MHz reprogrammed
the same FPGA image, read JTAG ID `0x1100381b`, and finished with SRAM status
`0x0001f020`.

The final firmware adds vendor request `0x96` to remove both FPGA SPI devices,
free SPI3, hold CS high/SCK low, and release the data/IRQ pins as inputs.
Dynamic-delay and trace reads, as well as normal FPGA-SPI tool operations,
execute this release on success, error, and interrupt paths. Hardware confirmed
that `delay-status` and
`delay-set` can be followed immediately by SWD `spi-split` at 1 MHz with
`enabled=1` and `init_err=0`. A DSI START while SWD owned SPI3 was rejected
without activating DSI; STOP returned the lifecycle to OFF.

## Receiver comparison

| Receiver | Best zero-error lane rate | Best measured effective payload | Result |
| --- | ---: | ---: | --- |
| Gowin official RX, static tap 0 | 586 Mbps/lane | 1110.497 Mbps | 588 begins CRC failure; 600 is unusable |
| Simplified TLVDS/IDES8 RX, taps 34/34 | 720 Mbps/lane | 1277.424 Mbps | 740 and above are not stable |

The custom 720 Mbps/lane result used 1920x4092 RGB565 at an 80 MHz pixel
clock. Its final three-run 1277.393 to 1277.424 Mbps range is 88.71% of the
1.44 Gbps aggregate lane rate and about 99.80% of the 1.28 Gbps active-pixel
source ceiling. The tall frame removes nearly all vertical-blanking loss, so
P4 framebuffer feeding is not the current bandwidth blocker.

Official RX hardware sweep:

| Lane rate | Result | Effective payload | Integrity failures |
| ---: | --- | ---: | ---: |
| 80 Mbps/lane | PASS | 151.641 Mbps | 0 |
| 500 Mbps/lane | PASS | 915.634 Mbps | 0 |
| 580 Mbps/lane | PASS | 1099.110 Mbps | 0 |
| 586 Mbps/lane | PASS | 1110.497 Mbps | 0 |
| 588 Mbps/lane | FAIL | 485.931 Mbps | 10323 |
| 600 Mbps/lane | FAIL | 0.061 Mbps | 17144 |
| 720 Mbps/lane | ERROR | 0 Mbps | start timeout `0x103` |
| 800 Mbps/lane | FAIL | 0 Mbps | 9994 |

Raw evidence:

```text
hardware_crc25_official_rx_rate80_800_h64_20260722.csv
hardware_crc25_dynamic_t34_720_pllfix_repeat30_h64_20260722.csv
hardware_crc25_t34_720_hbprobe_integration_repeat10_20260722.csv
hardware_crc25_custom_rx_t34_720_1920x4092_postofficial_repeat3_20260722.csv
hardware_crc25_custom_rx_t34_720_1920x4092_spi_release_repeat3_20260722.csv
hardware_crc25_dynamic_t34_rate740_800_h64_20260722.csv
hardware_crc25_dynamic_800_symmetric_coarse_step4_h64_20260722.csv
```

The fixed clock-delay-32 experiment did not produce a stable improvement. A
720 Mbps/lane tap-34 point initially passed, then failed after the P4 D-PHY
was reset, and exhaustive 800 Mbps/lane scans found no passing phase.

## Timing and physical limits

The custom d5/25 byte domain closes at 125 MHz with Fmax 131.280 MHz and
`+0.383 ns` setup slack. This is enough for the maximum-rate experiment but
not a 30% production margin. The protected official RX closes its byte domain
at 130.799 MHz but fails its 500 MHz `opensync` fabric paths at 393.598 MHz
with `-0.541 ns` worst setup slack. Pins 81/82 also produce `PR1014` generic
clock routing. The custom RX removes that fabric endpoint, so its PNR cannot
prove the physical 1 Gbps sampling eye.

The strongest current physical limitation is the reversed transmitter
interconnect. Gowin's TLVDS MIPI RX topology uses about 50 ohms from every HS
conductor to the corresponding LP pin; pulling the LP pins low then supplies
about 100 ohms differential termination and the intended common-mode path.
The present harness has about 100 ohms per leg, or about 200 ohms
differential, and Bank 1 cannot supply the documented internal differential
termination. Replace each of the six per-leg 100-ohm parts with about 50 ohms,
or parallel another 100 ohms across each existing part, before repeating the
800 to 1000 Mbps/lane search. A single cross-pair 100-ohm part is not
equivalent. The non-GCLK forwarded-clock pair and uncontrolled ribbon routing
remain separate risks.

## Final hardware state

The FPGA was restored to the custom dynamic d5/25 image:

```text
variants/custom_rx_crc16_dynamic_125/impl/pnr/
fpga_p4_dsi_raw_fmax_crc16_dynamic_125_lq144.fs
size 1168358 bytes
SHA256 4310818B6700461CEBD2509C5D090A2AC5541F1C2E062D8D57CA53F026A3E0DE
checksum/user code 0x0000B107
```

Final readback: DSI `OFF`, active `0`, last error `0`, FPGA `d5/25`, dynamic
delay target/applied `34/34`, termination release-hold `0x04`, FPGA SPI
`initialized=0` and `bus_ready=0`, and SWD dedicated mode enabled.

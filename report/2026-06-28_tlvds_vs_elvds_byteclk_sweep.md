# TLVDS vs ELVDS Byteclk Sweep

Time: 2026-06-28 14:00 HKT

## Question

The user exported a TLVDS `MIPI_TX_Advance` variant and asked:

- ELVDS and TLVDS, which is better?
- Can `byteclk` go higher, for example 200 MHz?

## Short Answer

TLVDS is the better choice for this QN88 soft-DPHY experiment when enough true-LVDS pins are available and the board/pinout can route them correctly. TLVDS uses true LVDS output buffers; ELVDS is an emulated differential output. However, TLVDS is still not real MIPI IO. For MIPI D-PHY compatibility it still needs the external resistor/LP-HS emulation network described by Gowin, and it still needs hardware validation with ESP32-P4 CSI RX.

`byteclk=200 MHz` is not a realistic target on this GW1N-LV4 QN88 path:

- In 8:1 mode, 200 MHz byte clock means 1.6 Gbps/lane.
- DS100 says soft MIPI D-PHY implemented with GPIO supports up to 1.2 Gbps/lane.
- ESP32-P4 CSI RX is also not a 1.6 Gbps/lane receiver target.
- The current unpipelined custom packetizer fails timing badly at 200 MHz.

Current recommended baseline remains `byteclk=100 MHz`, or 800 Mbps/lane. `110 MHz` passes in this probe; `115 MHz` passes but is too marginal for product signoff, especially on TLVDS where worst setup slack is only +0.057 ns. `125 MHz` and above currently fail setup timing.

## Relevant Gowin Facts

From `download/text/DS100E_GW1N_series_FPGA_Products_Data_Sheet.txt`:

- Soft MIPI D-PHY RX/TX by GPIO supports TLVDS, ELVDS, and MIPI IO.
- GPIO soft MIPI D-PHY data rate is listed up to 1.2 Gbps/lane.
- With TLVDS/ELVDS, MIPI HS/LP is emulated and requires external resistors.

From `download/text/UG103E_GW1N_series_Package_Pinout_User_Guide.txt`:

- GW1N-4 QN88 has 25 differential pairs but only 11 true-LVDS output pairs.
- Bank distribution for QN88 true LVDS output is:
  - Bank0: 0
  - Bank1: 2
  - Bank2: 7
  - Bank3: 2

From `download/text/UG289E_Gowin_Programmable_IO_GPIO_User_Guide.txt`:

- `TLVDS_OBUF/TBUF` is true LVDS output.
- `ELVDS_OBUF/TBUF` is emulated LVDS output.

## TLVDS Pin Placement Fix

The first TLVDS PnR failed with:

```text
ERROR (PR0003): Failed to place with '3 IOBUF(s) unPlaced'
```

The reason was pin allocation. Automatic placement allowed other signals and Bank VCCIO settings to consume or conflict with the true-LVDS-capable pins. QN88 has no true-LVDS output in Bank0, while the previous ELVDS run had placed HS signals in Bank0.

The sweep script now generates a TLVDS CST that fixes HS signals to Bank2 true-LVDS pairs:

```text
HS_CLK   17/18
HS_DATA0 19/20
HS_DATA1 25/26
```

LP/control/debug pins are moved away from those TLVDS resources:

```text
reset_n       57
byteclk       11
clk_bit       52
clk_bit_90    35
frame_active  13
probe         14
LP_CLK        50/51
LP_DATA0      48/53
LP_DATA1      15/16
```

With this fixed placement, TLVDS PnR passes at 100, 110, and 115 MHz.

Important caveat: `clk_bit_90` is constrained as LVCMOS33 because it is in Bank2, which TLVDS locks to 2.5/3.3 V. This is acceptable for the synthetic probe, but the final hardware design should generate high-speed bit clocks internally with PLL/clocking resources, not route them as arbitrary external test inputs.

## Timing Sweep

All runs use the same custom CSI-2 packetizer proof path:

`csi2_la_packetizer -> MIPI_TX_Advance wrapper`

The sweep only changes the D-PHY wrapper variant and timing constraints.

| Variant | byteclk | Lane rate | Gross CSI byte stream | Actual Fmax | Setup viol | Hold viol | Worst setup | Worst hold |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| ELVDS | 100 MHz | 800 Mbps/lane | 200 MB/s | 129.361 MHz | 0 | 0 | +2.270 ns | +0.708 ns |
| ELVDS | 110 MHz | 880 Mbps/lane | 220 MB/s | 121.295 MHz | 0 | 0 | +0.847 ns | +0.708 ns |
| ELVDS | 115 MHz | 920 Mbps/lane | 230 MB/s | 120.000 MHz | 0 | 0 | +0.363 ns | +0.708 ns |
| ELVDS | 125 MHz | 1.0 Gbps/lane | 250 MB/s | 116.491 MHz | 14 | 0 | -0.584 ns | +0.708 ns |
| ELVDS | 150 MHz | 1.2 Gbps/lane | 300 MB/s | 123.528 MHz | 42 | 0 | -1.428 ns | +0.708 ns |
| ELVDS | 200 MHz | 1.6 Gbps/lane | 400 MB/s | 116.261 MHz | 133 | 0 | -3.601 ns | +0.708 ns |
| TLVDS | 100 MHz | 800 Mbps/lane | 200 MB/s | 117.712 MHz | 0 | 0 | +1.505 ns | +0.708 ns |
| TLVDS | 110 MHz | 880 Mbps/lane | 220 MB/s | 112.129 MHz | 0 | 0 | +0.173 ns | +0.708 ns |
| TLVDS | 115 MHz | 920 Mbps/lane | 230 MB/s | 115.750 MHz | 0 | 0 | +0.057 ns | +0.708 ns |
| TLVDS | 125 MHz | 1.0 Gbps/lane | 250 MB/s | 118.633 MHz | 13 | 0 | -0.429 ns | +0.708 ns |
| TLVDS | 150 MHz | 1.2 Gbps/lane | 300 MB/s | 117.032 MHz | 55 | 0 | -1.878 ns | +0.708 ns |
| TLVDS | 200 MHz | 1.6 Gbps/lane | 400 MB/s | 115.683 MHz | 143 | 0 | -3.644 ns | +0.708 ns |

The 125 MHz failing paths are in the byteclk-domain custom packetizer, not the TLVDS/ELVDS output buffers. Example TLVDS 125 MHz worst path:

```text
payload_counter_5_s1/Q -> u_packetizer/crc_1_s1/D
```

This is the current one-cycle CRC/payload datapath. To push beyond about 115 MHz, the packetizer must be pipelined. For a 125 or 150 MHz target, the first fixes should be:

- register payload input before CRC;
- split CRC16 update into two byte stages or a precomputed/pipelined step;
- register header/ECC selection before `hs_data0/hs_data1`;
- decouple payload generation from packetizer CRC control;
- then rerun timing with the same TLVDS fixed-pin CST.

## Decision

Use TLVDS rather than ELVDS for the QN88 CSI experiment if the board routing can use the fixed Bank2 true-LVDS pairs and the required external MIPI emulation network is acceptable. Use ELVDS only as a fallback/probe path.

Use 100 MHz byteclk as the bring-up target. It gives 800 Mbps/lane and 200 MB/s gross CSI byte stream before packet overhead, and it has real timing margin in both ELVDS and TLVDS runs.

Do not target 200 MHz on this path. It exceeds the documented GPIO soft-DPHY lane rate and fails fabric timing. A realistic next stretch target is 125 MHz after packetizer pipelining; 150 MHz is the upper soft-DPHY lane-rate target and should be treated as a later stretch goal, not the current baseline.

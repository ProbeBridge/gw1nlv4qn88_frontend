# I_BYTE_CLK 50 MHz default and LA payload bandwidth

Date: 2026-06-28

## Question

The Gowin IP generator GUI defaults `I_BYTE_CLK` to 50 MHz. Does that mean the IP only supports a stable 50 MHz? What do the documents say, and what is the maximum effective LA data bandwidth at this frequency?

## Findings

The GUI default of 50 MHz should not be interpreted as the IP's only stable operating frequency.

Official Gowin document evidence:

- `download/text/IPUG1037E_Gowin_MIPI_DSI_CSI2_Transmitter_User_Guide.txt` defines `I_BYTE_CLK` as the operating clock.
- The same guide lists `I_BYTE_CLK Frequency` range as `10.0 to 160.0MHz`.
- The guide describes this frequency as the reference clock used to calculate later D-PHY time parameters.
- The guide also says IP performance/resource use can vary across device family, density, speed, and grade.
- `download/text/IPUG948E_Gowin_MIPI_DPHY_RX_TX_Advance_User_Guide.txt` lists LittleBee D-PHY examples with per-lane fabric clocks above 50 MHz, such as 74.25 MHz, 92.81 MHz, and 111.38 MHz, depending on lane rate and gearing.

Therefore:

- 50 MHz is a GUI/default configuration point, not a documented hard maximum.
- `I_BYTE_CLK Frequency` must match the intended operating point because it affects TLPX/THS timing-cycle calculations.
- The actual stable maximum for this composed design on GW1N-LV4QN88 must come from implementation timing, not the GUI default.

## Current measured project result

For the current GUI packetizer plus `MIPI_TX_Advance_Top2` LP-clock wrapper:

- 66.667 MHz byte clock closes timing.
- 70 MHz was marginal in the earlier no-LP-clock probe.
- 100 MHz fails timing.
- The limiting path is inside encrypted Gowin `MIPI_DSI_CSI2_TX_Top`, around internal BSRAM/FIFO control logic.

This means the current practical target is not "only 50 MHz", but it is also not 100 MHz. The measured safe point is 66.667 MHz. A 50 MHz build should have wider timing margin, provided the IP timing parameters are generated or checked for that byte-clock frequency.

## Bandwidth at 50 MHz

Current generated mode:

- D-PHY mode: 8:1
- Data lanes: 2
- `I_DATA` width: 16 bits per `I_BYTE_CLK`
- `I_BYTE_CLK`: 50 MHz

Theoretical packet payload input bandwidth:

```text
50e6 cycles/s * 16 bits/cycle / 8 = 100 MB/s
```

Equivalent wire rate:

```text
per lane = 50 MHz * 8 = 400 Mbps
two lanes = 800 Mbps = 100 MB/s
```

This 100 MB/s is the upper bound for bytes entering CSI-2 long-packet payload plus protocol overhead. Effective LA payload is slightly lower after CSI-2 packet overhead and D-PHY transition gaps.

Ignoring D-PHY transition gaps, with one LA frame carried as one CSI-2 long packet:

```text
effective_LA_MBps = 100 * LA_payload_bytes / (LA_payload_bytes + 6 + 8)
```

Where:

- 6 bytes = CSI-2 long packet header/footer overhead.
- 8 bytes = FS + FE short packets, if one long packet is framed by one FS/FE pair.

Examples:

| LA payload per CSI frame | Effective LA payload bandwidth |
| ---: | ---: |
| 64 bytes | 82.05 MB/s |
| 1024 bytes | 98.65 MB/s |
| 2048 bytes | 99.32 MB/s |
| 4096 bytes | 99.66 MB/s |
| 65535 bytes | 99.98 MB/s |

If the LA frame has its own internal header, subtract that from useful LA data according to the same ratio. If "LA data" means decoded original samples rather than encoded RLE bytes, the raw-sample-equivalent bandwidth depends on the RLE compression ratio.

For uncompressed 16-channel LA samples, one sample tick is 16 bits = 2 bytes. At 100 MB/s payload, the no-compression equivalent is:

```text
100 MB/s / 2 bytes = 50 MS/s
```

Higher sample rates require RLE compression, fewer active channels, or accepted overflow reporting.

## Conclusion

The 50 MHz GUI default is not a hard stability limit. Gowin's document range for `I_BYTE_CLK Frequency` is 10 to 160 MHz, but that is a configurable timing reference and not a guarantee that every generated composition closes timing on GW1N-LV4QN88.

At 50 MHz, the current 2-lane 8:1 CSI path can carry at most about 100 MB/s of CSI long-packet byte stream. With reasonably large LA frames, effective encoded LA payload is about 99 MB/s. With very small packets, CSI-2 overhead becomes visible.

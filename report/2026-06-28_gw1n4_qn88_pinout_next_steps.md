# GW1N-4 QN88 Pinout and Next Steps

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Added Reference Material

Added the official GW1N-4 pinout files:

- `download/UG105E_GW1N-4_Pinout.pdf`
- `download/UG105-1.8.5E_GW1N-4 Pinout.xlsx`

Extracted text:

- `download/text/UG105E_GW1N-4_Pinout.txt`

Generated derived QN88 CSV files from the official PDF and XLSX main pin-list tables:

- `download/derived/UG105E_GW1N-4_QN88_pinout_from_pdf.csv`
- `download/derived/UG105E_GW1N-4_QN88_pinout_from_xlsx.csv`

The official Gowin database lists both `GW1N-4 Pinout (pdf)` and `GW1N-4 Pinout (xlsx)` as UG105 version 1.8.5E. The official XLSX is now present under `download/` and is the preferred table source. The PDF-derived CSV and XLSX-derived CSV agree on the QN88 facts used below.

## QN88 Pinout Facts from UG105

For GW1N-4 QN88, the official XLSX main pin-list table gives 71 user-I/O rows.

User-I/O distribution by bank:

- Bank0: 20
- Bank1: 15
- Bank2: 23
- Bank3: 13

Single-ended global-clock input candidates are only the `GCLKT` pins:

- Pin 11: `IOL11A/GCLKT_6`, Bank3
- Pin 35: `IOB20A/GCLKT_4`, Bank2
- Pin 52: `IOR11A/GCLKT_3`, Bank1

UG105 explicitly notes that `GCLKC_[x]` is not a global clock when used as a single-ended input, so pins 36 and 51 must not be counted as additional single-ended GCLK inputs.

Best external active-oscillator choice:

- Use pin 11 (`GCLKT_6`, Bank3) for the precision LA sample/reference clock.

Reasons:

- It is a real single-ended global clock input.
- It does not consume the Bank2 TLVDS pairs needed by the CSI soft-DPHY experiment.
- It avoids burning pin 52/51, which is one of only two Bank1 true-LVDS pairs.

Avoid using these pins as final board-level serializer clocks:

- Pin 35 (`GCLKT_4`) because it is also the true side of the Bank2 pair 35/36.
- Pin 52 (`GCLKT_3`) because it is also the true side of the Bank1 pair 52/51.

## True-LVDS Pair Budget

The official XLSX-derived QN88 table shows 11 complete true-LVDS pairs:

- Bank1: 2 pairs
  - 52/51: `IOR11A/GCLKT_3` / `IOR11B/GCLKC_3`
  - 49/48: `IOR17A` / `IOR17B`
- Bank2: 7 pairs
  - 31/32: `IOB12A` / `IOB12B`
  - 35/36: `IOB20A/GCLKT_4` / `IOB20B/GCLKC_4`
  - 17/18: `IOB2A` / `IOB2B`
  - 41/42: `IOB30A` / `IOB30B`
  - 19/20: `IOB4A` / `IOB4B`
  - 25/26: `IOB6A` / `IOB6B`
  - 27/28: `IOB8A` / `IOB8B`
- Bank3: 2 pairs
  - 13/14: `IOL15A` / `IOL15B`
  - 15/16: `IOL17A` / `IOL17B`

The current TLVDS CSI probe uses these Bank2 pairs:

- HS clock: 17/18
- HS data lane 0: 19/20
- HS data lane 1: 25/26

This is a good fixed placement for the CSI soft-DPHY experiment because it uses 3 of 7 Bank2 true-LVDS pairs and leaves 27/28, 31/32, 35/36, and 41/42 available for later review. However, the final design must not also consume pin 35 as an external `clk_bit_90` input.

## Current Problem to Fix

The latest TLVDS probe consumed all three package GCLK pins:

- `byteclk` on pin 11
- `clk_bit` on pin 52
- `clk_bit_90` on pin 35

That was acceptable only as a synthetic timing stress probe. It is not acceptable for the final LA front end, because the external active oscillator must remain on a GCLK pin and the high-speed MIPI serializer clocks must not be top-level board clocks.

## Recommended Next Step

Build a QN88 pin-budget integration probe before adding more functional depth.

The probe should have exactly one mandatory external clock:

- `osc_ref` or `sample_ref` on pin 11 (`GCLKT_6`)

It should remove these final top-level inputs:

- `byteclk`
- `clk_bit`
- `clk_bit_90`

It should generate the MIPI clocks internally from `osc_ref`, using one of:

1. a TLVDS MIPI TX Advance export with internal PLL enabled, if the Gowin GUI supports that combination for GW1N-LV4QN88; or
2. a Gowin PLL/clock wrapper that generates the byte clock, bit clock, and 90-degree bit clock needed by the current MIPI TX Advance IP.

The probe should include only enough logic to validate integration constraints:

- 16 LA input pins with IDES-compatible placement policy
- one external sample/reference clock on pin 11
- reset/control pins
- ESP32-P4 control interface pins
- 2-lane TLVDS CSI HS pins fixed to 17/18, 19/20, and 25/26
- required CSI LP pins and external resistor-network assumptions
- minimal CSI packetizer source or static payload generator

Do not include broad debug buses in this pin-budget probe. QN88 I/O is tight enough that debug should go through the captured frame stream, a very small status pin set, or simulation.

## Decision

Continue the CSI path only after the single-reference-clock pin-budget probe closes PnR with package GCLK usage reduced to `1/3` or, after explicit review, `2/3`.

If that cannot be made to close because the MIPI TX clocks cannot be generated internally at the required rate/phase, the practical fallback is to return to the LV4 PARLIO path for the reliable product baseline and keep CSI/TLVDS as an experimental bandwidth path.

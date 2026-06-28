# GW1N-4 Pin Assignment Plan

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Scope

This note creates a board-level pin assignment draft for two paths:

- QN88: current package, suitable for continuing the LV4 RLE plus CSI/PARLIO link experiments, but too tight for all requested board features at once.
- LQ144: candidate package for using TLVDS inputs as the LA front-end comparator/receiver matrix.

The assignment files are:

- `report/2026-06-28_pin_assignment_qn88.csv`
- `report/2026-06-28_pin_assignment_qn88_full_audit.csv`
- `report/2026-06-28_pin_assignment_lq144_tlvds_la.csv`
- `report/2026-06-29_pin_assignment_lq144_low_voltage_dedicated_links.csv`

For QN88, use `report/2026-06-28_pin_assignment_qn88_full_audit.csv` as the current table. It supersedes the earlier shorter QN88 draft because it lists every user-I/O pin and explicitly marks unused pins.

For LQ144, use `report/2026-06-29_pin_assignment_lq144_low_voltage_dedicated_links.csv` as the current table. It supersedes the 2026-06-28 LQ144 draft because PARLIO TX and MIPI CSI TX are no longer pin-multiplexed, and because the LA input front-end is now biased toward a low-voltage sequencing range.

The new derived official pinout source is:

- `download/derived/UG105E_GW1N-4_LQ144_pinout_from_xlsx.csv`

## Source Facts

Official source: `download/UG105-1.8.5E_GW1N-4 Pinout.xlsx`, cross-checked against the existing UG105 PDF/text extraction and UG103 package pin counts.

QN88 facts:

- Usable user I/O: 71 pins. `MODE2` is internally grounded and is not board-usable.
- Complete true-LVDS pairs: 11.
- Independent VCCIO package pins in the UG105 pin list:
  - `VCCIO0`: pin 67
  - `VCCIO1`: pin 58
  - `VCCIO2`: pins 23 and 44
  - `VCCIO3`: pin 12
- Single-ended GCLK candidates:
  - pin 11, `IOL11A/GCLKT_6`
  - pin 35, `IOB20A/GCLKT_4`
  - pin 52, `IOR11A/GCLKT_3`

LQ144 facts:

- Usable user I/O: 120 pins. The `MODE2` row is internally grounded and not board-usable.
- Complete true-LVDS pairs: 22.
- VCCIO package pins:
  - `VCCIO0`: pins 109 and 127
  - `VCCIO1`: pins 77 and 91
  - `VCCIO2`: pins 37 and 55
  - `VCCIO3`: pins 5 and 19
- Complete true-LVDS pair count by bank:
  - Bank1: 5 pairs
  - Bank2: 12 pairs
  - Bank3: 5 pairs

## Electrical Priority

MIPI HS/LP compatibility must drive the bank-voltage decision. P4 control, configuration pins, and external target SWD/JTAG should use level shifting or bus switches when their natural voltage does not match the selected FPGA bank voltage.

For the current soft-DPHY path, do not assume the LP pins are electrically final until the exported Gowin IP constraints are checked. If the generated IP uses a true MIPI I/O standard, its VCCIO requirements must be followed. If it uses TLVDS/LVDS25 for HS and LVCMOS12 or LVCMOS12UDxx for LP, the LP bank can be chosen accordingly and combined with the HS lanes through the external matching/resistor network.

## QN88 Assessment

Correction after the full 71-user-I/O audit: QN88 is not pin-count blocked if the configuration pins are budgeted the way the board actually needs them.

The corrected assumptions are:

- FPGA JTAG remains usable: keep `JTAGSEL_N`, `TMS`, `TCK`, `TDI`, and `TDO` reserved for configuration/debug.
- `MODE0` connects to ESP32-P4 as requested.
- SPI configuration multifunction pins may be used as ordinary user I/O after configuration.
- CSI and PARLIO are alternate link modes on the same connector group, not simultaneous independent interfaces.
- The QN88 LA inputs are ordinary single-ended inputs, not the TLVDS-as-comparator scheme.

Under those assumptions, `report/2026-06-28_pin_assignment_qn88_full_audit.csv` assigns:

- 16 ordinary LA input pins.
- 17 link pins for 2-lane CSI or 16-bit PARLIO alternate mode.
- 10 pins for an external target SWD/JTAG interface plus level-translator OE/DIR controls.
- 4 pins for a P4 SPI/user-control interface using multifunction configuration pins as ordinary GPIO.
- FPGA JTAG, `RECONFIG_N`, `DONE`, external oscillator, `MODE0`, and `MODE1`.

The corrected QN88 audit leaves 14 user-I/O pins unused.

QN88 still cannot implement the proposed TLVDS-as-comparator LA input matrix, because that requires 16 TLVDS pairs for single-ended channels plus 2 TLVDS pairs for differential channels and 3 TLVDS pairs for CSI HS. QN88 only has 11 complete true-LVDS pairs. That limitation is a TLVDS-pair budget issue, not a total-pin-count issue.

## LQ144 Assessment

The LQ144 package is the coherent path for the TLVDS-as-LA-input idea.

The proposed allocation uses 21 of 22 complete true-LVDS pairs:

- 3 pairs for MIPI CSI HS: clock, data0, data1
- 16 pairs for single-ended LA channels using a TLVDS input as a threshold receiver
- 2 pairs for real differential LA channels
- 1 pair left spare

This fits the requested package-level idea:

- MIPI CSI consumes 3 true-LVDS pairs.
- 16 single-ended LA channels consume 16 true-LVDS pairs if each channel uses one pair as signal versus threshold/reference.
- 2 differential LA channels consume 2 true-LVDS pairs.

The proposed split is:

- Bank2:
  - MIPI HS clock/data0/data1
  - LA single-ended channels 0 through 8
- Bank3:
  - LA single-ended channels 9 through 13
  - external oscillator can use a non-LVDS GCLK pin if desired
- Bank1:
  - LA single-ended channels 14 and 15
  - LA differential channels 0 and 1
  - one true-LVDS pair left spare
- Bank0:
  - MIPI LP pins and low-speed control pins
  - external target SWD/JTAG control-side pins and OE/DIR controls
  - optional PARLIO expansion pins in alternate-link mode

## TLVDS as Comparator Caveat

The TLVDS input buffer is not a precision comparator. For single-ended LA use, the board would drive one side of the pair from the signal and the other side from an external threshold/reference network. This requires a real analog front-end decision:

- input protection and clamping
- threshold generation and per-channel or per-bank threshold policy
- bias network when the input is floating
- common-mode and absolute input voltage checks against Gowin limits
- signal-integrity validation for the intended maximum sample rate

The FPGA pin budget works in LQ144; the analog front-end still needs validation before this becomes a product-level LA input scheme.

## Configuration Reuse Rule

Use "reuse" as an explicit board mode, not as simultaneous electrical ownership.

For configuration JTAG, P4 SPI/user control, and external J-Link access:

- P4 and J-Link must never actively drive the same FPGA pin at the same time.
- Use a bus switch, analog switch, or strict tri-state plus series-resistor policy.
- `MODE0` goes to P4 so firmware can select the intended configuration mode.
- `JTAGSEL_N`, `RECONFIG_N`, and `DONE` should also be visible to P4 or to a small debug header.

## Next Step

The next technical step should be a pin-only LQ144 integration probe:

1. Instantiate dummy TLVDS input buffers for the 16 single-ended LA channels and 2 differential channels.
2. Instantiate the selected MIPI TX Advance export with the proposed HS and LP pins.
3. Add only the external oscillator, reset, mode/config, and low-speed control pins.
4. Run PnR with explicit bank-voltage and IO-standard constraints.

If that closes and the IP accepts the LP/HS standards, the LQ144 package should replace QN88 for the full-feature board. If it does not close, the lower-risk product path remains QN88/LV4 with a reduced feature set and PARLIO as the reliable baseline.

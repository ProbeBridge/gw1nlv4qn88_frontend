# QN88 Pin Budget Correction

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Answer

The earlier conclusion that QN88 is pin-count blocked was too conservative.

With the corrected assumptions, QN88 has enough total user I/O for the current single-ended LA plus LV4 link product direction:

- Keep FPGA JTAG usable.
- Keep `MODE0` connected to ESP32-P4.
- Use SPI configuration multifunction pins as ordinary user I/O after configuration.
- Treat CSI and PARLIO as alternate modes sharing the same physical link connector group.
- Use ordinary single-ended LA inputs on QN88.

The full audit table is `report/2026-06-28_pin_assignment_qn88_full_audit.csv`. It lists all 71 QN88 user-I/O pins and marks unused pins explicitly.

## Corrected QN88 Budget

The current QN88 audit allocates:

- FPGA JTAG and configuration control: `JTAGSEL_N`, `TMS`, `TCK`, `TDI`, `TDO`, `RECONFIG_N`, `DONE`, `MODE0`, `MODE1`
- External oscillator/reference clock: 1 pin
- CSI/PARLIO shared link group: 17 pins
- P4 SPI/user control: 4 pins
- 16 ordinary single-ended LA inputs: 16 pins
- External target SWD/JTAG plus level-shifter controls: 10 pins

This leaves 14 user-I/O pins unused in the audit table.

## Meaning of the Old Wording

The phrase "Available only if link mode does not need it" meant:

- The pin was not needed by the 2-lane CSI mode.
- It might still be needed by the alternate PARLIO mode or by a wider debug/link connector.

That wording was ambiguous for this board. The full QN88 audit uses clearer modes:

- `parlio_only`: used only by the alternate PARLIO mode.
- `link_alt`: shared by CSI and PARLIO as mutually exclusive link modes.
- `unused`: not used by this draft.

## Remaining Real Limit

QN88 still does not fit the TLVDS-as-comparator LA input concept.

That concept needs:

- 3 true-LVDS pairs for 2-lane CSI HS
- 16 true-LVDS pairs for single-ended LA threshold receivers
- 2 true-LVDS pairs for differential LA inputs

Total: 21 true-LVDS pairs.

QN88 has 11 complete true-LVDS pairs. LQ144 has 22 complete true-LVDS pairs. Therefore:

- QN88 is acceptable for ordinary single-ended LA input plus LV4/CSI/PARLIO experiments.
- LQ144 is the candidate package for the TLVDS-input front-end idea.

## Next Step

Run a QN88 pin-only PnR probe using the corrected audit:

- one external oscillator on pin 11
- FPGA JTAG kept usable
- `MODE0` on pin 88 to P4
- 16 ordinary LA inputs
- CSI/PARLIO shared link group
- P4 SPI/user control on ordinary GPIO use of multifunction configuration pins
- external target SWD/JTAG and OE/DIR controls

This probe should verify placement, bank-voltage choices, and the final MIPI LP/HS IO-standard constraints.

# SWD/JTAG Level Translation Options

Date: 2026-07-06

Scope: ESP32-P4 -> Gowin GW1N-LV4 FPGA bridge, target VTREF coverage from low-voltage targets up to 5 V, with an 80 MHz SWCLK/TCK stretch goal.

## Conclusion

Use a high-speed direction-controlled path for the normal 1.2 V to 5.5 V product target, and treat sub-1.1 V target support as a lower-speed compatibility mode.

Recommended high-speed BOM:

| Function | TI part | Channels | Direction | Voltage range | TI 1k+ reference price |
|---|---:|---:|---|---|---:|
| Fixed JTAG/SWD support | TXU0304PWR | 4 | 3 x A->B, 1 x B->A | 1.1 V to 5.5 V on each port | USD 0.331 |
| SWDIO/TMS dynamic direction | SN74LXC1T45DCKR | 1 | DIR-controlled | 1.1 V to 5.5 V on each port | USD 0.212 |

Estimated TI direct silicon cost for the high-speed translator path is about USD 0.543 at 1k+, excluding reset buffer, passives, connector, ESD, freight, and local tax.

Low-voltage compatibility option:

| Function | TI part | Channels | Direction | Voltage range | TI 1k+ reference price |
|---|---:|---:|---|---|---:|
| 0.95 V class compatibility | LSF0204QPWRQ1 | 4 | auto-bidirectional | 0.95 V to 5.5 V listed translation cases; product description also describes 0.8 V to 5.5 V capability | USD 0.491 |

The LSF option should not be the main 80 MHz path. It is pass-FET style and load/pull-up dependent. TI lists up to 100 MHz at <=30 pF and 40 MHz at 50 pF. Use it only for lower-speed compatibility if 0.9 V/0.95 V targets are a hard requirement.

## Signal Mapping

Recommended high-speed mapping with FPGA side as A and target side as B:

| Signal | Direction in JTAG | Direction in SWD | Suggested device/channel |
|---|---|---|---|
| TCK / SWCLK | FPGA -> target | FPGA -> target | TXU0304 A->B |
| TDI | FPGA -> target | unused | TXU0304 A->B |
| TDO / SWO | target -> FPGA | target -> FPGA when used as SWO | TXU0304 B->A |
| nRESET | FPGA/open-drain -> target | FPGA/open-drain -> target | Prefer small NMOS/open-drain buffer, not the high-speed translator |
| TMS / SWDIO | FPGA -> target | bidirectional with turnaround | SN74LXC1T45, DIR controlled by FPGA |

If nTRST is required for some JTAG targets, add another low-speed translator channel or an open-drain/discrete path. Do not consume the SWDIO direction-controlled channel for reset.

## 80 MHz Feasibility

80 MHz SWCLK/TCK means a 12.5 ns clock period. The return-data timing is tighter than the clock-output timing because TDO/SWDIO read data passes through target output delay, board/cable delay, level translator delay, and FPGA input delay before sampling.

The high-speed TXU/LXC path is plausible for 3.3 V and 5 V targets:

- TXU0304: TI lists fully configurable 1.1 V to 5.5 V dual-rail operation and up to 200 Mbps for 3.3 V to 5.0 V.
- SN74LXC1T45: TI lists 1.1 V to 5.5 V dual-rail operation and up to 420 Mbps for 3.3 V to 5.0 V.

Do not claim 80 MHz across all target voltages. A conservative product-speed table should be:

| VTREF range | Recommended claim |
|---|---|
| 3.0 V to 5.0 V | 80 MHz candidate, must pass board/cable/target validation |
| 1.8 V to 2.5 V | speed-bin after hardware testing, likely below the 3.3 V/5 V limit |
| 1.1 V to 1.3 V | compatibility mode first; do not advertise 80 MHz before measurement |
| 0.9 V to 1.0 V | LSF-class low-speed compatibility only |

## Design Notes

- Avoid TXS/TXB-style auto-direction translators for the 80 MHz push-pull SWD/JTAG path.
- Put 22 ohm to 33 ohm series resistors close to the translator outputs for SWCLK/TCK, TDI, TMS/SWDIO-out, and optional reset drive.
- Keep translator-to-connector and FPGA-to-translator traces short. SWCLK and TDO/SWDIO-in timing should be length-matched enough to support phase-based sampling.
- Default all OE/DIR pins to a safe state with resistors. During FPGA reset, target pins should not be strongly driven unexpectedly.
- For SWDIO with SN74LXC1T45, insert at least two turnaround SWCLK cycles in the first hardware bring-up mode. Tighten later only after scope/logic-analyzer validation of DIR, SWDIO, and SWCLK timing.
- For the 80 MHz target, the FPGA should use an IOLOGIC-based PHY: OSER for SWCLK/SWDIO/OE output phase control and IDES for SWDIO/TDO input sampling.

## References

- TI TXU0304 product / part details: https://www.ti.com/product/TXU0304 and https://www.ti.com/product/TXU0304/part-details/TXU0304PWR
- TI SN74LXC1T45 product / part details: https://www.ti.com/product/SN74LXC1T45 and https://www.ti.com/product/SN74LXC1T45/part-details/SN74LXC1T45DCKR
- TI LSF0204-Q1 product / part details: https://www.ti.com/product/LSF0204-Q1 and https://www.ti.com/product/LSF0204-Q1/part-details/LSF0204QPWRQ1

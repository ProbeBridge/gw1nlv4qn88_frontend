# GUI CSI TX IP probe

Date: 2026-06-28

## Scope

This task checked the two Gowin GUI-exported IP blocks and built a minimal implementation probe:

- `MIPI_DSI_CSI2_TX_Top` from `src/mipi_dsi_csi2_tx`
- `MIPI_TX_Advance_Top` from `src/mipi_tx_advance`
- Probe top: `src/rtl/csi_tx_gui_ip_probe_top.v`
- Project: `fpga_csi_tx_gui_ip_probe.gprj`

The probe emits periodic CSI-2 FS, one 64-byte long packet on data type `6'h30`, and FE. It connects packetizer HS outputs directly into the MIPI TX Advance D-PHY wrapper.

## Exported IP parameters

`mipi_dsi_csi2_tx.ipc`:

- CSI-2 mode enabled, DSI disabled.
- 8:1 mode enabled, 16:1 disabled.
- 2 lanes.
- Packet CRC generation enabled.
- GUI byte clock parameter: 100 MHz.
- Timing parameters: `TLPX=6`, `THS_PREPARE=6`, `THS_ZERO=10`, `THS_TAIL=7`, `THS_EXIT=10`.
- Generated resource estimate: 1037 LUT, 694 register, 2 BSRAM.

`mipi_tx_advance.ipc`:

- 8:1 mode.
- Clock lane, lane0, lane1 enabled.
- Internal PLL disabled.
- HS IO type is ELVDS for clock/lane0/lane1.
- LP mode on clock lane is disabled, so the generated module has no `LP_CLK` port.
- LP data0 and LP data1 ports are present.

## Implementation result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_csi_tx_gui_ip_probe.ps1
```

Final closed profile:

- `byteclk`: 66.667 MHz, SDC period 15.000 ns.
- `clk_bit` and `clk_bit_90`: 533.333 MHz, SDC period 1.875 ns.
- Setup violations: 0.
- Hold violations: 0.
- Reported `byteclk` Fmax: 70.521 MHz.
- Worst setup slack: +0.820 ns.

Resource usage after PnR:

- Logic: 1157 / 4608, 26%.
- Register: 786 / 3624, 22%.
- BSRAM: 2 / 10, 20%.
- IOLOGIC: 6 / 56, including 3 OSER8.
- I/O ports: 18 / 71.
- Clock resources: 3 / 3 GCLK pins used, 3 / 8 primary clocks used.

Pin/IO observation:

- HS clock and two HS data lanes are placed as `LVCMOS33D` differential-style outputs on bank 0.
- This matches the ELVDS export style and is not a native MIPI IO export.
- Current GUI export has no physical LP clock lane. `LP_CLK_MON` in the probe is only a monitor of the packetizer `O_LP_CLK`, not a D-PHY clock-lane LP pin.

## Failed timing points

The 100 MHz byte clock target was tested first with the same wrapper and timing-driven PnR options.

- `byteclk`: 100 MHz, `clk_bit`: 800 MHz.
- Bitstream generation completed, but timing did not close.
- Setup violations: 150.
- Hold violations: 0.
- TNS: -191.067 ns.
- Reported `byteclk` Fmax: 73.227 MHz.
- Worst setup slack: -3.656 ns.
- Worst paths are inside the encrypted Gowin DSI/CSI2 TX packetizer, from `u_dphy/u_data_buf/u_sdpram/.../DO[7]` into packetizer FIFO/count control registers.

The 70 MHz byte clock target was also tested.

- Setup violations: 1.
- Hold violations: 0.
- TNS: -0.009 ns.
- Reported `byteclk` Fmax: 69.954 MHz.
- This is too marginal to call closed.

## Assessment

The GUI-exported packetizer plus MIPI TX Advance can be implemented on GW1N-LV4QN88, but this specific packetizer export should not be treated as a 100 MHz byte-clock block on this device/speed grade. A practical closed setting is 66.667 MHz byte clock, giving a 2-lane payload feed rate of about 133.3 MB/s before CSI-2 packet overhead.

This is above the previous 80 MB/s Parlio RX target, but far below the headline bandwidth that ESP32-P4 CSI and PSRAM movement can absorb. If the LA front-end needs higher sustained transport bandwidth through CSI, the next architecture should avoid this encrypted Gowin packetizer critical path: either write a narrow, pipelined CSI-2 packet formatter tailored for the LA frame stream, or regenerate/probe IP variants such as CRC disabled and different lane/clock options.

For real board bring-up, the clocking and D-PHY electrical assumptions remain important:

- The probe consumes all 3 GCLK pins by treating `byteclk`, `clk_bit`, and `clk_bit_90` as external top-level clocks. The real design should generate `clk_bit` and `clk_bit_90` from a planned PLL tree where possible.
- The current export is ELVDS/LVCMOS33D, not native MIPI IO.
- The missing clock-lane LP pins may be a CSI receiver interoperability risk if ESP32-P4 requires LP-11 / LP-to-HS sequencing on the clock lane.

## Next steps

1. Decide whether the CSI path target accepts 66.667 MHz byte clock / 133.3 MB/s payload.
2. If higher bandwidth is required, probe a custom LA-specific CSI-2 formatter before investing more in the Gowin DSI/CSI2 TX packetizer.
3. If staying with the GUI IP, regenerate MIPI TX Advance with clock-lane LP enabled if the GUI/device combination allows it.
4. Add final board pin constraints only after deciding ELVDS wiring and ESP32-P4 electrical compatibility.

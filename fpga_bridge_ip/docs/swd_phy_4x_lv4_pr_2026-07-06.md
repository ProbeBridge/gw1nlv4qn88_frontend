# SWD 4x IOLOGIC PHY LV4 PR Report

Date: 2026-07-06

Target: GW1N-LV4LQ144C6/I5

## Purpose

Validate the pure-FPGA high-speed SWD pin PHY needed for an 80 MHz SWCLK target before connecting the full SWD transfer state machine.

This test intentionally isolates the pin layer:

- `pclk = 80 MHz`: one SWD bit period per cycle.
- `fclk = 160 MHz`: high-speed IOLOGIC clock for `OSER4` / `IDES4`.
- `OSER4` emits four phase points per SWD bit period.
- `IDES4` captures four input phase points per SWD bit period.

The generated SWCLK phase pattern is:

| Phase | SWCLK |
|---:|---:|
| D0 | 0 |
| D1 | 0 |
| D2 | 1 |
| D3 | 1 |

This gives a nominal 80 MHz SWCLK from an 80 MHz pclk-side protocol engine while keeping the high-speed edge placement in IOLOGIC.

## Files

- RTL: `rtl/fpga_swd_phy_4x.v`
- PR top: `rtl/fpga_swd_phy_4x_pr_top.v`
- Simulation: `sim/tb_fpga_swd_phy_4x.v`
- Simulation script: `scripts/run_swd_phy_4x_sim.ps1`
- LV4 PR project: `fpga_swd_phy_4x_pr.gprj`
- LV4 PR script: `scripts/run_gowin_swd_phy_4x_pr.ps1`
- Constraints: `constraints/swd_phy_4x_pr.sdc`

## Simulation Result

Command:

```powershell
.\fpga_bridge_ip\scripts\run_swd_phy_4x_sim.ps1
```

Result:

```text
PASS tb_fpga_swd_phy_4x
```

Checked items:

- Active SWCLK phase sequence: `0,0,1,1`.
- Idle SWCLK phase sequence: `1,1,1,1`.
- SWDIO output and SWDIO OE are serialized consistently across the four phase points.
- Input sampling can select the low-phase midpoint sample.

## LV4 PR Result

Command:

```powershell
.\fpga_bridge_ip\scripts\run_gowin_swd_phy_4x_pr.ps1
```

Result: placement, routing, timing analysis, power analysis, and bitstream generation completed.

Timing:

| Clock | Constraint | Actual |
|---|---:|---:|
| pclk | 80.000 MHz | 263.204 MHz Fmax |
| fclk | 160.000 MHz | no fabric Fmax path reported |

Timing violations:

| Check | Violated endpoints |
|---|---:|
| Setup | 0 |
| Hold | 0 |

Worst reported path slack:

| Check | Slack |
|---|---:|
| Setup | 4.544 ns |
| Hold | 0.708 ns |

Resource:

| Resource | Usage |
|---|---:|
| Logic | 22 / 4608 |
| Register | 35 / 3756 |
| IO Port | 15 / 120 |
| IOLOGIC | 4 / 100 |
| IDES4 | 1 |
| OSER4 | 3 |
| BSRAM | 0 |

## Interpretation

The IOLOGIC-based PHY path is viable as a low-resource way to generate an 80 MHz SWCLK-class waveform on LV4. It avoids running the complete SWD transaction FSM at a 320 MHz fabric rate.

This PR does not yet prove the full 80 MHz product path. Remaining items:

- Generate related 160 MHz `fclk` and 80 MHz `pclk` from the board clock with Gowin PLL/CLKDIV and verify PR.
- Add board-specific pin constraints for the selected SWD/JTAG pins.
- Add external timing budget for level shifter, connector, cable, and target TDO/SWDIO delay.
- Connect this PHY to a refactored SWD transfer engine and run module-level simulation plus LV4 PR again.
- Validate with hardware capture because SWDIO turnaround and read sampling phase depend on target and board timing.

# SWD 4x PHY With PLL LV4 PR Report

Date: 2026-07-06

Target: GW1N-LV4LQ144C6/I5

## Purpose

Validate the pure-FPGA SWD PHY clock boundary:

- board/reference clock: 50 MHz
- rPLL `CLKOUT`: 160 MHz `fclk`
- rPLL `CLKOUTD`: 80 MHz `pclk`
- `fpga_swd_phy_4x`: OSER4/IDES4 pin PHY
- SWCLK target: 80 MHz

This proves that the previous externally-clocked 4x PHY can be driven by an on-chip Gowin rPLL on LV4.

## PLL Parameters

The first attempted PLL setting used `IDIV_SEL=4`, `FBDIV_SEL=15`, `ODIV_SEL=2`, and was rejected because the VCO was 320 MHz, below Gowin's 400 MHz minimum. The accepted setting is:

| Parameter | Value |
|---|---:|
| `FCLKIN` | 50 |
| `IDIV_SEL` | 4 |
| `FBDIV_SEL` | 15 |
| `ODIV_SEL` | 4 |
| `DYN_SDIV_SEL` | 2 |

This gives a 640 MHz VCO, 160 MHz `CLKOUT`, and 80 MHz `CLKOUTD`.

## Files

- PLL wrapper: `rtl/fpga_bridge_rpll_50m_to_160m_80m.v`
- PLL+PHY top: `rtl/fpga_swd_phy_4x_pll_pr_top.v`
- Simulation: `sim/tb_fpga_swd_phy_4x_pll_top.v`
- Simulation script: `scripts/run_swd_phy_4x_pll_top_sim.ps1`
- LV4 PR project: `fpga_swd_phy_4x_pll_pr.gprj`
- LV4 PR script: `scripts/run_gowin_swd_phy_4x_pll_pr.ps1`
- Constraints: `constraints/swd_phy_4x_pll_pr.sdc`

## Simulation Result

Command:

```powershell
.\fpga_bridge_ip\scripts\run_swd_phy_4x_pll_top_sim.ps1
```

Result:

```text
PASS tb_fpga_swd_phy_4x_pll_top swclk_period_ns=12.500
```

## LV4 PR Result

Command:

```powershell
.\fpga_bridge_ip\scripts\run_gowin_swd_phy_4x_pll_pr.ps1
```

Result: synthesis, placement, routing, timing analysis, power analysis, and bitstream generation completed.

Timing:

| Clock | Constraint | Actual |
|---|---:|---:|
| pclk | 80.000 MHz | 252.504 MHz Fmax |
| fclk | 160.000 MHz | constrained as rPLL/IOLOGIC clock |

Timing violations:

| Check | Violated endpoints |
|---|---:|
| Setup | 0 |
| Hold | 0 |

Worst reported path slack:

| Check | Slack |
|---|---:|
| Setup | 5.041 ns |
| Hold | 0.568 ns |

Resource:

| Resource | Usage |
|---|---:|
| Logic | 23 / 4608 |
| Register | 35 / 3756 |
| IO Port | 14 / 120 |
| IOLOGIC | 4 / 100 |
| IDES4 | 1 |
| OSER4 | 3 |
| rPLL | 1 / 2 |
| BSRAM | 0 |

## Notes

No board-specific CST was applied in this PR target, so Gowin auto-placed pins. The reported pin locations are not a board recommendation. A real board build must add CST constraints for the selected SWD/JTAG connector pins and for the actual 50 MHz oscillator pin.

This stage validates the clock/PHY feasibility only. It does not yet validate target-side setup/hold through the external level shifter, cable, and target TDO/SWDIO delay.

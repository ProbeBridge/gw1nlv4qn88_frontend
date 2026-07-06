# SWD Transfer 4x PHY With PLL LV4 PR Report

Date: 2026-07-06

Target: GW1N-LV4LQ144C6/I5

## Purpose

Validate the pure-FPGA 80 MHz SWD transfer path after connecting these blocks:

- 50 MHz board/reference clock input
- Gowin rPLL generating 160 MHz `fclk` and 80 MHz `pclk`
- `fpga_swd_transfer_phy4x` pclk-domain SWD transaction sequencer
- `fpga_swd_phy_4x` OSER4/IDES4 pin PHY

This PR target verifies the LV4 resource and timing cost of the SWD transfer state machine plus the 4x IOLOGIC PHY. It does not include SPI, command FIFO, or target electrical timing.

## Files

- Transfer core: `rtl/fpga_swd_transfer_phy4x.v`
- PHY: `rtl/fpga_swd_phy_4x.v`
- PLL wrapper: `rtl/fpga_bridge_rpll_50m_to_160m_80m.v`
- PLL+transfer+PHY PR top: `rtl/fpga_swd_transfer_phy4x_pll_pr_top.v`
- Direct transfer simulation: `sim/tb_fpga_swd_transfer_phy4x.v`
- PLL+PHY integration simulation: `sim/tb_fpga_swd_transfer_phy4x_pll_top.v`
- Simulation scripts:
  - `scripts/run_swd_transfer_phy4x_sim.ps1`
  - `scripts/run_swd_transfer_phy4x_pll_top_sim.ps1`
- LV4 PR project: `fpga_swd_transfer_phy4x_pll_pr.gprj`
- LV4 PR script: `scripts/run_gowin_swd_transfer_phy4x_pll_pr.ps1`
- Constraints: `constraints/swd_transfer_phy4x_pll_pr.sdc`

## Implementation Note

The first PR build completed bitstream generation but did not meet the 80 MHz `pclk` timing target. Gowin reported:

| Item | Result |
|---|---:|
| `pclk` constraint | 80.000 MHz |
| First actual Fmax | 71.188 MHz |
| Worst setup slack | -1.547 ns |

The failing path was inside `fpga_swd_transfer_phy4x`, mainly from dynamic `bit_index` based bit selection to `phy_swdio_drive`. The core was changed to transmit request and write data through shift registers, reducing the per-bit pclk combinational path.

## Simulation Result

Direct transfer core simulation:

```powershell
.\fpga_bridge_ip\scripts\run_swd_transfer_phy4x_sim.ps1
```

Result:

```text
PASS tb_fpga_swd_transfer_phy4x
```

Covered cases:

- write transfer with OK ACK
- read transfer with OK ACK
- read parity error reporting
- WAIT ACK with read data-phase dummy clocks

PLL+transfer+PHY integration simulation:

```powershell
.\fpga_bridge_ip\scripts\run_swd_transfer_phy4x_pll_top_sim.ps1
```

Result:

```text
PASS tb_fpga_swd_transfer_phy4x_pll_top swclk_period_ns=12.500 edges=393
```

This confirms the integrated wrapper generates 80 MHz SWCLK in simulation and exercises both SWDIO drive and release phases.

## LV4 PR Result

Command:

```powershell
.\fpga_bridge_ip\scripts\run_gowin_swd_transfer_phy4x_pll_pr.ps1
```

Result: synthesis, placement, routing, timing analysis, power analysis, and bitstream generation completed.

Timing after the shift-register optimization:

| Clock | Constraint | Actual |
|---|---:|---:|
| `pclk` | 80.000 MHz | 105.671 MHz Fmax |
| `fclk` | 160.000 MHz | constrained as rPLL/IOLOGIC clock |

Timing violations:

| Check | Violated endpoints | TNS |
|---|---:|---:|
| Setup | 0 | 0.000 |
| Hold | 0 | 0.000 |

Worst reported path slack:

| Check | Slack |
|---|---:|
| Setup | 3.037 ns |
| Hold | 0.708 ns |

Resource:

| Resource | Usage |
|---|---:|
| Logic | 349 / 4608 |
| LUT/ALU | 341 LUT, 8 ALU |
| Register | 185 / 3756 |
| IO Port | 14 / 120 |
| IOLOGIC | 4 / 100 |
| IDES4 | 1 |
| OSER4 | 3 |
| rPLL | 1 / 2 |
| BSRAM | 0 / 10 |

## Notes

No board-specific CST was applied in this PR target, so Gowin auto-placed pins. The reported pin locations are not a board recommendation. A real board build must constrain the actual oscillator, SWD/JTAG pins, voltage bank, and level-shifter direction pins.

This validates the FPGA internal 80 MHz SWD transfer path on LV4. The remaining risk is outside this PR target: level shifter propagation delay, connector/cable loading, target-side SWDIO turnaround timing, and real-board signal integrity.

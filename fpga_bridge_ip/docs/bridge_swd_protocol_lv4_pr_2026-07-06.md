# SPI FIFO To SWD Protocol Bridge LV4 PR Report

Date: 2026-07-06

Target: GW1N-LV4LQ144C6/I5

## Purpose

Validate the first integrated pure-FPGA bridge path on LV4:

- SPI byte transport with two Gowin FIFO_HS BSRAM FIFOs.
- Protocol parser for the bridge frame format.
- Native SWD single-transfer command execution.
- 80 MHz SWD transfer engine and 4x OSER4/IDES4 pin PHY.

This build is an integration/timing PR target. It does not include final board pin constraints, level-shifter electrical validation, JTAG execution, or CMSIS-DAP `DAP_Transfer` packet translation yet.

## Integrated Architecture

Clocking:

- `osc_50m` -> Gowin rPLL.
- rPLL `fclk`: 160 MHz for the 4x SWD IOLOGIC PHY.
- rPLL `pclk`: 80 MHz for `fpga_swd_transfer_phy4x`.
- Gowin `CLKDIV /2` from `pclk`: 40 MHz `ctrl_clk` for SPI FIFO system side and protocol parsing.
- External `spi_sck`: constrained to 80 MHz.

Data path:

- Host SPI writes bridge frames into the FPGA RX FIFO.
- `fpga_bridge_protocol_swd` reads frames from RX FIFO in `ctrl_clk`.
- Supported commands in this revision:
  - CTRL `HELLO`
  - CTRL `PING`
  - CTRL `FLUSH`
  - SWD_NATIVE `SWD_BATCH` with one `TRANSFER` record
- `fpga_swd_transfer_cdc` passes SWD commands/results between `ctrl_clk` and 80 MHz `pclk`.
- `fpga_swd_transfer_phy4x` executes the SWD request.
- `fpga_swd_phy_4x` drives/samples SWCLK/SWDIO with OSER4/IDES4.
- Protocol responses are written into the FPGA TX FIFO for SPI readback.

## Files

- SPI FIFO bridge: `rtl/fpga_spi_fifo_bridge.v`
- Gowin FIFO wrapper: `rtl/fpga_bridge_async_fifo.v`
- Protocol parser/SWD command adapter: `rtl/fpga_bridge_protocol_swd.v`
- Control clock divider: `rtl/fpga_bridge_clkdiv2.v`
- SWD command CDC: `rtl/fpga_swd_transfer_cdc.v`
- SWD transfer engine: `rtl/fpga_swd_transfer_phy4x.v`
- SWD 4x PHY: `rtl/fpga_swd_phy_4x.v`
- PLL wrapper: `rtl/fpga_bridge_rpll_50m_to_160m_80m.v`
- Integrated PR top: `rtl/fpga_bridge_swd_protocol_pr_top.v`
- LV4 PR project: `fpga_bridge_swd_protocol_pr.gprj`
- LV4 constraints: `constraints/bridge_swd_protocol_pr.sdc`
- LV4 PR script: `scripts/run_gowin_bridge_swd_protocol_pr.ps1`
- Simulation scripts:
  - `scripts/run_spi_fifo_bridge_sim.ps1`
  - `scripts/run_swd_transfer_cdc_sim.ps1`
  - `scripts/run_bridge_protocol_swd_sim.ps1`

## Timing Iteration Notes

The first fully integrated build used 80 MHz `pclk` for both protocol parsing and SWD transfer. It completed bitstream generation but failed timing:

| Clock | Constraint | First actual Fmax |
|---|---:|---:|
| `spi_sck` | 80.000 MHz | 75.589 MHz |
| `pclk` | 80.000 MHz | 60.758 MHz |

Gowin reported 245 setup-violated endpoints. The worst path ran from the Gowin FIFO full logic into the protocol response FSM. The protocol/control side was moved to a 40 MHz `ctrl_clk`; SWD transfer/PHY remained at 80/160 MHz. A small toggle CDC was added between the protocol and SWD transfer domains.

One later build had a single `spi_sck` setup violation of -0.140 ns. The SPI command decode path was shortened by returning `0x00` for invalid SPI opcodes instead of `0xee`, and the write-length `N-1` subtract was moved from the length byte cycle into the data phase counter. This cleared timing.

## Simulation Result

SPI FIFO bridge:

```powershell
.\fpga_bridge_ip\scripts\run_spi_fifo_bridge_sim.ps1
```

Result:

```text
PASS tb_fpga_spi_fifo_bridge rx_space=2048 tx_level=0
```

SWD transfer CDC:

```powershell
.\fpga_bridge_ip\scripts\run_swd_transfer_cdc_sim.ps1
```

Result:

```text
PASS tb_fpga_swd_transfer_cdc
```

Protocol plus real SWD transfer engine:

```powershell
.\fpga_bridge_ip\scripts\run_bridge_protocol_swd_sim.ps1
```

Result:

```text
PASS tb_fpga_bridge_protocol_swd
```

The integrated top was also compiled with ModelSim using simulation FIFO/PHY models:

```text
Errors: 0, Warnings: 0
```

## LV4 PR Result

Command:

```powershell
$env:QT_OPENGL='software'
.\fpga_bridge_ip\scripts\run_gowin_bridge_swd_protocol_pr.ps1
```

Timing result:

| Item | Result |
|---|---:|
| Setup violated endpoints | 0 |
| Hold violated endpoints | 0 |
| Worst setup slack | 0.691 ns |
| Worst hold slack | 0.529 ns |

Clock Fmax:

| Clock | Constraint | Actual Fmax |
|---|---:|---:|
| `spi_sck` | 80.000 MHz | 84.678 MHz |
| `pclk` | 80.000 MHz | 85.599 MHz |
| `ctrl_clk` | 40.000 MHz | 50.588 MHz |

The report has no ordinary fabric timing paths for `fclk`; it is the 160 MHz high-speed IOLOGIC clock used by the SWD PHY. The 80 MHz SWCLK behavior is covered by the PHY/transfer simulation and the `pclk`/IOLOGIC placement result in this integrated PR.

Resource result:

| Resource | Usage | Utilization |
|---|---:|---:|
| Logic | 1543 / 4608 | 34% |
| LUT | 1458 | - |
| ALU | 85 | - |
| Register | 1234 / 3756 | 33% |
| CLS | 1314 / 2304 | 58% |
| IO Port | 18 / 120 | 15% |
| IOLOGIC | 4 / 100 | 4% |
| IDES4 | 1 | - |
| OSER4 | 3 | - |
| BSRAM | 2 / 10 | 20% |
| SDPB | 2 | - |
| CLKDIV | 1 / 6 | 17% |
| rPLL | 1 / 2 | 50% |

## Warnings And Limits

- Gowin reports logical-loop warnings inside the generated FIFO_HS IP (`wfull_val1_s10`, `Full_s8`). These are from the Gowin FIFO_HS generated netlist and also appeared in earlier FIFO-only PR validation.
- No final CST pin assignment is included in this PR target; pins were auto-placed by Gowin.
- This revision supports only a single native SWD transfer record per bridge frame.
- JTAG and CMSIS-DAP packet translation are not implemented in this revision.
- Hardware margin through the external level shifter, connector, cable, and target board is not validated by this PR.

# QN88 MIPI TX Probe and LV4 Timing Closure

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Summary

Two tasks were completed:

- Built and ran a QN88 MIPI D-PHY TX probe.
- Fixed the previous LV4 RLE skeleton timing convergence issue.

Main conclusion:

- The LV4 RLE skeleton timing issue is resolved in the current resource skeleton: setup and hold violated endpoints are both 0.
- `GW1N-LV4QN88C6/I5` does not accept true `MIPI IO` for the generated 2-lane MIPI TX Advance IP. The IP generator reports `MIPI IO` as out of range for Lane0/Lane1 and falls back to `ELVDS`.
- The ELVDS D-PHY TX probe can PnR cleanly, but its HS outputs are reported as `LVCMOS33D`, not as ESP32-P4-compatible MIPI D-PHY electrical pins. Therefore this is not enough for direct FPGA-to-P4 CSI RX.

## Files Added or Changed

Timing closure:

- `src/rtl/la_lv4_rle_resource_skeleton.v`
- `scripts/run_lv4_skeleton_sim.ps1`
- Updated key captures under `caputure/lv4_skeleton/`

MIPI TX probe:

- `src/gowin_mipi_tx_qn88_elvds/mipi_tx_qn88.ipc`
- `src/gowin_mipi_tx_qn88_elvds/mipi_tx_qn88.v`
- `src/gowin_mipi_tx_qn88_elvds/mipi_tx_qn88.vo`
- `src/gowin_mipi_tx_qn88_elvds/mipi_tx_qn88_tmp.v`
- `src/rtl/mipi_tx_qn88_probe_top.v`
- `constraints/mipi_tx_qn88_probe.sdc`
- `fpga_mipi_tx_qn88_probe.gprj`
- `scripts/run_gowin_mipi_tx_qn88_probe.ps1`

Reference extracts:

- `download/text/SUG940E_Gowin_Design_Timing_Constraints_User_Guide.txt`
- `download/text/SUG1220E_Gowin_Software_Tcl_Commands_User_Guide.txt`

## LV4 Timing Closure Fix

Previous issue:

- The rough LV4 skeleton wrote raw buffer data with `fclk`.
- It read/committed raw buffer data in the `pclk` emit path.
- It also detected `pclk` edges inside the `fclk` domain with `pclk_d_f`.
- Gowin timing then saw real fclk/pclk paths through raw BSRAM and control logic and reported setup/hold violations.

Fix applied:

- Raw buffer RAM instances now use `pclk`.
- Raw buffer write address, write phase, active raw bank, and ready raw bank are all updated in the `pclk` domain.
- The `pclk` edge detector in `fclk` domain was removed.
- The skeleton no longer has `raw_a/raw_b -> frame_wdata` crossing between `fclk` and `pclk`.
- `scripts/run_lv4_skeleton_sim.ps1` now refreshes `.sr`, `.dsl`, and sigrok-cli built-in `parallel` decoder text outputs in one run.

Important limitation:

- This keeps the current resource skeleton timing-clean. It is not the final full-rate one-BSRAM raw writer. A true 128-bit-per-pclk raw buffer using one BSRAM still requires a carefully phase-scheduled fclk writer or a wider multi-BSRAM write path. That future implementation must keep a disciplined clock relationship and constraints from the beginning.

## LV4 Verification Results

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_lv4_skeleton_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_lv4_skeleton.ps1
```

Simulation:

- Result: `PASS tb_lv4_rle_resource_skeleton`
- Updated VCD: `caputure/lv4_skeleton/tb_lv4_rle_resource_skeleton.vcd`
- Updated PARLIO CSV: `caputure/lv4_skeleton/lv4_skeleton_parlio.csv`
- Updated SR/DSL:
  - `caputure/lv4_skeleton/lv4_skeleton_parlio_lo.sr`
  - `caputure/lv4_skeleton/lv4_skeleton_parlio_lo.dsl`
  - `caputure/lv4_skeleton/lv4_skeleton_parlio_hi.sr`
  - `caputure/lv4_skeleton/lv4_skeleton_parlio_hi.dsl`
- Updated built-in sigrok `parallel` decode text:
  - `caputure/lv4_skeleton/decoded_parlio_lo.txt`
  - `caputure/lv4_skeleton/decoded_parlio_hi.txt`
- SR/DSL sample count: 4288 samples per lo/hi artifact.

Gowin implementation:

- Target: `GW1N-LV4QN88C6/I5`
- Project: `fpga_la_frontend_lv4_rle_skeleton.gprj`
- Top: `la_lv4_rle_resource_skeleton_top`
- Result: PnR and bitstream completed.
- Timing: 0 setup violated endpoints, 0 hold violated endpoints.
- Resource summary:
  - Logic: 1066/4608, 24%
  - Register: 881/3624, 25%
  - IO Port: 48/71, 68%
  - IOLOGIC: 32/56, including 16 IDES8
  - BSRAM: 6/10, 60%
  - CLKDIV: 1/6

## QN88 MIPI TX Probe

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_mipi_tx_qn88_probe.ps1
```

The script does two checks:

1. Tries to generate `mipi_dsi_csi2_tx` and `mipi_tx_advance` through Gowin Tcl.
2. Runs a committed ELVDS `MIPI_TX_QN88` probe project through PnR.

### CSI-2 TX IP Generator Result

The Tcl command:

```tcl
create_ipc -name mipi_dsi_csi2_tx -module_name CSI2_TX_QN88 ...
```

did not produce a usable IPC or properties in this Gowin installation/target combination, even though the installed `.ipspec` metadata lists `GW1N-*` support. This means the official Gowin DSI/CSI-2 TX packetizer remains unresolved for command-line generation and needs GUI or vendor confirmation before depending on it.

### MIPI TX Advance Generator Result

The script attempted to force true MIPI IO:

```tcl
set_property {CONFIG.CLK_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
set_property {CONFIG.Lane0_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
set_property {CONFIG.Lane1_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
```

The generator reported:

- `Value 'MIPI IO' is out of the range for configuration option 'LANE0_IO_TYPE'`
- `Value 'MIPI IO' is out of the range for configuration option 'LANE1_IO_TYPE'`

The generated IPC therefore uses:

- `MODE=8`
- `DPHY_LANE0=true`
- `DPHY_LANE1=true`
- `CLK_IO_TYPE=ELVDS`
- `LANE0_IO_TYPE=ELVDS`
- `LANE1_IO_TYPE=ELVDS`

This is the critical board/device finding.

## ELVDS D-PHY TX PnR Probe

Committed project:

- `fpga_mipi_tx_qn88_probe.gprj`
- Top: `mipi_tx_qn88_probe_top`

Constraints:

- `sclk`: 10.000 ns
- `clk_bit`: 1.250 ns
- `clk_bit_90`: 1.250 ns

PnR result:

- PnR and bitstream completed.
- Timing: 0 setup violated endpoints, 0 hold violated endpoints.
- Logic: 31/4608, <1%
- Register: 24/3624, <1%
- I/O Port: 17/71, 24%
- IOLOGIC: 6/56, including 3 OSER8
- BSRAM: 0

Pin/electrical result from PnR:

- `HS_CLK_P/N`, `HS_DATA0_P/N`, and `HS_DATA1_P/N` were assigned as `LVCMOS33D`.
- LP lanes were ordinary `LVCMOS18` inouts.
- This is not the ESP32-P4 CSI RX MIPI D-PHY electrical interface.

## Decision

Do not proceed with direct FPGA CSI TX to ESP32-P4 CSI RX on the current `GW1N-LV4 QN88` assumption.

Reason:

- P4 CSI bandwidth is sufficient.
- Gowin MIPI TX Advance can generate an ELVDS D-PHY-like probe and close timing.
- But true `MIPI IO` is not available for this exact QN88 target through the IP generator.
- The generated HS outputs are not true MIPI D-PHY IO.

Practical options:

- Keep PARLIO as the reliable current P4 link.
- Change FPGA/package to one where Gowin true MIPI IO TX is available on usable pins.
- Use an external MIPI D-PHY/CSI bridge if CSI RX on P4 is required.
- Treat ELVDS/TLVDS soft-MIPI as an experiment only; do not count it as a guaranteed P4 CSI-compatible product path.

## Next Implementation Direction

For the current QN88 front-end:

- Continue with PARLIO for the main data path.
- Carry forward the LV4 timing-clean pclk-domain skeleton.
- When implementing the final raw writer, either:
  - accept a wider multi-BSRAM raw write path, or
  - implement a carefully constrained fclk phase writer with no unstructured pclk/fclk control crossing.
- Keep overflow/truncation flags in the frame header as already agreed.

For a future CSI variant:

- Select a package/device with confirmed true MIPI IO TX.
- Regenerate MIPI TX Advance with `MIPI IO` accepted for clock and data lanes.
- Confirm the DSI/CSI-2 TX packetizer can be generated through Tcl or GUI.
- Then re-run the P4 custom 8bpp CSI receive tests.

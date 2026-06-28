# CSI clock-lane LP and timing closure plan

Date: 2026-06-28

## Scope

This task checked the newly GUI-exported MIPI TX Advance IP with clock-lane LP enabled, connected it to the existing Gowin `MIPI_DSI_CSI2_TX_Top` packetizer, ran implementation on GW1N-LV4QN88, and analyzed why the 100 MHz byte-clock target still does not close timing.

New local files:

- `src/mipi_tx_advance_2/mipi_tx_advance.ipc`
- `src/mipi_tx_advance_2/mipi_tx_advance.v`
- `src/rtl/csi_tx_gui_ip_lpclk_probe_top.v`
- `fpga_csi_tx_gui_ip_lpclk_probe.gprj`
- `constraints/csi_tx_gui_ip_lpclk_probe.sdc`
- `scripts/run_gowin_csi_tx_gui_ip_lpclk_probe.ps1`

No capture waveform was generated in this task. The work was implementation/timing analysis only.

## Direct answer: is clock-lane LP necessary?

For ESP32-P4 CSI bring-up, clock-lane LP should be treated as necessary.

Reasons:

- ESP32-P4 CSI is a standard MIPI CSI-2 / D-PHY receiver, with dedicated CSI clock pins and two data lanes. The datasheet lists CSI as `2-lane x 1.5 Gbps`, and the IDF snapshot enforces `MIPI_CSI_HOST_LL_LANE_NUM_MAX = 2`.
- ESP32-P4 TRM describes D-PHY LP states and stop state. `LP-11` is the default stop state of a lane, high-speed data reception enters through `LP-11 -> LP-01 -> LP-00`, and software observes `CSI_HOST_PHY_STOPSTATECLK` for the clock lane.
- Gowin `MIPI_DSI_CSI2_TX_Top` exports `O_LP_CLK[1:0]`; its user guide states that after reset it outputs the LP clock-lane initialization sequence `11 -> 01 -> 00` before enabling HS clock.
- Gowin D-PHY TX Advance exposes `LP_CLK[1:0]` when clock-lane LP is enabled. Its user guide defines `LP_CLK[1:0]` as the bidirectional LP clock lane, and `hs_clk_en` switches the clock lane between LP handling and HS clock output.

The previous no-LP-clock export can still be useful as a timing probe, but it should not be the compatibility baseline for P4. It assumes the receiver tolerates a nonstandard or continuous-HS-clock-only behavior. The new `LP_MODE_ON_CLOCK_LANE=true` export is the correct direction for board bring-up.

## New IP parameters

`src/mipi_tx_advance_2/mipi_tx_advance.ipc`:

- Module: `MIPI_TX_Advance_Top2`
- Device target: `gw1n4-004`
- Mode: `8`
- Internal PLL: disabled
- DPHY clock lane: enabled
- DPHY lane 0/1: enabled
- DPHY lane 2/3: disabled
- HS IO type: `ELVDS` for clock, lane0, lane1
- `LP_MODE_ON_CLOCK_LANE=true`

The LP-clock probe top connects:

- packetizer `O_LP_CLK` to D-PHY `lp_clk_out`
- D-PHY `LP_CLK[1:0]` to top-level inout pins
- `lp_clk_dir=1'b1`
- data lane 0 LP from packetizer `O_LP_DATA0`
- data lane 1 LP held at `2'b11`

## Implementation result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_csi_tx_gui_ip_lpclk_probe.ps1
```

Closed profile:

- `byteclk`: 66.667 MHz, SDC period 15.000 ns.
- `clk_bit` and `clk_bit_90`: 533.333 MHz, SDC period 1.875 ns.
- Setup violations: 0.
- Hold violations: 0.
- Reported `byteclk` Fmax: 74.338 MHz.
- Worst setup slack: +1.548 ns.

Resource usage:

- Logic: 1160 / 4608, 26%.
- Register: 786 / 3624, 22%.
- BSRAM: 2 / 10, 20%.
- IOLOGIC: 6 / 56, including 3 OSER8.
- I/O ports: 18 / 71.
- GCLK pins: 3 / 3 used.

Bandwidth at this closed point:

- 8:1 D-PHY, 2 data lanes.
- Per-lane HS rate: about 533.333 Mbps.
- Payload feed rate before CSI-2 packet overhead: about 133.333 MB/s.

## 100 MHz timing failure

The same LP-clock wrapper was stress-tested at 100 MHz byte clock / 800 Mbps per lane. Bitstream generation completed, but timing did not close:

- Setup violations: 91.
- Hold violations: 0.
- TNS: -100.923 ns.
- Reported `byteclk` Fmax: 77.255 MHz.
- Worst setup slack: -2.944 ns.

The failing endpoints remain inside the encrypted Gowin `MIPI_DSI_CSI2_TX_Top` packetizer, not in the wrapper or D-PHY TX Advance IO wrapper. Representative failing paths are from:

- `u_csi2_tx/u_tx/u_csi_tx/u_dphy/u_data_buf/u_sdpram/mBsram_mBsram_0_1_s/DO[7]`

to packetizer internal counter/offset registers such as:

- `u_csi2_tx/u_tx/u_csi_tx/u_dphy/u_data_buf/rCnt_7_s1/D`
- `u_csi2_tx/u_tx/u_csi_tx/u_dphy/u_data_buf/rWrOffset_*`
- `u_csi2_tx/u_tx/u_csi_tx/u_dphy/u_data_buf/rRdOffset_*`

At the closed 66.667 MHz point, the worst paths are the same class of paths. This confirms the root cause: the encrypted Gowin packetizer has a BSRAM/FIFO read output feeding control decisions in one byte-clock cycle. The BSRAM output delay, control logic, and routing do not fit a 10 ns period on this device/speed grade.

Adding clock-lane LP improves protocol completeness, but it is not a timing fix.

## Timing closure assessment

The current GUI packetizer plus D-PHY TX Advance should be considered a 66.667 MHz byte-clock solution on GW1N-LV4QN88, not a 100 MHz byte-clock solution.

Important observations:

- `clk_bit` and `clk_bit_90` report no fabric timing paths; they feed OSER-style serialization clocks and are not the failing domain.
- Timing-driven PnR, clock route ordering, resource replication, and text timing reports are already enabled.
- External wrapper pipelining cannot break the internal encrypted packetizer path.
- Adding false paths or multicycle constraints would hide a real same-clock packetizer path and is not safe.

## Solutions

1. Safe short-term transport point:
   Use the LP-clock GUI IP at 66.667 MHz byte clock. It is timing closed and protocol-complete enough for ESP32-P4 bring-up. This gives about 133 MB/s before packet overhead, above the earlier 80 MB/s Parlio target.

2. Do not solve ESP32-P4 bandwidth by increasing lane count:
   ESP32-P4 CSI has two data lanes. Four-lane CSI is not available on the P4 side, even though the Gowin IP can generate more lanes on some devices/packages.

3. Try cheaper GUI packetizer variants only as confirmation:
   Regenerate `MIPI_DSI_CSI2_TX_Top` with options that reduce internal work if the GUI allows it, especially CRC disabled and the simplest packet mode. This may improve margin, but the current failing BSRAM/control path means it should not be relied on as the primary 100 MHz fix.

4. Robust high-bandwidth path:
   Keep `MIPI_TX_Advance_Top2` as the D-PHY serializer/LP/HS wrapper, but replace the encrypted Gowin CSI2 packetizer with a small LA-specific CSI-2 packet formatter:

   - frame/RLE FIFO emits 16-bit words at CSI byte clock
   - formatter emits FS/FE short packets and one or more long packets
   - header ECC and payload CRC16 are pipelined
   - every payload/control stage is registered
   - no BSRAM read output should feed FIFO/counter feedback in the same cycle
   - overflow or truncation is recorded in the LA frame header

   This is the practical route for 100 MHz byte clock and above because it gives direct control of timing depth and removes the encrypted critical path.

5. If custom packetizer still cannot close at the desired rate:
   Keep LA RLE/frame generation and CSI TX in separate clock domains, with an async FIFO between them. CSI TX can then run at the highest timing-closed byte-clock point while the LA side records overflow in the frame header.

6. Electrical item to keep open:
   The current QN88 GUI export is still ELVDS/LVCMOS-style IO, not native ESP32-P4 MIPI D-PHY electrical IO. Board-level compatibility, resistor network, and level assumptions must be validated before treating this as a final hardware link.

## Next step

Use the LP-clock GUI IP as the bring-up baseline, but start implementing a minimal LA-specific CSI-2 packetizer that feeds `MIPI_TX_Advance_Top2` directly. The first verification target should be byte-for-byte packet output simulation, then Gowin implementation at 100 MHz byte clock. Waveform exports should include `.sr` and `.dsl` only for meaningful verification captures, not debug-only iterations.

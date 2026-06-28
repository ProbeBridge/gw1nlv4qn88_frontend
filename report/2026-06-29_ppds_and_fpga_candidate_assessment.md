# 2026-06-29 PPDS and Candidate FPGA Assessment

## Question

Assess whether Spartan-6 `PPDS_33/PPDS_25` is more suitable than `LVDS_25` for pseudo-comparator LA inputs, and identify more cost-effective Xilinx/AMD or Lattice device candidates for:

- CSI TX / MIPI D-PHY output to ESP32-P4.
- Gearbox / SERDES for about 1 GHz input sampling.
- Low-VID differential input mode.
- Reasonable cost and implementation risk.

## PPDS_33 / PPDS_25 as Comparator-like Input

Source: AMD/Xilinx DS162 Table 10 and UG381.

DS162 Table 10:

- `LVDS_25`: `VID = 100 to 600 mV`, `VICM = 0.3 to 2.35 V`.
- `PPDS_33`: `VID = 100 to 400 mV`, `VICM = 0.2 to 2.3 V`.
- `PPDS_25`: `VID = 100 to 400 mV`, `VICM = 0.2 to 2.3 V`.

UG381 states PPDS inputs can be placed on any I/O bank and require parallel termination, either external termination or `DIFF_TERM`. UG381 Table 1-6 lists PPDS_25 and PPDS_33 input/input-with-DIFF_TERM support with `VCCAUX = 2.5/3.3`, `VCCO = Any`, `Allowed Banks = All`.

### Assessment

PPDS is somewhat better than LVDS for near-ground pseudo-comparator experiments because `VICM min` is 0.2 V instead of 0.3 V.

However, PPDS is not more sensitive:

- The minimum valid differential input is still 100 mV.
- The maximum valid differential input is lower: 400 mV instead of LVDS 600 mV.
- The input still requires the signal to stay inside a differential-input standard window, not an arbitrary single-ended comparator range.
- Like LVDS, it is not a precision comparator and does not specify comparator offset, hysteresis, or propagation delay versus overdrive.

For the earlier low-voltage example:

- 0.6 V input with 1.5x attenuation gives 0.4 V at the FPGA pin.
- If the complementary input is tied to GND, then `VICM = 0.2 V`, `VID = 0.4 V`.
- This is exactly on the PPDS common-mode minimum and differential maximum. It has essentially no margin.

Therefore PPDS is useful only if the analog front-end actively constrains both inputs:

- Bias the complementary input to a controlled threshold.
- Clamp or attenuate so `VID <= 400 mV`.
- Keep `VICM >= 0.2 V` with real tolerance margin.
- Prefer `VCCAUX = 2.5 V` for low-common-mode use, because DS162 warns of higher DCD when `VCCAUX = 3.3 V` and `VICM < 0.7 V` for PPDS/LVDS-related standards.

## Candidate Device Assessment

This is a technical fit assessment, not a final procurement quote. Spot distributor data on 2026-06-29 shows CrossLink-NX LIFCL-17 parts around the tens-of-USD range at low quantity, but production pricing must be checked through distributors or Lattice.

### 1. Lattice CrossLink-NX LIFCL-17 / LIFCL-40

Best technical fit.

Official Lattice product page:

- High-speed interfaces: 2.5 Gbps hardened MIPI D-PHY, 1.5 Gbps programmable I/O, LVDS/subLVDS/OpenLDI/GigE.
- Up to two hardened 4-lane MIPI D-PHY transceivers at 10 Gbps per PHY / 2.5 Gbps per lane.
- Up to 37 programmable source-synchronous I/O pairs.
- Device sizes include LIFCL-17, LIFCL-33, LIFCL-40.

CrossLink-NX data sheet snippets found in distributor-hosted official PDF:

- SubLVDS input: `VID = 70/150/200 mV`, `VICM = 0.4/0.9/1.4 V`.
- SLVS input: `VID min = 70 mV`, `VICM = 70/200/330 mV`.
- This is materially better aligned with low-VID, low-common-mode probe experiments than Spartan-6 LVDS/PPDS.

Fit:

- CSI TX: strong, because hardened D-PHY exists on LIFCL-17/LIFCL-40 package options.
- 1 GHz input: plausible, because programmable I/O is advertised at 1.5 Gbps and high-speed I/O supports 4:1/8:1 style gearing.
- Low-VID input: strong, because SLVS/subLVDS modes have lower threshold/common-mode specs than Spartan-6 PPDS/LVDS.
- Pin budget: likely feasible only in packages exposing enough HP/source-sync pairs; 121 csfBGA or larger should be checked first. Very small WLCSP/QFN packages are likely pin-limited for 16 differential LA inputs plus D-PHY.

Recommendation: first candidate to evaluate in detail.

### 2. Lattice CrossLink / LIF-MD6000 family

Lower logic and older process, but potentially cheaper.

Official Lattice page says:

- Two 4-lane MIPI D-PHY transceivers at 6 Gbps per PHY.
- 15 programmable source-synchronous I/O pairs.
- More than 5900 LUTs.
- Supports LVDS, SLVS, subLVDS, OpenLDI.

Fit:

- CSI TX: good.
- Low-VID input: likely good.
- 16 differential input channels: weak, because only 15 source-synchronous pairs are advertised.
- Logic and buffering: likely tight.

Recommendation: not a primary fit for 16 differential LA inputs, but worth keeping in mind for a reduced-channel variant.

### 3. AMD/Xilinx Spartan-7 / Artix-7

Good for 1 GHz-class SelectIO, weaker for low-cost CSI TX.

Official AMD/Xilinx PG202 MIPI D-PHY IP:

- Supports MIPI D-PHY TX/RX, high-speed transfer up to 2500 Mb/s depending on device family/speed grade.
- Shows a 7-series TX architecture using OSERDES/OBUFDS and LP lanes.

AMD Artix-7 product table:

- Artix-7 offers 12.8k to 215k logic cells, GTP options, and a cost/transceiver optimized positioning.

AMD Spartan-7 product page:

- Spartan-7 is the low-cost, low-power 7-series family with 800 Mb/s DDR3 support and small packages.

Fit:

- 1 GHz input: good on suitable speed grade/package using ISERDES/SelectIO.
- CSI TX: possible via AMD MIPI D-PHY IP on 7-series, but it is a soft/SelectIO D-PHY implementation, not a hardened low-cost bridge path like CrossLink-NX.
- Low-VID input: likely not better than Spartan-6 PPDS unless the chosen 7-series I/O standard gives a suitable common-mode/VID window. Also 7-series does not generally retain all older Spartan-6 I/O standards in the same way.
- Cost: Artix-7 is typically more expensive than CrossLink-NX for a small bridge-style part; Spartan-7 may be lower cost but still lacks a hard D-PHY advantage.

Recommendation: viable if the design already needs Xilinx tooling or larger FPGA fabric, but not the best cost/risk fit for this LA front-end.

### 4. AMD Spartan UltraScale+

Technically interesting, not first-pass cost-effective.

Current AMD collateral indicates Spartan UltraScale+ adds modern sensor interfaces including MIPI/Sub-LVDS/SLVS-EC and higher I/O capabilities. But as of this assessment it is newer, likely larger-BGA oriented, and higher implementation/procurement risk than CrossLink-NX for this project.

Recommendation: keep as future option, not first evaluation target.

## Short Conclusion

PPDS_33/25 is better than LVDS_25 only for near-ground common-mode margin, not for sensitivity. It can make the 0.4 V low-level experiment barely legal when compared against GND, but it is right on the limits and still not robust.

For the overall project requirement, the best next device family to evaluate is Lattice CrossLink-NX, especially LIFCL-17 in 121 csfBGA or LIFCL-40 in a package with enough HP/source-sync pairs. It has the right combination of hardened CSI/MIPI D-PHY TX, 1.5 Gbps programmable differential I/O, and SLVS/subLVDS low-VID input modes.


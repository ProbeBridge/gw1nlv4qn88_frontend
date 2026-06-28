# 2026-06-29 Cost Reality: CrossLink-NX vs GW1N-LV4 / Spartan-6

## Question

LIFCL-17 / CrossLink-NX appears much more expensive than GW1N-LV4 and Spartan-6. Re-assess whether the technical fit justifies the BOM impact.

## Public Price Snapshot

Checked public distributor/search results on 2026-06-29:

- Lattice `LIFCL-17-8MG121C`: Mouser shows 1 pc about USD 19.80, 100 pc about USD 16.58.
- Lattice `LIFCL-17-8MG121I`: DigiKey shows 1 pc about USD 23.98, 100 pc about USD 19.36.
- Lattice `LIFCL-17-8MG121I`: Newark/Farnell promotional display around USD 15.62.
- Gowin `GW1NR-LV4QN88C6/I5`: Edge Electronics page shows about USD 4.90.
- Gowin `GW1N-LV4QN88A4`: Mouser Europe / aggregator pages show much higher public small-quantity pricing, around EUR 31 to 41 / USD 34 to 46. This likely reflects channel/stock, not the low-cost Chinese-market positioning.
- AMD/Xilinx `XC6SLX16`: Octopart search result shows authorized-channel pricing around USD 52 to 63 for common CSG324 variants; DigiKey Canada shows CAD 96.66 for `XC6SLX16-2CSG324C`.

## Interpretation

The user observation is correct if the relevant comparison is a China/low-cost Gowin channel versus Lattice authorized distribution:

- GW1N-LV4 / GW1NR-LV4 can be about USD 5 class.
- LIFCL-17 is about USD 16 to 24 class in public authorized distribution.
- That is roughly 3x to 5x more expensive than low-cost Gowin.

Spartan-6 is not automatically the cheap option in reliable new supply:

- Authorized prices for `XC6SLX16` are high because it is an old Xilinx family with limited modern cost advantage.
- Low-cost Spartan-6 boards/chips from secondary channels can be cheaper, but authenticity, speed grade, package, and long-term supply are risks.

## Technical Value of LIFCL-17

CrossLink-NX buys real technical simplification:

- Hardened MIPI D-PHY up to 2.5 Gbps/lane.
- Programmable high-speed I/O around 1.5 Gbps.
- SLVS/subLVDS-style low-VID differential inputs, better aligned with the pseudo-comparator experiment than Spartan-6 LVDS/PPDS or Gowin TLVDS.
- More natural CSI bridge role.

But it does not eliminate the analog-front-end problem:

- 0 to 5 V LA inputs still require attenuation, clamping, ESD, threshold generation, and overvoltage protection.
- Low-voltage threshold accuracy still needs validation unless using a real comparator/front-end receiver.
- For a low-cost LA, hard D-PHY may be an expensive way to solve a transport problem that ESP32-P4 PARLIO can already handle at high bandwidth.

## Revised Recommendation

Do not move the baseline design to LIFCL-17 solely for technical neatness.

Use this cost order:

1. **Baseline low-cost path: GW1N-LV4 / GW1NR-LV4 + external front-end + PARLIO**
   - Best BOM direction.
   - Use external comparator or threshold receiver if reliable low-voltage / 0 to 5 V input is required.
   - Avoid depending on TLVDS as a precision comparator.
   - Keep CSI as optional stretch goal only if Gowin soft D-PHY can close timing and pinout.

2. **Experiment / premium bridge path: LIFCL-17 or LIFCL-40**
   - Use only if hard CSI/MIPI TX and low-VID differential inputs are worth an extra roughly USD 10 to 20 per unit.
   - Better for a premium/high-bandwidth variant, not for the cheapest SKU.

3. **Spartan-6 path**
   - Attractive only if there is a known cheap, reliable supply.
   - Technically useful for PPDS/LVDS experiments, but not better than LIFCL for CSI TX and not cheaper in reliable new authorized channels.

## Next Engineering Action

The immediate next step should not be a full CrossLink-NX port. Instead:

- Continue GW1N-LV4 feasibility for the digital capture/compress path.
- Prototype one or two external front-end options for 0 to 5 V and low-voltage thresholds.
- Keep a small CrossLink-NX evaluation note as a premium fallback if CSI TX becomes mandatory and Gowin soft D-PHY remains timing-risky.


# 2026-06-29 XC6SLX16 LVDS Input as Comparator

## Question

Check whether Xilinx/AMD Spartan-6 `XC6SLX16` LVDS inputs can be used as comparator-like LA probe inputs, similar to the previous GW1N-LV4 TLVDS idea. The probe idea is a passive compensated divider with about 1.5x attenuation, intended to support 0 to 5 V input while still seeing low-voltage signals such as 0.6 V, which becomes about 0.4 V at the FPGA pin.

## Local Source Documents Added

- `download/xilinx/ds162_spartan6_dc_switching.pdf`
- `download/xilinx/ds162_spartan6_dc_switching.txt`
- `download/xilinx/ug381_spartan6_selectio.pdf`
- `download/xilinx/ug381_spartan6_selectio.txt`

These are AMD/Xilinx official documents:

- DS162, Spartan-6 FPGA Data Sheet: DC and Switching Characteristics.
- UG381, Spartan-6 FPGA SelectIO Resources User Guide.

## Key LVDS_25 Electrical Parameters

DS162 Table 10 lists the LVDS_25 differential input/output DC levels:

- `VID`: 100 mV min, 600 mV max.
- `VICM`: 0.3 V min, 2.35 V max.
- LVDS output `VOD`: 247 mV min, 454 mV max.
- LVDS output `VOCM`: 1.125 V min, 1.375 V max.

DS162 recommended operating conditions also list `VIN` absolute/recommended device input voltage relative to GND for all non-PCI I/O standards:

- Commercial: -0.5 to 4.0 V.
- Industrial/Expanded: -0.5 to 3.95 V.

Important note from DS162 Table 10:

- With `VCCAUX = 3.3 V`, duty-cycle distortion can be higher than 5% for `VICM < 0.7 V` when using LVDS_25/LVDS_33 and several related differential standards.
- `-1L` devices require `VCCAUX = 2.5 V` when using LVDS_25/LVDS_33 and related standards on inputs.

UG381 Table 1-6 says LVDS_25 input, with or without `DIFF_TERM`, supports:

- `VCCAUX`: 2.5 V or 3.3 V.
- `VCCO`: Any.
- Allowed banks: All.

UG381 also states that LVDS inputs require parallel termination, either external 100 ohm differential termination or internal `DIFF_TERM`. Internal differential termination is nominally 100 ohm when `VCCAUX = 3.3 V`; it can be used at `VCCAUX = 2.5 V`, but with a wider resistance range.

## Speed / Sampling Context

DS162 Table 25 interface performance for Spartan-6 LVDS receiver paths:

- SDR LVDS receiver using IOB SDR register: 400 / 400 / 375 / 250 Mb/s for speed grades `-3 / -3N / -2 / -1L`.
- DDR LVDS receiver using IDDR2: 800 / 800 / 750 / 500 Mb/s.
- SDR LVDS receiver using ISERDES2 retimed mode, data width 4 to 8: 1080 / 1050 / 950 Mb/s.
- DDR LVDS receiver using ISERDES2 retimed mode, data width 4 to 8: 1080 / 1050 / 950 Mb/s.

DS162 Table 49/51 also gives relevant I/O clock tree limits:

- BUFIO2 Fmax for LX devices: 540 / 525 / 500 / 300 MHz.
- BUFPLL Fmax for LX devices: 1080 / 1050 / 950 / 500 MHz.

So `XC6SLX16` has an officially documented path near 1 Gb/s only with the faster speed grades and the correct source-synchronous ISERDES/clocking architecture. This is digital interface performance, not analog comparator bandwidth.

## Assessment for the 1.5x Passive Probe

### 0 to 5 V is still not acceptable as direct LVDS input

With 1.5x attenuation:

`5 V / 1.5 = 3.33 V`

This is under the broad Spartan-6 `VIN` absolute/recommended device input range, but it is not inside the LVDS receiver operating window if used directly as one leg of a differential receiver:

- LVDS `VICM` must be 0.3 to 2.35 V.
- LVDS `VID` must be 100 to 600 mV.

A 0 to 3.33 V single-ended swing against a fixed reference can easily exceed both `VICM` and `VID` LVDS limits. Therefore, bare 1.5x attenuation is not a valid direct LVDS_25 input front-end.

### Low-voltage near-GND operation is possible only with proper bias/reference

For a 0.6 V signal attenuated to 0.4 V:

- If the negative LVDS pin is tied to 0 V, then `VICM = (0.4 + 0) / 2 = 0.2 V`, below the 0.3 V LVDS minimum. This is outside the LVDS common-mode range.
- If a reference is generated around 0.2 V, then `VICM = (0.4 + 0.2) / 2 = 0.3 V` and `VID = 200 mV`, which is inside the LVDS_25 input range.
- If a reference is generated around 0.3 V, then `VICM = 0.35 V` and `VID = 100 mV`, exactly at the LVDS_25 minimum and therefore too marginal for noise, tolerance, and threshold uncertainty.

Because DS162 warns that `VCCAUX = 3.3 V` can increase DCD when `VICM < 0.7 V`, a low-common-mode experiment should prefer `VCCAUX = 2.5 V` and should be validated with real hardware.

### Compared with GW1N-LV4

Spartan-6 LVDS_25 is more promising for pseudo-comparator use than the GW1N-LV4 TLVDS case because the Xilinx DS162 LVDS input table gives a 100 mV minimum differential input voltage and a common-mode range down to 0.3 V.

But it is still not a precision comparator:

- No specified analog threshold accuracy as a comparator.
- No hysteresis guarantee for arbitrary slow/noisy LA edges.
- No propagation-delay-over-overdrive characterization.
- LVDS input expects the signal to remain in the LVDS `VID` and `VICM` window.
- `DIFF_TERM` or external 100 ohm termination loads the probe heavily and conflicts with a high-impedance passive-probe goal.

## Recommendation

Do not use `XC6SLX16` LVDS inputs with only a 1.5x passive attenuator for guaranteed 0 to 5 V LA inputs.

Acceptable experimental use requires a real front-end network:

1. Attenuate and clamp the input so both LVDS pins stay within `VICM = 0.3 to 2.35 V` and `VID = 100 to 600 mV`.
2. Generate a per-channel or grouped threshold/reference on the complementary LVDS pin; do not compare low-voltage signals directly against GND.
3. Prefer `VCCAUX = 2.5 V` if operating near `VICM < 0.7 V`.
4. Disable internal `DIFF_TERM` for high-impedance probe experiments, unless the analog front-end is explicitly designed to drive 100 ohm differential termination.
5. Treat the mode as experimental unless validated across threshold, temperature, noise, edge rate, and process spread.

For a robust product-grade LA input, an external comparator or dedicated threshold receiver remains the better architecture.


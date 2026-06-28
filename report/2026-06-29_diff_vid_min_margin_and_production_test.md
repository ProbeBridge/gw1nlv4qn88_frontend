# 2026-06-29 Differential VID Minimum, Margin, and Production Test

## Question

What does a differential input range such as `VID = 100 to 600 mV` mean? Can the input work stably around 100 mV in normal environments? If production test shows stable behavior around 100 mV, does that imply shipped units will probably remain stable?

## Source Context

AMD/Xilinx DS162 Table 10 lists Spartan-6 differential input/output DC levels:

- `LVDS_25`: `VID = 100 to 600 mV`, `VICM = 0.3 to 2.35 V`.
- `PPDS_25/PPDS_33`: `VID = 100 to 400 mV`, `VICM = 0.2 to 2.3 V`.

DS162 also notes that with `VCCAUX = 3.3 V`, DCD can be higher than 5% when `VICM < 0.7 V` for LVDS/PPDS-related input standards. UG381 says LVDS/PPDS inputs require parallel differential termination, either external or `DIFF_TERM`.

## Meaning of `VID = 100 to 600 mV`

`VID` is the differential voltage magnitude between the two input pins:

`VID = abs(VP - VN)`

The table is an input-standard operating window:

- Below `VID min`, the input is not guaranteed to resolve correctly.
- At or above `VID min`, and only if common-mode, supply, temperature, timing, termination, and noise assumptions are also satisfied, the receiver is intended to operate as that I/O standard.
- Above `VID max`, the input is outside the standard's recommended differential range even if the absolute pin voltage is still below the FPGA absolute maximum.

It does **not** mean:

- The internal comparator threshold is exactly 100 mV.
- Every device has 100 mV of clean noise margin.
- The receiver is characterized as a precision analog comparator.
- A slow/noisy signal sitting near 100 mV has stable timing or low jitter.

For our pseudo-comparator use, this distinction is critical. The datasheet specifies a digital receiver standard, not a comparator offset/hysteresis/propagation-delay-over-overdrive spec.

## Can It Work Stably Around 100 mV?

Possibly in a clean lab setup, but it should not be treated as robust design margin.

Reasons:

- 100 mV is the minimum valid differential amplitude, so a nominal 100 mV design has no formal margin.
- Probe divider tolerance, reference DAC tolerance, resistor mismatch, input leakage, crosstalk, ground bounce, VCCAUX noise, temperature, and board contamination can all move the effective differential voltage by several to tens of millivolts.
- Near the switching point, small noise directly becomes output jitter or metastability risk.
- Without hysteresis, a slow LA edge or noisy analog input can chatter.
- At high sampling rates, timing uncertainty at the input buffer can matter as much as static DC recognition.

For a product design, a better target is to keep the valid high/low states comfortably inside the standard window. For example:

- PPDS: target about 150 to 250 mV differential overdrive rather than exactly 100 mV, while keeping below 400 mV max.
- LVDS: target about 200 to 350 mV, aligned with normal LVDS-style swings.
- Use `VCCAUX = 2.5 V` if intentionally operating at low common-mode, to avoid the documented low-`VICM` DCD warning at `VCCAUX = 3.3 V`.

## Does Production Test at 100 mV Prove Field Stability?

No, not by itself.

A room-temperature production test that passes at about 100 mV only proves that the tested unit worked under that exact setup. It does not cover:

- Hot/cold temperature corners.
- Supply min/max and supply ripple.
- Input common-mode corners.
- Threshold/reference tolerance.
- External probe and cable noise.
- Channel-to-channel crosstalk.
- Aging and contamination.
- Different edge rates.
- High-speed sampling jitter.

If the shipped product will be expected to work with only 100 mV nominal differential input, then production test must be a guard-banded characterization, not a simple functional pass:

- Sweep differential amplitude and record per-channel fail/pass threshold.
- Sweep common-mode, at least around the intended low-common-mode operating point.
- Test at supply min/max, especially VCCAUX.
- Test hot/cold on engineering samples; production can use a guard-band derived from characterization.
- Inject or emulate realistic input noise/crosstalk.
- Check edge timing/jitter at the intended sample rate, not only static logic state.

Even then, a product should not rely on "passed at 100 mV" as the field operating point. A better production rule is:

- Characterize the real switching threshold distribution.
- Set the analog front-end so real input states produce substantial margin above the worst observed threshold plus noise.
- Use production test to catch outliers, not to justify a zero-margin design.

## Recommendation for ProbeBridge

Do not design the LA input such that the expected differential signal is only about 100 mV at the FPGA input.

If using FPGA differential inputs experimentally:

- Treat 100 mV as an absolute lower bound, not a target.
- Bias and clamp the front-end so common-mode stays safely inside spec.
- Target at least 150 to 250 mV differential overdrive for PPDS-like modes, or use a true external comparator if the source signal can be small/noisy.
- Add hysteresis externally if the input can be slow or noisy.

For shipping hardware, a real comparator/threshold receiver remains the correct answer if we need reliable low-voltage LA thresholds.


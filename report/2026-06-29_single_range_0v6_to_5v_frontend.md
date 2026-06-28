# 2026-06-29 Single-range 0.6 V to 5 V Front-end

## Request

The attenuation scheme must support both low-voltage sequencing inputs around 0.6 V and 5 V logic without changing the input range.

## Key Finding

A single passive linear attenuator cannot satisfy this requirement while keeping a comfortable TLVDS differential overdrive target.

For a 0.6 V rail with a 0.3 V threshold:

`Vdiff = (0.6 - 0.3) / N`

To get 200 mV:

`N <= 1.5`

For a 5 V signal and the GW1N differential-input pin voltage limit `VINA/VINB <= 2.15 V`:

`5 / N <= 2.15`

So:

`N >= 2.33`

These conflict. Therefore the circuit cannot be a simple fixed divider if the same input must cover both 0.6 V and 5 V.

## Recommended Single-range Circuit

Use the low-voltage divider for sensitivity, then add controlled overvoltage and differential limiting.

```text
Input
  |
  | R_TOP = 49.9 k, 0.1%
  +----||----+
  |   C_TOP  |  compensation footprint
  |          |
  +----------+---- LA_DIV ---- R_SER = 33R ---- FPGA TLVDS P
                    |
                    +-- R_BOT = 100 k, 0.1% to AGND
                    |
                    +-- SRV05-4D channel for ESD
                    |
                    +-- low-leakage clamp to ~1.8 V rail
                    |
                    +-- low-leakage clamp to GND

Threshold DAC / buffer
  |
  +---- R_SER_REF = 33R ---- FPGA TLVDS N

Between FPGA TLVDS P and N:
  anti-parallel low-leakage diode limiter, target clamp around 0.5 to 0.7 V
```

Nominal low-voltage gain:

`N = (49.9 k + 100 k) / 100 k = 1.499`

So a 0.6 V input and 0.3 V user threshold produce:

`Vdiff = 0.3 / 1.499 = 200 mV`

## 5 V Behavior

Without a clamp:

`5 / 1.499 = 3.34 V`

This exceeds the GW1N differential input pin range, so the clamp is mandatory.

With the divider, the Thevenin source resistance at `LA_DIV` is:

`Rth = 49.9 k || 100 k = 33.3 k`

If the divided node is clamped to about 2.05 V during a 5 V input:

`Iclamp = (3.34 - 2.05) / 33.3 k = 38.7 uA`

That is low enough for a small precision clamp network. Do not rely on `SRV05-4D` for this normal overrange clamp; use it for ESD. The normal clamp should be a low-leakage, low-capacitance diode to a local clamp rail, or an explicit protected analog limiter.

For 5 V logic with a 2.5 V user threshold:

- Scaled threshold is `2.5 / 1.499 = 1.67 V`.
- High input clamps around 2.05 V, so `Vdiff ~= +0.38 V`.
- Low input would otherwise give `Vdiff ~= -1.67 V`; the differential limiter between P and N should compress this to roughly `-0.5` to `-0.7 V`.

This makes 5 V logic work as a saturated digital input while preserving 0.6 V sensitivity.

## Design Consequences

This is no longer a pure compensated passive divider. It is a nonlinear protected front-end:

- Linear in the low-voltage region where 0.6 V rails are measured.
- Saturating for high-voltage 3.3 V / 5 V logic.
- Requires a real clamp rail and diode/limiter choice.
- Needs SPICE plus prototype measurement because clamp leakage and capacitance directly affect low-voltage accuracy and high-speed response.

## Component Guidance

- Keep `SRV05-4D` as the 4-channel ESD array after the divider.
- Add a separate normal-operation clamp; do not treat SRV05 as the precision range limiter.
- Use low-leakage, low-capacitance diodes for the absolute and differential limiters.
- The exact limiter part should be selected after checking leakage at high temperature and capacitance versus the bandwidth target.
- Keep the divided node short and include all clamp, SRV05, FPGA, and PCB capacitance in the compensation model.

## Alternative Robust Solution

If this must be production reliable across unknown inputs, process, temperature, slow edges, and noisy rails, use an external comparator/threshold receiver instead of FPGA TLVDS-as-comparator.

The external comparator approach cleanly solves:

- 0.6 V rail detection.
- 5 V tolerance.
- Hysteresis.
- Threshold accuracy.
- Overdrive-dependent propagation delay.

The nonlinear TLVDS front-end is feasible as an experiment and may be acceptable after validation, but it should not be assumed product-grade before measurement.

## Impact on LQ144 Pin Plan

The LQ144 pin assignment from `2026-06-29_pin_assignment_lq144_low_voltage_dedicated_links.csv` remains valid:

- 16 TLVDS pseudo-comparator channels still use one differential pair per channel.
- The new front-end changes the per-channel analog network, not FPGA pin allocation.
- Dedicated CSI and dedicated PARLIO pins remain unchanged.


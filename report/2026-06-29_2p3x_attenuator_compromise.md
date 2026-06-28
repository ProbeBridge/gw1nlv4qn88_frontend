# 2026-06-29 2.3x Attenuator Compromise

## Question

Reconsider the previous conclusion: a fixed attenuation around 2.3x may be enough to support both 0.6 V low-voltage rail sequencing and 5 V input.

## Updated Assessment

This is a reasonable compromise if we accept lower differential margin for 0.6 V signals. It does not meet the earlier 200 to 350 mV target at 0.6 V, but it can meet a 100 mV-class minimum differential input target with a suitable threshold.

The hard limit is the GW1N differential input pin voltage from DS100:

- `VINA, VINB`: 0 to 2.15 V.

For 5 V input:

`5 / N <= 2.15`

So:

`N >= 2.326`

Therefore exactly 2.3x is slightly too low:

`5 / 2.3 = 2.174 V`

That exceeds 2.15 V before resistor tolerance, overshoot, and rail tolerance are considered.

## Recommended Fixed Divider

Use a nominal 2.4x to 2.5x divider instead of exact 2.3x.

Recommended default:

- `R_TOP = 150 k`, 0.1%
- `R_BOT = 100 k`, 0.1%
- `N = 2.5`

Alternative tighter-to-2.3x option:

- `R_TOP = 137 k`, 0.1%
- `R_BOT = 100 k`, 0.1%
- `N = 2.37`

The 2.37x option gives better low-voltage margin but less 5 V headroom:

`5 / 2.37 = 2.11 V`

The 2.5x option gives more 5 V margin:

`5 / 2.5 = 2.00 V`

## Low-voltage Margin

Assume a 0.6 V rail and a threshold chosen for sequencing.

| Divider | Threshold 0.2 V | Threshold 0.25 V | Threshold 0.3 V |
| ---: | ---: | ---: | ---: |
| 2.37x | 169 mV | 148 mV | 127 mV |
| 2.50x | 160 mV | 140 mV | 120 mV |

This means:

- A 0.6 V rail can be detected if the threshold is around 0.2 to 0.3 V.
- The margin is above 100 mV, but below the earlier 200 mV preferred target.
- This is likely acceptable for clean power-sequencing measurements, but it is not a large-margin logic input.

## 5 V and 3.3 V Logic Margin

Using `N = 2.5` and mid-level thresholds:

| Signal | Threshold | Vdiff |
| ---: | ---: | ---: |
| 5.0 V | 2.5 V | 1.0 V before differential limiting |
| 3.3 V | 1.65 V | 660 mV before differential limiting |
| 1.8 V | 0.9 V | 360 mV |
| 0.6 V | 0.3 V | 120 mV |

The high-voltage logic cases exceed a LVDS-style 600 mV differential input range if the threshold is mid-supply. Therefore even with a 2.5x divider, add a small differential limiter between the TLVDS P/N inputs, or deliberately rely on the GW1N table only for absolute pin voltage and validate the over-differential behavior in hardware.

Recommended:

- Keep the divider at 2.37x to 2.5x.
- Keep `SRV05-4D` after the divider for ESD.
- Add optional low-leakage anti-parallel differential clamp footprint across FPGA P/N.
- Add optional clamp footprint from the divided signal node to a local safe rail/GND for overrange and ESD residual control.

## Compensation

For a compensated divider:

`R_TOP * C_TOP = R_BOT * C_BOT_TOTAL`

For `150 k / 100 k`:

`C_TOP = C_BOT_TOTAL * 100 / 150 = 0.667 * C_BOT_TOTAL`

For `137 k / 100 k`:

`C_TOP = 0.730 * C_BOT_TOTAL`

If the bottom capacitance including SRV05, FPGA input, PCB, and trim is around 6 pF:

- 150 k / 100 k: `C_TOP` around 4 pF.
- 137 k / 100 k: `C_TOP` around 4.4 pF.

Use NP0/C0G footprints and tune on the prototype.

## Recommendation

Adopt a fixed 2.37x to 2.5x divider as the next prototype front-end.

Default choice:

- `150 k / 100 k`, 2.5x, safer for 5 V and still gives 120 to 160 mV for 0.6 V rail detection depending on threshold.

Aggressive low-voltage choice:

- `137 k / 100 k`, 2.37x, better 0.6 V margin while still keeping 5 V below 2.15 V nominal.

Do not use exact 2.3x without a clamp because it puts a 5 V input above the GW1N differential input pin voltage limit.


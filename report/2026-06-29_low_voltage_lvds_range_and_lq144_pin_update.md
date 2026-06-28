# 2026-06-29 Low-voltage LVDS Range and LQ144 Pin Update

## Request

The previous attenuation was too high. The LA input must handle low-voltage power-sequencing signals around 0.6 V, where some core rails can be very low. After attenuation, the GW1N-LV4 LVDS/TLVDS pseudo-comparator input should still have enough differential voltage for stable sampling. Also update the LQ144 pin assignment table, with PARLIO TX and MIPI CSI TX no longer multiplexed.

## Electrical Constraint

A single fixed passive attenuation ratio cannot simultaneously satisfy both goals:

1. Low-voltage rail detection with 0.6 V input and about 0.3 V threshold:

   `Vdiff = (0.6 - 0.3) / N`

   To get at least 200 mV differential overdrive:

   `N <= 1.5`

2. 5 V logic detection with about 2.5 V threshold while staying under a 600 mV LVDS-style differential maximum:

   `Vdiff = (5.0 - 2.5) / N`

   To keep `Vdiff <= 600 mV`:

   `N >= 4.17`

These requirements conflict. Therefore the front-end needs selectable ranges or stuffing options. A single 7.04x divider is safe for 3.3 V / 5 V logic, but it is too insensitive for 0.6 V rail sequencing.

## Updated Range Plan

### Low-voltage / sequencing range

Default for low-voltage rail sequencing:

- `R_TOP = 49.9 k`
- `R_BOT = 100 k`
- `N = (49.9 k + 100 k) / 100 k = 1.499`

Scaled input:

`V_FPGA = V_IN / 1.499`

Scaled threshold:

`V_REF_FPGA = V_THRESHOLD / 1.499`

Differential input:

`V_DIFF = (V_IN - V_THRESHOLD) / 1.499`

Examples with mid-level threshold:

| Input high | Threshold | Vdiff high |
| ---: | ---: | ---: |
| 0.6 V | 0.3 V | 200 mV |
| 1.0 V | 0.5 V | 334 mV |
| 1.2 V | 0.6 V | 400 mV |
| 1.8 V | 0.9 V | 600 mV |

This range is appropriate for 0.6 V to about 1.2 V rail sequencing, and is still inside a 600 mV differential limit up to 1.8 V with a mid-level threshold. It is **not** the default 3.3 V / 5 V logic range.

### High-voltage logic range

Keep the previous high range as a stuffing option:

- `R_TOP = 604 k`
- `R_BOT = 100 k`
- `N = 7.04`

Examples with mid-level threshold:

| Input high | Threshold | Vdiff high |
| ---: | ---: | ---: |
| 3.3 V | 1.65 V | 234 mV |
| 5.0 V | 2.5 V | 355 mV |

This is the right range for normal 3.3 V / 5 V logic, but it is not suitable for reliable 0.6 V sequencing detection.

### Optional middle range

The previous `402 k / 100 k` option (`N = 5.02`) remains useful for 1.8 V / 3.3 V logic compromise, but it still gives only about 60 mV differential for a 0.6 V signal with a 0.3 V threshold. Do not use it for 0.6 V rail sequencing.

## Protection and ESD

Keep `SRV05-4D` as the ESD array, one package per four channels, placed at the divided node side near the FPGA-side input network.

For the low-voltage range, accidental 3.3 V / 5 V input can overdrive the FPGA divided node. `SRV05-4D` is ESD protection, not a precision range clamp. Therefore the low-voltage range should have one of these policies:

- Hardware range selection clearly separates low-voltage and high-voltage inputs.
- Add an explicit low-leakage overrange clamp near the divided node to keep FPGA pins within the differential input voltage limits.
- Or document low-voltage range as not 5 V tolerant and enforce it mechanically/with labeling.

Do not rely on the FPGA input clamp as the normal overrange path.

## Compensation

Both ranges still need compensated-divider footprints:

`R_TOP * C_TOP = R_BOT * C_BOT_TOTAL`

For the low-voltage range:

`R_TOP / R_BOT = 0.499`, so `C_BOT_TOTAL / C_TOP = 0.499`.

This means `C_TOP` is larger than the total bottom capacitance. If `C_BOT_TOTAL` is around 5 pF, `C_TOP` is about 10 pF. Use NP0/C0G footprints and tune on the prototype.

For the high-voltage range:

`R_TOP / R_BOT = 6.04`, so `C_TOP` is around `C_BOT_TOTAL / 6.04`.

The low and high ranges therefore need different compensation values. If a real range switch is used, switch both the resistive and capacitive arms or provide separate BOM options.

## Updated LQ144 Pin Assignment

New table:

- `report/2026-06-29_pin_assignment_lq144_low_voltage_dedicated_links.csv`

Changes versus the previous LQ144 draft:

- CSI and PARLIO are no longer shared.
- CSI HS keeps three TLVDS pairs in Bank2:
  - `csi_hs_clk_p/n`: pins 48/49
  - `csi_hs_d0_p/n`: pins 50/51
  - `csi_hs_d1_p/n`: pins 52/54
- CSI LP/control keeps dedicated Bank0 pins:
  - pins 129 to 134
- PARLIO now has dedicated pins:
  - `par_d0..par_d7`: pins 142, 141, 140, 139, 138, 137, 136, 135
  - `par_d8..par_d11`: pins 95, 94, 93, 92
  - `par_d12..par_d15`: pins 122, 123, 124, 126
  - `par_pclk`: pin 128
- LA TLVDS channels remain 16 single-ended pseudo-comparator pairs plus 2 real differential pairs.
- One complete TLVDS pair remains spare.
- The new CSV explicitly lists 25 unused user-I/O pins for audit.

CSV self-check:

- No duplicate numeric pins among assigned/provisional/spare rows.
- 95 assigned/provisional/spare numeric user pins.
- 25 unused user-I/O pins listed.

## Recommendation

Use two input range BOMs or a real range-switching network:

- Low-voltage sequencing: `49.9 k / 100 k`, target 0.6 V to 1.2 V rails.
- 3.3 V / 5 V logic: `604 k / 100 k`.

If the product must accept unknown 0 to 5 V inputs while also detecting 0.6 V rails with high confidence on the same connector and same setting, a passive divider into FPGA TLVDS is the wrong front-end. That requirement needs an external comparator/threshold receiver or an active programmable-gain/protected input stage.


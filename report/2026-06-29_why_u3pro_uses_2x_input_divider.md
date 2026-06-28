# 2026-06-29 Why DSLogic U3Pro16 Uses a 2x Input Divider

## Question

Why does DSLogic U3Pro16 only attenuate by 2x, while our earlier GW1N-LV4 analysis moved toward 2.37x to 2.5x?

## Sources

- Tom Verbeure DSLogic U3Pro16 teardown, 2025-04-12.
- DreamSourceLab DSLogic U3Pro16 product page / datasheet.
- AMD/Xilinx DS162 Spartan-6 DC and Switching Characteristics.
- Local GW1N DS100 analysis from previous reports.

## What U3Pro16 Appears to Do

The teardown reports:

- 100 k series resistance in the probe cable.
- 100 k shunt resistor to ground at the PCB input.
- This forms an approximate 2x divider.
- ESD protection before a 33 ohm series resistor into the Spartan-6 FPGA.
- The input threshold is implemented by using an FPGA differential input with one side driven from the signal and the other from a static programmable threshold.

DreamSourceLab public specs list:

- Threshold voltage: 0 to 5 V in 0.1 V steps.
- Operation voltage range: -0.9 V to 6 V on the product page.
- Datasheet safe voltage range: -30 V to 30 V with fly wires.

The -30 V to 30 V safe range cannot be explained by a pure 2x divider into an FPGA pin. It must rely on the large 100 k series resistance plus ESD/clamp structures limiting current during overvoltage.

## Why 2x Makes Sense for U3Pro16

### 1. It preserves low-voltage sensitivity

For low-voltage logic and power rails, 2x is much better than 5x or 7x attenuation.

Examples:

| Signal | Threshold | Vdiff after 2x |
| ---: | ---: | ---: |
| 0.6 V | 0.3 V | 150 mV |
| 1.0 V | 0.5 V | 250 mV |
| 1.2 V | 0.6 V | 300 mV |
| 1.8 V | 0.9 V | 450 mV |

This lines up with a product that advertises support for low-voltage logic families such as 1.0 V, 1.2 V, 1.5 V, and 1.8 V.

### 2. Spartan-6 has broader absolute input tolerance than GW1N TLVDS table

Spartan-6 DS162 lists non-PCI `VIN` absolute/recommended input voltage relative to GND up to about 4.0 V depending on temperature grade. A 5 V signal after 2x attenuation becomes 2.5 V, which is below that broad absolute pin limit.

That does not mean it is inside the ideal LVDS/PPDS differential standard window; it means the FPGA pin can tolerate the voltage better than GW1N's documented differential input `VINA/VINB <= 2.15 V` window.

For GW1N-LV4:

- `5 V / 2 = 2.5 V`.
- This exceeds the DS100 differential input pin limit of 2.15 V.

Therefore GW1N cannot copy the U3Pro16 2x input directly unless there is a normal-operation clamp before the FPGA pin.

### 3. U3Pro16 likely relies on characterization, not only datasheet LVDS limits

Using an FPGA LVDS input as a programmable-threshold single-ended comparator is already outside the cleanest interpretation of the differential I/O standard. U3Pro16 is a shipped product, so DreamSourceLab likely validated the behavior over enough process/temperature/noise cases for their product requirements.

That private characterization is not transferable to GW1N-LV4.

### 4. The high-value series resistor makes overvoltage manageable

With 100 k series resistance, clamp current remains small for accidental overvoltage. This is probably why the datasheet can claim a large safe voltage range with fly wires. The 2x divider is not the whole protection story.

For our design, `SRV05-4D` should be treated as ESD protection, not a precision normal-operation clamp. If we use 2x or near-2x attenuation on GW1N, we need an explicit low-leakage clamp/limiter that keeps the divided node within the GW1N input limit.

## Implication for ProbeBridge

U3Pro16 uses 2x because it is a good product compromise:

- Good low-voltage sensitivity.
- Acceptable 5 V handling on Spartan-6 with its input tolerance.
- Large 100 k current limiting.
- ESD/clamp protection.
- Product-specific validation.

For GW1N-LV4, the closest safe passive-only compromise remains about 2.37x to 2.5x:

- `137 k / 100 k` gives about 2.37x and keeps 5 V near 2.11 V.
- `150 k / 100 k` gives 2.5x and keeps 5 V near 2.00 V.

If we want DSLogic-like 2x sensitivity on GW1N, add a normal-operation clamp so a 5 V input cannot put 2.5 V on the TLVDS pin.

Recommended next prototype options:

1. Conservative passive option: `150 k / 100 k` plus optional differential limiter footprint.
2. Aggressive passive option: `137 k / 100 k` plus optional limiter.
3. DSLogic-like sensitivity option: `100 k / 100 k` plus mandatory low-leakage clamp to keep the FPGA pin below about 2.1 V.


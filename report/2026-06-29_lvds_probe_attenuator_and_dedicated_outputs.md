# 2026-06-29 LVDS Probe Attenuator and Dedicated Output Links

## Request

Design the LA input attenuation circuit around the GW1N-LV4 differential-input experiment target, using a conventional LVDS-like differential overdrive target around 200 to 350 mV instead of operating at the 100 mV edge. Use `SRV05-4D` for ESD protection. Do not multiplex PARLIO TX and MIPI CSI TX pins, so PARLIO remains a hardware fallback if CSI is not viable.

Reference provided by user:

- Tom Verbeure, DSLogic U3Pro16 Review and Teardown, 2025-04-12.

The DSLogic teardown reports a 100 k series resistor in the probe cable, 100 k shunt resistor on the PCB, an SRV05-4D-like ESD device, 33 ohm series resistor to the FPGA, and a programmable threshold implemented by using an FPGA differential input as a pseudo-comparator.

## Important Caveat

This remains an experimental FPGA-LVDS-as-comparator front-end. The previous reports still apply:

- GW1N-LV4 TLVDS is not a precision comparator.
- The official GW1N differential-input table gives an operating window, not comparator offset or hysteresis.
- A shipping design that must be robust for small/slow/noisy signals should use an external comparator or threshold receiver.

The design below is intended to make the FPGA-input experiment more defensible and measurable, not to turn TLVDS into a guaranteed comparator.

## Proposed Per-channel Circuit

Default 0 to 5 V capable stuffing option:

```text
Probe tip / input connector
    |
    |  R_TOP = 604 k, 0.1%, placed as close to probe head / connector as practical
    +----||----+
    |   C_TOP  |  C_TOP initial 1.0 pF NP0, trim/DNP footprint 0.5 to 2.0 pF
    |          |
    +----------+---- LAx_DIV node ---- R_SER = 33 ohm ---- GW1N TLVDS true input
                    |
                    +-- R_BOT = 100 k, 0.1% to AGND
                    |
                    +-- C_BOT optional NP0/DNP to AGND for compensation trim
                    |
                    +-- SRV05-4D protected I/O pin

Threshold DAC/buffer output, scaled to same divider domain
    |
    +---- R_SER_REF = 33 ohm ---- GW1N TLVDS comp input
```

Nominal DC attenuation:

`N = (R_TOP + R_BOT) / R_BOT = (604 k + 100 k) / 100 k = 7.04`

So:

`V_FPGA = V_IN / 7.04`

The threshold reference must be scaled into the same domain:

`V_REF_FPGA = V_THRESHOLD_USER / 7.04`

The differential input seen by the FPGA is:

`V_DIFF = (V_IN - V_THRESHOLD_USER) / 7.04`

## Expected Differential Overdrive

Assuming normal logic threshold near mid-supply:

| User signal family | User threshold | Low-state Vdiff | High-state Vdiff |
| --- | ---: | ---: | ---: |
| 5.0 V CMOS | 2.5 V | -355 mV | +355 mV |
| 3.3 V CMOS | 1.65 V | -234 mV | +234 mV |
| 2.5 V CMOS | 1.25 V | -178 mV | +178 mV |
| 1.8 V CMOS | 0.9 V | -128 mV | +128 mV |

This means the default `604 k / 100 k` option is good for 3.3 V and 5 V logic and acceptable for 2.5 V if noise is controlled. It is marginal for 1.8 V and not appropriate for 1.2 V if the goal is 200 to 350 mV overdrive.

For lower-voltage logic, add alternate stuffing:

- Sensitivity option: `R_TOP = 402 k`, `R_BOT = 100 k`, `N = 5.02`.
- 1.8 V mid-threshold overdrive becomes about `+/-179 mV`.
- 3.3 V mid-threshold overdrive becomes about `+/-329 mV`.
- 5 V mid-threshold overdrive becomes about `+/-498 mV`, still below a 600 mV LVDS-style max, but with less margin and more risk if the user threshold is set far from mid-supply.

Recommended product default:

- Stuff `604 k / 100 k` for a 0 to 5 V tolerant default input.
- Provide resistor footprints or a BOM option for `402 k / 100 k` high-sensitivity mode.
- Mark 1.8 V / low-voltage capture as a lower-noise or high-sensitivity configuration, not the default 5 V-safe configuration.

## Compensation Network

A high-value divider without capacitive compensation will be bandwidth-limited by the FPGA input, SRV05 capacitance, PCB capacitance, and probe cable capacitance. Therefore the divider must follow the scope-probe rule:

`R_TOP * C_TOP = R_BOT * C_BOT_TOTAL`

For `R_TOP / R_BOT = 6.04`, the required high-frequency capacitance ratio is:

`C_BOT_TOTAL / C_TOP = 6.04`

Example:

- If `C_BOT_TOTAL` is around 6 pF, use `C_TOP` around 1.0 pF.
- If `C_BOT_TOTAL` is around 9 pF, use `C_TOP` around 1.5 pF.

`C_BOT_TOTAL` includes:

- FPGA input capacitance.
- SRV05-4D line capacitance.
- PCB trace capacitance.
- Deliberate NP0 trim capacitor if populated.

Layout recommendation:

- Put `R_TOP` and `C_TOP` as close to the probe head / input connector as mechanically possible. If `R_TOP` is only on the main PCB after a long cable, the cable capacitance loads the circuit under test and compensation becomes much worse.
- Use a nearby ground return for every signal, matching the DSLogic probe-cable lesson.
- Give each channel a DNP/trim footprint for `C_TOP`; do not rely only on parasitic capacitance.
- Keep the divided high-impedance node short.

## SRV05-4D Placement

Use one SRV05-4D per four LA channels, matching its four protected I/O pins.

Recommended placement:

- Place SRV05-4D at the divided node side, before `R_SER = 33 ohm` into the FPGA.
- Connect SRV05 GND directly to the local ground plane with the shortest possible path.
- Connect SRV05 positive reference to a local clamp rail through the vendor-recommended isolation resistor option where appropriate.

Reasoning:

- If SRV05 is placed before the divider and tied to 3.3 V, a normal 5 V input will forward-bias the rail clamp.
- If SRV05 is placed after the divider, normal 0 to 5 V input becomes only about 0 to 0.71 V in the default 7.04x configuration.
- SRV05 capacitance must be included in `C_BOT_TOTAL`.

SRV05 source notes:

- ON Semiconductor SRV05-4/D: protects four I/O lines, low working voltage 5 V, low capacitance below 5 pF, IEC61000-4-2 protection.
- Semtech SRV05-4: protects four I/O lines, 3 pF typical capacitance, 5 V operating voltage, rail-clamp topology.

## Threshold Generation

The threshold reference should be generated in the divided domain, not at the original user-voltage domain.

Recommended:

- DAC range about 0.05 to 0.75 V for default 7.04x mode.
- Buffer the DAC with a low-noise, stable op amp.
- Fan out to all threshold negative inputs through small resistors, or use per-bank/per-group buffers if layout or crosstalk requires.
- Do not allow the scaled threshold to go all the way to 0 V in normal operation; keep common-mode above the GW1N differential-input lower bound with margin.

If the UI exposes user threshold in volts:

`DAC_output = user_threshold / 7.04`

For high-sensitivity `5.02x` stuffing:

`DAC_output = user_threshold / 5.02`

## Pin and Link Planning Change

PARLIO TX and MIPI CSI TX must not be pin-multiplexed.

Reason:

- Current QN88 CSI path remains electrically risky because Gowin MIPI TX on this package is ELVDS-style, not proven P4-compatible hard D-PHY.
- PARLIO is the practical fallback and should remain routable and testable even if CSI is not populated or not enabled.

Board-level consequence:

- Reserve separate pins/routes for PARLIO TX.
- Reserve separate pins/routes for CSI TX.
- Do not share series resistors, pads, or connector pins between them.
- Allow a firmware/RTL build option to select CSI output or PARLIO output, but the board should physically support both.

Package consequence:

- A 16-channel TLVDS-as-comparator front-end consumes 16 differential pairs, i.e. 32 FPGA pins, before outputs.
- GW1N-LV4 QN88 does not have enough true LVDS pairs for 16 channels plus dedicated CSI and PARLIO.
- Therefore this exact front-end is realistic for LQ144-class pin budgets or for a reduced-channel QN88 experiment.
- For QN88 low-cost baseline, the more practical robust path remains external comparators or threshold receivers feeding ordinary FPGA inputs, while keeping PARLIO dedicated.

## Next Steps

1. Update the schematic with one 4-channel input block using `604 k / 100 k`, SRV05-4D, 33 ohm FPGA series resistors, and C compensation footprints.
2. Add alternate stuffing for `402 k / 100 k` high-sensitivity mode.
3. Simulate the compensated probe model with estimated cable, SRV05, FPGA input, and PCB capacitance.
4. Prototype at least one 4-channel block and measure threshold jitter/chatter at 1.8 V, 3.3 V, and 5 V logic.
5. Update pin assignment so PARLIO TX and CSI TX are separate, then re-audit QN88 vs LQ144 feasibility.


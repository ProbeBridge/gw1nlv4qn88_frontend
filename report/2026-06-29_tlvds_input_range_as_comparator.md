# 2026-06-29 GW1N-LV4 TLVDS Input Range as Comparator

## Question

Evaluate whether GW1N-LV4 TLVDS inputs can be used as comparator-like LA inputs with a passive probe using `R1*C1 = R2*C2` compensation and about 1.5x attenuation for 0 to 5 V input signals. A key low-voltage case is 0.6 V at the probe input, attenuated to about 0.4 V at the FPGA pin.

## Local Source Documents

- `download/text/DS100E_GW1N_series_FPGA_Products_Data_Sheet.txt`
- `download/text/UG289E_Gowin_Programmable_IO_GPIO_User_Guide.txt`
- `download/text/UG105E_GW1N-4_Pinout.txt`

## Official Limits Found

### Input standard and bank voltage

DS100 Table 2-2 lists LVDS25 differential input implemented with TLVDS and `Bank VCCIO = 2.5/3.3 V`; MIPI differential input implemented with TLVDS uses `VCCIO = 1.2 V`, but DS100 footnote limits MIPI input support to specific GW1N-2/GW1N-1P5/GW1N-9 banks, not GW1N-4 QN88.

For GW1N-4 TLVDS LA input, the relevant practical standard is therefore LVDS25/TLVDS with a 2.5 V or 3.3 V bank.

### Differential input DC range

DS100 Table 3-13 gives these differential I/O DC limits:

- `VINA, VINB`: 0 to 2.15 V.
- `VCM`: 0.05 to 2.1 V, where `VCM = (VINA + VINB) / 2`.
- `VTHD`: differential input threshold, listed as `+/-100` to `+/-600 mV`.
- `IIN`: up to +/-20 uA.

This is the key table for the comparator idea. The absolute max table allows I/O voltage applied up to 3.75 V, but DS100 explicitly says operation outside recommended conditions is not guaranteed, so the 0 to 2.15 V differential-input range must be used for design.

### Termination / primitive behavior

UG289 states that differential receiver mode disables input hysteresis and bus-keeper. It also states that true LVDS input needs 100 ohm differential termination in the DS100 reference design. UG289 lists on-chip programmable 100 ohm differential matching for Bank 0 of GW1N-4; other banks need external termination if the design requires LVDS-style line termination.

For a high-impedance passive LA probe, enabling or adding 100 ohm termination is usually incompatible with the desired probe loading. Running TLVDS without LVDS-style termination may still switch, but that becomes board/front-end dependent and is not the same as the official LVDS design condition.

### Frequency / data-rate limits

DS100 Table 3-17 gives Gearbox serial input limits for `GW1N-1/4/9`:

- IDDR 1:2 input: 300 / 350 / 400 Mbps for C5/I4, C6/I5, C7/I6.
- IDES4 input: 700 / 750 / 800 Mbps.
- IDES7 input: 800 / 900 / 1000 Mbps.
- IDES8/IDES10 input: 900 / 1000 / 1100 Mbps.

The same table note says LVDS IO speed can be up to 1 Gbps, while warning that 1:4 and 1:2 Gearbox internal core logic may not reach the corresponding speed. Therefore, for GW1N-LV4 QN88, a 1 GS/s TLVDS + IDES8-style input path is at the edge of the documented LVDS IO capability and depends on speed grade, placement, clocking, and timing closure. This is a digital sampling/data-rate limit, not an analog-comparator bandwidth guarantee.

## Assessment of the 1.5x Passive Probe Idea

### 0 to 5 V input with 1.5x attenuation is not within TLVDS input range

`5 V / 1.5 = 3.33 V`, which exceeds the DS100 differential input pin limit `VINA/VINB <= 2.15 V`. It is below the absolute max I/O applied voltage, but not within the recommended differential I/O operating range.

Conclusion: 1.5x attenuation is not acceptable as the only protection/range scaling for direct TLVDS input.

To keep a 5 V signal within `2.15 V`, attenuation must be at least:

`5 / 2.15 = 2.33x`

In practice the divider should have margin and clamp/protection, so a larger attenuation or active front-end is preferred.

### Near-ground operation at 0.4 V common-mode is partially allowed, but not enough

The DS100 `VCM` limit is 0.05 to 2.1 V, so a differential pair biased around 0.4 V common-mode is inside the listed common-mode range. TLVDS is therefore not limited to a classic 1.2 V LVDS common-mode in this table.

However, the same table lists `VTHD` up to `+/-600 mV`. That makes the comparator use poor for low-voltage thresholds. If a 0.6 V input becomes 0.4 V at the FPGA pin, then even comparing against 0 V gives only 400 mV differential overdrive, which is below the 600 mV worst-case threshold number. Comparing against a real threshold such as 0.2 V or 0.3 V gives even less margin.

Conclusion: the near-GND common-mode itself is not the main blocker; the guaranteed differential threshold/overdrive is. A 0.6 V signal attenuated to 0.4 V cannot be treated as a guaranteed high through TLVDS.

### TLVDS is not a precision analog comparator

The TLVDS input can be abused as a fast differential threshold detector for experiments, but the official docs characterize it as a digital differential receiver:

- No hysteresis in differential receiver mode.
- No comparator offset/propagation-delay-over-overdrive characterization.
- Threshold tolerance is too large for small low-voltage signals.
- Official LVDS design expects differential termination, which conflicts with high-impedance passive probing unless the front-end is designed around it.

## Recommendation

Do not use bare TLVDS plus 1.5x passive attenuation as the guaranteed 0 to 5 V LA input front-end.

For a production-capable design, use one of these approaches:

1. External fast comparator or dedicated logic-input receiver with selectable threshold, then feed FPGA as LVCMOS or LVDS/TLVDS.
2. Active/buffered probe front-end that clamps and level-shifts the signal into a guaranteed FPGA input range.
3. If TLVDS-as-comparator is still kept as an experiment mode, document it as unguaranteed for low-voltage thresholds, add input clamping, use at least 2.33x attenuation for 5 V, and flag captures as overflow/invalid when front-end range assumptions are violated.

For the specific low-voltage question: 0.4 V common-mode is within the DS100 listed TLVDS differential common-mode range, but 0.4 V signal amplitude is not enough to guarantee switching across process/voltage/temperature because `VTHD` can be as large as +/-600 mV.


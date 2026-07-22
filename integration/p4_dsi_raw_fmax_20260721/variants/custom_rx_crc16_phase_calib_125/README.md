# DSI CRC16 IDES8 Phase-Calibration Profile

This isolated `d5/28` diagnostic image extends the d5/27 receive-session reset
profile with a two-bit IDES8 phase target. It tests whether replaying the four
documented IDES8 transfer states can make 720 Mbps/lane receive startup
deterministic.

## Architecture

- The phase controller runs from the external board `osc_50m` clock.
- A divided byte-clock heartbeat only proves that the forwarded DSI clock and
  CLKDIV are running.
- Phase target 0..3 generates zero to three 320 ns high/low CALIB pulses to both
  data-lane IDES8 primitives.
- CLKDIV CALIB is tied low in the selected implementation. Moving CLKDIV and
  IDES8 together did not control their relative transfer phase on hardware.
- The B8 aligner remains reset until calibration settles and phase-ready crosses
  into the byte-clock domain.
- Dynamic IODELAY remains independent for data0, data1, and clock.

No internal oscillator is instantiated. The design uses only the external
50 MHz board oscillator and the forwarded DSI HS clock.

## SPI ABI

- `0x01`: version `0x28`.
- `0x41[1:0]`: phase target, writable only while DSI is stopped and calibration
  is idle.
- `0x42[1:0]`: applied phase.
- `0x42[2]`: phase writes allowed.
- `0x42[3]`: ready.
- `0x42[4]`: busy.
- `0x42[5]`: CALIB active.
- `0x42[6]`: aligner held reset.
- `0x42[7]`: phase control supported.

ProbeBridge `delay-status`, `delay-set --phase`, and `sweep --phase` implement
this ABI and reject unsupported FPGA versions.

## Verification

These ModelSim regressions pass with zero errors and warnings:

```powershell
./run_phase_ctrl_modelsim.ps1
./run_phase_restart_modelsim.ps1
./run_phase_calib_regs_modelsim.ps1
```

The restart regression covers 16 receive sessions. The register regression
checks safe phase writes, status fields, and rejection while the receiver is
active.

## Selected implementation

Run the selected implementation with:

```powershell
./run_gowin_crc16_phase_calib_125_lq144.ps1
```

It defaults to `place_option=1`, `route_option=1`, `clock_route_order=0`, and
`replicate_resources=0`, using the original 2.000 ns HS and 8.000 ns generated
byte-clock constraints.

- Setup violations: 0
- Hold violations: 0
- Byte-clock Fmax: 125.781 MHz
- Setup WNS: +0.050 ns
- Hold WNS: +0.530 ns
- External 50 MHz domain Fmax: 62.296 MHz
- Logic: 2268/4608 (50%)
- Registers: 2024/3756 (54%)
- CLS: 1816/2304 (79%)
- IDES8 / IODELAY / CLKDIV / DHCEN: 2 / 3 / 1 / 1
- Current formal-rebuild FS SHA-256: `0E527111D3C43FB4122C1CDF4C57635F4852E91C631977E8DA24E34E11D56230`
- BIN SHA-256: `0EC16B202E156038C6FA5E095DDF13822483F94DE69D37BA2F4CBC0CB2C8E00C`

The earlier hardware sweep used an FS envelope with SHA-256
`3322AF3B849FCF0C8A8E04008015D5A7FF410D35AA24F74E1987F9B89DC07843`.
The formal-directory rebuild changed FS metadata but reproduced the BIN payload
byte-for-byte, so both files describe the same programmed configuration.

The setup margin is only 0.625% of the byte-clock period. This image is suitable
for diagnostic testing, not production signoff or the requested 30% timing
margin.

## Hardware conclusion

At 720 Mbps/lane, 1920x4092, taps 35/35/32, five independent starts per target
produced pass counts 0/5, 0/5, 1/5, and 0/5 for phase 0..3. The one phase-2
pass was not repeatable; failing sessions ranged from hundreds to tens of
thousands of CRC16 errors.

IDES8 CALIB changes the selected transfer state, but no target eliminates the
random good/bad startup modes. More digital four-state phase selection is not
justified. The next useful A/B tests are receiver termination, transmitter drive
strength, small symmetric source-series resistors, and a lower-rate stable
boundary sweep. Raw evidence and the full comparison are in
`reports/hardware_crc27_crc28_phase_characterization_20260722.md`.

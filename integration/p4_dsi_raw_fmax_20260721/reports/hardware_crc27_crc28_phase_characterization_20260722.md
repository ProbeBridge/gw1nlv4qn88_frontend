# DSI RX d5/27-d5/28 Hardware Characterization

Date: 2026-07-22

## Fixed conditions

- ESP32-P4 DSI TX: two lanes at 720 Mbps/lane, 80 MHz pixel clock.
- Payload geometry: 1920x4092 for repeated-start verification.
- FPGA data taps: lane0 35, lane1 35.
- FPGA images: d5/27 session reset, d5/28 phase calibration.
- Integrity criterion: zero CRC16 and protocol errors for each independent
  start/stop session.

## d5/27 session-reset result

Ten independent two-second starts were tested at each clock tap.

| Clock tap | Passes | Result |
| --- | ---: | --- |
| 31 | 0/10 | Rejected |
| 32 | 5/10 | Start-dependent |
| 33 | 2/10 | Start-dependent |
| 34 | 4/10 | Start-dependent |

The best fixed point, 35/35/32, alternated between zero-error sessions and
sessions with 1 to 10,301 CRC16 errors. Resetting and gating the receive chain
therefore did not select a reproducible startup state.

## d5/28 common CALIB result

The first d5/28 implementation pulsed CLKDIV and both IDES8 CALIB inputs
together. At fixed taps 35/35/32, ten two-second starts per target produced:

| Target | Passes |
| --- | ---: |
| 0 | 1/10 |
| 1 | 0/10 |
| 2 | 0/10 |
| 3 | 0/10 |

A 4x7 target/clock scan and a phase-1 data retrain found isolated short clean
starts but no stable point. Moving both sides together did not control the
relative IDES8-to-PCLK transfer phase.

## d5/28 IDES8-only CALIB result

The final implementation keeps CLKDIV CALIB low and pulses only both IDES8
instances. Five independent one-second starts at taps 35/35/32 produced:

| Target | Passes | CRC16 errors by start |
| --- | ---: | --- |
| 0 | 0/5 | 25849, 3492, 14153, 12222, 12877 |
| 1 | 0/5 | 1564, 1001, 18505, 12788, 1664 |
| 2 | 1/5 | 11796, 1405, 12149, 0, 596 |
| 3 | 0/5 | 1147, 1432, 1546, 11985, 594 |

The selected d5/28 image was loaded to volatile SRAM through OpenOCD at 10 MHz.
IDCODE `0x1100381b` and final status `0x0001f020` matched. The hardware sweep
used FS SHA-256
`3322AF3B849FCF0C8A8E04008015D5A7FF410D35AA24F74E1987F9B89DC07843`.
A formal-directory rebuild reproduced the BIN payload byte-for-byte at SHA-256
`0EC16B202E156038C6FA5E095DDF13822483F94DE69D37BA2F4CBC0CB2C8E00C`;
its regenerated FS metadata envelope is
`0E527111D3C43FB4122C1CDF4C57635F4852E91C631977E8DA24E34E11D56230`.
The regenerated FS was then loaded into SRAM at 10 MHz. The final readback was
IDCODE `0x1100381b`, USERCODE `0x0000d34f`, and status `0x0001f020`.

## Conclusion

The phase controls alter error distributions but do not provide an absolute,
repeatable phase target. The remaining 720 Mbps/lane failures are more
consistent with a marginal sampling eye, physical signal integrity, or
forwarded-clock startup behavior than a deterministic four-state gearbox phase.
Do not promote d5/28 to a product image. Continue with electrical A/B tests and
establish a lower-rate region with repeatable zero-error starts before adding
more phase states.

## Raw evidence

- `hardware_crc27_session_train_720_h64_20260722.csv`
- `hardware_crc27_rescan_d35_d35_c31_720_h4092_20260722.csv` through `c34`
- `hardware_crc28_phase0_d35_d35_c32_720_h4092_20260722.csv` through `phase3`
- `crc28_phase_clock_scan/p0_c30.csv` through `p3_c36.csv`
- `hardware_crc28_phase1_train_data_c32_720_h64_20260722.csv`
- `hardware_crc28_ides_phase0_d35_d35_c32_720_h4092_20260722.csv` through
  `hardware_crc28_ides_phase3_d35_d35_c32_720_h4092_20260722.csv`
- `hardware_crc28_formal_fs_openocd_20260722.log`

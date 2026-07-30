# GW1N-9C MIPI IO d5/25 CRC16 validation variant

This variant reuses the validated `d5/25` official-RX checker, register bank,
LP/HS controller, SPI bridge, and complete legacy top without modifying them.
Only two board/device adaptation layers are new:

- the already validated GW1N-9C MIPI IO compatibility PHY from the `d5/22`
  bring-up; and
- a thin outer top that maps each shared MIPI pair to the legacy HS and LP
  ports.

Target device: `GW1N-LV9LQ144C6/I5`.

MIPI IO pins:

- clock P/N: 123/122
- data lane 0 P/N: 136/135
- data lane 1 P/N: 134/133

The implementation target remains the validated high-rate profile:
500 MHz forwarded DDR clock / 125 MHz recovered byte clock, corresponding to
1 Gbps per lane. Hardware rate qualification is performed by ProbeBridge's
`sweep` command and is not inferred from PnR alone.

## 2026-07-30 hardware result

The selected `p2_f8_r1_c0` test candidate passed 28/28 starts at
945 Mbps/lane with no CRC16, sequence, or protocol errors over
98,711,408,640 checked payload bits. This includes three independent
10-second runs totaling 53,734,225,920 checked payload bits.

This is a hardware-qualified test candidate, not a timing-clean production
image. The 12-way PnR sweep still reports setup violations; the selected image
has 15 setup violations, zero hold violations, a -4.820 ns worst setup path,
and a reported recovered-byte-clock Fmax of 107.465 MHz.

The observed boundary is phase-sensitive rather than monotonic:

- 945 Mbps/lane: repeatable PASS
- 950 Mbps/lane: intermittent CRC16 failures
- 1000 Mbps/lane: successful data runs, but an intermittent HS-entry failure
- 1050/1100 Mbps/lane: some successful runs, not repeatable
- 1150/1200 Mbps/lane: FAIL

See `validated_20260730/HARDWARE_VALIDATION.md` for the exact evidence and
candidate hash.

# GW1N-9C MIPI IO 1:16 CRC16 candidate

This variant targets `GW1N-LV9LQ144C6/I5` and extends the validated d5/25
MIPI-IO DSI RX design with a 1:16 receive path. The wider deserializer lowers
the recovered processing clock from 150 MHz to 75 MHz at the user-specified
1.2 Gbps/lane ceiling.

The implementation deliberately reuses the validated LP/HS controller, SPI
bridge, CDC, register bank, counters, and outer control behavior. The new code
is limited to:

- a generated two-lane MIPI-IO 1:16 receiver;
- a compatibility wrapper and compile-time selector;
- a 32-bit-per-cycle packet/CRC16 checker; and
- project, constraint, simulation, and parallel-PnR scripts.

MIPI IO pins:

- clock P/N: 123/122
- data lane 0 P/N: 136/135
- data lane 1 P/N: 134/133

The generated receiver presents bytes in this chronological order:

`D0[7:0]`, `D1[7:0]`, `D0[15:8]`, `D1[15:8]`.

The checker accepts SoT sync in either 16-bit half, supports back-to-back
packets, and preserves the d5/25 register ABI. It pipelines packet completion,
counter events, header checks, and a direct 32-bit CRC16 transform to close the
75 MHz recovered-word domain.

## Simulation

Run:

```powershell
.\scripts\run_mipi_rx_1to16_order_modelsim.ps1
.\scripts\run_crc16_checker_1to16_modelsim.ps1
```

The structural receiver test verifies the vendor-netlist byte ordering. The
checker regression covers both SoT alignments, a minimum-size payload,
CRC/protocol error injection, and 256 consecutive packets carrying 65,536
payload bytes.

## Parallel PnR result

The 16-way sweep is reproducible with:

```powershell
.\scripts\run_pnr_sweep_parallel_1to16_9c.ps1
```

Seven variants routed successfully and close the recovered-word domain at
75 MHz with zero setup or hold violations. The selected
`p2_f8_r0_c1_rep1` candidate reports:

- recovered-word Fmax: 82.889 MHz
- recovered-word setup/hold violations: 0/0
- total setup/hold violations: 9/0
- bitstream SHA-256:
  `4d106c94fb3872047a83c42e1612b0c705726b6599386aa830752f08474e3b1b`

All nine reported setup violations are inside the generated, protected MIPI
PHY `opensync` network under the explicit 600 MHz forwarded-clock constraint;
none terminates in the packet checker or control logic.

The selected build products and complete sweep summary are stored under
`candidate_20260730/`.

## Validation status

The selected candidate was programmed through HBProbe and verified against the
ESP32-P4 DSI transmitter:

- 800 Mbps/lane: 1/1 pass, 49,580 packets and zero integrity errors;
- 945 Mbps/lane: 3/3 pass with zero integrity errors;
- 1.0 Gbps/lane: 2/3 pass; one run reported six CRC16 errors;
- 1.1 Gbps/lane: 2/3 pass; one run received no matching packets; and
- 1.2 Gbps/lane: 0/3 pass; almost every received packet failed CRC16.

The 1.2 Gbps/lane result shows a physical sampling-margin problem rather than a
packet-checker throughput limit. Static, equal-lane IODELAY values can be
generated and built in parallel with:

```powershell
.\scripts\run_iodelay_coarse_parallel_1to16_9c.ps1
```

The initial 0, 4, 8, 12, 16, 20, 24, and 28 tap sweep produced eight
word-domain timing-clean bitstreams. All eight bitstreams programmed with a
matching JTAG USER_CODE. Taps 0, 4, and 28 started at 1.2 Gbps/lane but failed
CRC16 on essentially every packet. Taps 8 through 24 entered FPGA status
`0x07` during arm, so ProbeBridge rejected the start with `0x103` before DSI
traffic began. This arm/status interaction must be resolved before the middle
of the delay range can be evaluated.

The design is therefore hardware-proven through 945 Mbps/lane, but is not yet
qualified at the 1.2 Gbps/lane target.

# GW1N-9C DSI RX MIPI IO hardware validation

Date: 2026-07-30

## Configuration

- FPGA: GW1N-LV9LQ144C6/I5
- Receiver: reused d5/25 official-RX CRC16 checker
- DSI source: ESP32-P4 / ProbeBridge
- Lanes: 2
- Geometry: 1920 x 64, RGB565
- MIPI IO pins: clock P/N 123/122, lane 0 P/N 136/135,
  lane 1 P/N 134/133
- External termination: 100 ohm differential
- PnR candidate: `p2_f8_r1_c0`
- Candidate SHA-256:
  `caf53dc49069fc119490d83b4046590e7687bc271a645303fa28489e71707aaf`

## Stable result

At 945 Mbps/lane:

- 5/5 boundary-sweep starts passed
- 20/20 independent one-second starts passed
- 3/3 independent ten-second starts passed
- 98,711,408,640 payload bits checked in total
- 0 CRC16 failures
- 0 sequence errors
- 0 protocol errors
- median effective payload throughput: approximately 1,790.24 Mbps

The three ten-second runs alone checked 53,734,225,920 payload bits.

## Boundary observations

| Lane rate | Observation |
| ---: | --- |
| 900 Mbps | 10/10 PASS |
| 925 Mbps | 10/10 PASS |
| 930-945 Mbps | 5/5 PASS at each 5 Mbps step |
| 950 Mbps | 7/10 PASS in the repeat run; failing runs had 1-294 CRC16 errors |
| 1000 Mbps | 19/20 PASS; one HS-entry failure, successful runs had zero CRC16 errors |
| 1050 Mbps | successful runs observed, but not repeatable across PnR candidates |
| 1100 Mbps | successful runs observed, but one 10-start run passed only 5/10 |
| 1150 Mbps | no stable pass |
| 1200 Mbps | no pass; CRC failure and HS-entry failure observed |

The MIPI IO limit was treated as 1.2 Gbps/lane and was not exceeded.

## PnR qualification

All 12 PnR variants generated a bitstream with all six requested MIPI pins.
All had zero hold violations, but none closed the requested 125 MHz
recovered-byte-clock / 500 MHz forwarded-HS timing target. The selected
candidate reports:

- setup violations: 15
- hold violations: 0
- worst setup slack: -4.820 ns
- recovered-byte-clock Fmax: 107.465 MHz
- reported HS clock Fmax: 85.912 MHz

The image is therefore retained as a volatile SRAM test candidate and must not
be presented as a production timing-clean build.

## Final hardware state

- FPGA identity: d5/25
- DSI TX state: off
- start/stop counts: 178/178
- LDO owner: released
- DSI host, DSI interrupt, and bridge interrupt status: all zero

ProbeBridge CSV and log evidence is stored under:

`artifacts/lv9_dsi_rx_20260730`

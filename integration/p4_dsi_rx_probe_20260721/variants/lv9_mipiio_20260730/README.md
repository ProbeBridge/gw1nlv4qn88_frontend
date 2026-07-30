# GW1N-9C MIPI IO DSI RX retest

This variant reuses the validated GW1N-4 `d5/22` DSI RX probe without changing
its control, monitor, trace RAM, SPI register bank, or packet-observation RTL.
Only the device-specific D-PHY wrapper, top-level shared-pin adapter,
constraints, and build scripts are new.

The DSI MIPI IO pin map is:

| Lane | P | N |
| --- | ---: | ---: |
| CLK | 123 | 122 |
| D0 | 136 | 135 |
| D1 | 134 | 133 |

All three pairs are GW1N-9C Bank 0 MIPI IO. Bank 0 is powered at 1.2 V. The
board is expected to carry the external 100-ohm matching/termination required
by IPUG948 for 1.2 V GW1N-9/4 MIPI RX.

The outer wrapper connects each shared MIPI pair to both legacy HS and LP
ports. The compatibility module ignores the legacy HS inputs and instantiates
the generated GW1N-9C MIPI IO RX on the legacy LP inout nets. This preserves
the complete validated `d5/22` core source byte-for-byte.


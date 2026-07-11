# QSPI minimal bridge plan

Date: 2026-07-09

This plan replaces the first-board-debug SPI-only transport with a minimal
transaction-level QSPI transport. New code and constraints must stay under
`integration/global_oversample_capture_verify_20260708`.

## Pin mapping

ESP32-P4 uses GP-SPI3.

| GP-SPI3 signal | ESP32-P4 GPIO | FPGA LQ144 pin | FPGA signal | External LA |
| --- | ---: | ---: | --- | --- |
| CS | IO48 | 3 | `qspi_cs_n` | existing SPI LA channel |
| SCK | IO47 | 6 | `qspi_sck` | existing SPI LA channel |
| DQ0 / MOSI | IO46 | 8 | `qspi_dq[0]` | existing SPI LA channel |
| DQ1 / MISO | IO45 | 10 | `qspi_dq[1]` | existing SPI LA channel |
| DQ2 | IO49 | 9 | `qspi_dq[2]` | CH15 |
| DQ3 | IO50 | 11 | `qspi_dq[3]` | CH14 |

Important package note:

- LQ144 pin 9 was used as `dbg_pin9` in the SPI-only ILA_SYS baseline. It is
  reassigned to `qspi_dq[2]` in the QSPI bring-up build and must not be used as
  a debug pin in that build.
- LQ144 pin 11 was used as `dbg_pin11` in the SPI-only ILA_SYS baseline. It is
  reassigned to `qspi_dq[3]` in the QSPI bring-up build and must not be used as
  a debug pin in that build.
- LQ144 pin 144 is `IOT2B/MODE0` and is no longer used for QSPI DQ3.
- LQ144 pin 143 is `MODE1` and remains unused.
- LQ144 pin 4 is `JTAGSEL_N` and remains unused.
- LQ144 pin 141 is no longer treated as the CH14 debug connection in the QSPI
  bring-up plan; CH14 moves to `qspi_dq[3]` on pin 11.

## Protocol rule

Do not implement a persistent QPI mode in the first version. The FPGA resets to
SPI command parsing at every `CS_N` rising edge.

Each transaction uses:

```text
CS_N low
  opcode       1-bit on DQ0
  address[31:0] 1-bit on DQ0
  optional dummy/turnaround
  data phase   width selected by opcode
CS_N high -> return to SPI idle
```

## Opcodes

| Opcode | Command/address phase | Data phase | Purpose |
| ---: | --- | --- | --- |
| `0x02` | 1-bit SPI | 1-bit write | Legacy fallback single-byte write |
| `0x03` | 1-bit SPI | 1-bit read | Legacy fallback single-byte read |
| `0x32` | 1-bit SPI | 4-bit write | Minimal quad write burst |
| `0x6b` | 1-bit SPI | 4-bit read | Minimal quad read burst |

QSPI data phase byte order:

- Quad write: master drives high nibble first, then low nibble.
- Quad read: FPGA drives high nibble first, then low nibble.
- Quad read includes one dummy byte or at least two SCK turnaround cycles before
  FPGA drives `DQ[3:0]`.

## First validation scope

The first QSPI build should support only:

- ID/version register read.
- Scratch register write/read.
- Contiguous scratch window quad write/read.
- ILA status/control registers.
- ILA sample dump through `0x6b` quad read after capture is done.

Keep legacy `0x02/0x03` available at all times so the board can recover if quad
transactions fail.

## External LA use during QSPI bring-up

During QSPI transport validation, keep external LA on the QSPI bus:

- CS, SCK, DQ0, DQ1, DQ2, DQ3.
- DQ2 is visible on external LA CH15.
- DQ3 is visible on external LA CH14.

After QSPI is stable and internal ILA readout works, the external LA channels
that were used for SPI/QSPI can move to FPGA LA input validation. QSPI should
then be verified primarily through FPGA internal ILA.

## Acceptance criteria

1. Legacy `0x02/0x03` still reads ID/version and scratch.
2. `0x32` quad write fills a scratch window.
3. `0x6b` quad read returns the same scratch window.
4. Internal ILA captures the same QSPI opcode/address/data observed by the
   external LA.
5. Programming/configuration still works with pins 9/11 assigned as QSPI
   DQ2/DQ3.

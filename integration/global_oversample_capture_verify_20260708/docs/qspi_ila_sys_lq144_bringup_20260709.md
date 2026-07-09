# QSPI + ILA_SYS LQ144 bring-up

Date: 2026-07-09

This is the first transaction-level QSPI bridge build under
`integration/global_oversample_capture_verify_20260708`. It keeps the legacy
single-bit SPI read/write opcodes as a fallback and adds minimal quad data
phases for scratch-window and ILA readback validation.

## Scope

Implemented:

- `0x02` legacy single-bit write.
- `0x03` legacy single-bit read.
- `0x32` quad write burst.
- `0x6b` quad read burst.
- One 64-byte scratch window at `0x80..0xbf`.
- Existing ILA_SYS control/status/readback registers.
- One internal 512 x 36-bit ILA implemented as inferred SDPB BSRAM.

Not implemented:

- Persistent QPI mode.
- 4-bit command/address phase.
- DDR QSPI.
- High-speed timing signoff.
- Product data transport.

## Pin mapping

| GP-SPI3 signal | ESP32-P4 GPIO | FPGA LQ144 pin | FPGA signal | External LA |
| --- | ---: | ---: | --- | --- |
| CS | IO48 | 3 | `qspi_cs_n` | existing SPI LA channel |
| SCK | IO47 | 6 | `qspi_sck` | existing SPI LA channel |
| DQ0 | IO46 | 8 | `qspi_dq[0]` | existing SPI LA channel |
| DQ1 | IO45 | 10 | `qspi_dq[1]` | existing SPI LA channel |
| DQ2 | IO49 | 9 | `qspi_dq[2]` | CH15 |
| DQ3 | IO50 | 11 | `qspi_dq[3]` | CH14 |

Pin notes:

- Pin 9 is QSPI DQ2 in this build, not a debug pin.
- Pin 11 is QSPI DQ3 in this build, not a debug pin.
- Pin 144/MODE0, pin 143/MODE1, and pin 4/JTAGSEL_N are not used.
- `qspi_dq[2]` and `qspi_dq[3]` are both in Bank3 and are constrained as
  `LVCMOS33`.

## Protocol

Every transaction starts in single-bit SPI mode and returns to idle on `CS_N`
rising edge:

```text
opcode[7:0]      1-bit on DQ0
address[31:0]   1-bit on DQ0
data phase      selected by opcode
```

Quad read includes one dummy byte before the FPGA drives `DQ[3:0]`.

Quad byte order:

- Quad write: high nibble first, then low nibble.
- Quad read: high nibble first, then low nibble.
- Register burst byte order follows increasing register addresses. For 32-bit
  ILA words, read `0x32..0x35` and assemble little-endian.

## Register subset

| Address | Register | Notes |
| ---: | --- | --- |
| `0x00` | ID | Reads `0xa7` |
| `0x01` | version | Reads `0x20` |
| `0x02` | scratch | Legacy read/write smoke test |
| `0x20` | ILA_CTRL | bit0 arm, bit1 disarm, bit2 clear done, bit3 force trigger |
| `0x21` | ILA_STATUS | bit3 armed, bit4 triggered, bit5 done |
| `0x2c..0x2d` | POST_DEPTH | 9-bit post-trigger depth |
| `0x30..0x31` | ILA_RD_ADDR | 9-bit sample read address |
| `0x32..0x35` | ILA_RD_DATA | little-endian low 32 bits of selected ILA sample |
| `0x36..0x37` | TRIGGER_ADDR | 9-bit trigger sample address |
| `0x80..0xbf` | scratch window | 64-byte quad write/read validation window |

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_qspi_ila_sys_sim.ps1
```

Result:

```text
PASS legacy id value=0xa7
PASS legacy version value=0x20
PASS legacy scratch initial value=0x5a
PASS legacy scratch readback value=0xc3
PASS quad burst word0 value=0xdeadbeef
PASS quad burst word1 value=0x01234567
PASS ila armed status=0x08
PASS ila done status=0x30
PASS quad ila trigger addr/data value=0x80180820
PASS quad ila trigger force value=0x80180820
PASS tb_qspi_ila_sys
```

The ILA trigger word read through quad read decodes as a little-endian 32-bit
word. Low 16 bits are `0x0820`, meaning force-trigger write to register `0x20`
with data `0x08`; bit19 is the force-trigger event bit.

## Gowin implementation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_qspi_ila_sys_lq144.ps1
```

Result:

- Bitstream: `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_qspi_ila_sys_lq144.fs`
- Setup violated endpoints: `0`
- Hold violated endpoints: `0`
- Actual Fmax:
  - `sys_clk` constraint `20.000MHz`, actual `52.436MHz`
  - `qspi_sck` constraint `1.000MHz`, actual `36.655MHz`
- Resource:
  - Logic `1285/4608` (`28%`)
  - Registers `1044/3756` (`28%`)
  - CLS `1203/2304` (`53%`)
  - I/O ports `8/120` (`7%`)
  - Inout buffers `4`
  - BSRAM `1/10`, one `SDPB`
  - PRIMARY clocks `2/8`

Known warning:

- `PR1014`: `qspi_sck_d` uses generic routing as a low-speed QSPI sampling
  clock. This is acceptable for the current <=1 MHz bring-up target. If the
  transport needs to run faster, replace the direct SCK-domain slave with a
  `sys_clk`-sampled SPI/QSPI input frontend.

License handling:

- `run_gowin_qspi_ila_sys_lq144.ps1` and `run_gowin_spi_ila_sys_lq144.ps1`
  retry Gowin license-server failures instead of exiting on the first
  `License verification failed` / `Server not responding` result. The 2026-07-09
  QSPI rerun hit this once and completed on the second attempt.

## Board validation sequence

1. Program `fpga_qspi_ila_sys_lq144.fs` through the existing ESP32-P4/OpenOCD
   path.
2. Set GP-SPI3 clock to <= 1 MHz.
3. Validate legacy fallback:
   - `0x03` read `0x00` => `0xa7`
   - `0x03` read `0x01` => `0x20`
   - `0x02` write `0x02 = 0xc3`
   - `0x03` read `0x02` => `0xc3`
4. Validate quad window:
   - `0x32` quad write `0x80..0x87 = de ad be ef 01 23 45 67`
   - `0x6b` quad read `0x80..0x87`, expect the same bytes.
5. Validate ILA readback:
   - legacy write `0x2c=0x04`, `0x2d=0x00`
   - legacy write `0x20=0x01` to arm
   - legacy read `0x21`, expect `0x08`
   - legacy write `0x20=0x08` to force trigger
   - legacy read `0x21`, expect `0x30`
   - legacy read `0x36/0x37` trigger address
   - legacy write trigger address to `0x30/0x31`
   - `0x6b` quad read `0x32..0x35`
   - assemble little-endian, expect low 16 bits `0x0820` and bit19 set.
6. External LA should confirm:
   - command/address remains 1-bit on DQ0.
   - DQ2 is active on CH15 during quad phase.
   - DQ3 is active on CH14 during quad phase.
   - FPGA does not drive `DQ[3:0]` during quad write.
   - FPGA drives `DQ[3:0]` only after the quad-read dummy byte.

HBProbe command:

```powershell
cd D:\hbpn\probebridge\code\hbprobe
python tools\hbprobe_fpga_spi.py qspi-smoke --clock 1000000
```

This command runs the same legacy ID/version/scratch checks, quad scratch
window write/read, and ILA force-trigger readback sequence.

## Next step

After board validation passes, keep QSPI as the control/ILA readout transport
and move the external LA channels away from the QSPI bus to the first FPGA 4ch
capture inputs. The next RTL stage should add the 4-channel synthetic Stage A
source behind this QSPI/ILA_SYS base.

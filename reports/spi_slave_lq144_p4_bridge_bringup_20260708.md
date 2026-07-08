# SPI slave LQ144 P4 bridge bring-up, 2026-07-08

## Scope

This report records the GW1N-LV4B FPGA-side changes for the LQ144 SPI slave
probe and the validation performed with HBProbe on ESP32-P4.

## Board wiring

ESP32-P4 to GW1N-LV4LQ144 wiring used for the successful validation:

| P4 GPIO | FPGA pin | FPGA signal |
| --- | --- | --- |
| IO48 | pin 3 | `spi_cs_n` |
| IO47 | pin 6 | `spi_sck` |
| IO46 | pin 8 | `spi_mosi` |
| IO45 | pin 10 | `spi_miso` |
| IO44 | pin 12 | `irq` |

DSLogic U2Pro16 validation wiring:

| DSLogic channel | P4 GPIO | Signal |
| --- | --- | --- |
| CH4 | IO44 | IRQ |
| CH5 | IO45 | MISO |
| CH6 | IO46 | MOSI |
| CH7 | IO47 | SCK |
| CH8 | IO48 | CS_N |

The JTAG programming path through HBProbe uses:

| P4 GPIO | JTAG signal |
| --- | --- |
| IO42 | TCK |
| IO41 | TDI |
| IO40 | TDO |
| IO43 | TMS |

## FPGA changes

Relevant files:

- `src/rtl/spi_slave_lq144_probe_top.v`
  - Removed `cs_out`; FPGA pin 4 is reserved for `JTAGSEL_N` and is no longer
    driven by user logic.
- `constraints/spi_slave_lq144_probe.cst`
  - Removed the `cs_out` placement on pin 4.
  - Documents pin 4 as reserved for `JTAGSEL_N`.
  - Keeps SPI pins as pin3/pin6/pin8/pin10/pin12 for CS/SCK/MOSI/MISO/IRQ.
- `scripts/run_gowin_spi_slave_lq144_probe.ps1`
  - Sets `-use_jtag_as_gpio 0` so JTAG pins are not consumed as regular GPIO.
- `src/rtl/spi_slave.v`
  - Changed `spi_miso` from tri-state idle to push-pull idle-high:
    `spi_cs_n ? 1'b1 : miso_q`.
  - Initializes and resets `miso_q` to `1`.
  - Preloads `tx_pending` with `read_reg8(...)` after address receipt.

The QN88 probe files were updated in the same direction:

- `src/rtl/spi_slave_qn88_probe_top.v`
- `constraints/spi_slave_qn88_probe.cst`
- `scripts/run_gowin_spi_slave_qn88_probe.ps1`

Those changes remove `cs_out` from pin 4 and keep `-use_jtag_as_gpio 0`.

## Build and programming

Simulation:

```powershell
scripts\run_spi_slave_sim.ps1
```

Simulation result:

```text
PASS id value=0xa5
PASS version value=0x01
PASS scratch-initial value=0x5a
PASS scratch-readback value=0x3c
PASS arbitrary-readback value=0xc9
PASS write-count value=0x02
PASS error-count value=0x00
PASS tb_spi_slave
```

Gowin implementation:

```powershell
scripts\run_gowin_spi_slave_lq144_probe.ps1
```

Implementation result:

- Device: `GW1N-4B / GW1N-LV4LQ144C6/I5`
- Output bitstream: `impl\pnr\fpga_spi_slave_lq144_probe.fs`
- `JTAGAsRegularIO: OFF`
- UserCode: `0x00006E81`
- Synthesized `spi_miso` output buffer: `OBUF spi_miso_obuf`
- Known warning: `PR1014` for the debug `sck_out_d` route.

FPGA SRAM programming through HBProbe/OpenOCD:

```powershell
python D:\hbpn\probebridge\skill\program_gowin_gw1n_ram_openocd.py `
  D:\hbpn\gw1nlv4qn88_frontend\impl\pnr\fpga_spi_slave_lq144_probe.fs
```

Programming result:

- JTAG IDCODE: `0x1100381b`
- Final SRAM status: `0x0001f020`
- Final user code: `0x00006e81`

## Functional validation

HBProbe SPI bridge commands:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py read 0 --repeat 3 --gap-ms 10
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py read 1
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py read 2
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py write 2 0x3c
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py write 0xA7 0xC9
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py read 3
python D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py read 9
```

Observed results:

| Register/action | Expected | Observed |
| --- | --- | --- |
| `read 0x00000000` | `0xa5` | `0xa5` |
| `read 0x00000001` | `0x01` | `0x01` |
| `read 0x00000002` initial | `0x5a` | `0x5a` |
| write/readback `0x00000002 = 0x3c` | `0x3c` | `0x3c` |
| write/readback `0x000000a7 = 0xc9` | `0xc9` | `0xc9` |
| write count register `0x00000003` | `0x02` | `0x02` |
| error count register `0x00000009` | `0x00` | `0x00` |

DSLogic capture:

```powershell
python D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py `
  --samplerate 20MHz `
  --samples 20000000 `
  --channels 4-8 `
  --out D:\hbpn\probebridge\capture\ds_p4_io44_48_spi_read0_corrected_pinmap_20m_20m.sr `
  --threshold 1.8
```

Decoded capture:

| Signal | Channel | Decoded value |
| --- | --- | --- |
| CS_N | CH8 | 49.0 us low window |
| SCK | CH7 | 48 rising edges |
| MOSI | CH6 | `03 00 00 00 00 00` |
| MISO | CH5 | `80 00 00 00 00 a5` |
| IRQ | CH4 | Toggles at transaction end |

The final MISO byte `0xa5` is the expected ID register value. The leading
`0x80` reflects idle-high MISO before the response byte.

## Current status

The LQ144 SPI slave probe is functional with the corrected P4 pin order. Pin 4
is no longer used as GPIO, `JTAGSEL_N` is not reused, and SRAM programming
through HBProbe/OpenOCD remains working.

Untracked `download/` and `integration/` files already present in the worktree
were not included in this change.

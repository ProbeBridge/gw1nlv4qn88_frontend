# SPI + ILA_SYS LQ144 bring-up baseline

Date: 2026-07-09

This is the first board-verifiable debug baseline under
`integration/global_oversample_capture_verify_20260708`. It intentionally does
not depend on the root `src/rtl` tree.

## Scope

The build proves the control/debug base for later 4-channel Stage A capture:

- ESP32-P4 compatible 6-byte SPI read/write protocol.
- SPI request crossing into the `osc_20m`/`sys_clk` domain.
- One internal 512 x 36-bit ILA implemented as inferred SDPB BSRAM.
- ILA arm, force-trigger, done status, trigger address, and SPI readback.
- Six external debug pins limited to currently headered safe pins.

This build does not instantiate real `PLL_SYS_FIXED`, `PLL_SAMPLE`, `CLKDIV/4`,
`IDES8`, or Stage A raw-ring capture.

## Pin decision

Checked against `download/derived/UG105E_GW1N-4_LQ144_pinout_from_xlsx.csv` and
the existing LQ144 SPI bring-up constraints.

| LQ144 pin | External LA channel | Function in this build | IO standard | Decision |
| ---: | --- | --- | --- | --- |
| 15 | CH0 | `dbg_pin15 = ila_armed` | LVCMOS33 | Use |
| 11 | CH1 | `dbg_pin11 = ila_triggered` | LVCMOS33 | Use |
| 9 | CH2 | `dbg_pin9 = ila_done` | LVCMOS33 | Use |
| 7 | CH3 | `dbg_pin7 = spi_req_toggle` | LVCMOS33 | Use |
| 142 | CH9 | `dbg_pin142 = sys_write_toggle` | LVCMOS18 | Use |
| 141 | CH10 | `dbg_pin141 = sys_read_toggle` | LVCMOS18 | Use |
| 4 | `JTAGSEL_N/LPLL_T_in` | n/a | Do not drive |
| 143 | `MODE1` | n/a | Do not drive |
| 144 | `MODE0` | n/a | Do not drive |

Note: pins 9 and 11 are debug outputs only in this SPI-only ILA_SYS baseline. In
the QSPI bring-up build, pin 9 is reassigned to `qspi_dq[2]` and pin 11 is
reassigned to `qspi_dq[3]`; neither pin is available as a debug pin there.

SPI/control pins stay on the already validated LQ144 wiring:

| Signal | LQ144 pin |
| --- | ---: |
| `spi_cs_n` | 3 |
| `spi_sck` | 6 |
| `spi_mosi` | 8 |
| `spi_miso` | 10 |
| `irq` | 12 |
| `osc_20m` | 56 |

## Register map subset

| Address | Register | Notes |
| ---: | --- | --- |
| `0x00` | ID | Reads `0xa6` |
| `0x01` | version | Reads `0x10` |
| `0x02` | scratch | Read/write smoke test |
| `0x20` | ILA_CTRL | bit0 arm, bit1 disarm, bit2 clear done, bit3 force trigger |
| `0x21` | ILA_STATUS | bit3 armed, bit4 triggered, bit5 done |
| `0x2c..0x2d` | POST_DEPTH | 9-bit post-trigger depth |
| `0x30..0x31` | ILA_RD_ADDR | 9-bit sample read address |
| `0x32..0x35` | ILA_RD_DATA | low 32 bits of the selected 36-bit sample |
| `0x36..0x37` | TRIGGER_ADDR | 9-bit trigger sample address |
| `0x38..0x39` | FINAL_WR_ADDR | 9-bit final write address |

For this first implementation, keep SPI SCK at or below 1 MHz. The readback byte
is returned in the same 6-byte transaction, and the sys-clock response must
arrive before the response byte is shifted out.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_spi_ila_sys_sim.ps1
```

Result:

```text
PASS id value=0xa6
PASS version value=0x10
PASS scratch-initial value=0x5a
PASS scratch-readback value=0x3c
PASS ila armed status=0x08
PASS ila done status=0x30
PASS ila trigger word addr/data value=0x8e980820
PASS ila trigger word force value=0x8e980820 bit19 set
PASS dbg_pin9 ila_done high
PASS tb_spi_ila_sys
```

The trigger sample read back through SPI contains:

- low byte `0x20`: the triggering write address.
- next byte `0x08`: `ILA_CTRL.force_trigger`.
- bit19 set: force-trigger event captured by ILA.

## Gowin implementation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_ila_sys_lq144.ps1
```

Result:

- Bitstream: `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_ila_sys_lq144.fs`
- Setup violated endpoints: `0`
- Hold violated endpoints: `0`
- Actual Fmax:
  - `sys_clk` constraint `20.000MHz`, actual `58.016MHz`
  - `spi_sck` constraint `1.000MHz`, actual `99.746MHz`
- Resource:
  - Logic `484/4608` (`11%`)
  - Registers `326/3756` (`9%`)
  - CLS `355/2304` (`16%`)
  - I/O ports `12/120` (`10%`)
  - BSRAM `1/10`, one `SDPB`
  - PRIMARY clocks `2/8`

Known warning:

- `PR1014`: `spi_sck_d` uses generic routing as a low-speed SPI sampling clock.
  This is acceptable for the current <=1 MHz debug bridge. A later production
  bridge should sample SPI synchronously in `sys_clk` if the SPI clock needs to
  run faster or if timing margin becomes important.

## Board validation sequence

1. Program `fpga_spi_ila_sys_lq144.fs` through the existing ESP32-P4/OpenOCD
   path.
2. Set P4 SPI clock to <= 1 MHz for this debug build.
3. Attach the external logic analyzer:
   - SPI: pins 3, 6, 8, 10, 12.
   - Debug: pin15->CH0, pin11->CH1, pin9->CH2, pin7->CH3,
     pin142->CH9, pin141->CH10.
   - Use a 1.8 V threshold for pins 141/142; pins 7/9/11/15 are 3.3 V.
4. SPI smoke test:
   - read `0x00` => `0xa6`
   - read `0x01` => `0x10`
   - read/write/read `0x02` => scratch readback
5. ILA test:
   - write `0x2c = 0x04`, `0x2d = 0x00`
   - write `0x20 = 0x01` to arm
   - read `0x21`, expect bit3 set (`0x08`)
   - write `0x20 = 0x08` to force trigger
   - read `0x21`, expect bits4/5 set (`0x30`)
   - read `0x36/0x37` for trigger address
   - write that address to `0x30/0x31`
   - read `0x32..0x35`, expect low 16 bits `0x0820` and bit19 set
6. External LA expectations:
   - pin 7 toggles on each SPI request.
   - pin 142 toggles on sys-domain writes.
   - pin 141 toggles on sys-domain reads.
   - pin 15 is high while ILA is armed.
   - pin 11 goes high after trigger.
   - pin 9 goes high after capture completes.

## Next integration step

Keep all new code under this integration directory. The next step is to add a
4-channel Stage A synthetic source behind this same SPI/ILA debug base, then use
`ILA_SYS` plus a second capture-domain ILA to verify descriptor generation and
raw-ring write activity before adding real Gowin `PLL_SAMPLE/CLKDIV/IDES8`.

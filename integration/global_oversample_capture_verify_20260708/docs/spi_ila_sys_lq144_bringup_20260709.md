# SPI + ILA_SYS LQ144 bring-up baseline

Date: 2026-07-09

操作手册见：
`integration/global_oversample_capture_verify_20260708/docs/spi_ila_openocd_spi_usage_20260709.md`。

This is the first board-verifiable debug baseline under
`integration/global_oversample_capture_verify_20260708`. It intentionally does
not depend on the root `src/rtl` tree.

## Scope

The build proves the control/debug base for later 4-channel Stage A capture:

- ESP32-P4 compatible 6-byte SPI read/write protocol.
- SPI request crossing into the internal OSC `sys_clk` domain.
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

The board build now uses the GW1N-4B internal `OSC` primitive for `sys_clk`.
`FREQ_DIV=10` gives an expected debug-domain clock of about 21 MHz, so the
build no longer depends on an external clock at pin 56.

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
  - `sys_clk` constraint `21.000MHz`, actual `66.026MHz`
  - `spi_sck` constraint `1.000MHz`, actual `68.914MHz`
- Resource:
  - Logic `484/4608` (`11%`)
  - Registers `326/3756` (`9%`)
  - CLS `367/2304` (`16%`)
  - I/O ports `11/120` (`10%`)
  - BSRAM `1/10`, one `SDPB`
  - PRIMARY clocks `2/8`
  - OSC `1/1`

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

## Board result, 2026-07-09

The updated internal-OSC build was programmed through ESP32-P4/OpenOCD:

```text
JTAG IDCODE: 0x1100381b
final user code: 0x00002e1d
final SRAM status: 0x0001f020
DONE/READY/POR: asserted
```

After programming, P4 SPI register access passed:

```text
read 0x00 -> 0xa6
read 0x01 -> 0x10
read 0x02 -> 0x5a
write 0x02 = 0x3c
read 0x02 -> 0x3c
```

Online ILA export is implemented in:

```text
G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools\hbprobe_fpga_spi.py
```

Example force-trigger capture:

```powershell
python tools\hbprobe_fpga_spi.py ila-capture `
  --clock 1000000 --mode 0 `
  --post-depth 8 `
  --force-trigger `
  --out-prefix capture\fpga_spi_ila_internal_osc_20260709_1131
```

Example internal signal trigger on `bus_rd_en`:

```powershell
python tools\hbprobe_fpga_spi.py ila-capture `
  --clock 1000000 --mode 0 `
  --post-depth 8 `
  --trigger-mask 0x00020000 `
  --trigger-value 0x00020000 `
  --no-force-trigger `
  --out-prefix capture\fpga_spi_ila_bus_rd_trigger_20260709_1131
```

Generated files:

- `capture\fpga_spi_ila_internal_osc_20260709_1131.vcd`
- `capture\fpga_spi_ila_internal_osc_20260709_1131.sr`
- `capture\fpga_spi_ila_internal_osc_20260709_1131.dsl`
- `capture\fpga_spi_ila_bus_rd_trigger_20260709_1131.vcd`
- `capture\fpga_spi_ila_bus_rd_trigger_20260709_1131.sr`
- `capture\fpga_spi_ila_bus_rd_trigger_20260709_1131.dsl`

The non-force-trigger capture reported:

```text
samples=512 status=0x30 trigger_addr=0x032 trigger_index=502
final_wr_addr=0x03b wr_addr=0x03c sample_count=511
trigger sample word=0xc3120120, bus_rd_en=1, force=0
```

`sigrok-cli` successfully opened the generated `.sr` file:

```text
Samplerate: 21000000
Channels: 32
Logic unitsize: 4
Logic sample count: 512
```

## Next integration step

Keep all new code under this integration directory. The next step is to add a
4-channel Stage A synthetic source behind this same SPI/ILA debug base, then use
`ILA_SYS` plus a second capture-domain ILA to verify descriptor generation and
raw-ring write activity before adding real Gowin `PLL_SAMPLE/CLKDIV/IDES8`.

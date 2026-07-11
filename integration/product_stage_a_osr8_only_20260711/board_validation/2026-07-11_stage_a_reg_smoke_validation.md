# 2026-07-11 Stage-A S1 Register Smoke Board Validation

## Scope

Directory:

```text
integration/product_stage_a_osr8_only_20260711
```

Bitstream:

```text
impl/pnr/fpga_stage_a_reg_smoke_lq144.fs
```

Git HEAD during validation:

```text
2e6ba8a
```

Note: S1 files were uncommitted at validation time.

## Implemented RTL

- `rtl/pb_spi_reg_bridge_20260711.v`
- `rtl/pb_capture_reg_bank_20260711.v`
- `rtl/pb_stage_a_reg_smoke_lq144_top_20260711.v`

This stage only validates the USB-SPI register surface. It does not instantiate
sample PLL, capture datapath, QSPI, or internal ILA.

## Debug Pin Map

| DSLogic channel | FPGA pin | S1 signal |
| ---: | ---: | --- |
| CH0 | 23 | `osc_50m` divided by 512 |
| CH1 | 24 | `capture_active` |
| CH2 | 25 | `start_accepted_toggle` |
| CH3 | 26 | `invalid_start_cfg` |
| CH4 | 27 | `spi_req_toggle` |
| CH5 | 28 | `sys_wr_toggle` |
| CH6 | 29 | `sys_rd_toggle` |
| CH7 | 30 | `guarded_write_blocked_toggle` |

No DSLogic capture was required for S1 exit because the core S1 behavior is
covered by USB-SPI register readback. SPI waveform captures, if taken, must use
CS falling-edge trigger.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_reg_smoke_sim.ps1
```

Result:

```text
PASS tb_pb_capture_reg_bank_20260711
PASS tb_pb_spi_reg_bridge_20260711 version=0xc5 scratch=0x5a default=0xe5
PASS tb_pb_stage_a_reg_smoke_lq144_top_20260711
```

Text checks:

```powershell
rg -n -i "[o]sr[24]" integration\product_stage_a_osr8_only_20260711
```

Result: no match.

Self-contained project/script/sim path check:

```powershell
rg -n "\.\.\\|\.\./|D:\\hbpn|gw1nlv4qn88_frontend\\src|/src/|\\src\\" `
  integration\product_stage_a_osr8_only_20260711\fpga_stage_a_reg_smoke_lq144.gprj `
  integration\product_stage_a_osr8_only_20260711\scripts `
  integration\product_stage_a_osr8_only_20260711\sim
```

Result: no match.

## Gowin PR

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_reg_smoke_lq144.ps1
```

Result: pass on first `gw_sh` attempt.

Resource summary from `impl/pnr/fpga_stage_a_reg_smoke_lq144.rpt.txt`:

```text
Logic:      246/4608, 6%
Register:   190/3756, 6%
CLS:        200/2304, 9%
I/O Port:    14/120, 12%
Clock: PRIMARY 2/8, LW 1/8
```

Timing summary from `impl/pnr/fpga_stage_a_reg_smoke_lq144.tr`:

```text
Setup violated endpoints: 0
Hold violated endpoints: 0
osc_50m constraint: 50.000 MHz, actual Fmax: 96.615 MHz
spi_sck constraint: 1.000 MHz, actual Fmax: 79.970 MHz
```

Warning:

```text
PR1014: Generic routing resource will be used to clock signal 'spi_sck_d'
```

S1 treats this as non-blocking because `spi_sck` is the external slow SPI clock
domain and is asynchronous to `osc_50m`.

## FPGA SRAM Programming

Upload:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py upload --target sram --no-progress integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_reg_smoke_lq144.fs
```

Result:

```text
state_name=ready
expected_size=1168358
host_crc32=238878774
running_crc32=238878774
```

Program SRAM:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py program-sram --no-progress
```

Result:

```text
state_name=programmed
idcode=285227035
usercode_expected=26973
usercode_read=26973
status=0
```

## USB-SPI Register Smoke

Tool:

```text
D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py
```

Do not run multiple USB-SPI commands in parallel. Parallel host access can
produce libusb access-denied errors even when the FPGA path is working.

Key readbacks:

| Step | Register | Expected | Observed | Result |
| --- | --- | ---: | ---: | --- |
| version | `0x00` | `0xa8` | `0xa8` | pass |
| build id | `0x01` | `0x31` | `0x31` | pass |
| reset status | `0x03` | `0x01` | `0x01` | pass |
| scratch write/read | `0x02` | `0x5a` | `0x5a` | pass |
| legal bypass start | `0x04=0x01`, `0x03` | `0x03` | `0x03` | pass |
| legal bypass ctrl readback | `0x04` | `0x01` | `0x01` | pass |
| accepted count after bypass | `0x20` | `0x01` | `0x01` | pass |
| guarded write while active | write `0x05=0x00`, read `0x05` | `0x0f` | `0x0f` | pass |
| guarded violation reason | `0x23` | `0x20` | `0x20` | pass |
| stop after bypass | `0x03` | `0x01` | `0x01` | pass |
| reserved mode 1 start | write `0x04=0x03`, read `0x03` | `0x09` | `0x09` | pass |
| reserved mode 1 ctrl | `0x04` | `0x02` | `0x02` | pass |
| reserved mode 1 reason | `0x23` | `0x02` | `0x02` | pass |
| reserved mode 2 start | write `0x04=0x05`, read `0x03` | `0x09` | `0x09` | pass |
| reserved mode 2 ctrl | `0x04` | `0x04` | `0x04` | pass |
| reserved mode 2 reason | `0x23` | `0x02` | `0x02` | pass |
| legal OSR8 start | write `0x04=0x07`, read `0x03` | `0x03` | `0x03` | pass |
| legal OSR8 ctrl readback | `0x04` | `0x07` | `0x07` | pass |
| accepted count after OSR8 | `0x20` | `0x02` | `0x02` | pass |
| stop after OSR8 | `0x03` | `0x01` | `0x01` | pass |

After OSR8 stop, `CAPTURE_CTRL0` readback was `0x06`: `capture_active=0` and
`osr_mode_shadow=3`. This matches the documented readback semantics.

## Conclusion

S1 SPI register bank stage passes simulation, Gowin PR, SRAM programming, and
board-level USB-SPI validation. The stage exit criteria are met with USB-SPI
evidence. The next stage is S2 sample PLL SDIV=4 direct control and DSLogic CH0
clock observation.

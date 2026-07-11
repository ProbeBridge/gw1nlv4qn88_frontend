# 2026-07-11 Stage-A S2 PLL SDIV4 Board Validation

## Scope

Directory:

```text
integration/product_stage_a_osr8_only_20260711
```

Bitstream:

```text
impl/pnr/fpga_stage_a_pll_sdiv4_lq144.fs
```

Git HEAD during validation:

```text
2e6ba8a
```

Note: S2 files were uncommitted at validation time.

## Implemented RTL

- `rtl/pb_spi_reg_bridge_20260711.v`
- `rtl/pb_capture_reg_bank_20260711.v`
- `rtl/pb_rpll_sdiv4_dyn_20260711.v`
- `rtl/pb_sample_clock_ctrl_20260711.v`
- `rtl/pb_stage_a_pll_sdiv4_lq144_top_20260711.v`

This stage validates USB-SPI controlled Gowin rPLL dynamic parameters with
`CLKOUT -> FCLK` and `CLKOUTD(SDIV=4) -> PCLK`. It does not instantiate the
capture datapath.

## Debug Pin Map

| DSLogic channel | FPGA pin | S2 signal |
| ---: | ---: | --- |
| CH0 | 23 | `pll_ready ? sample_pclk : 1'b0` |
| CH1 | 24 | `pll_ready ? sample_fclk : 1'b0` |
| CH2 | 25 | `pll_raw_lock` |
| CH3 | 26 | `pll_ready` |
| CH4 | 27 | `pll_reset || pll_busy` |
| CH5 | 28 | `pll_profile_tag[0]` |
| CH6 | 29 | `pll_profile_tag[1]` |
| CH7 | 30 | `pll_profile_tag[2]` |

The DSLogic frequency measurements below use CH0 / FPGA pin23.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_pll_sdiv4_sim.ps1
```

Result:

```text
PASS tb_pb_sample_clock_ctrl_20260711
PASS tb_pb_stage_a_pll_sdiv4_lq144_top_20260711
```

The PLL controller reset logic was revised so `req_seen` resets to a constant
zero. This removed Gowin warning `DI0004` from synthesis.

## Gowin PR

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_pll_sdiv4_lq144.ps1
```

Result: pass on first `gw_sh` attempt.

Resource summary from `impl/pnr/fpga_stage_a_pll_sdiv4_lq144.rpt.txt`:

```text
Logic:      340/4608, 8%
Register:   238/3756, 7%
CLS:        273/2304, 12%
I/O Port:    14/120, 12%
rPLL:          1/2, 50%
Clock: PRIMARY 4/8, LW 1/8, GCLK_PIN 2/6
```

Timing summary from `impl/pnr/fpga_stage_a_pll_sdiv4_lq144.tr`:

```text
Setup violated endpoints: 0
Hold violated endpoints: 0
osc_50m constraint: 50.000 MHz, actual Fmax: 84.550 MHz
spi_sck constraint: 1.000 MHz, actual Fmax: 83.846 MHz
```

Warning:

```text
PR1014: Generic routing resource will be used to clock signal 'spi_sck_d'
```

S2 treats this as non-blocking for the same reason as S1: `spi_sck` is the
external slow SPI clock domain. No `DI0004` synthesis warning remains.

## FPGA SRAM Programming

Upload:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py upload --target sram --no-progress integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_pll_sdiv4_lq144.fs
```

Result:

```text
state_name=ready
expected_size=1168358
host_crc32=597097724
running_crc32=597097724
```

Program SRAM:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py program-sram --no-progress
```

Result:

```text
state_name=programmed
idcode=285227035
usercode_expected=27262
usercode_read=27262
status=0
```

## USB-SPI PLL Smoke

Tool:

```text
D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py
```

Observed baseline after a warm-up read:

| Register | Expected | Observed | Result |
| --- | ---: | ---: | --- |
| `VERSION` `0x00` | `0xa8` | `0xa8` | pass |
| `BUILD_ID` `0x01` | `0x32` | `0x32` | pass |
| `STATUS0` `0x03` | ready `0x01` | `0x01` | pass |
| `PLL_SDIV` `0x15` | `0x04` | `0x04` | pass |

One ad-hoc first read immediately after re-opening the USB device returned a
stale `VERSION=0x77`; repeated reads and the formal warm-up flow returned stable
`0xa8`. Treat the first transaction after programming or USB re-claim as a
dummy transaction.

Representative PLL profiles:

| Profile | Tag | IDSEL | FBDSEL | ODSEL | Status poll | Readback | Result |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- |
| `800M_OSR1` | `0x00` | `0x3f` | `0x38` | `0x3f` | `0x04 -> 0x01` | tag/params/SDIV match | pass |
| `400M_OSR1` | `0x04` | `0x3f` | `0x3c` | `0x3e` | `0x04 -> 0x01` | tag/params/SDIV match | pass |
| `100M_OSR8` | `0x09` | `0x3f` | `0x38` | `0x3f` | `0x04 -> 0x01` | tag/params/SDIV match | pass |
| `5M_OSR8` | `0x11` | `0x3b` | `0x3e` | `0x30` | `0x04 -> 0x01` | tag/params/SDIV match | pass |

`PLL_CTRL[0]` is a write-only relock pulse and reads back as zero.

## DSLogic PCLK Validation

Capture tool:

```text
D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py
```

All captures used `--trigger CH0=r --trigger-pos 10 --no-default-decoders` and
reported `triggers=1 overflow=0`.

| Profile | CH0 expected | DSLogic sample rate | Captured samples | Measured CH0 | Capture files |
| --- | ---: | ---: | ---: | ---: | --- |
| `5M_OSR8` | 5 MHz | 100 MHz | 99,328 | 4,999,949.56 Hz | `captures/ds_stage_a_pll_5m_pclk_ch0.sr`, `.dsl` |
| `100M_OSR8` | 100 MHz | 1 GHz | 199,680 | 100,000,000.00 Hz | `captures/ds_stage_a_pll_100m_pclk_ch0.sr`, `.dsl` |

Measured period details:

| Profile | Average period samples | Min | Max | Duty high fraction |
| --- | ---: | ---: | ---: | ---: |
| `5M_OSR8` | 20.0002018 | 19 | 21 | 0.50749 |
| `100M_OSR8` | 10.0 | 9 | 11 | 0.59734 |

The 100 MHz duty fraction is quantized by the 1 GHz one-channel capture. The
edge count and average period confirm continuous 100 MHz output.

## Conclusion

S2 PLL SDIV4 direct stage passes simulation, Gowin PR, FPGA SRAM programming,
USB-SPI profile control/readback, and DSLogic CH0 PCLK measurement. The next
stage is S3 OSR8-only lane4 processing.

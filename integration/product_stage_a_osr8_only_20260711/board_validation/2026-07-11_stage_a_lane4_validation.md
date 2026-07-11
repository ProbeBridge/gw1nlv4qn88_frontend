# 2026-07-11 Stage-A S3 OSR8-only Lane4 Board Validation

## Scope

Directory:

```text
integration/product_stage_a_osr8_only_20260711
```

Bitstream:

```text
impl/pnr/fpga_stage_a_lane4_lq144.fs
```

Git HEAD during validation:

```text
2e6ba8a
```

Note: S3 files were uncommitted at validation time.

## Implemented RTL

- `rtl/pb_spi_reg_bridge_20260711.v`
- `rtl/pb_capture_reg_bank_20260711.v`
- `rtl/pb_rpll_sdiv4_dyn_20260711.v`
- `rtl/pb_sample_clock_ctrl_20260711.v`
- `rtl/pb_osr8_filter_20260711.v`
- `rtl/pb_osr8_lane4_20260711.v`
- `rtl/pb_stage_a_lane4_lq144_top_20260711.v`

This stage validates the OSR8-only lane4 processing block with a synthetic
4-channel test pattern. It does not instantiate IDES8, raw ring, descriptor
FIFO, replay encoder, or internal ILA.

The S3 bitstream defaults to the validated 5 MHz PCLK profile:

```text
PLL_PROFILE_TAG=0x11
PLL_IDSEL=0x3b
PLL_FBDSEL=0x3e
PLL_ODSEL=0x30
PLL_SDIV=0x04
```

## Debug Pin Map

| DSLogic channel | FPGA pin | S3 signal |
| ---: | ---: | --- |
| CH0 | 23 | `sample_pclk` gated by PLL ready |
| CH1 | 24 | lane0 byte-valid toggle |
| CH2 | 25 | lane0 byte-valid level |
| CH3 | 26 | capture active synchronized into PCLK domain |
| CH4 | 27 | lane mode active |
| CH5 | 28 | `stage_last_byte0[0]` |
| CH6 | 29 | `stage_last_byte0[1]` |
| CH7 | 30 | `stage_last_byte0[2]` |

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_lane4_sim.ps1
```

Result:

```text
PASS tb_pb_osr8_filter_20260711
PASS tb_pb_osr8_lane4_20260711
PASS tb_pb_stage_a_lane4_lq144_top_20260711 bypass_count=1949 osr8_count=1217
```

The unit tests cover:

- majority8 `ones >= 5` -> 1.
- majority8 `ones <= 3` -> 0.
- majority8 `ones == 4` -> hold previous bit.
- bypass byte output every PCLK.
- OSR8 byte output every 8 PCLK.
- reserved mode does not produce lane data.

S1 and S2 regression simulations were also rerun and passed after the register
bank was parameterized for S3 stage status.

## Gowin PR

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_lane4_lq144.ps1
```

Result: pass on first `gw_sh` attempt after CDC and SDC fixes.

Resource summary from `impl/pnr/fpga_stage_a_lane4_lq144.rpt.txt`:

```text
Logic:      390/4608, 9%
Register:   304/3756, 9%
CLS:        307/2304, 14%
I/O Port:    14/120, 12%
rPLL:          1/2, 50%
Clock: PRIMARY 3/8, LW 1/8, GCLK_PIN 2/6
```

Timing summary from `impl/pnr/fpga_stage_a_lane4_lq144.tr`:

```text
Setup violated endpoints: 0
Hold violated endpoints: 0
osc_50m constraint: 50.000 MHz, actual Fmax: 78.343 MHz
spi_sck constraint: 1.000 MHz, actual Fmax: 83.775 MHz
capture_pclk_5m constraint: 5.000 MHz, actual Fmax: 151.065 MHz
```

Warnings:

```text
NL0002: pb_osr8_filter_20260711 instances were swept in optimization
TA1123: capture_pclk_5m frequency does not match the rPLL static CLKOUTD estimate
PR1014: Generic routing resource will be used to clock signal 'spi_sck_d'
```

`NL0002` is expected because this S3 top uses fixed synthetic input patterns and
Gowin optimizes the small combinational filter hierarchy into the lane4 logic.
`TA1123` is expected because S3 intentionally constrains `CLKOUTD` as the
runtime 5 MHz dynamic profile used for this stage, while the rPLL primitive still
has static default parameters. `PR1014` is the same slow external SPI clock
warning recorded in S1/S2.

## FPGA SRAM Programming

Upload:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py upload --target sram --no-progress integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_lane4_lq144.fs
```

Result:

```text
state_name=ready
expected_size=1168358
host_crc32=299823098
running_crc32=299823098
```

Program SRAM:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py program-sram --no-progress
```

Result:

```text
state_name=programmed
idcode=285227035
usercode_expected=38305
usercode_read=38305
status=0
```

## USB-SPI Lane4 Smoke

Tool:

```text
D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_fpga_spi.py
```

Observed baseline after a warm-up read:

| Register | Expected | Observed | Result |
| --- | ---: | ---: | --- |
| `VERSION` `0x00` | `0xa8` | `0xa8` | pass |
| `BUILD_ID` `0x01` | `0x33` | `0x33` | pass |
| `STATUS0` `0x03` | ready `0x01` | `0x01` | pass |
| `PLL_PROFILE_TAG` `0x14` | `0x11` | `0x11` | pass |
| `PLL_IDSEL` `0x10` | `0x3b` | `0x3b` | pass |
| `PLL_FBDSEL` `0x11` | `0x3e` | `0x3e` | pass |
| `PLL_ODSEL` `0x12` | `0x30` | `0x30` | pass |
| `PLL_SDIV` `0x15` | `0x04` | `0x04` | pass |

One first transaction after USB re-claim returned stale `VERSION=0x77`, matching
the S2 observation. The formal flow discards a warm-up read.

Mode results with `CH_EN0=0x01`:

| Mode | Start write | Active status | Stop status | `COUNT0` | `LAST_BYTE0` | Result |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| bypass | `0x04=0x01` | `0x03` | `0x01` | 34128 | `0x4f` | pass |
| OSR8 | `0x04=0x07` | `0x03` | `0x01` | 5200 | `0x55` | pass |

The USB-SPI count ratio was `34128 / 5200 = 6.563`. This count includes
software start/stop and SPI transaction time, so DSLogic is the authoritative
valid-rate measurement.

Reserved mode 1 rejection was rechecked:

```text
write CAPTURE_CTRL0=0x03
STATUS0=0x09
CAPTURE_CTRL0 readback=0x02
INVALID_CFG=0x02
```

## DSLogic Lane Timing Validation

Capture tool:

```text
D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py
```

All captures used:

```text
--samplerate 100MHz --samples 200000 --channels 0-1 --trigger CH0=r --trigger-pos 10 --threshold 1.8 --no-default-decoders
```

Both captures reported `triggers=1 overflow=0`.

| Mode | CH0 PCLK measured | CH1 valid-toggle measured | Ratio | Capture files |
| --- | ---: | ---: | ---: | --- |
| bypass | 4,999,974.93 Hz | 2,499,987.45 Hz | CH0/CH1 = 2.000000 | `captures/ds_stage_a_lane4_bypass_ch0_ch1.sr`, `.dsl` |
| OSR8 | 4,999,974.93 Hz | 312,498.41 Hz | CH0/CH1 = 16.000001 | `captures/ds_stage_a_lane4_osr8_ch0_ch1.sr`, `.dsl` |

CH1 is a toggle that flips on each lane0 output byte. Therefore the output byte
event rate is `2 * CH1`. The measured byte event rates are:

```text
bypass byte event rate = 4,999,974.90 Hz ~= PCLK
OSR8 byte event rate   =   624,996.81 Hz ~= PCLK / 8
```

This validates the S3 rate behavior: bypass outputs one byte per PCLK, OSR8
outputs one packed byte per 8 PCLK.

## Conclusion

S3 OSR8-only lane4 stage passes simulation, Gowin PR with timing closure, FPGA
SRAM programming, USB-SPI register validation, and DSLogic CH0/CH1 timing
validation. The next stage is S4 4-channel raw ring and descriptor FIFO.

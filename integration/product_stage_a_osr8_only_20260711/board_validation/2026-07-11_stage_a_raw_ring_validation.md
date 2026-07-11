# 2026-07-11 Stage-A S4 4ch Raw Ring Board Validation

## Scope

S4 validates the first 4-channel raw ring stage in the self-contained
`product_stage_a_osr8_only_20260711` workspace.

New RTL:

- `rtl/pb_block_descriptor_fifo_20260711.v`
- `rtl/pb_raw_ring_4ch_20260711.v`
- `rtl/pb_stage_a_raw_ring_lq144_top_20260711.v`

The S4 bitstream keeps the S3 lane4 synthetic source and adds a 4-channel raw
ring. Only a full 4-channel valid group is written to the raw ring. Partial
valid groups are counted as drops.

The first board validation was a low-speed functional smoke of the raw ring
plumbing. It intentionally used the already-validated 5 MHz PCLK profile
inherited from S3 so that USB-SPI readback and DSLogic edge-rate checks were
easy to observe.

This report also includes the supplemental product-rate `OSR1_BYPASS`
validation requested after review. Per the detailed design, the lowest product
`OSR1_BYPASS` profile is `hardware_sample_rate=160MS/s`, `FCLK=80MHz`,
`PCLK=20MHz`.

## Bitstream

```text
impl/pnr/fpga_stage_a_raw_ring_lq144.fs
VERSION=0xa8
BUILD_ID=0x34
Default PLL profile for this S4 smoke: 5 MHz PCLK, SDIV=4, profile tag 0x11
```

SRAM programming through P4 DAPLink passed:

```text
upload expected_size=1773030 crc32=3759580874
program-sram idcode=285227035 fs_idcode=285227035
usercode_expected=51071 usercode_read=51071
state=programmed
jtag_clock_hz=4000000
```

## Debug Pin Map

DSLogic fixed wiring: CH0..CH7 = FPGA pin 23..30.

| DSLogic channel | FPGA pin | S4 signal |
| ---: | ---: | --- |
| CH0 | 23 | FCLK gated by PLL ready |
| CH1 | 24 | PCLK gated by PLL ready |
| CH2 | 25 | lane0 byte-valid toggle |
| CH3 | 26 | raw ring write toggle |
| CH4 | 27 | raw ring block-commit toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | raw ring overflow seen |
| CH7 | 30 | raw ring drop seen |

## Simulation

Commands:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_reg_smoke_sim.ps1
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_pll_sdiv4_sim.ps1
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_lane4_sim.ps1
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_raw_ring_sim.ps1
```

Result:

```text
PASS tb_pb_capture_reg_bank_20260711
PASS tb_pb_spi_reg_bridge_20260711
PASS tb_pb_stage_a_reg_smoke_lq144_top_20260711
PASS tb_pb_sample_clock_ctrl_20260711
PASS tb_pb_stage_a_pll_sdiv4_lq144_top_20260711
PASS tb_pb_osr8_filter_20260711
PASS tb_pb_osr8_lane4_20260711
PASS tb_pb_stage_a_lane4_lq144_top_20260711 bypass_count=1949 osr8_count=1217
PASS tb_pb_raw_ring_4ch_20260711
PASS tb_pb_stage_a_raw_ring_lq144_top_20260711 bypass_count=9999 osr8_count=1249 partial_drop=15
```

## Gowin PR

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_raw_ring_lq144.ps1
```

Resource summary from `impl/pnr/fpga_stage_a_raw_ring_lq144.rpt.txt`:

| Resource | Usage |
| --- | ---: |
| Logic | 699 / 4608, 16% |
| Register | 706 / 3756, 19% |
| CLS | 601 / 2304, 27% |
| I/O Port | 14 / 120, 12% |
| BSRAM | 1 / 10, 10% |
| rPLL | 1 / 2, 50% |

Timing summary from `impl/pnr/fpga_stage_a_raw_ring_lq144.tr`:

| Clock | Constraint | Actual Fmax |
| --- | ---: | ---: |
| `osc_50m` | 50.000 MHz | 70.149 MHz |
| `spi_sck` | 1.000 MHz | 91.063 MHz |
| `capture_pclk_5m` | 5.000 MHz | 78.627 MHz |

Setup violated endpoints: 0.

Hold violated endpoints: 0.

Notes:

- Gowin extracted RAM for both `ring_mem` and `fifo_mem`; final placement uses
  1 BSRAM.
- `NL0002` on selected `pb_osr8_filter_20260711` instances is expected because
  the S4 top still uses fixed synthetic patterns.
- `TA1123` is expected for the runtime PLL profile constraint.
- `PR1014` on `spi_sck_d` is the known slow external SPI-domain routing warning.

## USB-SPI Validation

USB-SPI mode 0, 1 MHz.

Initial readback:

| Register | Value |
| --- | ---: |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x34` |
| `STATUS0` | `0x01` |
| `PLL_IDSEL` | `0x3b` |
| `PLL_FBDSEL` | `0x3e` |
| `PLL_ODSEL` | `0x30` |
| `PLL_PROFILE_TAG` | `0x11` |
| `PLL_SDIV` | `0x04` |

Capture readback:

| Mode | `CH_EN0` | `COUNT0` | `PTR` | `BLOCK_COUNT` | `RING_STATUS` | `DROP` | `OVF` | raw word bytes | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |
| bypass | `0x0f` | 16692 | 52 | 260 | `0x17` | 0 | 65 | `ff 10 21 32` | pass |
| OSR8 | `0x0f` | 3187 | 115 | 49 | `0x17` | 0 | 12 | `aa 00 ff 00` | pass |
| partial | `0x01` | 0 | 0 | 0 | `0x08` | 136 | 0 | unchanged | pass |

Bypass raw word validates channel order:

```text
CH1 = CH0 + 0x11
CH2 = CH0 + 0x22
CH3 = CH0 + 0x33
```

OSR8 raw word validates the S4 top synthetic OSR8 stream:

```text
CH0 = 0x55 or 0xaa depending start phase
CH1 = 0x00 tie-hold
CH2 = 0xff majority one
CH3 = 0x00 majority zero
```

Reserved mode still rejects:

```text
write CAPTURE_CTRL0=0x03
STATUS0=0x09
CAPTURE_CTRL0 readback=0x02
INVALID_CFG=0x02
```

## DSLogic Low-Speed Smoke

Capture tool:

```text
D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py
```

Both captures used:

```text
--samplerate 100MHz --samples 200000 --channels 0-3 --trigger CH0=r --trigger-pos 10 --threshold 1.8 --no-default-decoders
```

Both captures reported `triggers=1 overflow=0`.

These low-speed smoke captures were taken before the FCLK/PCLK debug remap. In
these files, CH0 was PCLK, CH1 was lane0 byte-valid toggle, CH2 was raw ring
write toggle, and CH3 was raw ring block-commit toggle.

| Smoke mode | CH0 PCLK | CH1 lane toggle | CH2 ring-write toggle | CH3 block-commit toggle | Ratio checks | Capture files |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| bypass | 4,999,949.92 Hz | 2,499,987.48 Hz | 2,499,987.48 Hz | 39,062.30 Hz | CH0/CH1 ~= 2, CH0/CH2 ~= 2, CH0/CH3 ~= 128 | `captures/ds_stage_a_raw_ring_bypass_ch0_ch3.sr`, `.dsl` |
| OSR8 | 4,999,974.96 Hz | 312,498.43 Hz | 312,498.43 Hz | 4,882.78 Hz | CH0/CH1 = 16, CH0/CH2 = 16, CH0/CH3 ~= 1024 | `captures/ds_stage_a_raw_ring_osr8_ch0_ch3.sr`, `.dsl` |

CH1 and CH2 are toggles, so their event rates are `2 * measured rising-edge
frequency`. CH3 toggles once per 64 raw ring writes, so its rising-edge
frequency is `byte_event_rate / 128`.

## DSLogic 160MS/s Bypass Product-Rate Validation

S4 debug mapping was changed and the bitstream was rebuilt so DSLogic can
observe both sample clocks:

```text
CH0 / FPGA pin23 = FCLK
CH1 / FPGA pin24 = PCLK
CH2 / FPGA pin25 = lane0 byte-valid toggle
CH3 / FPGA pin26 = raw ring write toggle
CH4 / FPGA pin27 = raw ring block-commit toggle
```

Rebuilt bitstream:

```text
impl/pnr/fpga_stage_a_raw_ring_lq144.fs
upload expected_size=1773030 crc32=3467363308
program-sram idcode=285227035 fs_idcode=285227035
usercode_expected=24156 usercode_read=24156
state=programmed
```

Simulation and PR after the debug remap:

```text
PASS tb_pb_raw_ring_4ch_20260711
PASS tb_pb_stage_a_raw_ring_lq144_top_20260711 bypass_count=9999 osr8_count=1249 partial_drop=15
Logic 699/4608, Register 706/3756, BSRAM 1/10, rPLL 1/2
setup violated endpoints=0
hold violated endpoints=0
```

USB-SPI configured the product-rate bypass PLL profile:

| Register | Value |
| --- | ---: |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x34` |
| `PLL_PROFILE_TAG` | `0x04` |
| `PLL_IDSEL` | `0x3b` |
| `PLL_FBDSEL` | `0x38` |
| `PLL_ODSEL` | `0x3c` |
| `PLL_SDIV` | `0x04` |
| `STATUS0` before start | `0x01` |

This profile corresponds to:

```text
hardware_sample_rate = 160MS/s
physical_rate        = 160MHz
FCLK                 = 80MHz
PCLK                 = 20MHz
```

USB-SPI readback after capture stop:

| Register | Value |
| --- | ---: |
| `STATUS0` | `0x11` |
| `CAPTURE_CTRL0` | `0x00` |
| `COUNT0` | 50272 |
| `STAGE_PTR` | 96 |
| `BLOCK_COUNT` | 34577 |
| `STAGE_STATUS` | `0x17` |
| `DROP_COUNT` | 0 |
| `OVERFLOW_COUNT` | 196 |
| `RAW_WORD0_B0..B3` | `ff 10 21 32` |
| `DESC_LEVEL` | 16 |
| `DESC_OVF_COUNT` | 1 |

The raw word still validates channel-major order:

```text
CH1 = CH0 + 0x11
CH2 = CH0 + 0x22
CH3 = CH0 + 0x33
```

DSLogic capture command:

```text
--samplerate 1GHz --samples 1000000 --channels 0-4 --trigger CH0=r --trigger-pos 10 --threshold 1.8 --no-default-decoders
```

Capture result: `triggers=1 overflow=0`.

| Signal | Expected | Measured rising-edge frequency | Ratio |
| --- | ---: | ---: | ---: |
| CH0 FCLK | 80 MHz | 79,999,639.79 Hz | - |
| CH1 PCLK | 20 MHz | 19,999,899.94 Hz | CH0/CH1 = 4.000002 |
| CH2 lane valid toggle | 10 MHz | 9,999,949.97 Hz | CH1/CH2 = 2.000000 |
| CH3 ring write toggle | 10 MHz | 9,999,949.97 Hz | CH1/CH3 = 2.000000 |
| CH4 block commit toggle | 156.25 kHz | 156,249.22 Hz | CH1/CH4 = 128.000001 |

Capture files:

```text
captures/ds_stage_a_raw_ring_160m_bypass_ch0_ch4.sr
captures/ds_stage_a_raw_ring_160m_bypass_ch0_ch4.dsl
```

## Conclusion

S4 4ch raw ring passes simulation, Gowin PR with timing closure, SRAM
programming, USB-SPI register/raw-word validation, low-speed DSLogic timing
smoke, and 160MS/s product-rate bypass DSLogic validation. The next stage is S5
4ch Stage-A top integration around the raw ring status/readback path.
